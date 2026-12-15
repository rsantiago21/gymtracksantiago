// =========================================================
// js/features/workout/gym-dock.js
// Panel inferior para entrenar con una mano:
//  - "Serie actual": nombre sencillo, serie N de M, lo de la vez anterior,
//    botones grandes − / + para peso y reps, y "✓ Serie hecha".
//  - Temporizador de descanso que arranca solo al marcar una serie.
//    Usa la hora de fin (no un contador), así sigue bien aunque bloquees
//    la pantalla o cambies de app. Suena y vibra al terminar; con la
//    pantalla bloqueada suena gracias a rest-alarm.js.
//  - Reloj del entreno y opción de mantener la pantalla encendida.
// La tabla de series sigue siendo la fuente de verdad: el panel solo
// escribe en sus campos, así el borrador y el resumen siguen funcionando.
// =========================================================
import { state } from '../../core/state.js';
import { $, $$, esc, kgToDisplay, unitLabel, parseNum, findExerciseByName } from '../../core/utils.js';
import { modal, closeModal } from '../../core/ui.js';
import { saveSettings, saveLocalSettings } from '../../core/theme.js';
import { displayName, guideFor, guideThumbHtml } from './exercise-guide.js';
import {
  getStartedAt, startSession, getElapsedMs, isPaused, pauseSession, resumeSession, saveDraft
} from './draft.js';
import {
  startRestAlarm, stopRestAlarm, alarmCoversEnd, notifyRestDone,
  lockAlarmEnabled, askNotificationsOnce
} from './rest-alarm.js';
import { kindInfo } from '../../core/set-kind.js';
import { openSetKindMenu } from './set-kind-menu.js';

const REST_KEY = 'gymtrack_rest_v1';
const REST_PRESETS = [30, 45, 60, 90, 120, 150, 180, 240];

let _finalize = null;
let _openGuide = null;
let dock = null;
let currentRow = null;
let minimized = false;
let rest = null;          // { endAt, total, exId, label, pausedLeft? }
let tickTimer = null;
let audioCtx = null;
let wakeLock = null;
let refreshQueued = false;

// ---------------------------------------------------------
// Init
// ---------------------------------------------------------
export function initGymDock({ finalize, openGuide } = {}) {
  _finalize = finalize;
  _openGuide = openGuide;
  buildDock();

  try { rest = JSON.parse(localStorage.getItem(REST_KEY) || 'null'); } catch { rest = null; }
  if (rest && rest.pausedLeft == null && rest.endAt < Date.now() - 5000) { rest = null; localStorage.removeItem(REST_KEY); }

  const log = $('#exerciseLog');

  // Cualquier serie marcada (desde la tabla o desde el panel) arranca el descanso.
  log.addEventListener('click', (e) => {
    const btn = e.target.closest('.check-btn');
    if (!btn) return;
    unlockAudio();
    const row = btn.closest('.set-row');
    // El botón de la fila ya corrió su propio onclick (se ejecuta antes).
    if (row && row.classList.contains('done')) {
      const card = row.closest('.exercise-card');
      startRest(card);
      if (row === currentRow) currentRow = null;   // avanzar a la siguiente
    }
    queueRefresh();
  });

  // Tocar cualquier parte de un ejercicio (nombre, foto, notas, filas o
  // espacio vacío) lo vuelve el ejercicio del panel. Tocar una fila la vuelve
  // la "serie actual"; tocar el resto de la tarjeta toma su primera serie
  // pendiente (o se queda en la que ya estaba si es el mismo ejercicio).
  log.addEventListener('click', (e) => {
    if (e.target.closest('.check-btn, .remove-ex')) return;
    const card = e.target.closest('.exercise-card');
    if (!card || !card.isConnected) return;
    const row = e.target.closest('.set-row');
    const pending = [...card.querySelectorAll('.set-row:not(.done)')];
    let next = null;
    if (row && !row.classList.contains('done')) next = row;
    else if (e.target.closest('.add-set')) next = pending[pending.length - 1] || null;
    else if (currentRow && currentRow.isConnected && !currentRow.classList.contains('done')
             && currentRow.closest('.exercise-card') === card) next = currentRow;
    else next = pending[0] || null;
    if (!next) return;   // ejercicio terminado: no hay serie que mostrar
    currentRow = next;
    if (row && e.target.closest('.set-num, .set-prev')) minimized = false;
    queueRefresh();
  });
  log.addEventListener('focusin', (e) => {
    const row = e.target.closest('.set-row');
    if (row && !row.classList.contains('done')) { currentRow = row; queueRefresh(); }
  });
  log.addEventListener('input', queueRefresh);

  const obs = new MutationObserver(queueRefresh);
  obs.observe(log, { childList: true, subtree: true, attributes: true, attributeFilter: ['class'] });
  obs.observe($('#workout'), { attributes: true, attributeFilter: ['class'] });
  obs.observe($('#workoutLog'), { attributes: true, attributeFilter: ['class'] });

  document.addEventListener('gymtrack:names-changed', queueRefresh);
  // Al guardar, descartar o empezar otro entreno, el descanso se corta.
  document.addEventListener('gymtrack:workout-cleared', () => {
    if (rest) stopRest();
    minimized = false;
    queueRefresh();
  });
  document.addEventListener('visibilitychange', () => {
    if (!document.hidden) { tick(); syncWakeLock(); }
  });

  new ResizeObserver(() => {
    document.documentElement.style.setProperty('--dock-h', dock.offsetHeight + 'px');
  }).observe(dock);

  applyZoom(state.settings.dockZoom);
  bindGrip();

  tickTimer = setInterval(tick, 250);
  queueRefresh();
}

