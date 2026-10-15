// =========================================================
// js/features/workout/index.js
// Log de entrenamiento (estilo Hevy) + pantalla home de Entrenar.
// =========================================================
import { $, $$, esc, fmtDate, kgToDisplay, displayToKg, unitLabel } from '../../core/utils.js';
import { state, todayDayKey, DAY_LABELS } from '../../core/state.js';
import { modal } from '../../core/ui.js';
import { saveLocal } from '../../core/persistence.js';
import { renderSilhouette } from '../body/silhouette.js';
import { ZONE_TO_PIECES, LEGACY_GROUP_TO_ZONE, LEGACY_GROUP_TO_ZONES, zoneLabel } from '../body/muscle-map.js';
import {
  saveDraft, clearDraft, getDraft, restoreDraft, initDraft
} from './draft.js';
import { USE_SUPABASE } from '../../../config.js';
import * as SB from '../../../supabase-client.js';

let _onSaved = null;
let _onRequestHistory = null;

function findExercise(name) {
  return state.db.exercises.find(e => e.name.toLowerCase() === name.toLowerCase());
}

export { getDraft };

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
    updateSummary: updateWorkoutSummary
  });

  // Home: 3 tarjetas
  $('#homeRegister').onclick = () => { showLog(); newWorkout(); };
  $('#homeLoad').onclick = () => $('#loadRoutine').click();
  $('#homeHistory').onclick = () => { if (_onRequestHistory) _onRequestHistory(); };

  // Botón "Añadir ejercicio" del log — modal desde ARRIBA
  $('#addExercise').onclick = () => {
    modal(
      'Añadir ejercicio',
      `<div class="form">
         <div class="rt-add">
           <input id="exSearch" class="input" placeholder="Buscar ejercicio..." autocomplete="off">
           <div id="exResults" class="rt-results hidden"></div>
         </div>
         <label class="muted"><input type="checkbox" id="prefillEx" checked> Usar la última sesión como base</label>
       </div>`,
      () => {
        const input = $('#exSearch');
        const results = $('#exResults');

        const renderResults = (query) => {
          const q = query.trim().toLowerCase();
          if (!q) {
            results.classList.add('hidden');
            results.innerHTML = '';
            return;
          }

          const matches = state.db.exercises
            .filter(e => e.name.toLowerCase().includes(q))
            .slice(0, 8);

          if (!matches.length) {
            results.innerHTML = '<div class="rt-noresults">Sin resultados</div>';
            results.classList.remove('hidden');
            return;
          }

          results.innerHTML = matches.map(e => `
            <button class="rt-result" data-name="${esc(e.name)}" type="button">
              <span>${esc(e.name)}</span>
              ${e.muscle_group ? `<span class="tag">${esc(e.muscle_group)}</span>` : ''}
            </button>
          `).join('');
          results.classList.remove('hidden');

          results.querySelectorAll('.rt-result').forEach(btn => {
            btn.onclick = () => {
              addExerciseRow(btn.dataset.name, { prefill: $('#prefillEx').checked });
              $('#modal').classList.add('hidden');
            };
          });
        };

        input.oninput = (e) => renderResults(e.target.value);
        input.onfocus = (e) => renderResults(e.target.value);
        input.focus();
      }
    );
    $('#modal').classList.add('modal-top');
  };

  // Toggle del muscle picker
  $('#toggleMusclePicker').onclick = () => {
    const picker = $('#musclePicker');
    picker.classList.toggle('hidden');
    if (!picker.classList.contains('hidden')) {
      renderLogSilhouette();
    }
  };

 $('#closeMusclePicker').onclick = () => {
  $('#musclePicker').classList.add('hidden');
  const container = document.getElementById('workoutLogSilhouette');
  if (container) container.innerHTML = '';
};

  document.querySelectorAll('[data-close-muscle-sheet]').forEach(el => {
    el.onclick = () => $('#muscleSheet').classList.add('hidden');
  });

  // Cargar rutina (modal normal)
  $('#loadRoutine').onclick = () => {
    if (!state.db.routines.length) return alert('No tienes rutinas guardadas.');
    modal(
      'Cargar rutina',
      `<div class="form">
         <select id="pickRoutine" class="input">
           <option value="">Seleccionar rutina</option>
           ${state.db.routines.map((r,i) =>
             `<option value="${i}">${esc(r.name)}${r.scheduled_day ? ' · ' + DAY_LABELS[r.scheduled_day] : ''} — ${r.ex.length} ejercicios</option>`
           ).join('')}
         </select>
         <label class="muted"><input type="checkbox" id="prefillRoutine" checked> Usar la última sesión de cada ejercicio</label>
         <label class="muted"><input type="checkbox" id="replaceLog" checked> Reemplazar el log actual</label>
         <button class="primary" id="ok">Cargar</button>
       </div>`,
      () => {
        $('#ok').onclick = () => {
          const idx = $('#pickRoutine').value;
          if (idx === '') return;
          clearDraft();
          const routine = state.db.routines[+idx];
          const prefill = $('#prefillRoutine').checked;
          showLog();
          if ($('#replaceLog').checked) {
            $('#exerciseLog').innerHTML = '';
            $('#workoutName').value = routine.name + ' — ' + fmtDate(new Date());
          }
          routine.ex.forEach(ex => {
            const name = typeof ex === 'string' ? ex : ex.name;
            addExerciseRow(name, { prefill });
          });
          $('#modal').classList.add('hidden');
        };
      }
    );
  };

  // Finalizar entrenamiento
  $('#finalizeWorkout').onclick = async () => {
    const blocks = [];
    $$('#exerciseLog .exercise-card').forEach(c => {
      const name = c.dataset.exercise;
      if (!name) return;
      const type = c.dataset.type;
      const notes = c.querySelector('.exercise-notes')?.value.trim() || '';
      const sets = [];
      c.querySelectorAll('.set-row.done').forEach(r => {
        const wRaw = +r.querySelector('.weight')?.value || 0;
        const w = displayToKg(wRaw) || 0;
        const durSec = +r.querySelector('.duration')?.value || 0;
        const durMin = +r.querySelector('.duration-min')?.value || 0;
        const dist = +r.querySelector('.distance')?.value || null;
        const reps = +r.querySelector('.reps')?.value || 0;

        if (type === 'cardio') {
          if (!durMin) return;
          sets.push({ w: 0, reps: 0, duration_sec: durMin * 60, distance_km: dist, note: '' });
        } else if (type === 'time' && durSec) {
          sets.push({ w: 0, reps: 0, duration_sec: durSec, distance_km: null, note: '' });
        } else if (type !== 'time' && (w || reps)) {
          sets.push({ w, reps, duration_sec: null, distance_km: null, note: '' });
        }
      });
      if (sets.length) blocks.push({ name, notes, sets });
    });
    if (!blocks.length) return alert('Marca al menos una serie con ✓ antes de finalizar.');

    const name = $('#workoutName').value || 'Entrenamiento';

    try {
      clearDraft();
      if (USE_SUPABASE) {
        await SB.saveWorkout(name, blocks, state.db.exercises);
      } else {
        state.db.workouts.unshift({
          id: Date.now(), name, date: new Date().toISOString(),
          type: 'strength', ex: blocks
        });
        saveLocal();
      }
      if (_onSaved) await _onSaved();
      showHome();
    } catch (e) {
      alert('Error guardando: ' + e.message);
      console.error(e);
    }
  };

  // Descartar entrenamiento
  const discardBtn = $('#discardWorkout');
  if (discardBtn) {
    discardBtn.onclick = () => {
      const hasContent = $$('#exerciseLog .exercise-card').length > 0;
      if (!hasContent && !getDraft()) {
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
    if (e.target.closest('#exerciseLog')) updateWorkoutSummary();
  });

  let draftTimer = null;
  document.addEventListener('input', e => {
    if (!e.target.closest('#exerciseLog')) return;
    clearTimeout(draftTimer);
    draftTimer = setTimeout(() => saveDraft(), 800);
  });

  const draftObserver = new MutationObserver(() => {
    if ($('#workout')?.classList.contains('active')) {
      clearTimeout(draftTimer);
      draftTimer = setTimeout(() => saveDraft(), 800);
    }
  });
  const logEl = $('#exerciseLog');
  if (logEl) draftObserver.observe(logEl, { childList: true, subtree: true });
}

