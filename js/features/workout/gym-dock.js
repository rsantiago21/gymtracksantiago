// =========================================================
// js/features/workout/gym-dock.js
// Panel inferior para entrenar con una mano:
//  - "Serie actual": nombre sencillo, serie N de M, lo de la vez anterior,
//    botones grandes − / + para peso y reps, y "✓ Serie hecha".
//  - Temporizador de descanso que arranca solo al marcar una serie.
//    Usa la hora de fin (no un contador), así sigue bien aunque bloquees
//    la pantalla o cambies de app. Al terminar vibra, destella y da un
//    pitido corto que se mezcla con la música (no la pausa ni corta
//    llamadas). Sonar con la pantalla bloqueada es opcional (rest-alarm.js).
//  - Series por tiempo: ▶ en la fila cuenta 3, 2, 1, corre los segundos y al
//    llegar a cero marca la serie y arranca el descanso (core/hold.js).
//  - Reloj del entreno y opción de mantener la pantalla encendida.
//  - Fuera de Entrenar (Inicio, Progreso…), con un entreno abierto, el panel
//    queda como una barrita "Entreno en curso" que al tocarla vuelve.
//  - Fuera de la app, active-notice.js deja una notificación del entreno.
// La tabla de series sigue siendo la fuente de verdad: el panel solo
// escribe en sus campos, así el borrador y el resumen siguen funcionando.
// =========================================================
import { state } from '../../core/state.js';
import { icon } from '../../core/icons.js';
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
import { unlockCues, playTones, speak } from '../../core/cue-audio.js';
import { schedulePush, cancelPush } from '../../core/push.js';
import { startHold, holdAt, heldSeconds, holdTones, DEFAULT_SECONDS } from '../../core/hold.js';
import { IS_NATIVE, nativeFire } from '../../core/native.js';
import {
  initActiveNotice, activeNoticeEnabled, setWorkoutBadge, clearActiveNotice
} from './active-notice.js';
import { kindInfo } from '../../core/set-kind.js';
import { openSetKindMenu } from './set-kind-menu.js';
import { dockBumpText, applyBump } from './history-hints.js';
import { goalText } from '../routine-sets.js';
import { warmupOffer, addWarmup } from './warmup-card.js';

const REST_KEY = 'gymtrack_rest_v1';
const REST_PRESETS = [30, 45, 60, 90, 120, 150, 180, 240];

