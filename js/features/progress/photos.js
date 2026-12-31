// =========================================================
// js/features/progress/photos.js
// Fotos de progreso y medidas (brazo, pecho, cintura).
//  - Las fotos se guardan SOLO en este teléfono (IndexedDB), separadas
//    por cuenta. No se suben a Supabase ni a ningún otro lado.
//  - Las medidas van a body_measurements, igual que las del modal por
//    zona (así también las usan el % de grasa US Navy y la silueta).
//  - Comparar: dos fechas lado a lado, con la diferencia de cada medida.
// =========================================================
import { esc, todayLocalISO, parseNum, fmtDateLong } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { saveLocal } from '../../core/persistence.js';
import { USE_SUPABASE } from '../../../config.js';
import * as SB from '../../../supabase-client.js';

let _onDataChanged = null;
export function initPhotos({ onDataChanged } = {}) { _onDataChanged = onDataChanged || null; }

export const POSES = [
  { id: 'frente',  label: 'Frente' },
  { id: 'lado',    label: 'Lado' },
  { id: 'espalda', label: 'Espalda' }
];

// Medidas de este registro. `better`: hacia dónde es "mejor" el cambio
// (solo para el color de la diferencia; es una guía, no un juicio).
const FIELDS = [
  { key: 'biceps_r', label: 'Brazo der.', better: 'up' },
  { key: 'biceps_l', label: 'Brazo izq.', better: 'up' },
  { key: 'chest',    label: 'Pecho',      better: 'up' },
  { key: 'waist',    label: 'Cintura',    better: 'down' }
];
const FIELD_KEYS = FIELDS.map(f => f.key);

const REMIND_DAYS = 28;
const MAX_SIDE = 1280;     // lado más largo de la foto guardada (px)
const JPEG_QUALITY = 0.82;

// ---------------------------------------------------------
// IndexedDB
// ---------------------------------------------------------
const DB_NAME = 'gymtrack-photos';
const STORE = 'photos';
let _dbPromise = null;

function uid() { return state.session?.user?.id || 'local'; }

function openDB() {
  if (_dbPromise) return _dbPromise;
  _dbPromise = new Promise((resolve, reject) => {
    if (!('indexedDB' in window)) return reject(new Error('Este navegador no permite guardar fotos'));
    const req = indexedDB.open(DB_NAME, 1);
    req.onupgradeneeded = () => {
      const db = req.result;
      if (!db.objectStoreNames.contains(STORE)) {
        const st = db.createObjectStore(STORE, { keyPath: 'id' });
        st.createIndex('uid', 'uid', { unique: false });
      }
    };
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => { _dbPromise = null; reject(req.error); };
  });
  return _dbPromise;
}

function tx(mode, fn) {
  return openDB().then(db => new Promise((resolve, reject) => {
    const t = db.transaction(STORE, mode);
    const st = t.objectStore(STORE);
    let out;
    Promise.resolve(fn(st)).then(v => { out = v; });
    t.oncomplete = () => resolve(out);
    t.onerror = () => reject(t.error);
    t.onabort = () => reject(t.error || new Error('Guardado cancelado'));
  }));
}

