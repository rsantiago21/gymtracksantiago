// =========================================================
// js/features/apnea/audio.js
// Avisos de la sesión de apnea.
//
// Por defecto NO pausan la música de otras apps:
//  - App abierta: pitidos cortos y voz que bajan/mezclan la música un
//    momento (js/core/cue-audio.js).
//  - Pantalla bloqueada o fuera de la app: notificación a la hora de cada
//    cambio de fase (js/core/push.js). Al volver se cancelan las que falten.
// Avisos:
//  - Empieza a aguantar: un tono largo y grave.
//  - Empieza a respirar: dos pitidos agudos.
//  - Faltan 10 s de respiración: un pitido. Últimos 3 s de cada fase: tic.
//  - Fin de la sesión: tres pitidos largos.
//
// Si en Ajustes está encendido "Sonido continuo con pantalla bloqueada"
// (el mismo del descanso), se usa la pista de audio de antes: suena exacto
// con la pantalla bloqueada, pero pausa la música.
// =========================================================
import { unlockCues, playTones, scheduleCues, clearCues, useCueSession, speak as coreSpeak, stopSpeaking } from '../../core/cue-audio.js';
import { schedulePush, cancelPush } from '../../core/push.js';
import { lockAlarmEnabled, askNotificationsOnce } from '../workout/rest-alarm.js';

const RATE = 8000;
const MAX_SECONDS = 50 * 60;
const PUSH_GROUP = 'apnea';

let audio = null;
let audioUrl = null;
let session = null;   // { phases, startOffset, startedAt, mode: 'mix' | 'track' }

const PUSH_TEXT = {
  hold:    { title: 'Aguanta', body: 'Empieza la apnea' },
  breathe: { title: 'Respira', body: 'Termina la apnea' },
  ten:     { title: 'Faltan 10 segundos', body: 'Prepárate para aguantar' },
  end:     { title: 'Terminaste', body: 'Respira normal' }
};

// phases: [{ kind:'breathe'|'hold'|'prep'|'open', sec }]
// startOffset: segundos ya transcurridos de la primera fase.
// Llamar desde un toque (Empezar, Respiré, Seguir).
export function startSessionAudio(phases, { startOffset = 0, title = 'Apnea' } = {}) {
  stopSessionAudio();
  if (lockAlarmEnabled()) {
    session = { mode: 'track' };
    startTrack(phases, startOffset, title);
    return;
  }
  session = { mode: 'mix', phases, startOffset, startedAt: Date.now() };
  unlockCues();
  askNotificationsOnce();
  document.addEventListener('visibilitychange', onVisibility);
  if (document.hidden) goHidden(); else armOnScreen();
}

export function stopSessionAudio() {
  document.removeEventListener('visibilitychange', onVisibility);
  clearCues();
  cancelPush(PUSH_GROUP);
  stopTrack();
  session = null;
  stopSpeaking();
}

export function speak(text) { coreSpeak(text); }

function elapsed() {
  return session.startOffset + (Date.now() - session.startedAt) / 1000;
}

function armOnScreen() {
  if (!session || session.mode !== 'mix') return;
  const { cues } = cueTimes(session.phases, elapsed());
  scheduleCues(cues.map(c => ({ at: c.at, run: () => playTones(SOUNDS[c.type]) })));
}

function goHidden() {
  if (!session || session.mode !== 'mix') return;
  clearCues();
  const now = Date.now();
  const { cues } = cueTimes(session.phases, elapsed());
  schedulePush(PUSH_GROUP, cues
    .filter(c => PUSH_TEXT[c.type])
    .map(c => ({ at: now + c.at * 1000, tag: 'gymtrack-apnea', ...PUSH_TEXT[c.type] })));
}

function onVisibility() {
  if (!session) return;
  if (document.hidden) goHidden();
  else { cancelPush(PUSH_GROUP); armOnScreen(); }
}

// ---------------------------------------------------------
// Modo pista (opcional): suena con la pantalla bloqueada pero pausa la música
// ---------------------------------------------------------
function startTrack(phases, startOffset, title) {
  try {
    const { blob, duration } = buildTrack(phases, startOffset);
    if (!duration) return;
    if (!audio) {
      audio = new Audio();
      audio.preload = 'auto';
      audio.setAttribute('playsinline', '');
    }
    try { if (navigator.audioSession) navigator.audioSession.type = 'playback'; } catch {}
    audioUrl = URL.createObjectURL(blob);
    audio.src = audioUrl;
    const p = audio.play();
    if (p && p.catch) p.catch(() => {});
    setMediaSession(title, duration);
  } catch (e) {
    console.warn('No se pudo preparar el audio de apnea', e);
  }
}

