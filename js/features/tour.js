// =========================================================
// js/features/tour.js
// Tutorial interactivo (lo pidió Santiago para el lanzamiento con familia
// y amigos): burbujas paso a paso que señalan cada botón, en español, y la
// voz del teléfono las lee en voz alta (se puede apagar). Sale una sola vez
// a cada persona y se puede volver a ver en Ajustes > Ver tutorial.
// =========================================================
import { $ } from '../core/utils.js';
import { nav } from '../core/nav.js';
import { icon } from '../core/icons.js';
import { speak, stopSpeaking, unlockCues } from '../core/cue-audio.js';
import { voiceOn as appVoice, setVoice } from '../core/voice.js';

const DONE_KEY = 'gymtrack_tourDone';
const VOICE_KEY = 'gymtrack_tourVoice';
const isPhone = () => { try { return window.matchMedia('(max-width:640px)').matches; } catch { return false; } };
const navBtn = page => isPhone()
  ? `.bottom-nav [data-page="${page}"]`
  : `aside [data-page="${page}"]`;
const sheet = up => document.dispatchEvent(new CustomEvent('gymtrack:sheet', { detail: { up } }));

// Cada paso: página, a qué apunta (el primero que se vea) y qué dice
const STEPS = [
  { title: 'Bienvenido a GymTrack',
    text: 'Te muestro en un minuto dónde está cada cosa. Tocá Siguiente para seguir, o Saltar cuando quieras.' },
  { page: 'dashboard', target: ['#stageSlot svg', '#dashboardSilhouette'],
    title: 'Tu cuerpo',
    text: 'Los músculos se pintan según cuánto los entrenaste esta semana. Tocá un músculo para ver sus series y tus ejercicios.' },
  { page: 'dashboard', target: ['.stage-widget.tl:not([hidden])'],
    title: 'Datos rápidos',
    text: 'Alrededor de la silueta ves datos y botones de cada sección. Tocá un dato para verlo completo.' },
  { page: 'workout', target: ['.stage-widget.is-primary:not([hidden])', '#todayStart', '#homeRegister'],
    title: 'Empezar un entreno',
    text: 'Tocá acá para empezar el entreno de hoy, o un entreno libre para ir agregando ejercicios. Mientras entrenás, la silueta se achica y abajo marcás tus series.' },
  { page: 'workout', target: ['.stage-widget.tr:not([hidden])', '#homeLoad'],
    title: 'Cargar una rutina',
    text: 'Acá elegís una de tus rutinas para entrenarla con sus ejercicios ya puestos.' },
  { page: 'routines', target: ['.stage-widget.is-primary:not([hidden])', '#newRoutine'],
    title: 'Crear rutinas',
    text: 'En Rutinas creás las tuyas: les ponés nombre, los días y los ejercicios.' },
  { page: 'progress', up: true, target: ['#progress [data-progress-mode="cuerpo"]'],
    title: 'Tu progreso',
    text: 'En Progreso ves tu peso, la fuerza de cada ejercicio, la comida y la apnea. Cambiás entre ellos con estos botones.' },
  { page: 'progress', up: true, target: ['#progress [data-progress-mode="comida"]'],
    title: 'Comida',
    text: 'Tocá Comida para anotar lo que comés y ver tu proteína y tus calorías del día.' },
  { page: 'dashboard', target: [() => navBtn('more')],
    title: 'Más y Ajustes',
    text: 'En Más están tu perfil, el historial y los ajustes. Ahí podés cambiar el tema, las unidades, los avisos y volver a ver este tutorial.' },
  { title: '¡Listo!',
    text: 'Ya sabés dónde está todo. ¡A entrenar!' }
];

let el = null;
let i = 0;
let voiceOn = true;
let reflow = null;

function visible(node) {
  if (!node) return false;
  const r = node.getBoundingClientRect();
  return r.width > 4 && r.height > 4 && r.bottom > 0 && r.top < window.innerHeight;
}

function findTarget(step) {
  for (const t of step.target || []) {
    const sel = typeof t === 'function' ? t() : t;
    const node = document.querySelector(sel);
    if (visible(node)) return node;
  }
  return null;
}

export function tourDone() {
  try { return localStorage.getItem(DONE_KEY) === '1'; } catch { return true; }
}

// Una vez por persona: al entrar, si no hay un entreno abierto
export function maybeStartTour() {
  if (tourDone() || el) return;
  setTimeout(() => {
    if (tourDone() || el) return;
    if (document.querySelector('#exerciseLog .exercise-card')) return;
    if (document.querySelector('#modal:not(.hidden), .xp, .sil-recap')) return;
    startTour();
  }, 1400);
}

