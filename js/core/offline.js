// =========================================================
// js/core/offline.js
// Usar GymTrack sin señal en el gym.
//  - Registra el service worker (sw.js) para que la app abra sin red.
//  - Guarda en el teléfono (IndexedDB) una copia de tus datos para poder
//    ver ejercicios, rutinas e historial sin señal.
//  - Cola de entrenos por subir: si al tocar "Finalizar" no hay señal, el
//    entreno queda guardado en el teléfono y se sube solo al volver la
//    conexión. Cada entreno lleva su hora exacta de fin; antes de subirlo
//    se revisa si ya está en Supabase, así nunca se duplica ni se pierde.
// =========================================================
import { state } from './state.js';

const QUEUE_KEY = 'gymtrack_pending_workouts_v1';
const DB_NAME = 'gymtrack-offline';
const STORE = 'kv';
const RETRY_MS = 60 * 1000;

let _deps = null;          // { getSession, saveWorkout, onSynced }
let _flushing = null;
let _pill = null;
const _inFlight = new Set();  // entrenos que se están subiendo ahora (evita subir dos veces)

// ---------------------------------------------------------
// Errores de red
// ---------------------------------------------------------
export function isNetworkError(e) {
  if (!navigator.onLine) return true;
  const msg = String(e?.message || e || '');
  return e?.name === 'AuthRetryableFetchError' ||
    /failed to fetch|load failed|networkerror|network request failed|fetch failed|timeout|sin conexión/i.test(msg);
}

// Errores que se arreglan solos al volver la señal o renovar la sesión.
function isRetryable(e) {
  const msg = String(e?.message || e || '');
  return isNetworkError(e) ||
    /jwt expired|invalid jwt|auth session missing|not authenticated|sin sesión|ya se está subiendo/i.test(msg) ||
    (e?.status >= 500) || /^5\d\d$/.test(String(e?.code || ''));
}

export function withTimeout(promise, ms, label = 'timeout') {
  let t;
  return Promise.race([
    promise.finally(() => clearTimeout(t)),
    new Promise((_, rej) => { t = setTimeout(() => rej(new Error(label)), ms); })
  ]);
}

// ---------------------------------------------------------
// Cola de entrenos por subir (localStorage: escritura inmediata y segura)
// ---------------------------------------------------------
export function getQueue() {
  try {
    const q = JSON.parse(localStorage.getItem(QUEUE_KEY) || '[]');
    return Array.isArray(q) ? q : [];
  } catch { return []; }
}

function saveQueue(q) {
  localStorage.setItem(QUEUE_KEY, JSON.stringify(q));
  renderPill();
}

function newId() {
  return (crypto.randomUUID ? crypto.randomUUID() : Date.now() + '-' + Math.random().toString(36).slice(2));
}

// Crea la entrada que representa un entreno terminado (aún sin subir).
export function makeWorkoutEntry({ name, blocks, durationMinutes }) {
  return {
    cid: newId(),
    userId: state.session?.user?.id || null,
    name,
    blocks,
    durationMinutes: Number.isFinite(durationMinutes) ? durationMinutes : null,
    performedAt: new Date().toISOString(),
    tries: 0,
    lastError: null
  };
}

export function enqueueWorkout(entry) {
  const q = getQueue();
  if (!q.some(x => x.cid === entry.cid)) q.push(entry);
  saveQueue(q);   // si esto falla (memoria llena) el error sube y el borrador se conserva
}

// Corregir un entreno que todavía no se subió.
export function updatePendingWorkout(cid, blocks) {
  const q = getQueue(), it = q.find(x => x.cid === cid);
  if (!it || _inFlight.has(cid)) throw new Error('ese entreno se está subiendo. Cerrá y abrí el historial, y corregilo ahí.');
  const next = blocks.filter(b => b.sets.length).map(b => ({
    exercise_id: b.exercise_id, name: b.name,
    notes: it.blocks.find(x => String(x.exercise_id) === String(b.exercise_id))?.notes || '',
    sets: b.sets.map(({ id, ...s }) => s)
  }));
  it.blocks = next;
  it.lastError = null;
  saveQueue(q);
}

