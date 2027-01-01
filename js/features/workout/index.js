// =========================================================
// js/features/workout/index.js
// Log de entrenamiento (estilo Hevy) + pantalla home de Entrenar.
// =========================================================
import { icon } from '../../core/icons.js';
import { $, $$, esc, fmtDate, kgToDisplay, displayToKg, unitLabel, parseNum, findExerciseByName, activeExercises } from '../../core/utils.js';
import { state, todayDayKey, DAY_LABELS } from '../../core/state.js';
import { modal, closeModal } from '../../core/ui.js';
import { saveLocal } from '../../core/persistence.js';
import { LEGACY_GROUP_TO_ZONE, LEGACY_GROUP_TO_ZONES } from '../body/muscle-map.js';
import { openMusclePicker, openZoneExercises } from '../body/muscle-sheet.js';
import { setPageLens } from '../body/hero.js';
import { showStageTip } from '../../core/body-stage.js';
import { refreshStageWidgets } from '../../core/stage-widgets.js';
import {
  saveDraft, clearDraft, getDraft, restoreDraft, initDraft, getStartedAt, getElapsedMs
} from './draft.js';
import { displayName, technicalName, searchText, guideFor, guideThumbHtml, openGuideSheet, norm } from './exercise-guide.js';
import { initGymDock } from './gym-dock.js';
import { setsByZone, setsByZoneForBlocks, normalizeHeat, heatSummaryHtml, zoneSetsText, exerciseShares, indexAnatomy } from '../body/heatmap.js';
import { zoneLabel } from '../body/muscle-map.js';
import { activePlan, targetsFor, minutesFor, planLabel, raiseHtml, bindRaise } from '../routine-plan.js';
import { goalFor, goalLabel, goalTargets, goalText, goalValue, plannedSets, repsGoal, routineNote, secGoal } from '../routine-sets.js';
import { USE_SUPABASE } from '../../../config.js';
import * as SB from '../../../supabase-client.js';
import { makeWorkoutEntry, submitWorkout } from '../../core/offline.js';
import { renderApneaHomeCard } from '../apnea/index.js';
import { normKind } from '../../core/set-kind.js';
import { openSetKindMenu, paintSetNumbers } from './set-kind-menu.js';
import { refreshHistoryHints, paintBump } from './history-hints.js';
import './pr-flash.js';
import { enableExerciseInfo } from './exercise-info.js';
import { openExercisePicker } from '../exercise-picker.js';
import { initWarmup, paintWarmup, sharesFor } from './warmup-card.js';
import { similarExercises } from '../../core/swap.js';

let _onSaved = null;
let _onRequestHistory = null;

function findExercise(name) {
  return findExerciseByName(name);
}

export { getDraft };

// Añade los ejercicios de una rutina al log. Si la rutina tiene plan por
// ciclos, cada serie lleva el peso y las reps que tocan hoy. Sin plan, se
// abren las series y la meta de reps que tenga puesto cada ejercicio.
export function addRoutineExercises(routine, { prefill = true } = {}) {
  const plan = activePlan(routine);
  let note = routineNote(routine);   // "AMRAP 12 min": arriba del primero
  (routine.ex || []).forEach(ex => {
    const name = typeof ex === 'string' ? ex : ex.name;
    const t = plan ? targetsFor(plan, name) : null;
    if (t && !t.targets.length) return;   // hoy no toca
    const min = plan && !t ? minutesFor(plan, name) : null;
    const goal = t || min ? null : goalFor(routine, name);
    const info = [note, goal?.tip].filter(Boolean).join(' · ');
    note = '';
    addExerciseRow(name, t
      ? { prefill: false, targets: t.targets, planInfo: t.info }
      : min ? { prefill: false, planInfo: `Hoy tocan ${min} min` }
      : { prefill, goal, ...(info ? { planInfo: info } : {}) });
  });
}

// =========================================================
// Modal reutilizable: elegir ejercicio
// =========================================================
function openExercisePickerModal({ onPick, title = 'Añadir ejercicio', similar = null }) {
  modal(
    title,
    `<div class="form">
       <div class="rt-add">
         <input id="exSearch" class="input" placeholder="Buscar ejercicio..." autocomplete="off">
         <div id="exResults" class="rt-results hidden"></div>
       </div>
       <p class="muted lp-hint">Mantené presionado un ejercicio para ver qué trabaja y cómo se hace.</p>
       ${similar ? '' : '<label class="muted"><input type="checkbox" id="prefillEx" checked> Usar la última sesión como base</label>'}
     </div>`,
    () => {
      const input = $('#exSearch');
      const results = $('#exResults');
      enableExerciseInfo(results, '.rt-result');

      const renderResults = (query) => {
        const q = norm(query).trim();
        if (!q && similar?.length) {
          paint(similar, 'Mismos músculos');
          return;
        }
        if (!q) {
          results.classList.add('hidden');
          results.innerHTML = '';
          return;
        }

        // Busca por el nombre del catálogo, el nombre corto y el de la guía,
        // sin importar tildes ni mayúsculas. Todas las palabras deben aparecer.
        const words = q.split(' ').filter(Boolean);
        const matches = activeExercises()
          .filter(e => { const t = searchText(e); return words.every(w => t.includes(w)); })
          .slice(0, 12);

        if (!matches.length) {
          results.innerHTML = '<div class="rt-noresults">Sin resultados</div>';
          results.classList.remove('hidden');
          return;
        }

        paint(matches);
      };
      const paint = (list, head = '') => {
        results.innerHTML = (head ? `<div class="rt-res-head">${esc(head)}</div>` : '') + list.map(e => `
          <button class="rt-result" data-name="${esc(e.name)}" type="button">
            ${guideThumbHtml(guideFor(e), 'sm')}
            <span class="rt-result-name">
              <span>${esc(displayName(e))}</span>
              ${technicalName(e) ? `<small class="muted">${esc(e.name)}</small>` : ''}
            </span>
            ${e.match ? `<span class="tag tag-match">${Math.round(e.match * 100)} %</span>`
              : e.muscle_group ? `<span class="tag">${esc(e.muscle_group)}</span>` : ''}
          </button>
        `).join('');
        results.classList.remove('hidden');

        results.querySelectorAll('.rt-result').forEach(btn => {
          btn.onclick = () => {
            onPick(btn.dataset.name, $('#prefillEx')?.checked ?? true);
            $('#modal').classList.add('hidden');
          };
        });
      };

      input.oninput = (e) => renderResults(e.target.value);
      input.onfocus = (e) => renderResults(e.target.value);
      // Con parecidos a la vista no se abre el teclado: taparía la lista.
      if (similar?.length) renderResults(''); else input.focus();
    }
  );
  $('#modal').classList.add('modal-top');
}

// Ejercicios con los mismos músculos que este (la máquina está ocupada).
function similarTo(name) {
  const ex = findExercise(name);
  if (!ex) return [];
  const inLog = $$('#exerciseLog .exercise-card').map(c => c.dataset.exerciseId);
  const uses = {};
  (state.db.workouts || []).forEach(w => (w.ex || []).forEach(b => { uses[b.exercise_id] = (uses[b.exercise_id] || 0) + 1; }));
  return similarExercises(
    { id: ex.id, type: ex.type, shares: sharesFor(ex) },
    activeExercises().map(e => ({ ...e, shares: sharesFor(e), uses: uses[e.id] || 0 })),
    { skip: inLog });
}