export function startTour() {
  if (el) return;
  try { voiceOn = localStorage.getItem(VOICE_KEY) !== '0'; } catch { voiceOn = true; }
  if (!appVoice()) voiceOn = false;     // silenciada en Ajustes
  $('#moreSheet')?.classList.add('hidden');
  $('#modal')?.classList.add('hidden');
  i = 0;
  el = document.createElement('div');
  el.className = 'tour';
  el.setAttribute('role', 'dialog');
  el.setAttribute('aria-modal', 'true');
  el.setAttribute('aria-label', 'Tutorial de GymTrack');
  el.innerHTML = `
    <div class="tour-hole" aria-hidden="true"></div>
    <div class="tour-card" role="document">
      <div class="tour-top">
        <span class="tour-count"></span>
        <button type="button" class="tour-voice" aria-pressed="true"></button>
      </div>
      <h3 class="tour-title"></h3>
      <p class="tour-text"></p>
      <div class="tour-actions">
        <button type="button" class="tour-skip">Saltar</button>
        <button type="button" class="tour-back secondary">Atrás</button>
        <button type="button" class="tour-next primary">Siguiente</button>
      </div>
    </div>`;
  document.body.appendChild(el);
  document.body.classList.add('tour-on');

  el.querySelector('.tour-skip').onclick = () => finish();
  el.querySelector('.tour-back').onclick = () => go(i - 1);
  el.querySelector('.tour-next').onclick = () => (i >= STEPS.length - 1 ? finish() : go(i + 1));
  el.querySelector('.tour-voice').onclick = () => {
    voiceOn = !voiceOn;
    try { localStorage.setItem(VOICE_KEY, voiceOn ? '1' : '0'); } catch {}
    if (voiceOn) setVoice(true);
    paintVoice();
    if (voiceOn) say(); else stopSpeaking();
  };
  // Que los toques no lleguen a la app de abajo
  el.addEventListener('click', e => { if (e.target === el || e.target.classList.contains('tour-hole')) e.stopPropagation(); });

  reflow = () => place();
  window.addEventListener('resize', reflow);
  paintVoice();
  go(0);
}

function paintVoice() {
  const b = el?.querySelector('.tour-voice');
  if (!b) return;
  b.setAttribute('aria-pressed', String(voiceOn));
  b.setAttribute('aria-label', voiceOn ? 'Apagar la voz' : 'Encender la voz');
  b.innerHTML = `${icon(voiceOn ? 'sound' : 'mute', 16)}<span>${voiceOn ? 'Voz' : 'Sin voz'}</span>`;
}

function say() {
  const s = STEPS[i];
  if (!voiceOn || !s) return;
  unlockCues();
  speak(`${s.title}. ${s.text}`, { calm: true });
}

function go(n) {
  if (!el) return;
  i = Math.max(0, Math.min(STEPS.length - 1, n));
  const s = STEPS[i];
  if (s.page) {
    const active = document.querySelector('.page.active')?.id;
    if (active !== s.page) nav(s.page);
  }
  sheet(!!s.up);
  el.querySelector('.tour-count').textContent = `${i + 1} de ${STEPS.length}`;
  el.querySelector('.tour-title').textContent = s.title;
  el.querySelector('.tour-text').textContent = s.text;
  el.querySelector('.tour-back').hidden = i === 0;
  el.querySelector('.tour-next').textContent = i === 0 ? 'Empezar' : (i === STEPS.length - 1 ? 'Terminar' : 'Siguiente');
  el.classList.add('is-moving');
  place();
  // La página y el panel se mueven un momento: se vuelve a medir
  setTimeout(() => { place(); el?.classList.remove('is-moving'); }, 420);
  if (i > 0) say();
}

function place() {
  if (!el) return;
  const s = STEPS[i];
  const hole = el.querySelector('.tour-hole');
  const card = el.querySelector('.tour-card');
  const node = s.target ? findTarget(s) : null;
  const vw = window.innerWidth, vh = window.innerHeight;
  if (!node) {
    el.classList.add('no-target');
    card.style.top = ''; card.style.bottom = '';
    return;
  }
  el.classList.remove('no-target');
  const r = node.getBoundingClientRect();
  const pad = 8;
  const top = Math.max(6, r.top - pad), left = Math.max(6, r.left - pad);
  const w = Math.min(vw - left - 6, r.width + pad * 2), h = Math.min(vh - top - 6, r.height + pad * 2);
  Object.assign(hole.style, { top: `${top}px`, left: `${left}px`, width: `${w}px`, height: `${h}px` });
  placeCard(card, top, h, vh);
}

// La burbuja siempre entera en la pantalla: abajo del botón si entra,
// si no arriba, y si el botón es muy grande (la silueta) va abajo de todo,
// encima del botón, sin taparse con la hora ni la barra de abajo.
function safeInsets() {
  const p = document.createElement('div');
  p.style.cssText = 'position:fixed;top:0;left:0;visibility:hidden;pointer-events:none;padding-top:env(safe-area-inset-top);padding-bottom:env(safe-area-inset-bottom)';
  document.body.appendChild(p);
  const cs = getComputedStyle(p);
  const r = { t: parseFloat(cs.paddingTop) || 0, b: parseFloat(cs.paddingBottom) || 0 };
  p.remove();
  return r;
}
function placeCard(card, top, h, vh) {
  const ins = safeInsets();
  const st = ins.t + 10;
  const sb = ins.b + 10;
  const ch = card.offsetHeight || 200;
  const below = vh - sb - (top + h + 12);
  const above = top - 12 - st;
  if (below >= ch) { card.style.top = `${top + h + 12}px`; card.style.bottom = 'auto'; }
  else if (above >= ch) { card.style.top = 'auto'; card.style.bottom = `${vh - top + 12}px`; }
  else { card.style.top = 'auto'; card.style.bottom = `${sb}px`; }
}

function finish() {
  try { localStorage.setItem(DONE_KEY, '1'); } catch {}
  stopSpeaking();
  window.removeEventListener('resize', reflow);
  el?.remove();
  el = null;
  document.body.classList.remove('tour-on');
  sheet(false);
  nav('dashboard');
}