function queueRefresh() {
  if (refreshQueued) return;
  refreshQueued = true;
  requestAnimationFrame(() => { refreshQueued = false; refresh(); });
}

// ---------------------------------------------------------
// DOM
// ---------------------------------------------------------
function buildDock() {
  dock = document.createElement('div');
  dock.id = 'gymDock';
  dock.className = 'gym-dock hidden';
  dock.innerHTML = `
    <div class="dock-grip" role="slider" tabindex="0" aria-label="Tamaño del panel: arrastra arriba o abajo"
      aria-valuemin="${ZOOM_MIN * 100}" aria-valuemax="${ZOOM_MAX * 100}"><i></i></div>
    <div class="dock-rest hidden" role="timer" aria-live="polite">
      <div class="dock-rest-bar"><i></i></div>
      <div class="dock-rest-row">
        <button type="button" class="dock-chip" data-rest="-15" aria-label="Quitar 15 segundos">−15</button>
        <button type="button" class="dock-rest-time" aria-label="Cambiar tiempo de descanso">
          <small>Descanso</small><b>0:00</b>
        </button>
        <button type="button" class="dock-chip" data-rest="15" aria-label="Sumar 15 segundos">+15</button>
        <button type="button" class="dock-chip dock-skip" data-rest="skip">Saltar</button>
      </div>
    </div>

    <div class="dock-main">
      <div class="dock-head">
        <button type="button" class="dock-thumb" aria-label="Cómo se hace"></button>
        <button type="button" class="dock-title" aria-label="Mostrar u ocultar controles">
          <b></b>
          <span class="dock-sub-row"><small class="dock-sub"></small><span class="dock-clock" aria-label="Tiempo de entreno"></span></span>
          <span class="dock-target hidden"></span>
          <small class="dock-prev hidden"></small>
        </button>
        <div class="dock-side">
          <button type="button" class="dock-icon dock-more" aria-label="Más opciones" title="Calculadora, coach y pantalla">⋯</button>
          <button type="button" class="dock-icon dock-toggle" aria-label="Minimizar">▾</button>
        </div>
      </div>

      <button type="button" class="dock-resume hidden">▶ Reanudar entreno</button>

      <div class="dock-body">
        <div class="dock-fields"></div>
        <div class="dock-actions">
          <button type="button" class="dock-kind" aria-label="Tipo de serie" title="Tipo de serie: normal, calentamiento, drop set o al fallo">
            <b></b><small></small>
          </button>
          <button type="button" class="dock-done">✓ Serie hecha</button>
        </div>
      </div>

      <div class="dock-empty hidden">
        <span>Todas las series están marcadas.</span>
        <div class="dock-empty-actions">
          <button type="button" class="secondary dock-addset">+ Serie</button>
          <button type="button" class="primary dock-finish">Finalizar</button>
        </div>
      </div>
    </div>`;
  document.body.appendChild(dock);

  dock.querySelector('[data-rest="-15"]').onclick = () => adjustRest(-15);
  dock.querySelector('[data-rest="15"]').onclick = () => adjustRest(15);
  dock.querySelector('[data-rest="skip"]').onclick = () => stopRest();
  dock.querySelector('.dock-rest-time').onclick = () => openRestPicker();

  dock.querySelector('.dock-title').onclick = () => { minimized = !minimized; queueRefresh(); };
  dock.querySelector('.dock-toggle').onclick = () => { minimized = !minimized; queueRefresh(); };
  dock.querySelector('.dock-thumb').onclick = () => {
    const card = targetRow()?.closest('.exercise-card') || lastCard();
    const ex = card ? findExerciseByName(card.dataset.exercise) : null;
    if (ex && _openGuide) _openGuide(ex);
  };
  dock.querySelector('.dock-more').onclick = openDockMenu;
  dock.querySelector('.dock-resume').onclick = () => resumeWorkout();
  dock.querySelector('.dock-done').onclick = completeCurrent;
  dock.querySelector('.dock-kind').onclick = (e) => {
    const r = targetRow(); if (!r) return;
    openSetKindMenu(r, e.currentTarget, { onPick: queueRefresh });
  };
  dock.querySelector('.dock-addset').onclick = () => {
    const card = lastTouchedCard || lastCard();
    card?.querySelector('.add-set')?.click();
    currentRow = card ? [...card.querySelectorAll('.set-row:not(.done)')].pop() : null;
    queueRefresh();
  };
  dock.querySelector('.dock-finish').onclick = () => _finalize && _finalize();
}