// =========================================================
// HOME / LOG — alternancia de vistas
// =========================================================
export function showHome() {
  $('#workoutHome').classList.remove('hidden');
  $('#workoutLog').classList.add('hidden');
  const picker = $('#musclePicker');
  if (picker) picker.classList.add('hidden');
  renderHome();
}

export function showLog() {
  $('#workoutHome').classList.add('hidden');
  $('#workoutLog').classList.remove('hidden');
}

let homeSilhouetteView = 'front';

function renderHome() {
  const todayKey = todayDayKey();
  const todayRoutines = state.db.routines.filter(r => {
  if (!r.scheduled_day) return false;
  const days = String(r.scheduled_day).split(',').map(s => s.trim());
  return days.includes(todayKey);
});

    const focus = $('#homeFocus');

  // ¿Ya hay un entreno hoy?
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
        <div class="today-name">✅ Ya has entrenado hoy</div>
        <div class="today-ex muted">Puedes ver el historial o descansar. Mañana toca de nuevo.</div>
      </div>`;
  } else if (todayRoutines.length) {
    focus.innerHTML = `
      <div class="today-card">
        <div class="today-eyebrow">HOY TOCA</div>
        <div class="today-name">${esc(todayRoutines.map(r => r.name).join(' + '))}</div>
        <div class="today-ex muted">${todayRoutines.flatMap(r => r.ex).map(e => esc(typeof e === 'string' ? e : e.name)).join(' · ')}</div>
        <button class="primary" id="todayStart">Empezar entrenamiento</button>
      </div>`;
    $('#todayStart').onclick = () => {
      clearDraft();
      showLog();
      $('#exerciseLog').innerHTML = '';
      $('#workoutName').value = todayRoutines.map(r => r.name).join(' + ') + ' — ' + fmtDate(new Date());
      todayRoutines.forEach(r => {
        r.ex.forEach(ex => {
          const name = typeof ex === 'string' ? ex : ex.name;
          addExerciseRow(name, { prefill: true });
        });
      });
    };
  } else {
    focus.innerHTML = `
      <div class="today-card rest-card">
        <div class="today-eyebrow">HOY</div>
        <div class="today-name">Día de descanso</div>
        <div class="today-ex muted">No hay rutina programada para hoy. Puedes registrar un entreno libre o cargar una rutina.</div>
      </div>`;
  }

  renderHomeSilhouette(todayRoutines);
}

// =========================================================
// Silueta de la home: resalta las zonas de la rutina de hoy
// =========================================================
function renderHomeSilhouette(todayRoutines) {
  const container = document.getElementById('workoutHomeSilhouette');
  if (!container) return;

  const activeZones = collectZonesForRoutines(todayRoutines);

  const hasBackZone = activeZones.some(z => {
    const pieces = ZONE_TO_PIECES[z] || [];
    return pieces.some(p => p.startsWith('back-'));
  });
  const hasFrontZone = activeZones.some(z => {
    const pieces = ZONE_TO_PIECES[z] || [];
    return pieces.some(p => p.startsWith('front-'));
  });

  if (homeSilhouetteView === 'front' && hasBackZone && !hasFrontZone) {
    homeSilhouetteView = 'back';
  }

  renderSilhouette(container, {
    view: homeSilhouetteView,
    mode: 'picker',
    activeZones,
    onViewChange: (v) => {
      homeSilhouetteView = v;
      renderHomeSilhouette(todayRoutines);
    },
  });
}

// =========================================================
// Recolecta las zonas de una lista de rutinas
// =========================================================
function collectZonesForRoutines(routines) {
  const zones = new Set();
  const anatomy = state.db.exerciseAnatomy || [];
  const exByName = {};
  state.db.exercises.forEach(e => { exByName[e.name.toLowerCase()] = e; });

  routines.forEach(r => {
    r.ex.forEach(ex => {
      const name = (typeof ex === 'string' ? ex : ex.name).toLowerCase();
      const exObj = exByName[name];
      if (!exObj) return;

      const rows = anatomy.filter(a => a.exercise_id === exObj.id);
      if (rows.length) {
        rows.forEach(a => { if (a.zone_id) zones.add(a.zone_id); });
      } else {
        const legacyZones = LEGACY_GROUP_TO_ZONES[exObj.muscle_group] || [];
        legacyZones.forEach(z => zones.add(z));
      }
    });
  });

  return [...zones];
}

export function renderWorkout() {
  const hasCards = $$('#exerciseLog .exercise-card').length > 0;
  if (!hasCards) showHome();
  updateWorkoutSummary();
}

export function checkWorkoutDraft() {
  const hasCards = $$('#exerciseLog .exercise-card').length > 0;
  if (!hasCards) {
    // Intentar restaurar draft
    const draft = getDraft();
    if (draft && draft.blocks?.length) {
      showLog();
      restoreDraft(draft);
    } else {
      showHome();
    }
  }
}

export function hideWorkoutDraft() {
  // Ya no hay banner que ocultar
}

export function newWorkout() {
  $('#workoutName').value = 'Entrenamiento ' + fmtDate(new Date());
  $('#exerciseLog').innerHTML = '';
  const picker = $('#musclePicker');
  if (picker) picker.classList.add('hidden');
  updateWorkoutSummary();
  clearDraft();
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
  box.dataset.type = exercise ? exercise.type : 'weight';

  const initialSets = usePrefill ? lastSets : [{}];
  const setsHtml = initialSets.map((s, i) => 
  setRowHtml(s, exercise?.type, lastSets ? lastSets[i] : null)
).join('');

  box.innerHTML = `
    <div class="panel-head">
      <div class="ex-head-info">
        <select class="exercise-select">
          <option value="">Seleccionar ejercicio</option>
          ${state.db.exercises.map(e =>
            `<option value="${esc(e.name)}" ${exercise && e.name === exercise.name ? 'selected' : ''}>
               ${esc(e.name)}${e.muscle_group ? ' · ' + esc(e.muscle_group) : ''}
             </option>`
          ).join('')}
        </select>
        <input class="input exercise-notes" type="text" placeholder="Notas" value="" maxlength="80">
        <div class="ex-meta">
          ${exercise?.muscle_group ? `<span class="tag">${esc(exercise.muscle_group)}</span>` : ''}
          ${exercise?.type ? `<span class="tag tag-alt">${typeLabel(exercise.type)}</span>` : ''}
        </div>
      </div>
      <button class="danger remove-ex" aria-label="Eliminar ejercicio">×</button>
    </div>
    <div class="set-header">
      <span>SET</span>
      <span>ANTERIOR</span>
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
    box.querySelector('.sets').insertAdjacentHTML('beforeend', setRowHtml({}, ex?.type, lastSetForRow));
    bindSetEvents(box);
    renumberSets(box);
    updateWorkoutSummary();
  };
  box.querySelector('.remove-ex').onclick = () => { box.remove(); updateWorkoutSummary(); };
  box.querySelector('.exercise-select').onchange = e => {
    const newName = e.target.value;
    const newEx = findExercise(newName);
    box.dataset.exercise = newName;
    box.dataset.type = newEx?.type || 'weight';

    const last = newEx ? SB.lastPerformanceFor(newEx.name, state.db.workouts) : null;
    const setsContainer = box.querySelector('.sets');
    const currentCount = setsContainer.querySelectorAll('.set-row').length || 1;
    const newSets = [];
    for (let i = 0; i < currentCount; i++) {
      newSets.push(setRowHtml({}, newEx?.type, last ? last[i] : null));
    }
    setsContainer.innerHTML = newSets.join('');

    const meta = box.querySelector('.ex-meta');
    meta.innerHTML = `
      ${newEx?.muscle_group ? `<span class="tag">${esc(newEx.muscle_group)}</span>` : ''}
      ${newEx?.type ? `<span class="tag tag-alt">${typeLabel(newEx.type)}</span>` : ''}`;

    bindSetEvents(box);
    renumberSets(box);
    updateWorkoutSummary();
  };

  bindSetEvents(box);
  renumberSets(box);
  updateWorkoutSummary();
}