function removeFromQueue(cid) {
  saveQueue(getQueue().filter(x => x.cid !== cid));
}

function pendingForUser() {
  const uid = state.session?.user?.id || null;
  return getQueue().filter(x => !x.userId || !uid || x.userId === uid);
}

// Sube un entreno. Lo usan "Finalizar" y la cola; nunca dos a la vez.
async function uploadWorkout(entry) {
  if (_inFlight.has(entry.cid)) throw new Error('Ya se está subiendo');
  _inFlight.add(entry.cid);
  try {
    return await _deps.saveWorkout(entry.name, entry.blocks, state.db.exercises, {
      durationMinutes: entry.durationMinutes,
      performedAt: entry.performedAt
    });
  } finally { _inFlight.delete(entry.cid); }
}

// "Finalizar": primero queda guardado en el teléfono y después se sube.
// Devuelve { saved: true } si ya está en Supabase, o { queued: true } si
// quedó en el teléfono por falta de señal. Otros errores (p. ej. un
// ejercicio que ya no existe) se lanzan para que el entreno siga abierto.
export async function submitWorkout(entry) {
  enqueueWorkout(entry);
  if (!navigator.onLine) return { queued: true };
  try {
    await withTimeout(uploadWorkout(entry), 20000);
    removeFromQueue(entry.cid);
    return { saved: true };
  } catch (e) {
    if (isRetryable(e)) {
      renderPill();
      return { queued: true, error: e };
    }
    removeFromQueue(entry.cid);
    throw e;
  }
}

// Sube todo lo pendiente, de a uno y en orden.
export function flushQueue() {
  if (_flushing) return _flushing;
  _flushing = (async () => {
    const result = { synced: 0, failed: 0 };
    if (!_deps || !navigator.onLine) return result;
    const pending = pendingForUser();
    if (!pending.length) return result;

    let session = null;
    try { session = await withTimeout(_deps.getSession(), 8000); } catch {}
    if (!session) return result;   // sin sesión válida todavía (o sin señal real)

    for (const entry of pending) {
      if (_inFlight.has(entry.cid)) continue;
      try {
        await withTimeout(uploadWorkout(entry), 30000);
        removeFromQueue(entry.cid);
        result.synced++;
      } catch (e) {
        result.failed++;
        const q = getQueue();
        const it = q.find(x => x.cid === entry.cid);
        if (it) {
          it.tries = (it.tries || 0) + 1;
          it.lastError = isRetryable(e) ? null : String(e?.message || e);
          saveQueue(q);
        }
        if (isRetryable(e)) break;   // se cayó la señal: reintentar luego
      }
    }
    if (result.synced && _deps.onSynced) {
      try { await _deps.onSynced(result); } catch (e) { console.warn(e); }
    }
    return result;
  })().finally(() => { _flushing = null; renderPill(); });
  return _flushing;
}

// Agrega los entrenos pendientes al historial que se ve en pantalla.
export function overlayPending(db) {
  const exById = new Map((db.exercises || []).map(e => [String(e.id), e]));
  const known = new Set((db.workouts || []).map(w => Date.parse(w.date)));
  const extra = pendingForUser()
    .filter(p => !known.has(Date.parse(p.performedAt)))
    .map(p => ({
      id: 'pending-' + p.cid,
      name: p.name,
      date: p.performedAt,
      type: 'strength',
      notes: '',
      pending: true,
      ex: p.blocks.map(b => {
        const ex = exById.get(String(b.exercise_id)) || {};
        return {
          exercise_id: b.exercise_id ?? ex.id ?? null,
          name: ex.name || b.name,
          muscle_group: ex.muscle_group || '',
          radar_group: ex.radar_group || null,
          type: ex.type || 'weight',
          sets: b.sets.map(s => ({
            w: s.w || 0, reps: s.reps || 0,
            duration_sec: s.duration_sec ?? null,
            distance_km: s.distance_km ?? null,
            note: s.note || '',
            kind: s.kind || 'normal'
          }))
        };
      })
    }));
  if (!extra.length) return db;
  db.workouts = [...extra, ...(db.workouts || [])]
    .sort((a, b) => Date.parse(b.date) - Date.parse(a.date));
  return db;
}