let lastTouchedCard = null;

// ---------------------------------------------------------
// Asa de arriba: arrastrar cambia el tamaño del panel (se guarda);
// un toque lo minimiza o lo abre.
// ---------------------------------------------------------
const ZOOM_MIN = 0.75;
const ZOOM_MAX = 1.3;

function clampZoom(z) {
  const n = +z;
  if (!isFinite(n) || n <= 0) return 1;
  return Math.min(ZOOM_MAX, Math.max(ZOOM_MIN, n));
}

// Al agrandar, la letra crece poco (35% de lo que se arrastra) y lo demás
// del tamaño se va en altura: casillas y botón más altos, sin que nada se salga.
// Al achicar se reduce todo parejo, como antes.
const TEXT_GROW = 0.35;

function applyZoom(z) {
  const v = clampZoom(z ?? 1);
  const text = v > 1 ? 1 + (v - 1) * TEXT_GROW : v;
  dock.style.setProperty('--dock-zoom', text.toFixed(3));
  dock.style.setProperty('--dock-grow', Math.max(0, v - 1).toFixed(3));
  dock.querySelector('.dock-grip')?.setAttribute('aria-valuenow', String(Math.round(v * 100)));
  return v;
}

function saveZoom(v) {
  state.settings.dockZoom = Math.round(v * 100) / 100;
  saveLocalSettings();
  saveSettings();
}

function bindGrip() {
  const grip = dock.querySelector('.dock-grip');
  let drag = null;

  grip.addEventListener('pointerdown', (e) => {
    const main = dock.querySelector('.dock-main');
    const h = main ? main.getBoundingClientRect().height : 0;
    drag = { y: e.clientY, zoom: clampZoom(state.settings.dockZoom ?? 1), h: Math.max(h, 1), moved: false, cur: null };
    grip.setPointerCapture?.(e.pointerId);
    dock.classList.add('resizing');
    e.preventDefault();
  });
  grip.addEventListener('pointermove', (e) => {
    if (!drag) return;
    const dy = e.clientY - drag.y;           // hacia arriba es negativo: crece
    if (Math.abs(dy) > 6) drag.moved = true;
    if (!drag.moved || minimized) return;
    drag.cur = applyZoom(drag.zoom * (drag.h - dy) / drag.h);
  });
  const end = () => {
    if (!drag) return;
    const d = drag; drag = null;
    dock.classList.remove('resizing');
    if (!d.moved) { minimized = !minimized; queueRefresh(); return; }
    if (d.cur != null) saveZoom(d.cur);
  };
  grip.addEventListener('pointerup', end);
  grip.addEventListener('pointercancel', end);

  // Teclado: flechas para cambiar el tamaño, Enter para minimizar.
  grip.addEventListener('keydown', (e) => {
    const cur = clampZoom(state.settings.dockZoom ?? 1);
    if (e.key === 'ArrowUp' || e.key === 'ArrowDown') {
      saveZoom(applyZoom(cur + (e.key === 'ArrowUp' ? 0.05 : -0.05)));
      e.preventDefault();
    } else if (e.key === 'Enter' || e.key === ' ') {
      minimized = !minimized; queueRefresh(); e.preventDefault();
    }
  });
}

function lastCard() {
  const cards = $$('#exerciseLog .exercise-card');
  return cards[cards.length - 1] || null;
}

function targetRow() {
  if (currentRow && currentRow.isConnected && !currentRow.classList.contains('done')) return currentRow;
  currentRow = $('#exerciseLog .set-row:not(.done)');
  return currentRow;
}

