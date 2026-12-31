// =========================================================
// js/core/push.js
// Notificaciones con la pantalla bloqueada (Web Push).
//
// Con el teléfono bloqueado la página se congela y no puede avisar sola.
// Por eso, al bloquear (o salir de la app) en medio de un descanso o una
// sesión de apnea, la app le manda a Supabase la lista de avisos que
// faltan con su hora. Supabase los manda a la hora y el iPhone los muestra
// como notificación con sonido, sin pausar la música.
// Al volver a la app se cancelan los que falten (ahí avisa la app).
//
// Necesita: app instalada en la pantalla de inicio (iPhone, iOS 16.4+),
// permiso de notificaciones, sesión iniciada y las funciones "push" y
// "push-send" de supabase/functions instaladas (ver sql/2026-12-21-avisos-push.sql).
// Si falta algo, simplemente no hay notificación: nada se rompe.
//
// En la app de iPhone (ios/) no hace falta nada de eso: los mismos avisos
// se programan como notificaciones locales del teléfono (ver native.js).
// =========================================================
import { SUPABASE_URL, SUPABASE_ANON_KEY, USE_SUPABASE } from '../../config.js';
import { IS_NATIVE, nativeCall, nativeFire } from './native.js';

const FN_URL = `${SUPABASE_URL}/functions/v1/push`;
const SENT_KEY = 'gymtrack_push_endpoint';
const KEY_CACHE = 'gymtrack_push_key';

let supabaseMod = null;
const GROUPS_KEY = 'gymtrack_push_groups';
// Grupos con avisos pendientes en el servidor (sobrevive si iOS cierra la app).
const scheduled = new Set((() => {
  try { return JSON.parse(localStorage.getItem(GROUPS_KEY) || '[]'); } catch { return []; }
})());
function saveGroups() {
  try { localStorage.setItem(GROUPS_KEY, JSON.stringify([...scheduled])); } catch {}
}

export function pushSupported() {
  if (IS_NATIVE) return true;
  return USE_SUPABASE && 'serviceWorker' in navigator
    && 'PushManager' in window && 'Notification' in window;
}

async function accessToken() {
  try {
    if (!supabaseMod) supabaseMod = await import('../../supabase-client.js');
    const { data } = await supabaseMod.supabase.auth.getSession();
    return data?.session?.access_token || null;
  } catch { return null; }
}

async function call(body, { keepalive = false } = {}) {
  const token = await accessToken();
  if (!token) throw new Error('Sin sesión');
  const res = await fetch(FN_URL, {
    method: 'POST',
    keepalive,
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${token}`,
      apikey: SUPABASE_ANON_KEY
    },
    body: JSON.stringify(body)
  });
  if (!res.ok) throw new Error(`push ${res.status}`);
  return res.json().catch(() => ({}));
}

function b64urlToBytes(s) {
  const pad = '='.repeat((4 - (s.length % 4)) % 4);
  const bin = atob((s + pad).replace(/-/g, '+').replace(/_/g, '/'));
  return Uint8Array.from(bin, ch => ch.charCodeAt(0));
}

let ensuring = null;
// ask=true solo desde un toque: puede mostrar el permiso de notificaciones.
export function ensurePush({ ask = false } = {}) {
  if (IS_NATIVE) {
    return nativeCall('notifyPermission', { ask: !!ask })
      .then(r => !!r?.granted).catch(() => false);
  }
  if (!pushSupported()) return Promise.resolve(false);
  if (ensuring) return ensuring;
  ensuring = (async () => {
    try {
      if (Notification.permission === 'default') {
        if (!ask) return false;
        const p = await Notification.requestPermission();
        if (p !== 'granted') return false;
      }
      if (Notification.permission !== 'granted') return false;
      const reg = await navigator.serviceWorker.ready;
      let sub = await reg.pushManager.getSubscription();
      if (!sub) {
        let key = localStorage.getItem(KEY_CACHE);
        if (!key) {
          key = (await call({ action: 'key' }))?.key || '';
          if (!key) return false;
          localStorage.setItem(KEY_CACHE, key);
        }
        sub = await reg.pushManager.subscribe({
          userVisibleOnly: true,
          applicationServerKey: b64urlToBytes(key)
        });
      }
      if (localStorage.getItem(SENT_KEY) !== sub.endpoint) {
        await call({ action: 'subscribe', subscription: sub.toJSON() });
        localStorage.setItem(SENT_KEY, sub.endpoint);
      }
      return true;
    } catch (e) {
      console.warn('Avisos con pantalla bloqueada no disponibles', e);
      return false;
    } finally {
      setTimeout(() => { ensuring = null; }, 0);
    }
  })();
  return ensuring;
}

// ¿Llegan avisos con la pantalla bloqueada?
export function canPush() {
  if (IS_NATIVE) return true;
  return pushSupported() && Notification.permission === 'granted'
    && !!localStorage.getItem(SENT_KEY);
}

// items: [{ at: hora en ms, title, body, tag }]. Reemplaza lo pendiente del grupo.
export function schedulePush(group, items) {
  if (!canPush()) return;
  const now = Date.now();
  const list = items
    .filter(i => i.at > now - 1000)
    .slice(0, 120)
    .map(i => ({ at: new Date(i.at).toISOString(), title: i.title, body: i.body || '', tag: i.tag || '' }));
  if (!list.length) { cancelPush(group); return; }
  if (IS_NATIVE) {
    nativeFire('schedule', { group, items: list.slice(0, 60) });
    return;
  }
  scheduled.add(group); saveGroups();
  call({ action: 'schedule', group, items: list }, { keepalive: true }).catch(() => {});
}

export function cancelPush(group) {
  if (IS_NATIVE) { nativeFire('cancel', { group }); return; }
  if (!scheduled.has(group)) return;
  scheduled.delete(group); saveGroups();
  call({ action: 'cancel', group }, { keepalive: true }).catch(() => {});
}