function reqP(req) {
  return new Promise((resolve, reject) => {
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

async function listPhotos() {
  try {
    return await tx('readonly', st => reqP(st.index('uid').getAll(uid())));
  } catch { return []; }
}

function photoId(date, pose) { return `${uid()}|${date}|${pose}`; }

async function putPhoto(date, pose, blob) {
  const row = { id: photoId(date, pose), uid: uid(), date, pose, blob, created: Date.now() };
  await tx('readwrite', st => reqP(st.put(row)));
}

// Para la copia de seguridad (features/backup.js). Acá un error de lectura sí
// se avisa: si no, la copia saldría sin fotos sin que nadie se entere.
export const allPhotos = () => tx('readonly', st => reqP(st.index('uid').getAll(uid())));
export const addPhoto = putPhoto;

async function deletePhotosOfDate(date) {
  await tx('readwrite', st => Promise.all(POSES.map(p => reqP(st.delete(photoId(date, p.id))))));
}

// Pide al navegador no borrar estos datos si el teléfono se queda sin
// espacio. En iPhone, una app instalada en la pantalla de inicio ya
// los conserva; esto es un extra.
function askPersist() {
  try { navigator.storage?.persist?.(); } catch {}
}

// ---------------------------------------------------------
// Foto: achicar antes de guardar (una foto del iPhone pesa varios MB)
// ---------------------------------------------------------
function loadImage(file) {
  return new Promise((resolve, reject) => {
    const url = URL.createObjectURL(file);
    const img = new Image();
    img.onload = () => resolve({ img, url });
    img.onerror = () => { URL.revokeObjectURL(url); reject(new Error('No se pudo leer la foto')); };
    img.src = url;
  });
}

async function shrinkPhoto(file) {
  const { img, url } = await loadImage(file);
  try {
    const w0 = img.naturalWidth, h0 = img.naturalHeight;
    const scale = Math.min(1, MAX_SIDE / Math.max(w0, h0));
    const w = Math.round(w0 * scale), h = Math.round(h0 * scale);
    const canvas = document.createElement('canvas');
    canvas.width = w; canvas.height = h;
    canvas.getContext('2d').drawImage(img, 0, 0, w, h);
    const blob = await new Promise(r => canvas.toBlob(r, 'image/jpeg', JPEG_QUALITY));
    return blob || file;
  } finally {
    URL.revokeObjectURL(url);
  }
}

// ---------------------------------------------------------
// Datos: registros por fecha (fotos + medidas)
// ---------------------------------------------------------
function measureRow(date) {
  return state.db.body_measurements.find(m => String(m.date).slice(0, 10) === date) || null;
}

function hasOurMeasures(m) { return m && FIELD_KEYS.some(k => m[k] != null); }

async function loadEntries() {
  const photos = await listPhotos();
  const map = new Map();
  const get = (date) => {
    if (!map.has(date)) map.set(date, { date, photos: {}, m: null });
    return map.get(date);
  };
  photos.forEach(p => { get(p.date).photos[p.pose] = p.blob; });
  state.db.body_measurements.forEach(m => {
    const date = String(m.date).slice(0, 10);
    if (hasOurMeasures(m)) get(date).m = m;
  });
  // Las fechas con foto también muestran sus medidas aunque estén en otro registro
  map.forEach(e => { if (!e.m) e.m = measureRow(e.date); });
  return [...map.values()].sort((a, b) => b.date.localeCompare(a.date));
}

function daysAgo(date) {
  const a = new Date(date + 'T00:00:00');
  const b = new Date(todayLocalISO() + 'T00:00:00');
  return Math.round((b - a) / 86400000);
}

function shortDate(date) {
  try { return new Date(date + 'T12:00:00').toLocaleDateString('es-CR', { day: 'numeric', month: 'short' }); }
  catch { return date; }
}
function longDate(date) {
  try { return fmtDateLong(date + 'T12:00:00'); } catch { return date; }
}

function fmtCm(v) { return v == null ? '—' : `${(+v).toFixed(1).replace(/\.0$/, '')} cm`; }

// Peso del mismo día, o el más cercano dentro de 3 días
function weightNear(date) {
  let best = null, bestD = 4;
  state.db.bodyweight.forEach(b => {
    const d = Math.abs(daysAgo(String(b.date).slice(0, 10)) - daysAgo(date));
    if (d < bestD) { best = b; bestD = d; }
  });
  return best ? +best.weight : null;
}

// URLs temporales de las fotos (se liberan al volver a pintar / cerrar)
function makeUrlBag() {
  const urls = [];
  return {
    url(blob) { if (!blob) return ''; const u = URL.createObjectURL(blob); urls.push(u); return u; },
    free() { urls.splice(0).forEach(u => URL.revokeObjectURL(u)); }
  };
}

function closeOnBackdrop(modal, onClose) {
  const close = () => { modal.remove(); onClose?.(); };
  modal.querySelector('[data-close]').onclick = close;
  modal.addEventListener('click', e => { if (e.target === modal) close(); });
  return close;
}

// ---------------------------------------------------------
// Tarjeta en Progreso → Cuerpo
// ---------------------------------------------------------
const cardBag = makeUrlBag();

export function photosCardHtml() {
  return `
    <div class="pp-card" id="ppCard">
      <div class="pp-head">
        <div>
          <div class="pp-title">Fotos y medidas</div>
          <div class="pp-sub" id="ppSub">Brazo, pecho y cintura, una vez al mes</div>
        </div>
        <button class="ghost-btn-sm" id="ppAdd" type="button">+ Nuevo</button>
      </div>
      <div id="ppBody" class="pp-body"></div>
    </div>`;
}

export async function renderPhotosCard() {
  const body = document.getElementById('ppBody');
  if (!body) return;
  const addBtn = document.getElementById('ppAdd');
  if (addBtn) addBtn.onclick = () => openEntryModal();

  const entries = await loadEntries();
  if (!document.body.contains(body)) return;
  cardBag.free();

  const sub = document.getElementById('ppSub');
  const last = entries[0];
  if (sub) {
    if (!last) sub.textContent = 'Brazo, pecho y cintura, una vez al mes';
    else {
      const d = daysAgo(last.date);
      sub.textContent = d >= REMIND_DAYS
        ? `Último registro hace ${d} días: ya toca el de este mes`
        : d <= 0 ? 'Último registro: hoy' : `Último registro hace ${d} día${d === 1 ? '' : 's'}`;
      sub.classList.toggle('due', d >= REMIND_DAYS);
    }
  }

  if (!entries.length) {
    body.innerHTML = `
      <p class="pp-empty muted">Sacate una foto y anotá tus medidas hoy. En un mes las comparás lado a lado.
      Las fotos se guardan solo en este teléfono.</p>`;
    return;
  }

  body.innerHTML = `
    <div class="pp-strip">
      ${entries.map(e => {
        const blob = e.photos.frente || e.photos.lado || e.photos.espalda;
        const nPhotos = Object.keys(e.photos).length;
        const mText = e.m ? [e.m.biceps_r ?? e.m.biceps_l, e.m.chest, e.m.waist].some(v => v != null) : false;
        return `
          <button type="button" class="pp-thumb" data-date="${esc(e.date)}">
            ${blob
              ? `<img src="${cardBag.url(blob)}" alt="" loading="lazy">`
              : `<span class="pp-thumb-ph">${mText ? 'cm' : '—'}</span>`}
            <span class="pp-thumb-date">${esc(shortDate(e.date))}</span>
            ${nPhotos > 1 ? `<span class="pp-thumb-n">${nPhotos}</span>` : ''}
          </button>`;
      }).join('')}
    </div>
    ${entries.length >= 2
      ? `<button class="primary pp-compare-btn" id="ppCompare" type="button">Comparar dos fechas</button>`
      : `<p class="pp-empty muted">Con un segundo registro vas a poder compararlos lado a lado.</p>`}`;

  body.querySelectorAll('.pp-thumb').forEach(b => {
    b.onclick = () => {
      const e = entries.find(x => x.date === b.dataset.date);
      if (e) openViewer(e);
    };
  });
  const cmp = document.getElementById('ppCompare');
  if (cmp) cmp.onclick = () => openCompare(entries);
}

async function refresh(dataChanged) {
  if (dataChanged && _onDataChanged) await _onDataChanged();
  else renderPhotosCard();
}

// ---------------------------------------------------------
// Modal: nuevo registro (o editar una fecha)
// ---------------------------------------------------------
export async function openEntryModal(dateArg) {
  const today = todayLocalISO();
  let date = dateArg || today;
  const picked = {};            // pose → File nuevo
  const bag = makeUrlBag();
  const existingPhotos = {};
  (await listPhotos()).forEach(p => { (existingPhotos[p.date] ||= {})[p.pose] = p.blob; });

  const modal = document.createElement('div');
  modal.className = 'measure-modal';
  modal.innerHTML = `
    <div class="measure-modal-box">
      <div class="panel-head">
        <h2>Fotos y medidas</h2>
        <button class="close" type="button" data-close>×</button>
      </div>
      <div class="form">
        <label class="muted">Fecha</label>
        <input id="ppDate" class="input" type="date" value="${date}" max="${today}">

        <div class="profile-section-title">Fotos</div>
        <div class="pp-poses">
          ${POSES.map(p => `
            <label class="pp-pose" data-pose="${p.id}">
              <input type="file" accept="image/*" class="pp-file">
              <span class="pp-pose-img"></span>
              <span class="pp-pose-label">${p.label}</span>
            </label>`).join('')}
        </div>
        <p class="muted pp-note">Misma luz, mismo lugar y misma pose cada mes hace que la comparación sea justa. Las fotos se quedan en este teléfono.</p>

        <div class="profile-section-title">Medidas (cm)</div>
        <div class="pp-fields">
          ${FIELDS.map(f => `
            <div class="form-row">
              <label class="muted">${f.label}</label>
              <input class="input pp-field" data-key="${f.key}" type="text" inputmode="decimal" data-numeric="decimal" placeholder="cm">
            </div>`).join('')}
        </div>
        <p class="muted pp-note">Brazo flexionado en la parte más ancha, pecho a la altura de las tetillas y cintura a la altura del ombligo, sin apretar la cinta.</p>

        <button class="primary" id="ppSave" type="button">Guardar</button>
      </div>
    </div>`;
  document.body.appendChild(modal);
  const close = closeOnBackdrop(modal, () => bag.free());

  const fillFromDate = () => {
    const m = measureRow(date) || {};
    modal.querySelectorAll('.pp-field').forEach(inp => {
      const v = m[inp.dataset.key];
      inp.value = v == null ? '' : String(v);
    });
    modal.querySelectorAll('.pp-pose').forEach(el => {
      const pose = el.dataset.pose;
      const blob = picked[pose] || existingPhotos[date]?.[pose];
      const box = el.querySelector('.pp-pose-img');
      box.innerHTML = blob
        ? `<img src="${bag.url(blob)}" alt="">`
        : `<svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M23 19a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h4l2-3h6l2 3h4a2 2 0 0 1 2 2z"/><circle cx="12" cy="13" r="4"/></svg>`;
      el.classList.toggle('has', !!blob);
    });
  };
  fillFromDate();

  modal.querySelector('#ppDate').onchange = (e) => {
    date = e.target.value || today;
    fillFromDate();
  };

  modal.querySelectorAll('.pp-pose input[type=file]').forEach(inp => {
    inp.onchange = () => {
      const file = inp.files?.[0];
      if (!file) return;
      picked[inp.closest('.pp-pose').dataset.pose] = file;
      fillFromDate();
    };
  });

  modal.querySelector('#ppSave').onclick = async (ev) => {
    const btn = ev.currentTarget;
    const values = {};
    modal.querySelectorAll('.pp-field').forEach(inp => { values[inp.dataset.key] = parseNum(inp.value.trim()); });
    const anyMeasure = FIELD_KEYS.some(k => values[k] != null);
    const anyNewPhoto = Object.keys(picked).length > 0;
    const before = measureRow(date) || {};
    const measuresChanged = FIELD_KEYS.some(k => (before[k] ?? null) !== values[k]);

    if (!anyNewPhoto && !measuresChanged) {
      if (!anyMeasure && !existingPhotos[date]) alert('Agregá al menos una foto o una medida.');
      else close();
      return;
    }

    btn.disabled = true;
    btn.textContent = 'Guardando…';
    try {
      // 1) Fotos: en este teléfono
      if (anyNewPhoto) {
        askPersist();
        for (const [pose, file] of Object.entries(picked)) {
          const blob = await shrinkPhoto(file);
          await putPhoto(date, pose, blob);
        }
      }
      // 2) Medidas: donde ya viven las demás medidas
      if (measuresChanged) {
        const patch = { ...before, date, ...values };
        if (USE_SUPABASE) {
          await SB.upsertMeasurement(date, patch);
        } else {
          const idx = state.db.body_measurements.findIndex(m => String(m.date).slice(0, 10) === date);
          if (idx >= 0) Object.assign(state.db.body_measurements[idx], patch);
          else state.db.body_measurements.push({ id: Date.now(), ...patch });
          saveLocal();
        }
      }
      close();
      await refresh(measuresChanged);
    } catch (e) {
      btn.disabled = false;
      btn.textContent = 'Guardar';
      alert('No se pudo guardar: ' + (e?.message || e));
    }
  };
}

// ---------------------------------------------------------
// Modal: ver un registro
// ---------------------------------------------------------
function openViewer(entry) {
  const bag = makeUrlBag();
  const poses = POSES.filter(p => entry.photos[p.id]);
  const m = entry.m || {};
  const w = weightNear(entry.date);
  const canShare = !!(navigator.canShare && poses.length &&
    navigator.canShare({ files: [new File([entry.photos[poses[0].id]], 'foto.jpg', { type: 'image/jpeg' })] }));

  const modal = document.createElement('div');
  modal.className = 'measure-modal';
  modal.innerHTML = `
    <div class="measure-modal-box pp-viewer">
      <div class="panel-head">
        <h2>${esc(longDate(entry.date))}</h2>
        <button class="close" type="button" data-close>×</button>
      </div>
      ${poses.length ? `
        <div class="pp-view-photos">
          ${poses.map(p => `
            <figure>
              <img src="${bag.url(entry.photos[p.id])}" alt="${p.label}">
              <figcaption>${p.label}</figcaption>
            </figure>`).join('')}
        </div>` : `<p class="muted pp-empty">Sin fotos en esta fecha.</p>`}
      <div class="pp-view-measures">
        ${FIELDS.map(f => `<div><span>${f.label}</span><b>${fmtCm(m[f.key])}</b></div>`).join('')}
        ${w != null ? `<div><span>Peso</span><b>${w} kg</b></div>` : ''}
      </div>
      <div class="pp-view-actions">
        <button class="ghost-btn-sm" type="button" data-act="edit">Editar</button>
        ${canShare ? `<button class="ghost-btn-sm" type="button" data-act="share">Guardar en Fotos</button>` : ''}
        ${poses.length ? `<button class="ghost-btn-sm pp-del" type="button" data-act="del">Borrar fotos</button>` : ''}
      </div>
    </div>`;
  document.body.appendChild(modal);
  const close = closeOnBackdrop(modal, () => bag.free());

  modal.querySelector('[data-act="edit"]').onclick = () => { close(); openEntryModal(entry.date); };

  const share = modal.querySelector('[data-act="share"]');
  if (share) share.onclick = async () => {
    const files = poses.map(p => new File([entry.photos[p.id]], `gymtrack-${entry.date}-${p.id}.jpg`, { type: 'image/jpeg' }));
    try { await navigator.share({ files }); } catch {}
  };

  const del = modal.querySelector('[data-act="del"]');
  if (del) del.onclick = async () => {
    if (!del.classList.contains('confirm')) {
      del.classList.add('confirm');
      del.textContent = '¿Seguro? Tocá otra vez';
      return;
    }
    try {
      await deletePhotosOfDate(entry.date);
      close();
      renderPhotosCard();
    } catch (e) { alert('No se pudo borrar: ' + (e?.message || e)); }
  };
}

// ---------------------------------------------------------
// Modal: comparar dos fechas lado a lado
// ---------------------------------------------------------
function openCompare(entries) {
  const bag = makeUrlBag();
  const asc = [...entries].sort((a, b) => a.date.localeCompare(b.date));
  let aDate = asc[0].date;
  let bDate = asc[asc.length - 1].date;
  let pose = 'frente';

  const opts = (sel) => asc.map(e => `<option value="${esc(e.date)}"${e.date === sel ? ' selected' : ''}>${esc(longDate(e.date))}</option>`).join('');

  const modal = document.createElement('div');
  modal.className = 'measure-modal';
  modal.innerHTML = `
    <div class="measure-modal-box pp-compare">
      <div class="panel-head">
        <h2>Comparar</h2>
        <button class="close" type="button" data-close>×</button>
      </div>
      <div class="pp-cmp-pick">
        <label><span class="muted">Antes</span><select class="input" id="ppA">${opts(aDate)}</select></label>
        <label><span class="muted">Después</span><select class="input" id="ppB">${opts(bDate)}</select></label>
      </div>
      <div class="pp-cmp-poses" id="ppPoses"></div>
      <div class="pp-cmp-photos" id="ppPhotos"></div>
      <div id="ppTable"></div>
    </div>`;
  document.body.appendChild(modal);
  closeOnBackdrop(modal, () => bag.free());

  const draw = () => {
    bag.free();
    const A = entries.find(e => e.date === aDate);
    const B = entries.find(e => e.date === bDate);
    const avail = POSES.filter(p => A.photos[p.id] || B.photos[p.id]);
    if (avail.length && !avail.some(p => p.id === pose)) pose = avail[0].id;

    modal.querySelector('#ppPoses').innerHTML = avail.length > 1
      ? avail.map(p => `<button type="button" class="pp-chip${p.id === pose ? ' active' : ''}" data-pose="${p.id}">${p.label}</button>`).join('')
      : '';
    modal.querySelectorAll('#ppPoses [data-pose]').forEach(b => {
      b.onclick = () => { pose = b.dataset.pose; draw(); };
    });

    const cell = (e) => {
      const blob = e.photos[pose];
      return `
        <figure>
          ${blob ? `<img src="${bag.url(blob)}" alt="">` : `<div class="pp-cmp-none muted">Sin foto</div>`}
          <figcaption>${esc(shortDate(e.date))}</figcaption>
        </figure>`;
    };
    modal.querySelector('#ppPhotos').innerHTML = avail.length ? cell(A) + cell(B) : '';

    const rows = FIELDS.map(f => ({ ...f, a: A.m?.[f.key] ?? null, b: B.m?.[f.key] ?? null }));
    const wa = weightNear(A.date), wb = weightNear(B.date);
    if (wa != null || wb != null) rows.push({ key: 'w', label: 'Peso', a: wa, b: wb, unit: 'kg' });
    const shown = rows.filter(r => r.a != null || r.b != null);

    const days = Math.abs(daysAgo(A.date) - daysAgo(B.date));
    modal.querySelector('#ppTable').innerHTML = shown.length ? `
      <div class="pp-cmp-span muted">${days} día${days === 1 ? '' : 's'} entre una fecha y otra</div>
      <table class="pp-cmp-table">
        <thead><tr><th></th><th>Antes</th><th>Después</th><th>Cambio</th></tr></thead>
        <tbody>
          ${shown.map(r => {
            const u = r.unit || 'cm';
            const fmt = v => v == null ? '—' : `${(+v).toFixed(1).replace(/\.0$/, '')}`;
            let diff = '—', cls = '';
            if (r.a != null && r.b != null) {
              const d = +(r.b - r.a).toFixed(1);
              diff = `${d > 0 ? '+' : ''}${fmt(d)} ${u}`;
              if (d !== 0 && r.better) cls = (d > 0) === (r.better === 'up') ? 'good' : 'warn';
            }
            return `<tr><td>${r.label}</td><td>${fmt(r.a)}</td><td>${fmt(r.b)}</td><td class="${cls}">${diff}</td></tr>`;
          }).join('')}
        </tbody>
      </table>` : `<p class="muted pp-empty">Estas fechas no tienen medidas anotadas.</p>`;
  };

  modal.querySelector('#ppA').onchange = e => { aDate = e.target.value; draw(); };
  modal.querySelector('#ppB').onchange = e => { bDate = e.target.value; draw(); };
  draw();
}