// =========================================================
// INIT
// =========================================================
export function initWorkout({ onSaved, onRequestHistory } = {}) {
  _onSaved = onSaved || null;
  _onRequestHistory = onRequestHistory || null;

  initDraft({
    addExerciseRow,
    setRowHtml,
    bindSetEvents,
    renumberSets,
    updateSummary: updateWorkoutSummary,
    lastSets: (name) => SB.lastPerformanceFor(name, state.db.workouts)
  });

  initWarmup({ rowHtml: setRowHtml, bind: bindSetEvents, renumber: renumberSets, changed: updateWorkoutSummary });

  // Home: 3 tarjetas
  $('#homeRegister').onclick = startBlankWorkout;
  $('#homeLoad').onclick = () => $('#loadRoutine').click();
  const rutasBtn = $('#homeRutas');
  if (rutasBtn) rutasBtn.onclick = () => import('../rutas/index.js').then(m => m.openRutas());
  $('#homeHistory').onclick = () => { if (_onRequestHistory) _onRequestHistory(); };

  // Cambiar el orden de los ejercicios del entreno
  $('#reorderExercises').onclick = openReorderModal;

  // Botón "Añadir ejercicio" del log
  $('#addExercise').onclick = () => {
    openExercisePickerModal({
      onPick: (name, prefill) => {
        addExerciseRow(name, { prefill });
      }
    });
  };

  // Botón "Por músculo"
  $('#toggleMusclePicker').onclick = () => {
    openMusclePicker({
      onPick: (name) => {
        addExerciseRow(name, { prefill: true });
      }
    });
  };

  // Cargar rutina: lista de rutinas para tocar (sin menú del sistema), interruptores y un botón
  $('#loadRoutine').onclick = () => {
    if (!state.db.routines.length) return alert('No tienes rutinas guardadas.');
    const today = todayDayKey();
    const todayIdx = state.db.routines.findIndex(r => r.scheduled_day === today);
    const order = state.db.routines.map((r, i) => i);
    if (todayIdx > 0) { order.splice(order.indexOf(todayIdx), 1); order.unshift(todayIdx); }
    modal(
      'Cargar rutina',
      `<div class="load-rt">
         <div class="load-rt-list" role="radiogroup" aria-label="Rutinas">
           ${order.map(i => {
             const r = state.db.routines[i];
             const n = r.ex.length;
             const sub = [r.scheduled_day ? DAY_LABELS[r.scheduled_day] : '', `${n} ${n === 1 ? 'ejercicio' : 'ejercicios'}`].filter(Boolean).join(' · ');
             return `<button type="button" class="load-rt-item${i === todayIdx ? ' is-on' : ''}" role="radio" aria-checked="${i === todayIdx}" data-idx="${i}">
               <span class="load-rt-text"><span class="load-rt-name">${esc(r.name)}</span><span class="load-rt-sub">${esc(sub)}${i === todayIdx ? ' <b>· Hoy</b>' : ''}</span></span>
               <span class="load-rt-check" aria-hidden="true">${icon('check', 16)}</span>
             </button>`;
           }).join('')}
         </div>
         <label class="load-rt-switch"><span>Usar la última sesión de cada ejercicio</span><input type="checkbox" role="switch" id="prefillRoutine" checked></label>
         <label class="load-rt-switch"><span>Reemplazar el entreno actual</span><input type="checkbox" role="switch" id="replaceLog" checked></label>
         <button class="primary load-rt-go" id="ok"${todayIdx < 0 ? ' disabled' : ''}>${todayIdx < 0 ? 'Elegí una rutina' : 'Cargar ' + esc(state.db.routines[todayIdx].name)}</button>
       </div>`,
      () => {
        let picked = todayIdx >= 0 ? todayIdx : null;
        const go = $('#ok');
        $$('#modalBody .load-rt-item').forEach(btn => {
          btn.onclick = () => {
            picked = +btn.dataset.idx;
            $$('#modalBody .load-rt-item').forEach(b => {
              const on = b === btn;
              b.classList.toggle('is-on', on);
              b.setAttribute('aria-checked', String(on));
            });
            go.disabled = false;
            go.textContent = 'Cargar ' + state.db.routines[picked].name;
          };
        });
        go.onclick = () => {
          if (picked === null) return;
          const routine = state.db.routines[picked];
          const prefill = $('#prefillRoutine').checked;
          showLog();
          if ($('#replaceLog').checked) {
            clearDraft();
            $('#exerciseLog').innerHTML = '';
            $('#workoutTitle').value = routine.name + ' — ' + fmtDate(new Date());
          }
          addRoutineExercises(routine, { prefill });
          $('#modal').classList.add('hidden');
        };
      }
    );
  };

  // Finalizar entrenamiento (con spinner)
  $('#finalizeWorkout').onclick = async () => {
  const finalizeBtn = $('#finalizeWorkout');
  if (finalizeBtn.disabled) return;   // evita guardar dos veces con doble toque
  const blocks = [];
  $$('#exerciseLog .exercise-card').forEach(c => {
    const name = c.dataset.exercise;
    if (!name) return;
    const exercise_id = c.dataset.exerciseId ? Number(c.dataset.exerciseId) : null;
    const type = c.dataset.type;
    const notes = c.querySelector('.exercise-notes')?.value.trim() || '';
    const sets = [];
    c.querySelectorAll('.set-row.done').forEach(r => {
      const kind = normKind(r.dataset.kind);
      const wRaw = parseNum(r.querySelector('.weight')?.value) || 0;
      const w = displayToKg(wRaw) || 0;
      const durSec = parseNum(r.querySelector('.duration')?.value) || 0;
      const durMin = parseNum(r.querySelector('.duration-min')?.value) || 0;
      const dist = parseNum(r.querySelector('.distance')?.value);
      const reps = parseNum(r.querySelector('.reps')?.value) || 0;

      if (type === 'cardio') {
        if (!durMin) return;
        sets.push({ w: 0, reps: 0, duration_sec: durMin * 60, distance_km: dist, note: '', kind });
      } else if (type === 'time' && durSec) {
        sets.push({ w: 0, reps: 0, duration_sec: durSec, distance_km: null, note: '', kind });
      } else if (type !== 'time' && (w || reps)) {
        sets.push({ w, reps, duration_sec: null, distance_km: null, note: '', kind });
      }
    });
    if (sets.length) blocks.push({ exercise_id, name, notes, sets });
  });
  if (!blocks.length) return alert('Marca al menos una serie como hecha antes de finalizar.');

  const name = $('#workoutTitle').value || 'Entrenamiento';
  const startedAt = getStartedAt();
  const durationMinutes = startedAt ? getElapsedMs() / 60000 : null;   // sin las pausas

  // Asegura que el borrador esté al día por si el guardado falla.
  saveDraft();

  const originalHTML = finalizeBtn.innerHTML;
  finalizeBtn.disabled = true;
  finalizeBtn.innerHTML = `<span class="spinner"></span>Guardando...`;

  const start = Date.now();

  let queued = false;
  try {
    if (USE_SUPABASE) {
      // Queda guardado en el teléfono antes de subirlo: sin señal no se pierde
      // y se sube solo al volver la conexión (sin duplicarse).
      const res = await submitWorkout(makeWorkoutEntry({ name, blocks, durationMinutes }));
      queued = !!res.queued;
    } else {
      state.db.workouts.unshift({
        id: Date.now(), name, date: new Date().toISOString(),
        type: 'strength', ex: blocks
      });
      saveLocal();
    }
    // Solo se borra el borrador cuando el entreno ya quedó guardado.
    // Antes se borraba primero y, si fallaba la conexión, se perdía todo.
    clearDraft();
    $('#exerciseLog').innerHTML = '';

    const elapsed = Date.now() - start;
    if (elapsed < 350) await new Promise(r => setTimeout(r, 350 - elapsed));

    // Restaurar el botón ANTES de hacer showHome
    finalizeBtn.disabled = false;
    finalizeBtn.innerHTML = originalHTML;

    if (_onSaved) { try { await _onSaved(); } catch (err) { console.warn(err); } }
    showHome();
    // La silueta con los músculos de este entreno encendiéndose
    import('../body/recap.js')
      .then(({ showWorkoutRecap }) => showWorkoutRecap({ name, blocks, durationMinutes }))
      .catch(err => console.warn(err));
    if (queued) {
      alert('Sin señal: tu entreno quedó guardado en el teléfono y se sube solo cuando vuelva la conexión.');
    }
  } catch (e) {
    const offline = !navigator.onLine || /fetch|network|Failed/i.test(e.message || '');
    alert(offline
      ? 'No hay conexión. Tu entreno sigue guardado en el teléfono; vuelve a tocar "Finalizar" cuando tengas señal.'
      : 'Error guardando: ' + e.message + '\n\nTu entreno sigue guardado en el teléfono.');
    console.error(e);
    finalizeBtn.disabled = false;
    finalizeBtn.innerHTML = originalHTML;
  }
};

  // Descartar entrenamiento
  const discardBtn = $('#discardWorkout');
  if (discardBtn) {
    discardBtn.onclick = () => {
      const hasContent = $$('#exerciseLog .exercise-card').length > 0;
      if (!hasContent && !getDraft()) {
        clearDraft();   // corta también un descanso que haya quedado
        showHome();
        return;
      }
      if (!confirm('¿Descartar entrenamiento? Se perderán los datos sin guardar.')) return;
      clearDraft();
      $('#exerciseLog').innerHTML = '';
      updateWorkoutSummary();
      showHome();
    };
  }

  // Auto-save draft
  document.addEventListener('input', e => {
    if (!e.target.closest('#exerciseLog')) return;
    updateWorkoutSummary();
    const card = e.target.closest('.exercise-card');
    if (!card) return;
    // Cambió el tipo de una serie: re-emparejar con la vez anterior.
    if (e.target.classList.contains('set-row')) refreshHistoryHints(card);
    else paintBump(card);
  });

  let draftTimer = null;
  document.addEventListener('input', e => {
    if (!e.target.closest('#exerciseLog')) return;
    clearTimeout(draftTimer);
    draftTimer = setTimeout(() => saveDraft(), 800);
  });

  const draftObserver = new MutationObserver((muts) => {
    // Ignorar cambios que solo marcan la serie actual (no cambian datos).
    const relevant = muts.some(m => m.type === 'childList' ||
      (m.attributeName === 'class' && (m.oldValue || '').includes('done') !== m.target.classList.contains('done')));
    if (!relevant) return;
    if ($$('#exerciseLog .exercise-card').length) {
      clearTimeout(draftTimer);
      draftTimer = setTimeout(() => saveDraft(), 400);
    }
  });
  const logEl = $('#exerciseLog');
  // También se observa la clase "done": marcar una serie con ✓ no dispara
  // ningún evento "input", así que antes no se guardaba en el borrador.
  if (logEl) draftObserver.observe(logEl, {
    childList: true, subtree: true,
    attributes: true, attributeFilter: ['class'], attributeOldValue: true
  });

  // Guardar al instante si la app se cierra o pasa a segundo plano.
  const flushDraft = () => {
    if ($$('#exerciseLog .exercise-card').length) { clearTimeout(draftTimer); saveDraft(); }
  };
  window.addEventListener('pagehide', flushDraft);
  document.addEventListener('visibilitychange', () => { if (document.hidden) flushDraft(); });

  initGymDock({
    finalize: () => $('#finalizeWorkout').click(),
    openGuide: (ex) => openGuideSheet(ex, { onChange: refreshExerciseNames })
  });
}

