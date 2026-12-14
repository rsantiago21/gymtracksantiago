// =========================================================
// js/features/apnea/audio.js
// Avisos de la sesión de apnea que suenan con la pantalla bloqueada.
//
// Igual que el aviso de descanso (workout/rest-alarm.js): con la pantalla
// bloqueada la página se congela, pero el audio sigue. Al empezar (o
// reanudar) se arma UNA pista con silencio y todos los pitidos de las
// fases que faltan, y el reproductor del teléfono marca el tiempo.
//  - Empieza a aguantar: un tono largo y grave.
//  - Empieza a respirar: dos pitidos agudos.
//  - Faltan 10 s de respiración: un pitido. Últimos 3 s de cada fase: tic.
//  - Fin de la sesión: tres pitidos largos.
// Con la pantalla encendida, además, aviso de voz ("Respira", "Aguanta").
// =========================================================

const RATE = 8000;
const MAX_SECONDS = 50 * 60;

let audio = null;
let audioUrl = null;

// phases: [{ kind:'breathe'|'hold'|'prep'|'open', sec }]
// startOffset: segundos ya transcurridos de la primera fase.
export function startSessionAudio(phases, { startOffset = 0, title = 'Apnea' } = {}) {
  stopSessionAudio();
  try {
    const { blob, duration } = buildTrack(phases, startOffset);
    if (!duration) return;
    if (!audio) {
      audio = new Audio();
      audio.preload = 'auto';
      audio.setAttribute('playsinline', '');
    }
    audioUrl = URL.createObjectURL(blob);
    audio.src = audioUrl;
    const p = audio.play();
    if (p && p.catch) p.catch(() => {});
    setMediaSession(title, duration);
  } catch (e) {
    console.warn('No se pudo preparar el audio de apnea', e);
  }
}

export function stopSessionAudio() {
  if (audio) {
    try { audio.pause(); } catch {}
    audio.removeAttribute('src');
    try { audio.load(); } catch {}
  }
  if (audioUrl) { URL.revokeObjectURL(audioUrl); audioUrl = null; }
  clearMediaSession();
  try { window.speechSynthesis?.cancel(); } catch {}
}

export function speak(text) {
  try {
    if (document.hidden) return;
    const synth = window.speechSynthesis;
    if (!synth || typeof SpeechSynthesisUtterance === 'undefined') return;
    synth.cancel();
    const u = new SpeechSynthesisUtterance(text);
    u.lang = 'es-ES';
    const v = synth.getVoices().find(x => /^es(-|_|$)/i.test(x.lang));
    if (v) u.voice = v;
    u.rate = 1.05;
    synth.speak(u);
  } catch {}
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
