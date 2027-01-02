// =========================================================
// js/core/cue-audio.js
// Avisos con la app ABIERTA (apnea y descanso del entreno) que no cortan
// la música de otras apps.
//
//  - Sesión de audio (iPhone, iOS 16.4+): "transient" es la de los sonidos
//    cortos tipo aviso: suena encima de la música y puede bajarle el
//    volumen un momento. Si el teléfono no la conoce, "ambient" (se mezcla
//    sin bajarla). Nunca "playback", que es la que pausa Spotify.
//  - Pitidos con Web Audio. El contexto se suspende entre aviso y aviso
//    para que el teléfono no deje la música bajita todo el rato.
//  - Voz: frases grabadas (core/voice-clips.js), por el mismo camino que los
//    pitidos y después de ellos. Si no se puede (no se bajó todavía, teléfono
//    viejo), habla la voz del teléfono (speechSynthesis).
// Con la pantalla bloqueada nada de esto suena: ahí avisa la notificación
// (ver js/core/push.js).
//
// En la app de iPhone (ios/) los pitidos y la voz los hace Swift: baja el
// volumen de la música mientras suena el aviso y lo vuelve a subir después,
// sin pausarla nunca (ver ios/Sources/GymTrack/CueAudio.swift).
// =========================================================
import { IS_NATIVE, nativeFire } from './native.js';
import { state } from './state.js';
import { loadVoice, voiceBuffers } from './voice-clips.js';

let ctx = null;
let suspendTimer = null;
let timeline = [];   // setTimeout ids de avisos programados
let unlocked = false;
let busyUntil = 0;   // reloj del contexto: hasta cuándo suena algo
let tonesUntil = 0;  // y hasta cuándo suenan los pitidos: la voz espera
let voiceTurn = 0;   // la última frase pedida; las anteriores se sueltan
let voiceNodes = [];

function setSessionType(type) {
  try {
    if (!navigator.audioSession) return false;
    navigator.audioSession.type = type;
    return navigator.audioSession.type === type;
  } catch { return false; }
}

// Avisos cortos: bajar/mezclar, no pausar.
export function useCueSession() {
  if (IS_NATIVE) return;   // la app de iPhone maneja su propio audio
  if (!setSessionType('transient')) setSessionType('ambient');
}

export function canMixAudio() {
  return 'audioSession' in navigator;
}

// En iPhone sin sesión de audio (iOS viejo) el audio web pausa la música:
// ahí no hay pitidos, solo vibración, voz y notificación.
const IS_IOS = /iP(hone|ad|od)/.test(navigator.userAgent)
  || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
export function beepsAllowed() { return IS_NATIVE || !IS_IOS || canMixAudio(); }

function getCtx() {
  if (ctx) return ctx;
  const C = window.AudioContext || window.webkitAudioContext;
  if (!C) return null;
  try { ctx = new C(); } catch { ctx = null; }
  return ctx;
}

// Llamar desde un toque (Empezar, ✓ serie): los teléfonos solo dejan
// arrancar audio después de un toque. Basta una vez: después el contexto
// se reanuda solo para cada aviso (así marcar una serie no baja la música).
export function unlockCues() {
  if (IS_NATIVE) return;   // en la app no hace falta "desbloquear" el audio
  if (!beepsAllowed()) return;
  if (voiceWanted()) loadVoice(voiceWho());
  if (unlocked) return;
  useCueSession();
  const c = getCtx();
  if (!c) return;
  try {
    const p = c.resume?.();
    // Un instante de silencio "desbloquea" el audio en iPhone.
    const b = c.createBuffer(1, 1, 22050);
    const s = c.createBufferSource();
    s.buffer = b; s.connect(c.destination); s.start(0);
    if (p && p.then) p.then(() => { unlocked = true; scheduleSuspend(0.3); }).catch(() => {});
    else { unlocked = true; scheduleSuspend(0.3); }
  } catch {}
}

function scheduleSuspend(afterSec) {
  clearTimeout(suspendTimer);
  suspendTimer = setTimeout(() => {
    try { if (ctx && ctx.state === 'running') ctx.suspend(); } catch {}
  }, Math.max(0, afterSec, ctx ? busyUntil - ctx.currentTime + 0.3 : 0) * 1000);
}