// =========================================================
// HOME / LOG — alternancia de vistas
// =========================================================
export function showHome() {
  $('#workoutHome').classList.remove('hidden');
  $('#workoutLog').classList.add('hidden');
  renderHome();
  refreshWorkoutLens();
}

export function showLog() {
  $('#workoutHome').classList.add('hidden');
  $('#workoutLog').classList.remove('hidden');
  refreshWorkoutLens();
}

// ---------------------------------------------------------
// Silueta fija (teléfono): qué pinta en Entrenar.
// - Sin entreno abierto: lo mismo que la silueta de esta pantalla.
// - Con entreno abierto: los músculos del ejercicio que estás haciendo.
//   Tocar un músculo abre sus ejercicios para agregar uno.
// ---------------------------------------------------------
let homeLens = null;

function currentCard() {
  return $('#exerciseLog .exercise-card.is-current-card')
    || $$('#exerciseLog .exercise-card').find(c => c.querySelector('.set-row:not(.done)'))
    || $('#exerciseLog .exercise-card');
}

function logLens() {
  const card = currentCard();
  const name = card?.dataset.exercise || '';
  const ex = name ? findExercise(name) : null;
  let heat = {};
  if (ex) {
    const shares = exerciseShares(ex.id, ex, indexAnatomy(state.db.exerciseAnatomy)) || {};
    heat = normalizeHeat(shares);
  }
  const pickZone = (zone, label, sub) => {
    openZoneExercises(sub || zone, label || zoneLabel(sub || zone), n => addExerciseRow(n, { prefill: true }));
  };
  return {
    key: `log|${name}|${Object.keys(heat).length}`,
    autoFace: true,
    label: ex ? `Ahora: ${displayName(ex)}` : 'Tocá un músculo para agregar un ejercicio',
    opts: { mode: 'heat', heat, onZoneTap: pickZone }
  };
}

export function refreshWorkoutLens() {
  const inLog = !$('#workoutLog')?.classList.contains('hidden');
  setPageLens('workout', inLog ? logLens() : homeLens);
  refreshStageWidgets('workout');
}

document.addEventListener('gymtrack:focus', () => refreshWorkoutLens());

let homeSilhouetteView = 'front';

// Vista previa antes de empezar: rutina y ejercicios, botón grande Empezar.
// No guarda nada ni muestra la barra del entreno hasta que se toca Empezar.
function openStartPreview(routines) {
  const items = routines.flatMap(r => (r.ex || []).map(e => ({ r, e }))).map(({ r, e }, i) => {
    const name = typeof e === 'string' ? e : e.name;
    const ex = findExerciseByName(name);
    const goal = goalLabel(r, name);
    return `<li><span class="sp-n">${i + 1}</span><span class="sp-name">${esc(ex ? displayName(ex) : name)}</span>${goal ? `<small class="sp-goal">${esc(goal)}</small>` : ''}</li>`;
  }).join('');
  // En qué semana va, una vez por texto (las rutinas del mismo plan van juntas)
  const plans = routines.map(r => activePlan(r)).filter(Boolean), withLift = plans.filter(p => !p.only || p.only.length);
  const weeks = [...new Set((withLift.length ? withLift : plans).map(p => planLabel(p)))];
  modal(routines.map(r => r.name).join(' + '), `
    <div class="start-preview">
      <p class="muted">${routines.reduce((a, r) => a + (r.ex || []).length, 0)} ejercicios${routines.map(routineNote).filter(Boolean).map(n => `<br>${esc(n)}`).join('')}${weeks.length ? `<br>${weeks.map(esc).join('<br>')}` : ''}</p>
      ${routines.map(raiseHtml).join('')}
      <ul class="start-preview-list">${items}</ul>
      <button type="button" class="primary start-preview-go" id="startPreviewGo">${icon('play', 22)} Empezar</button>
      <button type="button" class="secondary start-preview-back" id="startPreviewBack">Volver</button>
    </div>`, () => {
    // Sin la X de arriba: Volver ya cierra (Santiago, 30 dic)
    $('#modal').classList.add('modal-no-x');
    bindRaise($('#modalBody'), () => openStartPreview(routines));
    $('#startPreviewGo').onclick = () => { closeModal(); $('#todayStart')?.click(); };
    $('#startPreviewBack').onclick = closeModal;
  });
}