// ---------------------------------------------------------
// Campos según el tipo de ejercicio
// ---------------------------------------------------------
function fieldsFor(type) {
  const unit = unitLabel();
  const wStep = unit === 'lb' ? 5 : 2.5;
  if (type === 'cardio') return [
    { cls: 'duration-min', label: 'min', step: 1, dec: false, prevKey: 'durMin' },
    { cls: 'distance', label: 'km', step: 0.1, dec: true, prevKey: 'distance_km' }
  ];
  if (type === 'time') return [
    { cls: 'duration', label: 'segundos', step: 5, dec: false, prevKey: 'duration_sec' }
  ];
  return [
    { cls: 'weight', label: type === 'reps' ? `lastre (${unit})` : unit, step: wStep, dec: true, prevKey: 'w' },
    { cls: 'reps', label: 'reps', step: 1, dec: false, prevKey: 'reps' }
  ];
}

function prevOf(row) {
  try { return row.dataset.prev ? JSON.parse(row.dataset.prev) : null; } catch { return null; }
}

// Lo que toca en esta serie según el plan por ciclos de la rutina (si tiene).
function targetOf(row) {
  try { return row.dataset.target ? JSON.parse(row.dataset.target) : null; } catch { return null; }
}

function targetText(t) {
  if (!t) return '';
  const w = t.w ? `${String(kgToDisplay(t.w)).replace('.', ',')} ${unitLabel()}` : '';
  const r = t.reps ? `${t.reps} reps` : '';
  return [w, r].filter(Boolean).join(' × ');
}

// Valor de partida de un campo: lo que toca, o lo de la vez anterior.
function baseValue(row, key) {
  const t = targetOf(row);
  if (t) {
    if (key === 'w' && t.w) return kgToDisplay(t.w);
    if (key === 'reps' && t.reps) return t.reps;
  }
  return prevValue(prevOf(row), key);
}

function prevValue(prev, key) {
  if (!prev) return null;
  if (key === 'w') return prev.w ? kgToDisplay(prev.w) : null;
  if (key === 'durMin') return prev.duration_sec ? Math.round(prev.duration_sec / 60) : null;
  return prev[key] || null;
}

function prevText(prev, type) {
  if (!prev) return '';
  if (type === 'cardio') {
    const m = prev.duration_sec ? Math.round(prev.duration_sec / 60) : 0;
    return `${m} min${prev.distance_km ? ` · ${prev.distance_km} km` : ''}`;
  }
  if (type === 'time') return `${prev.duration_sec || 0} s`;
  const w = prev.w ? `${kgToDisplay(prev.w)} ${unitLabel()} × ` : '';
  return `${w}${prev.reps || 0}`;
}

function fmtNum(n, dec) {
  if (n == null || isNaN(n)) return '';
  return dec ? String(Math.round(n * 100) / 100) : String(Math.round(n));
}

function setRowValue(row, cls, val) {
  const inp = row.querySelector('.' + cls);
  if (!inp) return;
  inp.value = val;
  inp.dispatchEvent(new Event('input', { bubbles: true }));
}

