// =========================================================
// js/features/workout/active-notice.js
// Aviso de "Entreno en curso" fuera de la app, como otras apps de gym.
//
// Lo que sí deja el teléfono a una app web:
//  - Al salir de la app (cambiar de app o bloquear la pantalla) con un
//    entreno abierto, se deja una notificación "Entreno en curso" con el
//    ejercicio y la serie que siguen (o la hora en que termina el
//    descanso). Al volver a la app se quita sola. Tocarla abre GymTrack.
//  - Mientras hay un entreno abierto, el ícono de la app muestra un 1.
// Lo que NO se puede: una notificación fija que se actualice sola (como
// la de Android en apps nativas) o una "Actividad en vivo" de iPhone. La
// página se congela al salir, así que el texto queda como estaba al salir.
// En iPhone las notificaciones solo funcionan con la app instalada en la
// pantalla de inicio y con permiso dado.
// Se apaga en ⋯ › "Aviso de entreno en curso".
// =========================================================
import { state } from '../../core/state.js';

const TAG = 'gymtrack-active';

let reg = null;          // registro del service worker, listo de antemano
let getInfo = null;      // () => null | { title, body }
let badgeOn = false;

export function activeNoticeEnabled() {
  return state.settings.activeNotice !== false;   // encendido por defecto
}

export function initActiveNotice({ info } = {}) {
  getInfo = info;
  // El registro se pide ahora: al salir de la app hay muy poco tiempo y
  // no conviene esperar una promesa antes de mostrar el aviso.
  try { navigator.serviceWorker?.ready.then(r => { reg = r; }).catch(() => {}); } catch {}

  const onHide = () => { if (document.visibilityState === 'hidden') showActiveNotice(); };
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'hidden') showActiveNotice();
    else hideActiveNotice();
  });
  window.addEventListener('pagehide', onHide);
  window.addEventListener('focus', hideActiveNotice);
  hideActiveNotice();   // por si quedó uno de una visita anterior
}

function canNotify() {
  return 'Notification' in window && Notification.permission === 'granted';
}

export function showActiveNotice() {
  if (!activeNoticeEnabled() || !canNotify() || !getInfo) return;
  let info = null;
  try { info = getInfo(); } catch {}
  if (!info) return;
  const opts = {
    body: info.body || '',
    tag: TAG,
    renotify: false,         // reemplaza el anterior sin volver a sonar
    silent: true,
    requireInteraction: true,
    icon: 'assets/icons/icon-192.png',
    badge: 'assets/icons/icon-192.png',
    data: { url: './', kind: 'active-workout' }
  };
  try {
    if (reg) reg.showNotification(info.title, opts).catch(() => {});
    else navigator.serviceWorker?.getRegistration()
      .then(r => r?.showNotification(info.title, opts)).catch(() => {});
  } catch {}
}

export function hideActiveNotice() {
  try {
    const r = reg;
    const close = (x) => x?.getNotifications?.({ tag: TAG })
      .then(list => list.forEach(n => n.close())).catch(() => {});
    if (r) close(r);
    else navigator.serviceWorker?.getRegistration().then(close).catch(() => {});
  } catch {}
}

// Número sobre el ícono de la app mientras hay un entreno abierto.
export function setWorkoutBadge(active) {
  const want = !!active && activeNoticeEnabled();
  if (want === badgeOn) return;
  badgeOn = want;
  try {
    if (want) navigator.setAppBadge?.(1)?.catch?.(() => {});
    else navigator.clearAppBadge?.()?.catch?.(() => {});
  } catch {}
}

// Al terminar o descartar el entreno.
export function clearActiveNotice() {
  hideActiveNotice();
  setWorkoutBadge(false);
}