function renderHome() {
  const todayKey = todayDayKey();
  const todayRoutines = state.db.routines.filter(r => {
    if (!r.scheduled_day) return false;
    const days = String(r.scheduled_day).split(',').map(s => s.trim());
    return days.includes(todayKey);
  });

  const focus = $('#homeFocus');

  const today = new Date();
  today.setHours(0,0,0,0);
  const todayWorkouts = state.db.workouts.filter(w => {
    const d = new Date(w.date);
    d.setHours(0,0,0,0);
    return d.getTime() === today.getTime();
  });

  if (todayWorkouts.length) {
    focus.innerHTML = `
      <div class="today-card rest-card">
        <div class="today-eyebrow">HOY</div>
        <div class="today-name">Ya entrenaste hoy</div>
        <div class="today-ex muted">Puedes ver el historial o descansar. Mañana toca de nuevo.</div>
      </div>`;
  } else if (todayRoutines.length) {
    focus.innerHTML = `
      <div class="today-card">
        <div class="today-eyebrow">HOY TOCA</div>
        <div class="today-name">${esc(todayRoutines.map(r => r.name).join(' + '))}</div>
        <div class="today-ex muted">${todayRoutines.flatMap(r => r.ex).map(e => esc(typeof e === 'string' ? e : displayName(e))).join(' · ')}</div>
        <div class="today-actions">
          <button class="primary" id="todayStart">Empezar entrenamiento</button>
          <button class="secondary" id="todayBlank" type="button">Empezar en blanco</button>
        </div>
      </div>`;
    $('#todayStart').onclick = () => {
      clearDraft();
      showLog();
      $('#exerciseLog').innerHTML = '';
      $('#workoutTitle').value = todayRoutines.map(r => r.name).join(' + ') + ' — ' + fmtDate(new Date());
      todayRoutines.forEach(r => addRoutineExercises(r, { prefill: true }));
    };
    $('#todayBlank').onclick = startBlankWorkout;
    // "Empezar rutina" (botón al lado de la silueta) primero muestra la rutina;
    // el entreno y su reloj empiezan solo con el botón grande Empezar
    // (Santiago, 30 dic: un toque sin querer lo arrancaba).
    let pv = $('#todayPreview');
    if (!pv) { pv = document.createElement('button'); pv.id = 'todayPreview'; pv.type = 'button'; pv.hidden = true; focus.after(pv); }
    pv.onclick = () => openStartPreview(todayRoutines);
  } else {
    focus.innerHTML = `
      <div class="today-card rest-card">
        <div class="today-eyebrow">HOY</div>
        <div class="today-name">Día de descanso</div>
        <div class="today-ex muted">No hay rutina programada para hoy. Podés empezar un entreno en blanco y agregar ejercicios sobre la marcha, o cargar una rutina.</div>
        <button class="primary" id="restBlank" type="button">Empezar en blanco</button>
      </div>`;
    $('#restBlank').onclick = startBlankWorkout;
  }

  renderHomeSilhouette(todayRoutines);
  renderApneaHomeCard($('#homeApnea'));
}

// Silueta de Entrenar: pinta los músculos que tocan.
// - Si ya entrenaste hoy: lo que hiciste hoy.
// - Si hay rutina para hoy: lo que va a trabajar (series que vas a hacer
//   × reparto de músculos de cada ejercicio).
// - Si no: lo trabajado en los últimos 7 días.
// Debajo va la lista de músculos y al tocar uno se ve cuántas series lleva.
function plannedBlocks(routines) {
  const blocks = [];
  routines.forEach(r => {
    (r.ex || []).forEach(ex => {
      const name = typeof ex === 'string' ? ex : ex.name;
      const exObj = findExercise(name);
      if (!exObj) return;
      const last = SB.lastPerformanceFor(exObj.name, state.db.workouts);
      const n = plannedSets(r, name) ?? (last?.length || 3);
      blocks.push({ exercise_id: exObj.id, name: exObj.name, muscle_group: exObj.muscle_group, sets: Array.from({ length: n }, () => ({})) });
    });
  });
  return blocks;
}

function renderHomeSilhouette(todayRoutines) {
  const container = document.getElementById('workoutHomeSilhouette');
  if (!container) return;

  const anatomy = state.db.exerciseAnatomy || [];
  const exercises = state.db.exercises || [];

  const today = new Date(); today.setHours(0, 0, 0, 0);
  const doneToday = state.db.workouts.filter(w => {
    const d = new Date(w.date); d.setHours(0, 0, 0, 0);
    return d.getTime() === today.getTime();
  });

  let title, subtitle, totals, unit = 'series', emptyText = '';
  if (doneToday.length) {
    title = 'Trabajado hoy';
    subtitle = 'Series de hoy repartidas por músculo';
    totals = setsByZoneForBlocks(doneToday.flatMap(w => w.ex || []), anatomy, exercises);
  } else if (todayRoutines.length) {
    title = 'Hoy trabajás';
    subtitle = 'Según las series de tu rutina de hoy';
    totals = setsByZoneForBlocks(plannedBlocks(todayRoutines), anatomy, exercises);
  } else {
    title = 'Últimos 7 días';
    subtitle = 'Lo que trabajaste esta semana';
    totals = setsByZone(state.db.workouts, anatomy, exercises, { days: 7 });
    emptyText = 'Todavía no hay series en los últimos 7 días.';
  }
  const heat = normalizeHeat(totals);

  homeLens = {
    key: `home|${title}|${Object.entries(totals).map(([z, v]) => z + ':' + (+v).toFixed(2)).join(',')}`,
    label: title,
    opts: {
      mode: 'heat',
      heat,
      onZoneTap: (zone, _label, sub) => showStageTip(zoneSetsText(totals, sub || zone, unit))
    }
  };

  const head = document.getElementById('workoutSilHead');
  if (head) head.innerHTML = `<h2>${title}</h2><p class="muted">${subtitle}</p>`;
  const list = document.getElementById('workoutSilMuscles');
  const note = document.getElementById('workoutSilNote');
  if (list) list.innerHTML = heatSummaryHtml(totals, { unit, emptyText });
  if (note) note.textContent = Object.keys(heat).length ? 'Tocá un músculo para ver sus series.' : '';

  import('../body/silhouette.js').then(({ renderSilhouette }) => {
    renderSilhouette(container, {
      view: homeSilhouetteView,
      mode: 'heat',
      heat,
      onZoneTap: (zone, _label, sub) => {
        if (note) note.textContent = zoneSetsText(totals, sub || zone, unit);
      },
      onViewChange: (v) => {
        homeSilhouetteView = v;
        renderHomeSilhouette(todayRoutines);
      }
    });
  });
}

export function renderWorkout() {
  const hasCards = $$('#exerciseLog .exercise-card').length > 0;
  if (!hasCards) {
    const draft = getDraft();
    if (draft && draft.blocks?.length) {
      showLog();
      restoreDraft(draft);
    } else {
      showHome();
    }
  }
  updateWorkoutSummary();
}