// ---------------------------------------------------------
// Copia de los datos en el teléfono (IndexedDB)
// ---------------------------------------------------------
function openDb() {
  return new Promise((resolve, reject) => {
    if (!('indexedDB' in window)) return reject(new Error('Sin IndexedDB'));
    const req = indexedDB.open(DB_NAME, 1);
    req.onupgradeneeded = () => req.result.createObjectStore(STORE);
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

async function kv(mode, fn) {
  const db = await openDb();
  try {
    return await new Promise((resolve, reject) => {
      const tx = db.transaction(STORE, mode);
      const req = fn(tx.objectStore(STORE));
      tx.oncomplete = () => resolve(req?.result);
      tx.onerror = () => reject(tx.error);
      tx.onabort = () => reject(tx.error);
    });
  } finally { db.close(); }
}

export async function saveSnapshot(userId, db) {
  if (!userId) return;
  try {
    const copy = { ...db, workouts: (db.workouts || []).filter(w => !w.pending) };
    await kv('readwrite', s => s.put({ db: copy, savedAt: Date.now() }, 'snapshot:' + userId));
  } catch (e) { console.warn('No pude guardar la copia sin señal', e); }
}

export async function loadSnapshot(userId) {
  if (!userId) return null;
  try { return (await kv('readonly', s => s.get('snapshot:' + userId))) || null; }
  catch { return null; }
}

// ---------------------------------------------------------
// Aviso en pantalla: "Sin señal" / "1 entreno por subir"
// ---------------------------------------------------------
function renderPill() {
  if (!_pill) return;
  const pending = pendingForUser();
  const offline = !navigator.onLine;
  const withError = pending.find(p => p.lastError);
  let text = '';
  if (pending.length) {
    const n = pending.length;
    text = (withError ? 'Error · ' : '') + (n === 1 ? '1 entreno por subir' : `${n} entrenos por subir`);
    if (_flushing) text = 'Subiendo entreno…';
  } else if (offline) {
    text = 'Sin señal · lo que registres se guarda en el teléfono';
  }
  _pill.textContent = text;
  _pill.classList.toggle('hidden', !text);
  _pill.classList.toggle('warn', !!withError);
}

function onPillClick() {
  const pending = pendingForUser();
  if (!pending.length) return;
  const withError = pending.find(p => p.lastError);
  if (!navigator.onLine) {
    alert('Tus entrenos están guardados en el teléfono y se suben solos cuando vuelva la señal.');
    return;
  }
  if (withError) {
    alert('No pude subir "' + withError.name + '": ' + withError.lastError +
      '\n\nSigue guardado en el teléfono. Voy a intentarlo de nuevo ahora.');
  }
  flushQueue();
}

// ---------------------------------------------------------
// Service worker
// ---------------------------------------------------------
export function registerServiceWorker() {
  if (!('serviceWorker' in navigator)) return;
  if (!/^https:|^http:\/\/localhost|^http:\/\/127\./.test(location.href)) return;
  // Versión nueva (Santiago, 30 dic): se aplica solo mientras la app abre,
  // antes de tocar nada; nunca a mitad de uso (entreno, ruta grabando,
  // escribiendo, una ventana abierta). Si llega más tarde, espera a la
  // próxima apertura o a volver a la app después de un rato sin nada en curso.
  const sw = navigator.serviceWorker;
  const hadController = !!sw.controller;
  const OPENING_MS = 12000;        // la app "está abriendo" durante estos segundos sin tocar nada
  const AWAY_MS = 15 * 60 * 1000;  // volver después de esto cuenta como abrir
  let openedAt = Date.now();
  let touched = false;
  let hiddenAt = 0;
  let applying = false;
  let reloaded = false;
  let reg = null;

  const markTouched = () => { touched = true; };
  const watchTouch = () => {
    touched = false;
    ['pointerdown', 'keydown'].forEach(ev => window.addEventListener(ev, markTouched, { once: true, capture: true }));
  };
  watchTouch();

  const busy = () => {
    if (document.querySelector('#exerciseLog .exercise-card')) return true;          // entreno abierto
    if (typeof window.gtRouteBusy === 'function' && window.gtRouteBusy()) return true; // ruta grabando o en pausa
    const a = document.activeElement;
    if (a && /^(INPUT|TEXTAREA|SELECT)$/.test(a.tagName)) return true;
    if (document.querySelector('#modal:not(.hidden), .xp, .tour, .rt-sheet, .rt-share, .fm-modal')) return true;
    return false;
  };
  const opening = () => !touched && Date.now() - openedAt < OPENING_MS && !busy();

  const reload = () => { if (reloaded) return; reloaded = true; location.reload(); };
  const applyIfOpening = () => {
    if (!reg || !reg.waiting || applying || !opening()) return;
    applying = true;
    reg.waiting.postMessage({ type: 'skip-waiting' });
  };

  // La versión nueva pregunta si esta página sabe esperar: sí.
  sw.addEventListener('message', (e) => {
    if (e.data && e.data.type === 'gt-hello' && e.ports && e.ports[0]) e.ports[0].postMessage('gt-waits');
  });
  let pendingReload = false;
  sw.addEventListener('controllerchange', () => {
    if (!hadController && !applying) return;     // primera instalación: nada que recargar
    if (applying || opening()) reload();
    else pendingReload = true;                   // tomó el control a mitad de uso: recargar en la próxima apertura
  });

  window.addEventListener('load', async () => {
    try {
      reg = await sw.register('sw.js');
      // Una versión nueva bajada en otra visita: aplicarla ahora que abre.
      applyIfOpening();
      reg.addEventListener('updatefound', () => {
        const nw = reg.installing;
        nw?.addEventListener('statechange', () => { if (nw.state === 'installed') applyIfOpening(); });
      });
      await sw.ready;
      // Guardar también lo que ya se cargó en esta visita (p. ej. la
      // librería de Supabase y sus módulos internos).
      const urls = performance.getEntriesByType('resource').map(e => e.name)
        .filter(u => /^https:\/\/esm\.sh\//.test(u) || u.startsWith(location.origin));
      (reg.active || sw.controller)?.postMessage({ type: 'cache-urls', urls });
      // El iPhone deja la app abierta en segundo plano: volver después de un
      // rato, sin nada en curso, cuenta como abrir.
      document.addEventListener('visibilitychange', () => {
        if (document.visibilityState === 'hidden') { hiddenAt = Date.now(); return; }
        if (hiddenAt && Date.now() - hiddenAt >= AWAY_MS && !busy()) {
          openedAt = Date.now();
          watchTouch();
          if (pendingReload) { reload(); return; }
          applyIfOpening();
        }
        reg.update().catch(() => {});
      });
    } catch (e) { console.warn('Service worker no registrado', e); }
  });
}

// ---------------------------------------------------------
// Init
// ---------------------------------------------------------
export function initOffline({ getSession, saveWorkout, onSynced } = {}) {
  _deps = { getSession, saveWorkout, onSynced };

  _pill = document.createElement('button');
  _pill.type = 'button';
  _pill.id = 'syncPill';
  _pill.className = 'sync-pill hidden';
  _pill.setAttribute('aria-live', 'polite');
  _pill.onclick = onPillClick;
  document.body.appendChild(_pill);

  window.addEventListener('online', () => { renderPill(); flushQueue(); });
  window.addEventListener('offline', renderPill);
  document.addEventListener('visibilitychange', () => {
    if (!document.hidden) flushQueue();
  });
  setInterval(() => { if (pendingForUser().length) flushQueue(); }, RETRY_MS);
  renderPill();
}

export function refreshSyncPill() { renderPill(); }