function stopTrack() {
  const had = !!audioUrl;
  if (audio) {
    try { audio.pause(); } catch {}
    audio.removeAttribute('src');
    try { audio.load(); } catch {}
  }
  if (audioUrl) { URL.revokeObjectURL(audioUrl); audioUrl = null; }
  if (had) { clearMediaSession(); useCueSession(); }
}

// ---------------------------------------------------------
// Pista WAV de 8 bits
// ---------------------------------------------------------
export function cueTimes(phases, startOffset = 0) {
  const cues = [];
  let t = -startOffset;
  phases.forEach((ph, i) => {
    const end = t + (ph.sec || 0);
    if (i > 0 || startOffset === 0) {
      if (ph.kind === 'hold') cues.push({ at: t, type: 'hold' });
      if (ph.kind === 'breathe' || ph.kind === 'prep') cues.push({ at: t, type: 'breathe' });
    }
    if (ph.kind === 'open') {
      // Apnea libre (prueba de récord): un tic suave cada minuto.
      for (let m = 60; m <= MAX_SECONDS; m += 60) cues.push({ at: t + m, type: 'minute' });
    } else {
      if ((ph.kind === 'breathe' || ph.kind === 'prep') && ph.sec >= 20) cues.push({ at: end - 10, type: 'ten' });
      [3, 2, 1].forEach(k => { if (ph.sec > k) cues.push({ at: end - k, type: 'tick' }); });
    }
    t = end;
  });
  const last = phases[phases.length - 1];
  if (last && last.kind !== 'open') cues.push({ at: t, type: 'end' });
  return { cues: cues.filter(c => c.at >= 0), end: last?.kind === 'open' ? MAX_SECONDS : t };
}

const SOUNDS = {
  hold:    [{ d: 0, f: 520, len: 0.7 }],
  breathe: [{ d: 0, f: 990, len: 0.16 }, { d: 0.25, f: 990, len: 0.16 }],
  ten:     [{ d: 0, f: 880, len: 0.12 }],
  tick:    [{ d: 0, f: 1250, len: 0.07 }],
  minute:  [{ d: 0, f: 700, len: 0.09 }],
  end:     [{ d: 0, f: 880, len: 0.4 }, { d: 0.55, f: 880, len: 0.4 }, { d: 1.1, f: 1320, len: 0.6 }]
};

function buildTrack(phases, startOffset) {
  const { cues, end } = cueTimes(phases, startOffset);
  const seconds = Math.min(MAX_SECONDS, Math.max(0, end) + 2);
  if (seconds <= 2) return { blob: null, duration: 0 };
  const n = Math.round(seconds * RATE);
  const header = 44;
  const buf = new Uint8Array(header + n);
  writeHeader(new DataView(buf.buffer), n);
  buf.fill(128, header);
  cues.forEach(c => {
    (SOUNDS[c.type] || []).forEach(b => {
      const s0 = Math.round((c.at + b.d) * RATE);
      const len = Math.round(b.len * RATE);
      for (let i = 0; i < len && s0 + i < n; i++) {
        if (s0 + i < 0) continue;
        const tt = i / RATE;
        const env = Math.min(1, tt / 0.01, (b.len - tt) / 0.03);
        const v = Math.sin(2 * Math.PI * b.f * tt) * 105 * Math.max(0, env);
        buf[header + s0 + i] = Math.max(0, Math.min(255, Math.round(128 + v)));
      }
    });
  });
  return { blob: new Blob([buf], { type: 'audio/wav' }), duration: seconds };
}

function writeHeader(v, n) {
  const str = (o, s) => { for (let i = 0; i < s.length; i++) v.setUint8(o + i, s.charCodeAt(i)); };
  str(0, 'RIFF'); v.setUint32(4, 36 + n, true); str(8, 'WAVE');
  str(12, 'fmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true);
  v.setUint16(22, 1, true); v.setUint32(24, RATE, true); v.setUint32(28, RATE, true);
  v.setUint16(32, 1, true); v.setUint16(34, 8, true);
  str(36, 'data'); v.setUint32(40, n, true);
}

function setMediaSession(title, duration) {
  const ms = navigator.mediaSession;
  if (!ms || typeof MediaMetadata === 'undefined') return;
  try {
    ms.metadata = new MediaMetadata({
      title, artist: 'GymTrack', album: 'Apnea',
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