export function checkWorkoutDraft() {
  const hasCards = $$('#exerciseLog .exercise-card').length > 0;
  if (!hasCards) {
    const draft = getDraft();
    if (draft && draft.blocks?.length) {
      showLog();
      restoreDraft(draft);
    } else {
      showHome();
    }
  }
  refreshWorkoutLens();
}

// Silueta fija en Rutinas: lo que trabajan todas tus rutinas en una semana.
export function renderRoutinesLens() {
  const routines = state.db.routines || [];
  const totals = setsByZoneForBlocks(plannedBlocks(routines), state.db.exerciseAnatomy || [], state.db.exercises || []);
  const heat = normalizeHeat(totals);
  setPageLens('routines', {
    key: 'routines|' + Object.entries(totals).map(([z, v]) => z + ':' + (+v).toFixed(2)).join(','),
    label: routines.length ? 'Lo que trabajan tus rutinas' : 'Creá una rutina para ver qué trabaja',
    opts: {
      mode: 'heat',
      heat,
      onZoneTap: (zone, _l, sub) => showStageTip(zoneSetsText(totals, sub || zone, 'series'))
    }
  });
}

export function hideWorkoutDraft() {}

export function newWorkout() {
  $('#workoutTitle').value = 'Entrenamiento ' + fmtDate(new Date());
  $('#exerciseLog').innerHTML = '';
  updateWorkoutSummary();
  clearDraft();
}

// Entreno en blanco: sin rutina. Abre el entreno vacío y enseguida la lista
// para elegir ejercicios; después se agregan más con «Buscar ejercicio».
export function startBlankWorkout() {
  showLog();
  newWorkout();
  openExercisePicker({
    onDone: names => names.forEach(n => addExerciseRow(n, { prefill: true }))
  });
}

// =========================================================
// Añadir ejercicio al log
// =========================================================
export function addExerciseRow(name = '', opts = {}) {
  const exercise = findExercise(name);
  if (!exercise && name) return;

  const prefill = opts.prefill ?? true;
  const lastSets = exercise ? SB.lastPerformanceFor(exercise.name, state.db.workouts) : null;
  const usePrefill = prefill && lastSets;

  const box = document.createElement('div');
  box.className = 'exercise-card';
  box.dataset.exercise = exercise ? exercise.name : '';
  box.dataset.exerciseId = exercise ? exercise.id : '';
  box.dataset.type = exercise ? exercise.type : 'weight';

  let targets = Array.isArray(opts.targets) && opts.targets.length ? opts.targets : null;
  let baseSets = null;   // valores con los que abre cada serie
  let prevSets = lastSets;
  if (opts.goal && !targets) {
    const g = goalSets(opts.goal, usePrefill ? lastSets : null);
    targets = g.targets;
    baseSets = g.sets;
    prevSets = (lastSets || []).filter(s => normKind(s.kind) !== 'warmup');
  }
  if (targets) box.dataset.targets = JSON.stringify(targets);
  if (opts.planInfo) box.dataset.planInfo = opts.planInfo;

  const initialSets = baseSets || (targets ? targets.map(() => ({})) : (usePrefill ? lastSets : [{}]));
  const setsHtml = initialSets.map((s, i) => 
    setRowHtml(s, exercise?.type, prevSets ? prevSets[i] : null, targets ? targets[i] : null)
  ).join('');

  box.innerHTML = `
    <div class="exercise-head">
      <div class="exercise-head-top">
        <button class="exercise-title" type="button" aria-label="Cómo se hace">
          <span class="exercise-thumb">${guideThumbHtml(guideFor(exercise), 'sm')}</span>
          <span class="exercise-title-text">
            <span class="exercise-name">${esc(exercise ? displayName(exercise) : '')}</span>
            <small class="exercise-tech muted">${esc(exercise ? technicalName(exercise) : '')}</small>
          </span>
          <span class="exercise-info" aria-hidden="true">?</span>
        </button>
        <div class="exercise-actions">
          <button class="edit-exercise-btn" type="button" aria-label="Cambiar ejercicio">
            <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
              <path d="M12 20h9"/>
              <path d="M16.5 3.5a2.121 2.121 0 0 1 3 3L7 19l-4 1 1-4 12.5-12.5z"/>
            </svg>
          </button>
          <button class="remove-ex" type="button" aria-label="Eliminar ejercicio">×</button>
        </div>
      </div>
      <input class="input exercise-notes" type="text" placeholder="Notas" value="" maxlength="80">
      <div class="ex-meta">
        ${exercise?.muscle_group ? `<span class="tag">${esc(exercise.muscle_group)}</span>` : ''}
        ${exercise?.type ? `<span class="tag tag-alt">${typeLabel(exercise.type)}</span>` : ''}
      </div>
      ${opts.planInfo ? `<div class="ex-plan">${esc(opts.planInfo)}</div>` : ''}
      <div class="ex-bump hidden" aria-live="polite"></div>
      <div class="ex-bump ex-warm hidden"></div>
    </div>
    <div class="set-header">
      <span>SET</span>
      <span>${targets?.some(t => targetText(t, '')) ? 'TOCA' : 'ANTERIOR'}</span>
      <span class="unit-col">${unitLabel().toUpperCase()}</span>
      <span>REPS</span>
      <span></span>
    </div>
    <div class="sets">${setsHtml}</div>
    <button class="secondary add-set">+ Agregar serie</button>`;

  $('#exerciseLog').appendChild(box);

  box.querySelector('.add-set').onclick = () => {
    const ex = findExercise(box.dataset.exercise);
    const last = ex ? SB.lastPerformanceFor(ex.name, state.db.workouts) : null;
    const idx = box.querySelectorAll('.set-row').length;
    const lastSetForRow = last && last[idx] ? last[idx] : null;
    const tg = targetsOf(box);
    // Una serie extra en un plan repite lo que toca en la última serie.
    const tgRow = tg ? (tg[idx] || tg[tg.length - 1]) : null;
    box.querySelector('.sets').insertAdjacentHTML('beforeend', setRowHtml({}, ex?.type, lastSetForRow, tgRow));
    bindSetEvents(box);
    renumberSets(box);
    updateWorkoutSummary();
  };
  box.querySelector('.remove-ex').onclick = () => {
    // En el gym es fácil tocarlo sin querer: confirmar si ya hay series hechas.
    const done = box.querySelectorAll('.set-row.done').length;
    const label = box.querySelector('.exercise-name').textContent;
    if (done && !confirm(`¿Quitar "${label}"? Tiene ${done} serie${done > 1 ? 's' : ''} marcada${done > 1 ? 's' : ''}.`)) return;
    box.remove(); updateWorkoutSummary();
  };
  box.querySelector('.exercise-title').onclick = () => {
    const ex = findExercise(box.dataset.exercise);
    if (ex) openGuideSheet(ex, { onChange: refreshExerciseNames });
  };
  box.querySelector('.edit-exercise-btn').onclick = () => {
    openExercisePickerModal({
      title: 'Cambiar ejercicio',
      similar: similarTo(box.dataset.exercise),
      onPick: (newName) => {
        const newEx = findExercise(newName);
        if (!newEx || newEx.name === box.dataset.exercise) return;
        const oldType = box.dataset.type || 'weight';
        const newType = newEx.type || 'weight';
        const done = box.querySelectorAll('.set-row.done').length;
        const left = box.querySelectorAll('.set-row').length - done;
        if (!done && oldType !== newType && !confirm('Este ejercicio se registra de forma distinta. Las series se van a vaciar. ¿Continuar?')) return;
        if (!done) { swapExercise(box, newEx); return; }
        // Con series hechas: casi siempre se ocupó la máquina a la mitad. Lo hecho
        // se queda con su ejercicio; pasarlo todo es para cuando se eligió mal.
        const oldName = box.querySelector('.exercise-name').textContent, n = `${done} ${done === 1 ? 'serie hecha' : 'series hechas'}`;
        setTimeout(() => modal('Cambiar ejercicio', `
          <div class="form">
            <p>Ya tenés ${n} de <b>${esc(oldName)}</b>.</p>
            <button type="button" class="primary" id="swapRest">Dejarlas ahí y seguir con ${esc(displayName(newEx))}</button>
            ${oldType === newType ? `<button type="button" class="secondary" id="swapAll">Pasar todo a ${esc(displayName(newEx))}</button>` : ''}
          </div>`, () => {
          $('#swapRest').onclick = () => { closeModal(); splitExercise(box, newEx, Math.max(1, left)); };
          if ($('#swapAll')) $('#swapAll').onclick = () => { closeModal(); swapExercise(box, newEx); };
        }), 0);
      }
    });
  };

  bindSetEvents(box);
  renumberSets(box);
  updateWorkoutSummary();
}