// tones: [{ d: retraso s, f: Hz, len: s }]
export function playTones(tones, volume = 0.35) {
  if (!beepsAllowed() || !tones?.length) return;
  if (IS_NATIVE) { nativeFire('tones', { tones, volume }); return; }
  const c = getCtx();
  if (!c) return;
  useCueSession();
  clearTimeout(suspendTimer);
  const go = () => {
    try {
      const t0 = c.currentTime + 0.02;
      let end = 0;
      tones.forEach(b => {
        const o = c.createOscillator();
        const g = c.createGain();
        o.type = 'sine';
        o.frequency.value = b.f;
        const s = t0 + b.d;
        g.gain.setValueAtTime(0.0001, s);
        g.gain.exponentialRampToValueAtTime(volume, s + 0.015);
        g.gain.setValueAtTime(volume, s + Math.max(0.02, b.len - 0.04));
        g.gain.exponentialRampToValueAtTime(0.0001, s + b.len);
        o.connect(g).connect(c.destination);
        o.start(s);
        o.stop(s + b.len + 0.02);
        end = Math.max(end, b.d + b.len);
      });
      tonesUntil = t0 + end;
      busyUntil = Math.max(busyUntil, tonesUntil);
      scheduleSuspend(end + 0.5);
    } catch {}
  };
  try {
    if (c.state === 'running') go();
    else { const p = c.resume(); if (p && p.then) p.then(go).catch(() => {}); else go(); }
  } catch {}
}

// Programar avisos con la página abierta. cues: [{ at: s desde ahora, run }]
// Si la pantalla se bloquea los temporizadores se congelan: quien llama
// debe limpiar al ocultarse y volver a programar al volver.
export function scheduleCues(cues) {
  clearCues();
  cues.forEach(c => {
    if (!(c.at >= 0)) return;
    timeline.push(setTimeout(() => { if (!document.hidden) c.run(); }, c.at * 1000));
  });
}

export function clearCues() {
  timeline.forEach(id => clearTimeout(id));
  timeline = [];
}

function voiceWanted() { return state.settings?.voiceCues !== false; }
// Bajar la voz elegida antes de que haga falta (app.js, con la app ya abierta).
export function warmVoice() { if (!IS_NATIVE && voiceWanted() && beepsAllowed()) loadVoice(voiceWho()); }
export function voiceWho() { return state.settings?.voiceWho === 'hombre' ? 'hombre' : 'mujer'; }

// Solo con la app a la vista y si no está silenciada (js/core/voice.js). Los
// pitidos no dependen de esto. calm: puede esperar a que se baje la voz.
export function speak(text, { calm = false } = {}) {
  if (document.hidden || !voiceWanted()) return;
  stopSpeaking();
  const turn = voiceTurn;
  if (IS_NATIVE) { speakPhone(text); return; }
  playVoice(text, turn, calm).catch(() => false).then(ok => { if (!ok && turn === voiceTurn && !document.hidden) speakPhone(text); });
}

async function playVoice(text, turn, calm) {
  const c = beepsAllowed() && getCtx();
  if (!c) return false;
  const parts = await voiceBuffers(c, text, voiceWho(), calm);
  if (!parts) return false;
  if (turn !== voiceTurn) return true;
  useCueSession();
  clearTimeout(suspendTimer);
  // Sin un toque antes, el teléfono no deja arrancar y la promesa no termina.
  if (c.state !== 'running') await Promise.race([c.resume(), new Promise(r => setTimeout(r, 800))]);
  if (c.state !== 'running') return false;
  if (turn !== voiceTurn) { scheduleSuspend(0.3); return true; }
  let at = Math.max(c.currentTime + 0.02, tonesUntil + 0.05);
  voiceNodes = parts.map(b => {
    const s = c.createBufferSource();
    s.buffer = b; s.connect(c.destination); s.start(at);
    at += b.duration;
    return s;
  });
  busyUntil = Math.max(busyUntil, at);
  scheduleSuspend(0);
  return true;
}

// La voz del teléfono, de respaldo.
function speakPhone(text) {
  try {
    if (IS_NATIVE) { nativeFire('speak', { text, lang: 'es-ES', rate: 1.05 }); return; }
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

export function stopSpeaking() {
  voiceTurn++;
  voiceNodes.forEach(s => { try { s.stop(); } catch {} });
  if (voiceNodes.length && ctx) { voiceNodes = []; busyUntil = tonesUntil; scheduleSuspend(0.3); }
  if (IS_NATIVE) { nativeFire('stopSpeaking'); return; }
  try { window.speechSynthesis?.cancel(); } catch {}
}
