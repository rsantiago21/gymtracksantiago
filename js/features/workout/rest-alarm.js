// =========================================================
// js/features/workout/rest-alarm.js
// Aviso de fin de descanso que suena con la pantalla bloqueada (opcional).
//
// Con la pantalla bloqueada el teléfono congela la página y los
// temporizadores no corren, así que el pitido no se puede "programar".
// Lo que sí sigue andando es el audio: al empezar el descanso se arma una
// pista de audio con silencio exactamente igual al descanso y los pitidos
// al final, y se pone a sonar. El propio reproductor del teléfono marca el
// tiempo, sin depender de que la página esté despierta.
//  - Contra: como cualquier audio, toma el control del sonido del teléfono:
//    pausa la música de otras apps y en iPhone puede cortar una llamada.
//    Por eso va APAGADO por defecto y se activa en ⋯ › "Avisar con
//    pantalla bloqueada". Sin esto, la app avisa con vibración, un pitido
//    corto que se mezcla con la música (si el teléfono lo permite) y la
//    notificación.
//  - Si el teléfono corta la pista (llamada, otra app de música), se
//    desarma del todo para que no vuelva a sonar sola al volver a la app.
// Nada de audio arranca al abrir la app: solo al marcar una serie.
// =========================================================
import { state } from '../../core/state.js';
import { useCueSession, canMixAudio as coreCanMix } from '../../core/cue-audio.js';
import { ensurePush } from '../../core/push.js';
import { IS_NATIVE } from '../../core/native.js';

const RATE = 11025;           // muestras por segundo (suficiente para un pitido)
const MAX_SECONDS = 15 * 60;  // tope de la pista
const NOTIF_ASKED_KEY = 'gymtrack_notif_asked';

let audio = null;
let audioUrl = null;
let plannedEndAt = 0;

// Ajuste nuevo (lockAlarmOn) para que quede apagado también para quien ya
// tenía la app: el viejo "lockAlarm" venía encendido por defecto.
export function lockAlarmEnabled() {
  // En la app de iPhone no hace falta la pista de audio: el teléfono avisa
  // con una notificación local que no corta la música.
  if (IS_NATIVE) return false;
  return state.settings.lockAlarmOn === true;   // apagado por defecto
}

// Tipo de sesión de audio (iPhone, iOS 16.4+). "transient"/"ambient" bajan
// o mezclan la música sin cortarla (ver core/cue-audio.js); "playback" es
// el que sigue con la pantalla bloqueada pero interrumpe lo demás.
export function canMixAudio() {
  return coreCanMix();
}
function setAudioSession(type) {
  try { if (navigator.audioSession) navigator.audioSession.type = type; } catch {}
}
// Para los pitidos cortos con la app abierta: que no corten la música.
export function useMixingAudio() {
  if (!alarmPlaying()) useCueSession();
}
function alarmPlaying() {
  return !!audio && !audio.paused && !!audioUrl;
}

// ¿La pista está sonando y va a pitar al final de este descanso?
export function alarmCoversEnd(endAt) {
  return !!audio && !audio.paused && Math.abs(plannedEndAt - endAt) < 1500;
}

// Llamar SIEMPRE desde un toque (✓ serie, +15, −15, elegir tiempo):
// los teléfonos solo dejan empezar audio después de un toque.
export function startRestAlarm({ endAt, label = '' }) {
  if (!lockAlarmEnabled()) { stopRestAlarm(); askNotificationsOnce(); return; }
  const seconds = (endAt - Date.now()) / 1000;
  if (!(seconds > 1)) { stopRestAlarm(); return; }
  try {
    const { blob, tail } = buildTrack(Math.min(seconds, MAX_SECONDS));
    if (!audio) {
      audio = new Audio();
      audio.preload = 'auto';
      audio.setAttribute('playsinline', '');
      // Pausa que no pedimos (llamada, otra app, fin de la pista): desarmar
      // para que el teléfono no la reanude solo al volver a la app.
      audio.addEventListener('pause', () => { if (audio.paused) stopRestAlarm(); });
      audio.addEventListener('ended', () => stopRestAlarm());
    }
    setAudioSession('playback');
    const oldUrl = audioUrl;
    audioUrl = URL.createObjectURL(blob);
    audio.src = audioUrl;
    plannedEndAt = endAt;
    const p = audio.play();
    if (p && p.catch) p.catch(() => { plannedEndAt = 0; });
    if (oldUrl) setTimeout(() => URL.revokeObjectURL(oldUrl), 1000);
    setMediaSession(label, seconds + tail);
  } catch (e) {
    console.warn('No se pudo preparar el aviso de descanso', e);
  }
  askNotificationsOnce();
}