// ---------------------------------------------------------
// Render
// ---------------------------------------------------------
function refresh() {
  const onLog = $('#workout').classList.contains('active') && !$('#workoutLog').classList.contains('hidden');
  const cards = $$('#exerciseLog .exercise-card');
  const showMain = onLog && cards.length > 0;
  const showRest = !!rest;

  dock.classList.toggle('hidden', !showMain && !showRest);
  dock.classList.toggle('rest-only', !showMain);
  dock.classList.toggle('minimized', minimized);
  document.body.classList.toggle('has-dock', showMain || showRest);
  document.body.classList.toggle('dock-full', showMain);
  syncWakeLock();

  if (!showMain) { markCurrent(null); setFocus(false); return; }

  if (!getStartedAt()) startSession();

  const row = targetRow();
  markCurrent(row);

  dock.querySelector('.dock-more').classList.toggle('on', !!state.settings.keepAwake);
  dock.querySelector('.dock-toggle').textContent = minimized ? '▴' : '▾';
  dock.classList.toggle('paused', isPaused());
  dock.querySelector('.dock-resume').classList.toggle('hidden', !isPaused());

  const body = dock.querySelector('.dock-body');
  const empty = dock.querySelector('.dock-empty');
  const title = dock.querySelector('.dock-title b');
  const sub = dock.querySelector('.dock-sub');
  const tgEl = dock.querySelector('.dock-target');
  const prevEl = dock.querySelector('.dock-prev');
  const thumb = dock.querySelector('.dock-thumb');

  setFocus(!!row && !minimized);

  if (!row) {
    body.classList.add('hidden');
    empty.classList.toggle('hidden', minimized);
    title.textContent = 'Entreno completo';
    sub.textContent = `${$$('#exerciseLog .set-row.done').length} series hechas`;
    tgEl.classList.add('hidden');
    prevEl.classList.add('hidden');
    thumb.innerHTML = '✓';
    return;
  }

  empty.classList.add('hidden');
  body.classList.toggle('hidden', minimized);

  const card = row.closest('.exercise-card');
  lastTouchedCard = card;
  const ex = findExerciseByName(card.dataset.exercise);
  const type = card.dataset.type || 'weight';
  const rows = [...card.querySelectorAll('.set-row')];
  const idx = rows.indexOf(row);
  const prev = prevOf(row);

  title.textContent = ex ? displayName(ex) : card.dataset.exercise;
  const kind = kindInfo(row.dataset.kind);
  sub.textContent = `Serie ${idx + 1} de ${rows.length}` + (kind.id !== 'normal' ? ` · ${kind.label}` : '');
  const kindBtn = dock.querySelector('.dock-kind');
  kindBtn.className = 'dock-kind kind-' + kind.id;
  kindBtn.querySelector('b').textContent = kind.short || '#';
  kindBtn.querySelector('small').textContent = kind.id === 'normal' ? 'Tipo' : ({ warmup: 'Calent.', drop: 'Drop', failure: 'Fallo' })[kind.id];
  kindBtn.setAttribute('aria-label', 'Tipo de serie: ' + kind.label);
  const tg = targetOf(row);
  tgEl.textContent = tg ? 'Toca: ' + targetText(tg) : '';
  tgEl.classList.toggle('hidden', !tg);
  prevEl.textContent = prev ? 'Anterior: ' + prevText(prev, type) : '';
  prevEl.classList.toggle('hidden', !prev);
  const g = guideFor(ex);
  thumb.innerHTML = g && g.img ? guideThumbHtml(g, 'sm') : '?';

  // Campos
  const fields = fieldsFor(type);
  const wrap = dock.querySelector('.dock-fields');
  const sig = type + '|' + unitLabel();
  if (wrap.dataset.sig !== sig) {
    wrap.dataset.sig = sig;
    wrap.innerHTML = fields.map(f => `
      <div class="dock-field" data-cls="${f.cls}">
        <button type="button" class="dock-step" data-dir="-1" aria-label="Menos ${esc(f.label)}">−</button>
        <label class="dock-val">
          <input type="text" inputmode="${f.dec ? 'decimal' : 'numeric'}" data-numeric="${f.dec ? 'decimal' : 'integer'}" autocomplete="off">
          <small>${esc(f.label)}</small>
        </label>
        <button type="button" class="dock-step" data-dir="1" aria-label="Más ${esc(f.label)}">+</button>
      </div>`).join('');
    fields.forEach(f => {
      const el = wrap.querySelector(`[data-cls="${f.cls}"]`);
      const inp = el.querySelector('input');
      inp.addEventListener('input', () => {
        const r = targetRow(); if (!r) return;
        setRowValue(r, f.cls, inp.value);
      });
      el.querySelectorAll('.dock-step').forEach(b => {
        b.onclick = () => {
          const r = targetRow(); if (!r) return;
          const rowInp = r.querySelector('.' + f.cls);
          const current = parseNum(rowInp?.value) ?? baseValue(r, f.prevKey) ?? 0;
          const next = Math.max(0, current + (+b.dataset.dir) * f.step);
          setRowValue(r, f.cls, fmtNum(next, f.dec));
          if (navigator.vibrate) navigator.vibrate(8);
        };
      });
    });
  }
  fields.forEach(f => {
    const inp = wrap.querySelector(`[data-cls="${f.cls}"] input`);
    const rowInp = row.querySelector('.' + f.cls);
    const pv = baseValue(row, f.prevKey);
    inp.placeholder = pv != null ? String(pv) : '0';
    if (document.activeElement !== inp) inp.value = rowInp ? rowInp.value : '';
  });

  const checkBtn = row.querySelector('.check-btn');
  dock.querySelector('.dock-done').disabled = !!checkBtn?.disabled;
}

function markCurrent(row) {
  $$('#exerciseLog .set-row.is-current').forEach(r => { if (r !== row) r.classList.remove('is-current'); });
  if (row && !row.classList.contains('is-current')) row.classList.add('is-current');
  const card = row ? row.closest('.exercise-card') : null;
  $$('#exerciseLog .exercise-card.is-current-card').forEach(c => { if (c !== card) c.classList.remove('is-current-card'); });
  if (card && !card.classList.contains('is-current-card')) card.classList.add('is-current-card');
}