// Lo que se conserva al cambiar de ejercicio: cuántas series y la meta de reps
// o segundos. El peso no: cada ejercicio usa el suyo de la vez anterior.
function keepGoals(targets) {
  const keep = (targets || []).map(t => {
    const { w, ...rest } = t || {};
    return rest;
  });
  return keep.some(t => t.reps || t.sec) ? keep : null;
}

// Peso con que se abre cada serie del ejercicio nuevo: el de su vez anterior.
function lastWeights(ex) {
  const work = (SB.lastPerformanceFor(ex.name, state.db.workouts) || []).filter(s => normKind(s.kind) !== 'warmup');
  return i => (work[i] || work[work.length - 1])?.w || 0;
}

function swapExercise(box, newEx) {
  const newType = newEx.type || 'weight', sameType = (box.dataset.type || 'weight') === newType;
  const targets = sameType ? keepGoals(targetsOf(box)) : null;
  const rows = [...box.querySelectorAll('.set-row')].map(r => ({
    done: r.classList.contains('done'), kind: r.dataset.kind,
    w: displayToKg(parseNum(r.querySelector('.weight')?.value)) || 0,
    reps: r.querySelector('.reps')?.value || r.querySelector('.reps')?.getAttribute('placeholder') || '',
    sec: r.querySelector('.duration')?.value || '',
    min: r.querySelector('.duration-min')?.value || '', km: r.querySelector('.distance')?.value || ''
  })).filter(r => sameType || !r.done);
  // El calentamiento era para el peso del otro: se vuelve a proponer con el nuevo.
  const kept = sameType ? rows.map((r, i) => ({ ...r, i })).filter(r => r.done || normKind(r.kind) !== 'warmup') : [];
  delete box.dataset.planInfo;
  delete box.dataset.warmed;
  box.querySelector('.ex-plan')?.remove();
  const goals = targets ? kept.map(r => targets[r.i] || targets[targets.length - 1]) : null;
  if (goals) box.dataset.targets = JSON.stringify(goals); else delete box.dataset.targets;
  box.querySelector('.set-header span:nth-child(2)').textContent = goals?.some(t => targetText(t, '')) ? 'TOCA' : 'ANTERIOR';

  box.dataset.exercise = newEx.name;
  box.dataset.exerciseId = newEx.id;
  box.dataset.type = newType;
  paintExerciseTitle(box, newEx);
  box.querySelector('.ex-meta').innerHTML = `
    ${newEx.muscle_group ? `<span class="tag">${esc(newEx.muscle_group)}</span>` : ''}
    <span class="tag tag-alt">${typeLabel(newType)}</span>`;

  const weight = lastWeights(newEx);
  const goalReps = r => goals && !r.done;       // la meta queda en gris
  box.querySelector('.sets').innerHTML = kept.map((r, i) => setRowHtml({
    w: r.done ? r.w : weight(i - kept.filter(k => k.done).length),
    reps: goalReps(r) ? '' : (/^\d+$/.test(r.reps) ? +r.reps : ''),
    duration_sec: newType === 'cardio' ? (r.min ? +r.min * 60 : null) : goalReps(r) ? '' : (r.sec || ''),
    distance_km: r.km ? parseNum(r.km) : null,
    kind: r.kind
  }, newType, null, goals ? goals[i] : null)).join('')
    || Array.from({ length: Math.max(1, rows.length) }, () => setRowHtml({}, newType)).join('');
  [...box.querySelectorAll('.set-row')].forEach((el, i) => { if (kept[i]?.done) el.classList.add('done'); });
  bindSetEvents(box);
  renumberSets(box);
  updateWorkoutSummary();
}

// Deja lo hecho en su ejercicio y sigue con el otro las series que faltaban.
function splitExercise(box, newEx, n) {
  const goals = keepGoals(targetsOf(box));
  const same = (box.dataset.type || 'weight') === (newEx.type || 'weight');
  const rows = [...box.querySelectorAll('.set-row')];
  const left = rows.map((r, i) => ({ r, i })).filter(x => !x.r.classList.contains('done') && normKind(x.r.dataset.kind) !== 'warmup');
  const tg = same && goals ? (left.length ? left.map(x => goals[x.i] || goals[goals.length - 1]) : [goals[goals.length - 1]]) : null;
  const reps = left.map(x => x.r.querySelector('.reps')?.value || '');
  rows.filter(r => !r.classList.contains('done')).forEach(r => r.remove());
  if (box.dataset.targets) {
    const all = targetsOf(box) || [];
    box.dataset.targets = JSON.stringify(rows.map((r, i) => r.classList.contains('done') ? all[i] || all[all.length - 1] : null).filter(Boolean));
  }
  addExerciseRow(newEx.name, { prefill: false, targets: tg });
  const card = [...$$('#exerciseLog .exercise-card')].pop();
  const weight = lastWeights(newEx);
  if (!tg) {
    const count = Math.max(1, left.length || n);
    card.querySelector('.sets').innerHTML = Array.from({ length: count }, (_, i) =>
      setRowHtml({ w: weight(i), reps: same && /^\d+$/.test(reps[i] || '') ? +reps[i] : '' }, newEx.type)).join('');
    bindSetEvents(card);
  } else card.querySelectorAll('.set-row .weight').forEach((inp, i) => { inp.value = weight(i) ? kgToDisplay(weight(i)) : ''; });
  box.after(card);
  renumberSets(box); renumberSets(card);
  updateWorkoutSummary();
}

export function loadWorkoutIntoLog(w) {
  showLog();
  newWorkout();
  $('#workoutTitle').value = w.name + ' — ' + fmtDate(new Date());
  (w.ex || []).forEach(block => {
    addExerciseRow(block.name, { prefill: false });
    const card = [...$$('#exerciseLog .exercise-card')].pop();
    const ex = findExercise(block.name);
    const setsContainer = card.querySelector('.sets');
    setsContainer.innerHTML = block.sets.map(s => setRowHtml(s, ex?.type, null)).join('');
    setsContainer.querySelectorAll('.set-row').forEach(r => r.classList.add('done'));
    bindSetEvents(card);
    renumberSets(card);
  });
  updateWorkoutSummary();
}

function typeLabel(t) {
  return {
    weight:'Peso × reps',
    reps:'Reps',
    time:'Tiempo',
    cardio:'Cardio'
  }[t] || t;
}