export function stopRestAlarm() {
  plannedEndAt = 0;
  if (audio) {
    try { audio.pause(); } catch {}
    audio.removeAttribute('src');
    try { audio.load(); } catch {}
  }
  if (audioUrl) { URL.revokeObjectURL(audioUrl); audioUrl = null; }
  clearMediaSession();
  useCueSession();
}

// Notificación de "descanso terminado" (se ve en la pantalla bloqueada).
export async function notifyRestDone(label = '') {
  try {
    if (!('Notification' in window) || Notification.permission !== 'granted') return;
    const reg = await navigator.serviceWorker?.getRegistration();
    const body = label ? `Siguiente serie: ${label}` : 'Siguiente serie';
    const opts = {
      body, tag: 'gymtrack-rest', renotify: true, silent: false,
      icon: 'assets/icons/icon-192.png', badge: 'assets/icons/icon-192.png',
      vibrate: [250, 120, 250, 120, 450]
    };
    if (reg) await reg.showNotification('Descanso terminado', opts);
    else new Notification('Descanso terminado', opts);
  } catch {}
}

// Pedir permiso de notificaciones una sola vez, en un toque. Con permiso,
// además deja listo el aviso con pantalla bloqueada (core/push.js).
export function askNotificationsOnce(force = false) {
  try {
    if (IS_NATIVE) {
      if (!force && localStorage.getItem(NOTIF_ASKED_KEY)) { ensurePush(); return; }
      localStorage.setItem(NOTIF_ASKED_KEY, '1');
      ensurePush({ ask: true });
      return;
    }
    if (!('Notification' in window)) return;
    if (Notification.permission !== 'default') { ensurePush(); return; }
    if (!force && localStorage.getItem(NOTIF_ASKED_KEY)) return;
    localStorage.setItem(NOTIF_ASKED_KEY, '1');
    ensurePush({ ask: true }).then(ok => {
      // Sin Web Push (p. ej. modo local) igual pedir el permiso de siempre.
      if (!ok && Notification.permission === 'default') Notification.requestPermission().catch(() => {});
    });
  } catch {}
}

// ---------------------------------------------------------
// Pista WAV: silencio + dos tandas de tres pitidos
// ---------------------------------------------------------
function buildTrack(seconds) {
  const beeps = [];
  [0, 1.1].forEach(round => {
    [0, 0.3, 0.6].forEach((d, i) => beeps.push({ at: round + d, f: i === 2 ? 1320 : 880, len: 0.2 }));
  });
  const tail = 2.0;
  const n = Math.round((seconds + tail) * RATE);
  const header = 44;
  const buf = new Uint8Array(header + n);
  writeHeader(new DataView(buf.buffer), n);
  buf.fill(128, header);      // 128 = silencio en audio de 8 bits
  const start = seconds * RATE;
  for (const b of beeps) {
    const s0 = Math.round(start + b.at * RATE);
    const len = Math.round(b.len * RATE);
    for (let i = 0; i < len && s0 + i < n; i++) {
      const t = i / RATE;
      const env = Math.min(1, t / 0.01, (b.len - t) / 0.03);   // sin "clics"
      const v = Math.sin(2 * Math.PI * b.f * t) * 110 * Math.max(0, env);
      buf[header + s0 + i] = Math.max(0, Math.min(255, Math.round(128 + v)));
    }
  }
  return { blob: new Blob([buf], { type: 'audio/wav' }), tail };
}

function writeHeader(v, n) {
  const str = (o, s) => { for (let i = 0; i < s.length; i++) v.setUint8(o + i, s.charCodeAt(i)); };
  str(0, 'RIFF'); v.setUint32(4, 36 + n, true); str(8, 'WAVE');
  str(12, 'fmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true);   // PCM
  v.setUint16(22, 1, true); v.setUint32(24, RATE, true); v.setUint32(28, RATE, true);
  v.setUint16(32, 1, true); v.setUint16(34, 8, true);
  str(36, 'data'); v.setUint32(40, n, true);
}

// ---------------------------------------------------------
// Pantalla bloqueada: "Descanso" con barra de progreso
// ---------------------------------------------------------
function setMediaSession(label, duration) {
  const ms = navigator.mediaSession;
  if (!ms || typeof MediaMetadata === 'undefined') return;
  try {
    ms.metadata = new MediaMetadata({
      title: 'Descanso',
      artist: label ? `Luego: ${label}` : 'GymTrack',
      album: 'GymTrack · Entreno en curso',
      artwork: [
        { src: 'assets/icons/icon-192.png', sizes: '192x192', type: 'image/png' },
        { src: 'assets/icons/icon-512.png', sizes: '512x512', type: 'image/png' }
      ]
    });
    ms.playbackState = 'playing';
    ms.setPositionState?.({ duration, position: 0, playbackRate: 1 });
  } catch {}
}

function clearMediaSession() {
  const ms = navigator.mediaSession;
  if (!ms) return;
  try { ms.metadata = null; ms.playbackState = 'none'; } catch {}
}