// Atenúa la lista de arriba para que el panel y la serie actual resalten.
function setFocus(on) {
  document.body.classList.toggle('dock-focus', on);
}

// Menú "⋯" del panel: calculadora, coach y pantalla encendida.
function openDockMenu() {
  const awake = !!state.settings.keepAwake;
  const lockAlarm = lockAlarmEnabled();
  const paused = isPaused();
  modal('Opciones', `
    <div class="dock-menu">
      <button type="button" class="secondary dock-menu-item ${paused ? 'on' : ''}" data-act="pause" aria-pressed="${paused}">
        <span class="dock-menu-ico" aria-hidden="true">${paused ? '▶' : '⏸'}</span>
        <span>${paused ? 'Reanudar entreno' : 'Pausar entreno'}<small class="dock-menu-sub">${paused ? 'El reloj sigue desde donde quedó' : 'Detiene el reloj y el descanso'}</small></span>
      </button>
      <button type="button" class="secondary dock-menu-item dock-menu-danger" data-act="discard">
        <span class="dock-menu-ico" aria-hidden="true">✕</span>
        <span>Descartar entreno<small class="dock-menu-sub">Borra lo de hoy sin guardarlo</small></span>
      </button>
      <div class="dock-menu-sep" role="separator"></div>
      <button type="button" class="secondary dock-menu-item" data-act="calc">
        <span class="dock-menu-ico" aria-hidden="true">▦</span><span>Calculadora</span>
      </button>
      <button type="button" class="secondary dock-menu-item" data-act="coach">
        <span class="dock-menu-ico" aria-hidden="true">☆</span><span>Coach IA</span>
      </button>
      <button type="button" class="secondary dock-menu-item ${awake ? 'on' : ''}" data-act="awake" aria-pressed="${awake}">
        <span class="dock-menu-ico" aria-hidden="true">☀</span>
        <span>Mantener pantalla encendida</span>
        <span class="dock-menu-state">${awake ? 'Sí' : 'No'}</span>
      </button>
      <button type="button" class="secondary dock-menu-item ${lockAlarm ? 'on' : ''}" data-act="lockAlarm" aria-pressed="${lockAlarm}">
        <span class="dock-menu-ico" aria-hidden="true">🔔</span>
        <span>Avisar con pantalla bloqueada<small class="dock-menu-sub">Pausa la música de otras apps durante el descanso</small></span>
        <span class="dock-menu-state">${lockAlarm ? 'Sí' : 'No'}</span>
      </button>
    </div>`, () => {
    $$('#modalBody .dock-menu-item').forEach(b => {
      b.onclick = () => {
        const act = b.dataset.act;
        if (act === 'pause') {
          closeModal();
          if (isPaused()) resumeWorkout(); else pauseWorkout();
          return;
        }
        if (act === 'discard') {
          closeModal();
          discardWorkout();
          return;
        }
        if (act === 'lockAlarm') {
          state.settings.lockAlarm = !lockAlarmEnabled();
          saveLocalSettings(); saveSettings();
          if (state.settings.lockAlarm) {
            askNotificationsOnce(true);
            if (rest && rest.endAt > Date.now()) startRestAlarm(rest);
          } else stopRestAlarm();
          closeModal();
          return;
        }
        if (act === 'awake') {
          state.settings.keepAwake = !state.settings.keepAwake;
          saveLocalSettings(); saveSettings();
          syncWakeLock(); queueRefresh();
          closeModal();
          return;
        }
        closeModal();
        if (act === 'calc') $('#calcFab')?.click();
        if (act === 'coach') $('#coachFab')?.click();
      };
    });
  });
}

// ---------------------------------------------------------
// Pausar / descartar el entreno completo
// ---------------------------------------------------------
function pauseWorkout() {
  if (!getStartedAt()) startSession();
  pauseSession();
  if (rest && rest.pausedLeft == null) {
    const left = rest.endAt - Date.now();
    if (left > 0) {
      rest.pausedLeft = left;       // el descanso queda congelado
      stopRestAlarm();
      persistRest();
    } else {
      stopRest();
    }
  }
  saveDraft();
  if (navigator.vibrate) navigator.vibrate(15);
  tick();
  queueRefresh();
}

