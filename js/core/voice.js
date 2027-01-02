// =========================================================
// js/core/voice.js
// El interruptor de la voz (Santiago, 2 ene: poder silenciarla).
// Es uno solo para toda la app: Ajustes › Voz. Con la voz apagada no habla
// nada (descanso, apnea, correr, tutorial) y quedan los pitidos y la
// vibración. Se guarda en la cuenta (settings.voiceCues), como en la app de
// iPhone (Audio/Voice.swift).
// =========================================================
import { state } from './state.js';
import { icon } from './icons.js';
import { speak, stopSpeaking, unlockCues, voiceWho } from './cue-audio.js';

export function voiceOn() { return state.settings.voiceCues !== false; }

export function setVoice(on) {
  if (!on) stopSpeaking();
  if (voiceOn() === !!on) return;
  state.settings.voiceCues = !!on;
  import('./theme.js').then(m => m.saveSettings()).catch(() => {});
}

// Quién habla: 'mujer' o 'hombre'. Se oye al elegirla.
export function setVoiceWho(who) {
  state.settings.voiceWho = who === 'hombre' ? 'hombre' : 'mujer';
  unlockCues();
  speak('Descanso terminado. Siguiente serie', { calm: true });
  import('./theme.js').then(m => m.saveSettings()).catch(() => {});
}
export { voiceWho };

// El parlante de las pantallas que hablan: un toque la calla, otro la vuelve.
export function voiceButton(on) {
  return `<button type="button" class="voice-btn" data-voice aria-pressed="${!!on}" aria-label="${on ? 'Apagar la voz' : 'Encender la voz'}">${icon(on ? 'sound' : 'mute', 20)}</button>`;
}
export function bindVoiceButton(root, get, set) {
  const b = root?.querySelector('[data-voice]');
  if (!b) return;
  b.onclick = () => {
    set(!get());
    b.outerHTML = voiceButton(get());
    bindVoiceButton(root, get, set);
    root.querySelector('[data-voice]')?.focus({ preventScroll: true });
  };
}