let _finalize = null;
let _openGuide = null;
let dock = null;
let currentRow = null;
let minimized = false;
let rest = null;          // { endAt, total, exId, label, pausedLeft? }
let hold = null;          // { row, seconds, startAt, endAt, tones, plan } serie por tiempo corriendo
let tickTimer = null;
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
    clearActiveNotice();
    cancelHold();
    if (rest) stopRest();
    minimized = false;
    queueRefresh();
  });
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) {
      if (hold) { pushHold(); return; }
      // Pantalla bloqueada: el aviso de fin de descanso llega como
      // notificación (no pausa la música). Si la pista opcional ya va a
      // pitar, no hace falta.
      if (rest && rest.pausedLeft == null && rest.endAt > Date.now() + 1500 && !alarmCoversEnd(rest.endAt)) {
        schedulePush('rest', [{
          at: rest.endAt, tag: 'gymtrack-rest', title: 'Descanso terminado',
          body: rest.label ? `Siguiente serie: ${rest.label}` : 'Siguiente serie'
        }]);
      }
      return;
    }
    cancelPush('rest');
    if (hold) armHoldTones();
    // Si no hay un descanso corriendo, que no quede ningún audio armado.
    else if (!rest || rest.pausedLeft != null || rest.endAt <= Date.now()) stopRestAlarm();
    tick(); syncWakeLock();
  });

  // El ajuste viejo venía encendido por defecto; se borra (ahora es lockAlarmOn).
  if (state.settings && 'lockAlarm' in state.settings) {
    delete state.settings.lockAlarm;
    saveLocalSettings();
  }

  new ResizeObserver(() => {
    document.documentElement.style.setProperty('--dock-h', dock.offsetHeight + 'px');
  }).observe(dock);

  // El panel ya no cambia de tamaño: se borra el tamaño que se hubiera guardado.
  if (state.settings && 'dockZoom' in state.settings) {
    delete state.settings.dockZoom;
    saveLocalSettings();
  }

  initActiveNotice({ info: activeNoticeInfo });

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
    <div class="dock-rest hidden" role="timer" aria-live="polite">
      <div class="dock-rest-bar"><i></i></div>
      <div class="dock-rest-row">
        <button type="button" class="dock-chip dock-restonly" data-rest="-15" aria-label="Quitar 15 segundos">−15</button>
        <button type="button" class="dock-rest-time" aria-label="Cambiar tiempo de descanso">
          <small>Descanso</small><b>0:00</b>
        </button>
        <button type="button" class="dock-chip dock-restonly" data-rest="15" aria-label="Sumar 15 segundos">+15</button>
        <button type="button" class="dock-chip dock-skip dock-restonly" data-rest="skip">Saltar</button>
        <button type="button" class="dock-chip dock-hold-stop">Parar</button>
      </div>
    </div>

    <button type="button" class="dock-away hidden" aria-label="Entreno en curso: volver a Entrenar">
      <span class="dock-away-dot" aria-hidden="true"></span>
      <span class="dock-away-text"><b>Entreno en curso</b><small class="dock-away-sub"></small></span>
      <span class="dock-away-clock"></span>
      <span class="dock-away-go" aria-hidden="true">›</span>
    </button>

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
          <button type="button" class="dock-icon dock-pause" aria-label="Pausar entreno" title="Pausar entreno">${icon('pause', 18)}</button>
          <button type="button" class="dock-icon dock-discard" aria-label="Descartar entreno" title="Descartar entreno">${icon('close', 18)}</button>
          <button type="button" class="dock-icon dock-toggle" aria-label="Minimizar">${icon('down', 20)}</button>
        </div>
      </div>

      <button type="button" class="dock-warm hidden"></button>
      <ol class="dock-sets" aria-label="Series del ejercicio"></ol>

      <button type="button" class="dock-resume hidden">${icon('play', 18)} Reanudar entreno</button>

      <div class="dock-body">
        <div class="dock-fields"></div>
        <div class="dock-actions">
          <button type="button" class="dock-kind" aria-label="Tipo de serie" title="Tipo de serie: normal, calentamiento, drop set o al fallo">
            <b></b><small></small>
          </button>
          <button type="button" class="dock-done">${icon('check', 20)} Serie hecha</button>
        </div>
      </div>

      <div class="dock-empty hidden">
        <span>Todas las series están marcadas.</span>
        <div class="dock-empty-actions">
          <button type="button" class="secondary dock-addset">+ Serie</button>
          <button type="button" class="primary dock-finish">Finalizar</button>
        </div>
      </div>

      <button type="button" class="dock-routine" aria-label="Ver u ocultar la rutina completa">
        <span class="dock-routine-show">${icon('list', 18)} Ver rutina</span><span class="dock-routine-hide">${icon('down', 18)} Ocultar rutina</span>
      </button>
    </div>`;
  document.body.appendChild(dock);

  dock.querySelector('[data-rest="-15"]').onclick = () => adjustRest(-15);
  dock.querySelector('[data-rest="15"]').onclick = () => adjustRest(15);
  dock.querySelector('[data-rest="skip"]').onclick = () => stopRest();
  dock.querySelector('.dock-rest-time').onclick = () => { if (!hold) openRestPicker(); };
  dock.querySelector('.dock-hold-stop').onclick = () => stopHold();
  dock.querySelector('.dock-warm').onclick = () => {
    const card = targetRow()?.closest('.exercise-card');
    if (!card) return;
    addWarmup(card);
    currentRow = card.querySelector('.set-row:not(.done)');
    queueRefresh();
  };

  dock.querySelector('.dock-title').onclick = (e) => {
    // La sugerencia de subir peso se acepta tocándola (no minimiza).
    if (e.target.closest('.dock-target.is-bump')) {
      const card = targetRow()?.closest('.exercise-card');
      if (card) applyBump(card, true);
      queueRefresh();
      return;
    }
    if (document.body.classList.contains('stage-on')) return;
    minimized = !minimized; queueRefresh();
  };
  dock.querySelector('.dock-toggle').onclick = () => { minimized = !minimized; queueRefresh(); };
  dock.querySelector('.dock-thumb').onclick = () => {
    const card = targetRow()?.closest('.exercise-card') || lastCard();
    const ex = card ? findExerciseByName(card.dataset.exercise) : null;
    if (ex && _openGuide) _openGuide(ex);
  };
  // Solo dos acciones en el cuadro: pausar/reanudar y descartar (el resto está en Ajustes)
  dock.querySelector('.dock-pause').onclick = () => { if (isPaused()) resumeWorkout(); else pauseWorkout(); queueRefresh(); };
  dock.querySelector('.dock-discard').onclick = () => discardWorkout();
  dock.querySelector('.dock-away').onclick = goToWorkout;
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
  // Teléfono: abre o cierra el panel con todos los ejercicios y series
  dock.querySelector('.dock-routine').onclick = () => {
    document.dispatchEvent(new CustomEvent('gymtrack:sheet', { detail: { toggle: true } }));
  };
}

// Series del ejercicio actual, siempre a la vista en el cuadro.
// Santiago (30 dic): sin la fila aparte de − peso + / − reps + ni el botón
// grande "Serie hecha". El peso y las reps se cambian en la fila de cada
// serie (tocar el número abre − valor + debajo de esa serie), el ✓ de cada
// fila marca la serie (guarda, arranca el descanso y pasa a la siguiente) y
// tocar el número de la serie abre el tipo (normal, calentamiento, drop, fallo).
let editRow = null;      // serie con el editor abierto
let editField = null;    // campo enfocado al abrirlo
function renderDockSets(card, row) {
  const list = dock.querySelector('.dock-sets');
  if (!list) return;
  dock.classList.toggle('has-sets', !!card);
  if (!card) { list.innerHTML = ''; list.classList.add('hidden'); editRow = null; return; }
  // Mientras se escribe en el editor no se redibuja (si no, se pierde el foco).
  const ae = document.activeElement;
  if (ae && ae.tagName === 'INPUT' && list.contains(ae)) return;
  const type = card.dataset.type || 'weight';
  const fields = fieldsFor(type);
  const val = (r, sel) => {
    const inp = r.querySelector(sel);
    if (!inp) return { v: '', plan: false };
    if (inp.value) return { v: inp.value, plan: false };
    const ph = inp.getAttribute('placeholder') || '';
    return /\d/.test(ph) ? { v: ph, plan: true } : { v: '', plan: false };
  };
  const suffix = f => f.cls === 'weight' ? ' ' + unitLabel() : f.cls === 'reps' ? '' : f.cls === 'duration' ? ' seg' : ' ' + f.label;
  const rows = [...card.querySelectorAll('.set-row')];
  if (editRow && (!editRow.isConnected || !rows.includes(editRow))) editRow = null;
  list.innerHTML = rows.map((r, i) => {
    const num = (r.querySelector('.set-num')?.textContent || '').trim() || String(i + 1);
    let plan = false;
    const parts = fields.map(f => {
      const v = val(r, '.' + f.cls);
      plan = plan || v.plan;
      return `<button type="button" class="dock-set-f${editRow === r && editField === f.cls ? ' is-edit' : ''}" data-i="${i}" data-f="${f.cls}" aria-label="Cambiar ${esc(f.label)} de la serie ${esc(num)}">${esc(v.v ? v.v + suffix(f) : '—')}</button>`;
    });
    const main = parts.join(type === 'weight' || type === 'reps' ? '<span class="dock-set-x">×</span>' : '<span class="dock-set-x">·</span>');
    const done = r.classList.contains('done');
    const kind = r.dataset.kind && r.dataset.kind !== 'normal' ? ` kind-${esc(r.dataset.kind)}` : '';
    const editor = editRow === r ? `<li class="dock-set-edit" data-i="${i}">${fields.map(f => `
        <div class="dock-edit-f" data-f="${f.cls}">
          <button type="button" class="dock-edit-step" data-dir="-1" aria-label="Menos ${esc(f.label)}">−</button>
          <label class="dock-edit-val"><input type="text" inputmode="${f.dec ? 'decimal' : 'numeric'}" data-numeric="${f.dec ? 'decimal' : 'integer'}" autocomplete="off"><small>${esc(f.label)}</small></label>
          <button type="button" class="dock-edit-step" data-dir="1" aria-label="Más ${esc(f.label)}">+</button>
        </div>`).join('')}
      </li>` : '';
    return `<li class="dock-set${done ? ' is-done' : ''}${r === row ? ' is-now' : ''}${hold?.row === r ? ' is-holding' : ''}${plan && !done ? ' is-plan' : ''}${editRow === r ? ' is-editing' : ''}${kind}" data-i="${i}">
      <button type="button" class="dock-set-n" data-i="${i}" aria-label="Tipo de la serie ${esc(num)}">${esc(num)}</button>
      <span class="dock-set-v">${main}</span>
      ${type === 'time' && !done && r === row && hold?.row !== r ? `<button type="button" class="dock-set-go" data-i="${i}" aria-label="Contar los segundos de la serie ${esc(num)}">${icon('play', 18)}</button>` : ''}
      <button type="button" class="dock-set-ok" data-i="${i}" aria-label="${done ? 'Desmarcar' : 'Marcar'} serie ${esc(num)}">${icon('check', 18)}</button>
    </li>${editor}`;
  }).join('');
  list.classList.remove('hidden');
  // La serie actual (o la que se edita) siempre a la vista dentro de la lista
  const now = list.querySelector('.dock-set.is-editing') || list.querySelector('.dock-set.is-now');
  if (now && list.scrollHeight > list.clientHeight) {
    const edit = list.querySelector('.dock-set-edit');
    const h = now.offsetHeight + (edit ? edit.offsetHeight : 0);
    list.scrollTop = Math.max(0, now.offsetTop - list.offsetTop - list.clientHeight / 2 + h / 2);
  }
  const fade = () => list.classList.toggle('has-more', list.scrollHeight - list.scrollTop - list.clientHeight > 4);
  list.onscroll = fade;
  requestAnimationFrame(fade);
  // Tocar el peso o las reps: abre (o cierra) el editor de esa serie
  list.querySelectorAll('.dock-set-f').forEach(b => {
    b.onclick = () => {
      const r = rows[+b.dataset.i]; if (!r) return;
      if (editRow === r && editField === b.dataset.f) { editRow = null; editField = null; }
      else { editRow = r; editField = b.dataset.f; if (!r.classList.contains('done')) currentRow = r; }
      renderDockSets(card, targetRow());
      const inp = list.querySelector(`.dock-edit-f[data-f="${editField}"] input`);
      if (inp && !matchMedia('(pointer: coarse)').matches) inp.focus();
    };
  });
  // Número de la serie: tipo de serie
  list.querySelectorAll('.dock-set-n').forEach(b => {
    b.onclick = (e) => {
      const r = rows[+b.dataset.i]; if (!r) return;
      openSetKindMenu(r, e.currentTarget, { onPick: queueRefresh });
    };
  });
  list.querySelectorAll('.dock-set-ok').forEach(b => {
    b.onclick = () => completeRow(rows[+b.dataset.i]);
  });
  list.querySelectorAll('.dock-set-go').forEach(b => {
    b.onclick = () => beginHold(rows[+b.dataset.i]);
  });
  // Editor de la serie abierta
  const ed = list.querySelector('.dock-set-edit');
  if (ed && editRow) {
    const r = editRow;
    fields.forEach(f => {
      const box = ed.querySelector(`.dock-edit-f[data-f="${f.cls}"]`);
      const inp = box.querySelector('input');
      const rowInp = r.querySelector('.' + f.cls);
      const pv = baseValue(r, f.prevKey);
      inp.placeholder = rowInp?.getAttribute('placeholder') || (pv != null ? String(pv) : '0');
      inp.value = rowInp ? rowInp.value : '';
      inp.addEventListener('focus', () => { try { inp.select(); } catch {} });
      inp.addEventListener('input', () => setRowValue(r, f.cls, inp.value));
      inp.addEventListener('blur', () => setTimeout(queueRefresh, 0));
      box.querySelectorAll('.dock-edit-step').forEach(btn => {
        btn.onclick = () => {
          const cur = parseNum(rowInp?.value) ?? parseNum(rowInp?.getAttribute('placeholder')) ?? baseValue(r, f.prevKey) ?? 0;
          const next = Math.max(0, cur + (+btn.dataset.dir) * f.step);
          setRowValue(r, f.cls, fmtNum(next, f.dec));
          inp.value = rowInp ? rowInp.value : '';
          if (navigator.vibrate) navigator.vibrate(8);
        };
      });
    });
  }
}

// ✓ de una fila: lo mismo que hacía "Serie hecha" para esa serie
function completeRow(row) {
  if (!row) return;
  if (hold) { if (hold.row === row) { stopHold(); return; } cancelHold(); }
  const btn = row.querySelector('.check-btn');
  if (!btn || btn.disabled) return;
  const wasDone = row.classList.contains('done');
  const card = row.closest('.exercise-card');
  btn.click();                         // misma lógica que el ✓ de la tabla (guarda y arranca el descanso)
  if (editRow === row) { editRow = null; editField = null; }
  if (!wasDone && row.classList.contains('done')) {
    if (navigator.vibrate) navigator.vibrate(20);
    if (currentRow === row) currentRow = null;
    const next = targetRow();
    if (next && next.closest('.exercise-card') !== card) {
      next.closest('.exercise-card').scrollIntoView({ behavior: 'smooth', block: 'start' });
    }
  }
  queueRefresh();
}

let lastTouchedCard = null;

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
  const r = goalText(t);
  return [w, r].filter(Boolean).join(' × ');
}

// Valor de partida de un campo: lo que toca, o lo de la vez anterior.
function baseValue(row, key) {
  const t = targetOf(row);
  if (t) {
    if (key === 'w' && t.w) return kgToDisplay(t.w);
    if (key === 'reps' && t.reps) return t.reps;
    if (key === 'duration_sec' && t.sec) return t.sec;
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
  // Teléfono con la silueta fija: durante el entreno la silueta queda chica
  // arriba y el cuadro usa el resto de la pantalla, así que no se minimiza.
  if (document.body.classList.contains('stage-on')) minimized = false;
  const onLog = $('#workout').classList.contains('active') && !$('#workoutLog').classList.contains('hidden');
  const cards = $$('#exerciseLog .exercise-card');
  const showMain = onLog && cards.length > 0;
  const showRest = !!rest || !!hold;
  // Entreno abierto pero estás en otra sección: barrita para volver.
  const showAway = cards.length > 0 && !$('#workout').classList.contains('active');

  // Al empezar a entrenar, la lista de ejercicios queda guardada (se abre con "Ver rutina")
  if (showMain && !document.body.classList.contains('dock-full')) {
    document.dispatchEvent(new CustomEvent('gymtrack:sheet', { detail: { up: false } }));
  }
  dock.classList.toggle('hidden', !showMain && !showRest && !showAway);
  dock.classList.toggle('rest-only', !showMain);
  dock.classList.toggle('away', showAway);
  dock.querySelector('.dock-away').classList.toggle('hidden', !showAway);
  dock.classList.toggle('minimized', minimized);
  document.body.classList.toggle('has-dock', showMain || showRest || showAway);
  document.body.classList.toggle('dock-full', showMain);
  document.body.classList.toggle('dock-away-on', showAway);
  setWorkoutBadge(cards.length > 0);
  syncWakeLock();
  if (showAway) updateAway();

  if (!showMain) { markCurrent(null); setFocus(false); return; }

  if (!getStartedAt()) startSession();

  const row = targetRow();
  markCurrent(row);
  { const card = row?.closest('.exercise-card'), w = card && !hold ? warmupOffer(card, { cold: true }) : null;
    const b = dock.querySelector('.dock-warm');
    b.classList.toggle('hidden', !w);
    if (w && b.dataset.text !== w.text) { b.dataset.text = w.text; b.innerHTML = `<span><b>Calentamiento</b> ${esc(w.text)}</span><i>Agregar</i>`; } }
  renderDockSets(row ? row.closest('.exercise-card') : null, row);

  { const pb = dock.querySelector('.dock-pause'); const pz = isPaused();
    pb.innerHTML = icon(pz ? 'play' : 'pause', 18);
    pb.setAttribute('aria-label', pz ? 'Reanudar entreno' : 'Pausar entreno');
    pb.title = pb.getAttribute('aria-label'); pb.classList.toggle('on', pz); }
  dock.querySelector('.dock-toggle').innerHTML = icon(minimized ? 'up' : 'down', 20);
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
    thumb.innerHTML = icon('check', 26);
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
  const bump = tg ? '' : dockBumpText(card, row);
  tgEl.textContent = tg ? 'Toca: ' + targetText(tg) : bump;
  tgEl.classList.toggle('hidden', !tg && !bump);
  tgEl.classList.toggle('is-bump', !tg && !!bump);
  const ago = card.dataset.prevAgo ? ' · ' + card.dataset.prevAgo : '';
  prevEl.textContent = prev ? 'Anterior: ' + prevText(prev, type) + ago : '';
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
      inp.addEventListener('focus', () => { try { inp.select(); } catch {} });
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
  // Avisa cuando cambia el ejercicio actual (la silueta fija lo pinta)
  if (card !== markCurrent._card) {
    markCurrent._card = card;
    document.dispatchEvent(new CustomEvent('gymtrack:focus'));
  }
}

// Atenúa la lista de arriba para que el panel y la serie actual resalten.
function setFocus(on) {
  document.body.classList.toggle('dock-focus', on);
}

// Ajustes del entreno (antes en el menú ⋯ del cuadro; ahora en Más > Ajustes)
export function workoutPrefs() {
  return {
    awake: !!state.settings.keepAwake,
    voice: voiceEnabled(),
    lockAlarm: lockAlarmEnabled(),
    activeNotice: activeNoticeEnabled()
  };
}

export function setWorkoutPref(key, on) {
  if (key === 'lockAlarm') {
    state.settings.lockAlarmOn = !!on;
    saveLocalSettings(); saveSettings();
    if (on) {
      askNotificationsOnce(true);
      if (rest && rest.endAt > Date.now()) startRestAlarm(rest);
    } else stopRestAlarm();
  } else if (key === 'activeNotice') {
    state.settings.activeNotice = !!on;
    saveLocalSettings(); saveSettings();
    if (on) askNotificationsOnce(true);
    else clearActiveNotice();
    queueRefresh();
  } else if (key === 'voice') {
    state.settings.voiceCues = !!on;
    saveLocalSettings(); saveSettings();
    if (on) { unlockCues(); speak('Descanso terminado'); }
    else { unlockCues(); playTones(REST_TONES); }
  } else if (key === 'awake') {
    state.settings.keepAwake = !!on;
    saveLocalSettings(); saveSettings();
    syncWakeLock(); queueRefresh();
  }
}

// ---------------------------------------------------------
// Pausar / descartar el entreno completo
// ---------------------------------------------------------
function pauseWorkout() {
  if (!getStartedAt()) startSession();
  cancelHold();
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
// Entreno en curso fuera de Entrenar / fuera de la app
// ---------------------------------------------------------
// Ejercicio y serie que siguen, y cuántas series van.
function workoutSummary() {
  const cards = $$('#exerciseLog .exercise-card');
  if (!cards.length) return null;
  const all = $$('#exerciseLog .set-row');
  const done = $$('#exerciseLog .set-row.done').length;
  const row = targetRow();
  let name = '', sub = '';
  if (row) {
    const card = row.closest('.exercise-card');
    const ex = findExerciseByName(card.dataset.exercise);
    const rows = [...card.querySelectorAll('.set-row')];
    name = ex ? displayName(ex) : card.dataset.exercise;
    sub = `Serie ${rows.indexOf(row) + 1} de ${rows.length}`;
  }
  return { name, sub, done, total: all.length };
}

function restLeftMs() {
  if (!rest) return 0;
  if (rest.pausedLeft != null) return 0;
  return Math.max(0, rest.endAt - Date.now());
}

function updateAway() {
  const s = workoutSummary();
  const el = dock.querySelector('.dock-away-sub');
  let t = '';
  if (s) {
    t = s.name ? `${s.name} · ${s.sub}` : `${s.done} de ${s.total} series · listo para finalizar`;
    if (isPaused()) t = 'En pausa · ' + t;
  }
  if (el.textContent !== t) el.textContent = t;
}

function goToWorkout() {
  const btn = $('.bottom-nav button[data-page="workout"]') || $('.nav[data-page="workout"]');
  btn?.click();
  if (navigator.vibrate) navigator.vibrate(8);
}

// Texto de la notificación al salir de la app (la página queda congelada,
// así que se dice la hora de fin del descanso, no una cuenta regresiva).
function activeNoticeInfo() {
  const s = workoutSummary();
  if (!s) return null;
  const mins = Math.floor(getElapsedMs() / 60000);
  const title = isPaused() ? 'Entreno en pausa' : `Entreno en curso · ${mins} min`;
  const lines = [];
  const left = restLeftMs();
  if (left > 1000) {
    const end = new Date(Date.now() + left).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
    lines.push(`Descanso hasta las ${end}` + (rest.label ? ` · Luego: ${rest.label}` : ''));
  } else if (s.name) {
    lines.push(`Sigue: ${s.name} · ${s.sub}`);
  } else {
    lines.push('Todas las series hechas · falta finalizar');
  }
  lines.push(`${s.done} de ${s.total} series hechas`);
  return { title, body: lines.join('\n') };
}

// ---------------------------------------------------------
// Descanso
// ---------------------------------------------------------
function restSecondsFor(exId) {
  const map = state.settings.restByExercise || {};
  return (exId != null && map[exId]) || state.settings.restDefault || 90;
}

function startRest(card) {
  if (hold) cancelHold();
  if (isPaused()) resumeWorkout();
  const ex = card ? findExerciseByName(card.dataset.exercise) : null;
  const total = restSecondsFor(ex?.id);
  rest = { endAt: Date.now() + total * 1000, total, exId: ex?.id ?? null, label: ex ? displayName(ex) : '' };
  persistRest();
  dock.classList.remove('rest-done');
  startRestAlarm(rest);     // suena aunque se bloquee la pantalla
  if (activeNoticeEnabled()) askNotificationsOnce();   // en un toque, una vez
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

// ---------------------------------------------------------
// Serie por tiempo: 3, 2, 1, los segundos, y sola queda hecha
// ---------------------------------------------------------
function beginHold(row) {
  if (!row || row.classList.contains('done')) return;
  unlockAudio();
  if (isPaused()) resumeWorkout();
  if (rest) stopRest();
  const seconds = parseNum(row.querySelector('.duration')?.value) || baseValue(row, 'duration_sec') || DEFAULT_SECONDS;
  editRow = null; editField = null;
  hold = { row, ...startHold(seconds) };
  currentRow = row;
  dock.classList.add('holding');
  armHoldTones();
  startRestAlarm({ endAt: hold.endAt, label: '' });   // con "Sonido continuo" prendido, suena bloqueado
  if (navigator.vibrate) navigator.vibrate(15);
  tick(); syncWakeLock(); queueRefresh();
}

// Los pitidos van en dos tandas: los de empezar y los de terminar.
function armHoldTones() {
  clearTimeout(hold.tones);
  const now = Date.now(), all = holdTones(hold, now);
  if (!all.length) return;
  const lead = all.filter(t => t.at <= hold.startAt);
  const batch = lead.length ? lead : all, first = batch[0].at;
  hold.tones = setTimeout(() => {
    if (!hold) return;
    if (!document.hidden && Date.now() - first < 400) playTones(batch.map(t => ({ d: (t.at - first) / 1000, f: t.f, len: t.len })));
    if (batch === lead) hold.tones = setTimeout(() => hold && armHoldTones(), Math.max(0, hold.startAt - Date.now()) + 400);
  }, Math.max(0, first - now));
}

// Pantalla bloqueada a mitad de la serie: el aviso de que terminó y el del descanso.
function pushHold() {
  const ex = findExerciseByName(hold.row.closest('.exercise-card')?.dataset.exercise || '');
  if (alarmCoversEnd(hold.endAt)) return;
  schedulePush('rest', [
    { at: hold.endAt, tag: 'gymtrack-rest', title: 'Serie terminada', body: 'Quedó hecha. A descansar.' },
    { at: hold.endAt + restSecondsFor(ex?.id) * 1000, tag: 'gymtrack-rest', title: 'Descanso terminado', body: 'Siguiente serie' }
  ]);
}

function cancelHold() {
  if (!hold) return;
  clearTimeout(hold.tones);
  hold = null;
  dock.classList.remove('holding');
  stopRestAlarm();
  syncWakeLock(); tick(); queueRefresh();
}

// "Parar": anota lo que aguantaste. Antes de empezar (o casi) no anota nada.
function stopHold() {
  if (!hold) return;
  const secs = heldSeconds(hold);
  if (secs < 2) { cancelHold(); return; }
  finishHold(secs, Date.now());
}

function finishHold(seconds, at) {
  const { row } = hold;
  cancelHold();
  if (!row.isConnected) return;
  setRowValue(row, 'duration', String(seconds));
  completeRow(row);
  // Si terminó con la pantalla bloqueada, el descanso cuenta desde ahí.
  if (rest && Date.now() - at > 1000) {
    rest.endAt = at + rest.total * 1000;
    persistRest(); startRestAlarm(rest); tick();
  }
}

function tickHold(box) {
  const s = holdAt(hold);
  if (!hold.row.isConnected || hold.row.classList.contains('done')) { cancelHold(); return false; }
  if (s.phase === 'done') {
    const late = Date.now() - hold.endAt > 3000;
    const covered = alarmCoversEnd(hold.endAt);
    finishHold(hold.seconds, hold.endAt);
    if (!late && !document.hidden) {
      if (navigator.vibrate) navigator.vibrate([200, 100, 200]);
      if (!covered) { if (voiceEnabled()) speak('Serie terminada'); else playTones(REST_TONES); }
    }
    return false;
  }
  box.classList.remove('hidden');
  dock.classList.remove('rest-done');
  dock.classList.toggle('rest-soon', s.phase === 'lead' || s.left <= 3);
  box.querySelector('.dock-rest-time b').textContent = s.phase === 'lead' ? String(s.left) : fmtClock(s.left);
  box.querySelector('.dock-rest-time small').textContent = s.phase === 'lead' ? 'Preparate' : 'Dale';
  box.querySelector('.dock-rest-bar i').style.width = (s.part * 100).toFixed(1) + '%';
  return true;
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
    ? fmtClock(getElapsedMs() / 1000) + (paused ? ' · En pausa' : '')
    : '';
  // Reloj del entreno arriba a la derecha, a la altura del logo
  const st = document.getElementById('stageTimer');
  if (st) {
    const show = !!(started && document.body.classList.contains('dock-full'));
    st.textContent = show ? fmtClock(getElapsedMs() / 1000) : '';
    st.classList.toggle('is-paused', show && paused);
    st.hidden = !show;
  }
  if (dock.classList.contains('away')) {
    const ac = dock.querySelector('.dock-away-clock');
    const t = started ? (paused ? 'En pausa · ' : '') + fmtClock(getElapsedMs() / 1000) : '';
    if (ac.textContent !== t) ac.textContent = t;
  }

  if (hold && tickHold(box)) return;
  if (!rest) { box.classList.add('hidden'); dock.classList.remove('rest-soon'); return; }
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

// Sonido + vibración + destello al terminar el descanso (app abierta).
// Voz ("Descanso terminado") o tres pitidos, según Ajustes. Los dos bajan o
// se mezclan con la música en vez de pausarla (core/cue-audio.js). En un
// iPhone viejo sin esa opción no hay pitido (pausaría la música).
const REST_TONES = [{ d: 0, f: 880, len: 0.18 }, { d: 0.25, f: 880, len: 0.18 }, { d: 0.5, f: 1320, len: 0.18 }];

// Voz por defecto; se apaga en Más › Ajustes.
function voiceEnabled() { return state.settings.voiceCues !== false; }

function unlockAudio() { unlockCues(); }

// soundCovered: la pista del aviso ya está pitando; solo vibrar.
function alertDone(soundCovered = false) {
  if (navigator.vibrate) navigator.vibrate([250, 120, 250, 120, 450]);
  dock.classList.remove('rest-flash');
  void dock.offsetWidth;            // reiniciar la animación
  dock.classList.add('rest-flash');
  setTimeout(() => dock.classList.remove('rest-flash'), 1600);
  if (soundCovered) return;
  if (voiceEnabled()) speak(rest?.label ? `Descanso terminado. Siguiente serie: ${rest.label}` : 'Descanso terminado. Siguiente serie');
  else playTones(REST_TONES);
}

// ---------------------------------------------------------
// Pantalla encendida durante el entreno
// ---------------------------------------------------------
let wakePending = false;
async function syncWakeLock() {
  const want = (!!state.settings.keepAwake || !!hold) && !dock.classList.contains('hidden') && !document.hidden;
  if (IS_NATIVE) { nativeFire('keepAwake', { on: want }); return; }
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