function resumeWorkout() {
  resumeSession();
  if (rest && rest.pausedLeft != null) {
    rest.endAt = Date.now() + rest.pausedLeft;
    delete rest.pausedLeft;
    rest.notified = false;
    persistRest();
    startRestAlarm(rest);
  }
  saveDraft();
  tick();
  queueRefresh();
}

// Usa el mismo "Descartar" de abajo (con su confirmación).
function discardWorkout() {
  const btn = $('#discardWorkout');
  if (!btn) return;
  btn.click();
  // Si se confirmó, ya no quedan ejercicios: cortar también el descanso.
  if (!$$('#exerciseLog .exercise-card').length) {
    if (rest) stopRest();
    minimized = false;
    queueRefresh();
  }
}

function completeCurrent() {
  const row = targetRow();
  if (!row) return;
  const btn = row.querySelector('.check-btn');
  if (!btn || btn.disabled) return;
  const card = row.closest('.exercise-card');
  btn.click();                         // misma lógica que el ✓ de la tabla
  if (!row.classList.contains('done')) return;
  if (navigator.vibrate) navigator.vibrate(20);
  currentRow = null;
  const next = targetRow();
  // Si la siguiente serie es de otro ejercicio, mostrarlo en pantalla.
  if (next && next.closest('.exercise-card') !== card) {
    next.closest('.exercise-card').scrollIntoView({ behavior: 'smooth', block: 'start' });
  }
  queueRefresh();
}

// ---------------------------------------------------------
// Descanso
// ---------------------------------------------------------
function restSecondsFor(exId) {
  const map = state.settings.restByExercise || {};
  return (exId != null && map[exId]) || state.settings.restDefault || 90;
}

function startRest(card) {
  if (isPaused()) resumeWorkout();
  const ex = card ? findExerciseByName(card.dataset.exercise) : null;
  const total = restSecondsFor(ex?.id);
  rest = { endAt: Date.now() + total * 1000, total, exId: ex?.id ?? null, label: ex ? displayName(ex) : '' };
  persistRest();
  dock.classList.remove('rest-done');
  startRestAlarm(rest);     // suena aunque se bloquee la pantalla
  tick();
}

function adjustRest(delta) {
  if (!rest) return;
  if (rest.pausedLeft != null) {
    rest.pausedLeft = Math.max(0, rest.pausedLeft + delta * 1000);
    rest.total = Math.max(5, rest.total + delta);
    persistRest();
    tick();
    return;
  }
  rest.endAt = Math.max(Date.now(), rest.endAt + delta * 1000);
  rest.total = Math.max(5, rest.total + delta);
  rest.notified = false;
  persistRest();
  startRestAlarm(rest);
  tick();
}

function stopRest() {
  stopRestAlarm();
  rest = null;
  localStorage.removeItem(REST_KEY);
  dock.classList.remove('rest-done');
  tick();
  queueRefresh();
}

function persistRest() {
  if (rest) localStorage.setItem(REST_KEY, JSON.stringify(rest));
  else localStorage.removeItem(REST_KEY);
  queueRefresh();
}

function tick() {
  const box = dock.querySelector('.dock-rest');
  const clock = dock.querySelector('.dock-clock');

  const started = getStartedAt();
  const onLog = !dock.classList.contains('rest-only');
  const paused = isPaused();
  clock.textContent = started && onLog
    ? (paused ? '⏸ ' : '⏱ ') + fmtClock(getElapsedMs() / 1000) + (paused ? ' · En pausa' : '')
    : '';

  if (!rest) { box.classList.add('hidden'); return; }
  box.classList.remove('hidden');

  const left = Math.ceil((rest.endAt - Date.now()) / 1000);
  const timeEl = box.querySelector('.dock-rest-time b');
  const lbl = box.querySelector('.dock-rest-time small');
  const bar = box.querySelector('.dock-rest-bar i');

  if (rest.pausedLeft != null) {
    timeEl.textContent = fmtClock(Math.ceil(rest.pausedLeft / 1000));
    lbl.textContent = 'En pausa';
    bar.style.width = Math.max(0, Math.min(100, (rest.pausedLeft / 1000 / rest.total) * 100)) + '%';
    dock.classList.remove('rest-soon');
    return;
  }

  if (left > 0) {
    timeEl.textContent = fmtClock(left);
    lbl.textContent = 'Descanso';
    bar.style.width = Math.max(0, Math.min(100, (left / rest.total) * 100)) + '%';
    dock.classList.toggle('rest-soon', left <= 5);
    return;
  }

  // Terminó
  if (!rest.notified) {
    rest.notified = true;
    persistRest();
    const late = Date.now() - rest.endAt > 3000;   // p. ej. al desbloquear mucho después
    if (document.hidden) notifyRestDone(rest.label);
    else if (!late) alertDone(alarmCoversEnd(rest.endAt));
  }
  dock.classList.remove('rest-soon');
  dock.classList.add('rest-done');
  timeEl.textContent = '¡Vamos!';
  lbl.textContent = 'Siguiente serie';
  bar.style.width = '0%';
  // Ocultar el aviso unos segundos después de terminar.
  if (Date.now() - rest.endAt > 6000) stopRest();
}

