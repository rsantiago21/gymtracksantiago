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
//  - Los demás los elige Santiago en Apnea › Avisos (cueTimes en tables.js):
//    antes de aguantar, a la mitad, antes de respirar, cada tanto, los suyos…
//  - Fin de la sesión: tres pitidos largos.
//
// Si en Ajustes está encendido "Sonido continuo con pantalla bloqueada"
// (el mismo del descanso), se usa la pista de audio de antes: suena exacto
// con la pantalla bloqueada, pero pausa la música.
// =========================================================
import { unlockCues, playTones, scheduleCues, clearCues, useCueSession, speak as coreSpeak, stopSpeaking } from '../../core/cue-audio.js';
import { schedulePush, cancelPush, canPush } from '../../core/push.js';
import { cueTimes, MAX_SECONDS } from './tables.js';
import { lockAlarmEnabled, askNotificationsOnce } from '../workout/rest-alarm.js';

const RATE = 8000;
const PUSH_GROUP = 'apnea';

let audio = null;
let audioUrl = null;
let session = null;   // { phases, startOffset, startedAt, prefs, record, mode: 'mix' | 'track' }

const PUSH_TEXT = {
  hold:    () => ({ title: 'Aguanta', body: 'Empieza la apnea' }),
  breathe: () => ({ title: 'Respira', body: 'Termina la apnea' }),
  before:  p => ({ title: `Faltan ${p.cueBefore} segundos`, body: 'Prepárate para aguantar' }),
  half:    () => ({ title: 'Mitad', body: 'Sigue aguantando' }),
  left:    p => ({ title: `Faltan ${p.cueLeft} segundos`, body: 'Ya casi respiras' }),
  mark:    () => ({ title: 'Tu aviso', body: 'Sigue aguantando' }),
  best:    () => ({ title: 'Pasaste tu récord', body: 'Respira cuando quieras' }),
  end:     () => ({ title: 'Terminaste', body: 'Respira normal' })
};

// phases: [{ kind:'breathe'|'hold'|'prep'|'open', sec }]
// startOffset: segundos ya transcurridos de la primera fase.
// Llamar desde un toque (Empezar, Respiré, Seguir).
export function startSessionAudio(phases, { startOffset = 0, title = 'Apnea', prefs = {}, record = 0 } = {}) {
  stopSessionAudio();
  if (lockAlarmEnabled()) {
    session = { mode: 'track' };
    startTrack(cueTimes(phases, startOffset, prefs, record), title);
    return;
  }
  session = { mode: 'mix', phases, startOffset, prefs, record, startedAt: Date.now() };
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

// Para oír un aviso al elegirlo (desde un toque).
export function previewCue(type) {
  unlockCues();
  playTones(SOUNDS[type]);
}

// Qué pasa con los avisos si bloquea la pantalla: 'track' suenan (pausan la
// música), 'push' llegan como notificación, 'none' no suenan.
export function lockMode() {
  return lockAlarmEnabled() ? 'track' : canPush() ? 'push' : 'none';
}

function elapsed() {
  return session.startOffset + (Date.now() - session.startedAt) / 1000;
}

function armOnScreen() {
  if (!session || session.mode !== 'mix') return;
  const { cues } = cueTimes(session.phases, elapsed(), session.prefs, session.record);
  scheduleCues(cues.map(c => ({ at: c.at, run: () => playTones(SOUNDS[c.type]) })));
}

function goHidden() {
  if (!session || session.mode !== 'mix') return;
  clearCues();
  const now = Date.now();
  const { cues } = cueTimes(session.phases, elapsed(), session.prefs, session.record);
  schedulePush(PUSH_GROUP, cues
    .filter(c => PUSH_TEXT[c.type])
    .map(c => ({ at: now + c.at * 1000, tag: 'gymtrack-apnea', ...PUSH_TEXT[c.type](session.prefs) })));
}

function onVisibility() {
  if (!session) return;
  if (document.hidden) goHidden();
  else { cancelPush(PUSH_GROUP); armOnScreen(); }
}

// ---------------------------------------------------------
// Modo pista (opcional): suena con la pantalla bloqueada pero pausa la música
// ---------------------------------------------------------
function startTrack(times, title) {
  try {
    const { blob, duration } = buildTrack(times);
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
const SOUNDS = {
  hold:    [{ d: 0, f: 520, len: 0.7 }],
  breathe: [{ d: 0, f: 990, len: 0.16 }, { d: 0.25, f: 990, len: 0.16 }],
  before:  [{ d: 0, f: 880, len: 0.3 }],
  half:    [{ d: 0, f: 620, len: 0.16 }, { d: 0.22, f: 780, len: 0.2 }],
  left:    [{ d: 0, f: 780, len: 0.16 }, { d: 0.22, f: 620, len: 0.2 }],
  mark:    [{ d: 0, f: 700, len: 0.12 }, { d: 0.18, f: 700, len: 0.12 }],
  best:    [{ d: 0, f: 880, len: 0.14 }, { d: 0.18, f: 1100, len: 0.14 }, { d: 0.36, f: 1320, len: 0.3 }],
  every:   [{ d: 0, f: 700, len: 0.09 }],
  tick:    [{ d: 0, f: 1250, len: 0.07 }],
  end:     [{ d: 0, f: 880, len: 0.4 }, { d: 0.55, f: 880, len: 0.4 }, { d: 1.1, f: 1320, len: 0.6 }]
};

function buildTrack({ cues, end }) {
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