export function loadWorkoutIntoLog(w) {
  showLog();
  newWorkout();
  $('#workoutName').value = w.name + ' — ' + fmtDate(new Date());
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
  hideDraftBanner();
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
function setRowHtml(s = {}, exerciseType = 'weight', prevSet = null) {
  const isCardio = exerciseType === 'cardio';
  const isTime   = exerciseType === 'time';
  const unit = unitLabel();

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

  const phWeight = prevSet && !isCardio && !isTime && prevSet.w ? kgToDisplay(prevSet.w) : unit;
  const phReps = prevSet && !isCardio ? (prevSet.reps || 'reps') : 'reps';
  const phDur = prevSet && isTime ? (prevSet.duration_sec || 'seg') : 'seg';
  const phMin = prevSet && isCardio ? (prevSet.duration_sec ? Math.round(prevSet.duration_sec/60) : 'min') : 'min';
  const phKm = prevSet && isCardio && prevSet.distance_km ? prevSet.distance_km : 'km';

  if (isCardio) {
    return `
      <div class="set-row cardio-row" data-prev='${prevSet ? JSON.stringify(prevSet) : ""}'>
        <span class="set-num"></span>
        <span class="set-prev">${prevText || '—'}</span>
        <input class="input duration-min" type="number" inputmode="numeric" placeholder="${phMin}" value="${durSec}">
        <input class="input distance" type="number" step="0.01" inputmode="decimal" placeholder="${phKm}" value="${dist}">
        <button class="check-btn" type="button" aria-label="Completar serie">✓</button>
      </div>`;
  }

  if (isTime) {
    return `
      <div class="set-row" data-prev='${prevSet ? JSON.stringify(prevSet) : ""}'>
        <span class="set-num"></span>
        <span class="set-prev">${prevText || '—'}</span>
        <input class="input duration" type="number" inputmode="numeric" placeholder="${phDur}" value="${durSec}">
        <input class="input reps-hidden" type="hidden">
        <button class="check-btn" type="button" aria-label="Completar serie">✓</button>
      </div>`;
  }

  return `
    <div class="set-row" data-prev='${prevSet ? JSON.stringify(prevSet) : ""}'>
      <span class="set-num"></span>
      <span class="set-prev">${prevText || '—'}</span>
      <input class="input weight" type="number" step="0.01" inputmode="decimal" placeholder="${phWeight}" value="${weight}">
      <input class="input reps" type="number" inputmode="numeric" placeholder="${phReps}" value="${reps}">
      <button class="check-btn" type="button" aria-label="Completar serie">✓</button>
    </div>`;
}

// =========================================================
// Eventos de fila
// =========================================================
function bindSetEvents(box) {
  box.querySelectorAll('.set-row').forEach(row => {
    const checkBtn = row.querySelector('.check-btn');
    if (checkBtn && !checkBtn.dataset.bound) {
      checkBtn.dataset.bound = '1';
      checkBtn.onclick = () => {
        if (row.classList.contains('done')) {
          row.classList.remove('done');
          checkBtn.textContent = '✓';
          updateWorkoutSummary();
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

        if (type === 'cardio') {
          if (!durMinInput.value && prevObj?.duration_sec) durMinInput.value = Math.round(prevObj.duration_sec / 60);
          if (!distInput.value && prevObj?.distance_km) distInput.value = prevObj.distance_km;
          if (!durMinInput.value && !prevObj) return;
        } else if (type === 'time') {
          if (!durInput.value && prevObj?.duration_sec) durInput.value = prevObj.duration_sec;
          if (!durInput.value && !prevObj) return;
        } else {
          if (!weightInput.value && prevObj?.w) weightInput.value = kgToDisplay(prevObj.w);
          if (!repsInput.value && prevObj?.reps) repsInput.value = prevObj.reps;
          if (!weightInput.value && !repsInput.value) return;
        }

        row.classList.add('done');
        updateWorkoutSummary();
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
      if (type === 'cardio') {
        anyValue = !!row.querySelector('.duration-min')?.value;
      } else if (type === 'time') {
        anyValue = !!row.querySelector('.duration')?.value;
      } else {
        const hasWeight = !!row.querySelector('.weight')?.value;
        const hasReps = !!row.querySelector('.reps')?.value;
        anyValue = hasWeight && hasReps;
      }
      checkBtn.disabled = !anyValue && !hasPrev;
    };
    updateBtnState();
    row.querySelectorAll('input').forEach(inp => {
      inp.addEventListener('input', updateBtnState);
    });
  });
}

function renumberSets(box) {
  box.querySelectorAll('.set-row').forEach((r, i) => {
    r.querySelector('.set-num').textContent = i + 1;
  });
}

function updateWorkoutSummary() {
  let totalSets = 0, totalVol = 0, cardioMin = 0;
  $$('#exerciseLog .exercise-card').forEach(c => {
    const type = c.dataset.type;
    const sets = c.querySelectorAll('.set-row.done');
    totalSets += sets.length;
    sets.forEach(r => {
      if (type === 'cardio') {
        cardioMin += +r.querySelector('.duration-min')?.value || 0;
      } else {
        const wRaw = +r.querySelector('.weight')?.value || 0;
        const w = displayToKg(wRaw) || 0;
        const reps = +r.querySelector('.reps')?.value || 0;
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
}

// =========================================================
// Silueta interactiva dentro del log
// =========================================================
let logSilhouetteView = 'front';

function renderLogSilhouette() {
  const container = document.getElementById('workoutLogSilhouette');
  if (!container) return;

  const activeZones = getActiveZonesFromLog();

  renderSilhouette(container, {
    view: logSilhouetteView,
    mode: 'picker',
    activeZones,
    onZoneTap: (zoneId, pieceLabel) => openMuscleSheet(zoneId, pieceLabel),
    onViewChange: (v) => {
      logSilhouetteView = v;
      renderLogSilhouette();
    }
  });
}

function getActiveZonesFromLog() {
  const zones = new Set();
  const anatomy = state.db.exerciseAnatomy || [];
  const exByName = {};
  state.db.exercises.forEach(e => { exByName[e.name.toLowerCase()] = e; });

  $$('#exerciseLog .exercise-card').forEach(card => {
    const name = card.dataset.exercise?.toLowerCase();
    if (!name) return;
    const ex = exByName[name];
    if (!ex) return;

    const rows = anatomy.filter(a => a.exercise_id === ex.id);
    if (rows.length) rows.forEach(a => { if (a.zone_id) zones.add(a.zone_id); });
    else {
      const legacyZones = LEGACY_GROUP_TO_ZONES[ex.muscle_group] || [];
      legacyZones.forEach(z => zones.add(z));
    }
  });

  return [...zones];
}

// =========================================================
// Sheet de ejercicios por zona
// =========================================================
function openMuscleSheet(zoneId, pieceLabel) {
  const title = pieceLabel || zoneLabel(zoneId);
  $('#muscleSheetTitle').textContent = title;

  const allEx = state.db.exercises || [];
  const anatomy = state.db.exerciseAnatomy || [];

  // Ejercicios que tocan esa zona directamente
  const direct = allEx.filter(ex => {
    const rows = anatomy.filter(a => a.exercise_id === ex.id);
    if (rows.length) return rows.some(a => a.zone_id === zoneId);
    // Fallback legacy
    const legacyZones = LEGACY_GROUP_TO_ZONES[ex.muscle_group] || [];
    return legacyZones.includes(zoneId);
  });

  // Zonas hermanas (bíceps larga/corta, tríceps largo/lateral, etc.)
  const siblings = getSiblingZones(zoneId);

  const body = $('#muscleSheetBody');

  if (!direct.length && !siblings.length) {
    body.innerHTML = `<div class="empty">No hay ejercicios para esta zona todavía.<br><small class="muted">Crea uno desde Ejercicios o edita los existentes.</small></div>`;
    $('#muscleSheet').classList.remove('hidden');
    return;
  }

  let html = '';

  if (direct.length) {
    html += `<div class="muscle-ex-list">`;
    html += direct.map(ex => renderMuscleExItem(ex)).join('');
    html += `</div>`;
  }

  if (siblings.length) {
    html += `<div class="muscle-sheet-group-title">También trabajan esta zona</div>`;
    html += `<div class="muscle-ex-list">`;
    html += siblings.map(ex => renderMuscleExItem(ex)).join('');
    html += `</div>`;
  }

  body.innerHTML = html;

  body.querySelectorAll('.muscle-ex-item').forEach(item => {
    item.onclick = () => {
      const name = item.dataset.name;
      addExerciseRow(name, { prefill: true });
      $('#muscleSheet').classList.add('hidden');
      renderLogSilhouette();
    };
  });

  $('#muscleSheet').classList.remove('hidden');
}

function renderMuscleExItem(ex) {
  return `
    <button class="muscle-ex-item" data-name="${esc(ex.name)}" type="button">
      <div class="muscle-ex-info">
        <div class="muscle-ex-name">${esc(ex.name)}</div>
        <div class="muscle-ex-tags">
          ${ex.muscle_group ? `<span class="tag">${esc(ex.muscle_group)}</span>` : ''}
          ${ex.type ? `<span class="tag tag-alt">${typeLabel(ex.type)}</span>` : ''}
        </div>
      </div>
      <span class="muscle-ex-action">＋</span>
    </button>`;
}

// Zonas hermanas: si tocas biceps_long, devuelve los de biceps_short.
function getSiblingZones(zoneId) {
  const siblings = {
    biceps_long: 'biceps_short',
    biceps_short: 'biceps_long',
    triceps_long: 'triceps_lateral',
    triceps_lateral: 'triceps_long',
    forearm_flexors: 'forearm_extensors',
    forearm_extensors: 'forearm_flexors'
  };
  const sibling = siblings[zoneId];
  if (!sibling) return [];

  const allEx = state.db.exercises || [];
  const anatomy = state.db.exerciseAnatomy || [];

  return allEx.filter(ex => {
    const rows = anatomy.filter(a => a.exercise_id === ex.id);
    if (rows.length) return rows.some(a => a.zone_id === sibling);
    const legacyZones = LEGACY_GROUP_TO_ZONES[ex.muscle_group] || [];
    return legacyZones.includes(sibling);
  });
}