function fmtClock(sec) {
  sec = Math.max(0, Math.floor(sec));
  const h = Math.floor(sec / 3600);
  const m = Math.floor((sec % 3600) / 60);
  const s = String(sec % 60).padStart(2, '0');
  return h ? `${h}:${String(m).padStart(2, '0')}:${s}` : `${m}:${s}`;
}

function openRestPicker() {
  if (!rest) return;
  const current = rest.total;
  const label = rest.label || 'este ejercicio';
  modal('Tiempo de descanso', `
    <div class="form">
      <div class="rest-presets">
        ${REST_PRESETS.map(s => `<button type="button" class="secondary rest-preset ${s === current ? 'active' : ''}" data-s="${s}">${fmtClock(s)}</button>`).join('')}
      </div>
      <label class="muted"><input type="checkbox" id="restRemember" checked> Usar siempre para ${esc(label)}</label>
      <label class="muted"><input type="checkbox" id="restDefault"> Usar como descanso por defecto (${fmtClock(state.settings.restDefault || 90)} ahora)</label>
    </div>`, () => {
    $$('#modalBody .rest-preset').forEach(b => {
      b.onclick = () => {
        const secs = +b.dataset.s;
        const elapsed = rest ? rest.total - Math.max(0, (rest.endAt - Date.now()) / 1000) : 0;
        if (rest && rest.pausedLeft != null) {
          const done = rest.total * 1000 - rest.pausedLeft;
          rest.total = secs;
          rest.pausedLeft = Math.max(0, secs * 1000 - done);
          persistRest();
        } else if (rest) {
          rest.total = secs;
          rest.endAt = Date.now() + Math.max(0, secs - elapsed) * 1000;
          rest.notified = false;
          persistRest();
          startRestAlarm(rest);
        }
        if ($('#restRemember').checked && rest?.exId != null) {
          state.settings.restByExercise = { ...(state.settings.restByExercise || {}), [rest.exId]: secs };
        }
        if ($('#restDefault').checked) state.settings.restDefault = secs;
        saveLocalSettings(); saveSettings();
        closeModal();
        tick();
      };
    });
  });
}

// Sonido + vibración al terminar el descanso.
function unlockAudio() {
  try {
    if (!audioCtx) audioCtx = new (window.AudioContext || window.webkitAudioContext)();
    if (audioCtx.state === 'suspended') audioCtx.resume();
  } catch {}
}

// soundCovered: la pista del aviso ya está pitando; solo vibrar.
function alertDone(soundCovered = false) {
  if (navigator.vibrate) navigator.vibrate([250, 120, 250, 120, 450]);
  if (soundCovered || !audioCtx) return;
  try {
    const t0 = audioCtx.currentTime;
    [0, 0.25, 0.5].forEach((d, i) => {
      const o = audioCtx.createOscillator();
      const g = audioCtx.createGain();
      o.type = 'sine';
      o.frequency.value = i === 2 ? 1320 : 880;
      g.gain.setValueAtTime(0.0001, t0 + d);
      g.gain.exponentialRampToValueAtTime(0.35, t0 + d + 0.02);
      g.gain.exponentialRampToValueAtTime(0.0001, t0 + d + 0.18);
      o.connect(g).connect(audioCtx.destination);
      o.start(t0 + d);
      o.stop(t0 + d + 0.2);
    });
  } catch {}
}

// ---------------------------------------------------------
// Pantalla encendida durante el entreno
// ---------------------------------------------------------
let wakePending = false;
async function syncWakeLock() {
  const want = !!state.settings.keepAwake && !dock.classList.contains('hidden') && !document.hidden;
  if (!('wakeLock' in navigator) || wakePending) return;
  wakePending = true;
  try {
    if (want && !wakeLock) {
      wakeLock = await navigator.wakeLock.request('screen');
      wakeLock.addEventListener('release', () => { wakeLock = null; });
    } else if (!want && wakeLock) {
      await wakeLock.release();
      wakeLock = null;
    }
  } catch { wakeLock = null; }
  finally { wakePending = false; }
}