// =========================================================
// Fila de serie
// =========================================================
function targetsOf(box) {
  try { return box?.dataset.targets ? JSON.parse(box.dataset.targets) : null; } catch { return null; }
}

// Series que abre un ejercicio con series y reps puestas en la rutina. El peso
// sale de la vez anterior; las reps quedan vacías, con la meta en gris.
function goalSets(goal, last) {
  const { sets, target } = goal;
  const work = (last || []).filter(s => normKind(s.kind) !== 'warmup');
  const n = sets || work.length || 1;
  const targets = goalTargets({ ...goal, sets: n });
  const rows = Array.from({ length: n }, (_, i) => {
    const s = work[i] || work[work.length - 1];
    if (!s) return {};
    return {
      w: target.w ? '' : s.w,
      reps: target.reps ? '' : s.reps,
      duration_sec: target.sec ? '' : s.duration_sec,
      kind: work[i]?.kind
    };
  });
  return { sets: rows, targets };
}

function targetText(t, unit) {
  if (!t) return '';
  if (t.sec) return goalText(t);
  const w = t.w ? `${String(kgToDisplay(t.w)).replace('.', ',')} ${unit}` : '';
  const r = repsGoal(t);
  return w && r ? `${w} × ${r}` : (w || (r ? `${r} reps` : ''));
}

function setRowHtml(s = {}, exerciseType = 'weight', prevSet = null, target = null) {
  const isCardio = exerciseType === 'cardio';
  const isTime   = exerciseType === 'time';
  const unit = unitLabel();
  // Tipo de serie (calentamiento, drop, al fallo). Al copiar la última
  // sesión, los calentamientos siguen siendo calentamientos.
  const kind = normKind(s.kind);
  const kindAttr = kind !== 'normal' ? ` data-kind="${kind}"` : '';
  const kindCls = kind !== 'normal' ? ` kind-${kind}` : '';

  const reps = s.reps ?? '';
  const weight = s.w != null && s.w !== '' && s.w !== 0 ? kgToDisplay(s.w) : '';
  const durSec = isCardio && s.duration_sec ? Math.round(s.duration_sec / 60) : (s.duration_sec ?? '');
  const dist = s.distance_km ?? '';

  let prevText = '';
  if (prevSet) {
    if (isCardio) {
      const m = prevSet.duration_sec ? Math.round(prevSet.duration_sec / 60) : 0;
      prevText = `${m}min${prevSet.distance_km ? ` / ${prevSet.distance_km}km` : ''}`;
    } else if (isTime) {
      prevText = `${prevSet.duration_sec || 0}s`;
    } else {
      prevText = `${kgToDisplay(prevSet.w || 0)} ${unit} × ${prevSet.reps || 0}`;
    }
  }

  const phWeight = target?.w ? kgToDisplay(target.w)
    : (prevSet && !isCardio && !isTime && prevSet.w ? kgToDisplay(prevSet.w) : unit);
  const phReps = target?.reps ? repsGoal(target) : (prevSet && !isCardio ? (prevSet.reps || 'reps') : 'reps');
  const tgText = target && !isCardio && !!target.sec === isTime ? targetText(target, unit) : '';
  const tgAttr = tgText ? ` data-target="${esc(JSON.stringify(target))}"` : '';
  const prevCell = tgText
    ? `<span class="set-prev set-prev-plan"><b class="set-target">${esc(tgText)}</b>${prevText ? `<small>ant. ${esc(prevText)}</small>` : ''}</span>`
    : `<span class="set-prev">${prevText || '—'}</span>`;
  const phDur = target?.sec ? secGoal(target) : prevSet && isTime ? (prevSet.duration_sec || 'seg') : 'seg';
  const phMin = prevSet && isCardio ? (prevSet.duration_sec ? Math.round(prevSet.duration_sec/60) : 'min') : 'min';
  const phKm = prevSet && isCardio && prevSet.distance_km ? prevSet.distance_km : 'km';

  if (isCardio) {
    return `
      <div class="set-row cardio-row${kindCls}"${kindAttr} data-prev="${prevSet ? esc(JSON.stringify(prevSet)) : ''}">
        <span class="set-num" role="button" tabindex="0"></span>
        <span class="set-prev">${prevText || '—'}</span>
        <input class="input duration-min" type="text" inputmode="numeric" data-numeric="integer" placeholder="${phMin}" value="${durSec}">
        <input class="input distance" type="text" inputmode="decimal" data-numeric="decimal" placeholder="${phKm}" value="${dist}">
        <button class="check-btn" type="button" aria-label="Completar serie">${icon('check', 18)}</button>
      </div>`;
  }

  if (isTime) {
    return `
      <div class="set-row${kindCls}"${kindAttr} data-prev="${prevSet ? esc(JSON.stringify(prevSet)) : ''}"${tgAttr}>
        <span class="set-num" role="button" tabindex="0"></span>
        ${prevCell}
        <input class="input duration" type="text" inputmode="numeric" data-numeric="integer" placeholder="${phDur}" value="${durSec}">
        <input class="input reps-hidden" type="hidden">
        <button class="check-btn" type="button" aria-label="Completar serie">${icon('check', 18)}</button>
      </div>`;
  }

  return `
    <div class="set-row${kindCls}"${kindAttr} data-prev="${prevSet ? esc(JSON.stringify(prevSet)) : ''}"${tgAttr}>
      <span class="set-num" role="button" tabindex="0"></span>
      ${prevCell}
      <input class="input weight" type="text" inputmode="decimal" data-numeric="decimal" placeholder="${phWeight}" value="${weight}">
      <input class="input reps" type="text" inputmode="numeric" data-numeric="integer" placeholder="${phReps}" value="${reps}">
      <button class="check-btn" type="button" aria-label="Completar serie">${icon('check', 18)}</button>
    </div>`;
}

// =========================================================
// Eventos de fila
// =========================================================
function bindSetEvents(box) {
  // Tocar el número de la serie: elegir tipo (normal, calentamiento, drop, al fallo).
  box.querySelectorAll('.set-row .set-num').forEach(num => {
    if (num.dataset.bound) return;
    num.dataset.bound = '1';
    const open = () => openSetKindMenu(num.closest('.set-row'), num);
    num.addEventListener('click', open);
    num.addEventListener('keydown', e => {
      if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); open(); }
    });
  });

  box.querySelectorAll('.set-row').forEach(row => {
    const checkBtn = row.querySelector('.check-btn');
    if (checkBtn && !checkBtn.dataset.bound) {
      checkBtn.dataset.bound = '1';
      checkBtn.onclick = () => {
        if (row.classList.contains('done')) {
          row.classList.remove('done');
          checkBtn.innerHTML = icon('check', 18);
          updateWorkoutSummary();
          paintBump(box);
          return;
        }

        const type = box.dataset.type;
        const weightInput = row.querySelector('.weight');
        const repsInput = row.querySelector('.reps');
        const durInput = row.querySelector('.duration');
        const durMinInput = row.querySelector('.duration-min');
        const distInput = row.querySelector('.distance');

        const hasPrev = row.dataset.prev && row.dataset.prev !== '""' && row.dataset.prev !== '';
        let prevObj = null;
        try { prevObj = hasPrev ? JSON.parse(row.dataset.prev) : null; } catch {}
        let tg = null;   // lo que toca en esta serie
        try { tg = row.dataset.target ? JSON.parse(row.dataset.target) : null; } catch {}

        if (type === 'cardio') {
          if (!durMinInput.value && prevObj?.duration_sec) durMinInput.value = Math.round(prevObj.duration_sec / 60);
          if (!distInput.value && prevObj?.distance_km) distInput.value = prevObj.distance_km;
          if (!durMinInput.value && !prevObj) return;
        } else if (type === 'time') {
          if (!durInput.value && tg?.sec) durInput.value = goalValue(tg.sec, tg.secMax, prevObj?.duration_sec);
          if (!durInput.value && prevObj?.duration_sec) durInput.value = prevObj.duration_sec;
          if (!durInput.value && !prevObj) return;
        } else {
          // Lo que toca según el plan o la rutina va primero; si no hay plan, lo de la vez anterior.
          if (!weightInput.value && tg?.w) weightInput.value = kgToDisplay(tg.w);
          if (!repsInput.value && tg?.reps) repsInput.value = goalValue(tg.reps, tg.repsMax, prevObj?.reps);
          if (!weightInput.value && prevObj?.w) weightInput.value = kgToDisplay(prevObj.w);
          if (!repsInput.value && prevObj?.reps) repsInput.value = prevObj.reps;
          if (type === 'reps' ? !repsInput.value : (!weightInput.value && !repsInput.value)) return;
        }

        row.classList.add('done');
        updateWorkoutSummary();
        paintBump(box);
      };
    }
  });

  box.querySelectorAll('.set-row').forEach(row => {
    if (row.classList.contains('done')) return;
    const checkBtn = row.querySelector('.check-btn');
    if (!checkBtn) return;
    const updateBtnState = () => {
      const type = box.dataset.type;
      const hasPrev = row.dataset.prev && row.dataset.prev !== '""' && row.dataset.prev !== '';
      let anyValue = false;
      let goal = !!row.dataset.target;
      if (type === 'cardio') {
        anyValue = !!row.querySelector('.duration-min')?.value;
      } else if (type === 'time') {
        anyValue = !!row.querySelector('.duration')?.value;
      } else if (type === 'reps') {
        // Ejercicios de "solo reps" (dominadas, fondos…): el peso es opcional.
        anyValue = !!row.querySelector('.reps')?.value;
      } else {
        const hasWeight = !!row.querySelector('.weight')?.value;
        const hasReps = !!row.querySelector('.reps')?.value;
        anyValue = hasWeight && hasReps;
        // La rutina dice las reps, no el peso: sin peso no hay qué guardar.
        if (goal && !box.dataset.planInfo) goal = hasWeight;
      }
      checkBtn.disabled = !anyValue && !hasPrev && !goal;
    };
    updateBtnState();
    row.querySelectorAll('input').forEach(inp => {
      inp.addEventListener('input', updateBtnState);
    });
  });
}

function renumberSets(box) {
  paintSetNumbers(box);
  refreshHistoryHints(box);
}

function updateWorkoutSummary() {
  let totalSets = 0, totalVol = 0, cardioMin = 0;
  $$('#exerciseLog .exercise-card').forEach(c => {
    paintWarmup(c);
    const type = c.dataset.type;
    // El calentamiento no cuenta en series ni volumen.
    const sets = [...c.querySelectorAll('.set-row.done')].filter(r => r.dataset.kind !== 'warmup');
    totalSets += sets.length;
    sets.forEach(r => {
      if (type === 'cardio') {
        cardioMin += parseNum(r.querySelector('.duration-min')?.value) || 0;
      } else {
        const wRaw = parseNum(r.querySelector('.weight')?.value) || 0;
        const w = displayToKg(wRaw) || 0;
        const reps = parseNum(r.querySelector('.reps')?.value) || 0;
        totalVol += w * reps;
      }
    });
  });
  const el = $('#workoutSummary');
  if (el) {
    const parts = [];
    parts.push(`${$$('#exerciseLog .exercise-card').length} ejercicios`);
    parts.push(`${totalSets} series`);
    if (totalVol) parts.push(`${Math.round(kgToDisplay(totalVol)).toLocaleString()} ${unitLabel()}`);
    if (cardioMin) parts.push(`${cardioMin} min cardio`);
    el.textContent = parts.join(' · ');
  }
  $('#reorderExercises')?.classList.toggle('hidden', $$('#exerciseLog .exercise-card').length < 2);
  // Los datos alrededor de la silueta (teléfono) se actualizan con esto
  document.dispatchEvent(new CustomEvent('gymtrack:summary', { detail: { totalSets, totalVol, cardioMin } }));
}

// ---------------------------------------------------------
// Ordenar ejercicios: lista con ▲ ▼ que mueve las tarjetas del entreno.
// ---------------------------------------------------------
function openReorderModal() {
  const cards = () => $$('#exerciseLog .exercise-card');
  if (cards().length < 2) return;
  modal('Ordenar ejercicios', `
    <p class="muted reorder-hint">Tocá las flechas para subir o bajar cada ejercicio.</p>
    <ol class="reorder-list" id="reorderList"></ol>
    <div class="actions"><button class="primary" id="reorderDone" type="button">Listo</button></div>`, () => {
    const list = $('#reorderList');
    const paint = (focus) => {
      const all = cards();
      list.innerHTML = all.map((c, i) => {
        const rows = c.querySelectorAll('.set-row').length;
        const done = c.querySelectorAll('.set-row.done').length;
        const name = c.querySelector('.exercise-name')?.textContent || c.dataset.exercise || 'Ejercicio';
        return `<li class="reorder-row${c.classList.contains('is-current-card') ? ' is-current' : ''}" data-i="${i}">
          <span class="reorder-n">${i + 1}</span>
          <span class="reorder-name">${esc(name)}<small>${done}/${rows} series</small></span>
          <button type="button" class="secondary reorder-move" data-dir="-1" aria-label="Subir ${esc(name)}" ${i === 0 ? 'disabled' : ''}>${icon('up', 18)}</button>
          <button type="button" class="secondary reorder-move" data-dir="1" aria-label="Bajar ${esc(name)}" ${i === all.length - 1 ? 'disabled' : ''}>${icon('down', 18)}</button>
        </li>`;
      }).join('');
      if (focus) list.querySelector(`.reorder-row[data-i="${focus.i}"] .reorder-move[data-dir="${focus.dir}"]:not([disabled])`)?.focus();
    };
    list.onclick = (e) => {
      const b = e.target.closest('.reorder-move');
      if (!b || b.disabled) return;
      const i = +b.closest('.reorder-row').dataset.i;
      const dir = +b.dataset.dir;
      const all = cards();
      const card = all[i], other = all[i + dir];
      if (!card || !other) return;
      if (dir < 0) other.before(card); else other.after(card);
      updateWorkoutSummary();
      paint({ i: i + dir, dir });
    };
    $('#reorderDone').onclick = () => $('#modal').classList.add('hidden');
    paint();
  });
}

// Pinta el nombre corto + nombre técnico + miniatura en una tarjeta.
function paintExerciseTitle(box, ex) {
  box.querySelector('.exercise-name').textContent = displayName(ex);
  box.querySelector('.exercise-tech').textContent = technicalName(ex);
  box.querySelector('.exercise-thumb').innerHTML = guideThumbHtml(guideFor(ex), 'sm');
}

// Tras cambiar un nombre corto o una ilustración, actualizar las tarjetas abiertas.
function refreshExerciseNames() {
  $$('#exerciseLog .exercise-card').forEach(box => {
    const ex = findExercise(box.dataset.exercise);
    if (ex) paintExerciseTitle(box, ex);
  });
  document.dispatchEvent(new CustomEvent('gymtrack:names-changed'));
}
