// =========================================================
// js/features/workout/index.js
// Log de entrenamiento: render, añadir ejercicios, guardar.
// =========================================================
import { $, $$, esc, fmtDate, kgToDisplay, displayToKg, unitLabel } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { modal } from '../../core/ui.js';
import { saveLocal } from '../../core/persistence.js';
import {
  saveDraft, clearDraft, getDraft,
  showDraftBanner, hideDraftBanner, checkDraftBanner, initDraft
} from './draft.js';
import { USE_SUPABASE } from '../../../config.js';
import * as SB from '../../../supabase-client.js';

let _onSaved = null;

function findExercise(name) {
  return state.db.exercises.find(e => e.name.toLowerCase() === name.toLowerCase());
}

export { getDraft };

export function initWorkout({ onSaved } = {}) {
  _onSaved = onSaved || null;

  initDraft({
    addExerciseRow,
    setRowHtml,
    bindSetEvents,
    renumberSets,
    updateSummary: updateWorkoutSummary
  });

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
        setTimeout(() => input.focus(), 100);
      }
    );
  };

  $('#loadRoutine').onclick = () => {
    if (!state.db.routines.length) return alert('No tienes rutinas guardadas.');
    modal(
      'Cargar rutina',
      `<div class="form">
         <select id="pickRoutine" class="input">
           <option value="">Seleccionar rutina</option>
           ${state.db.routines.map((r,i) =>
             `<option value="${i}">${esc(r.name)} — ${r.ex.length} ejercicios</option>`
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

  $('#saveWorkout').onclick = async () => {
    const blocks = [];
    $$('#exerciseLog .exercise-card').forEach(c => {
      const name = c.dataset.exercise;
      if (!name) return;
      const type = c.dataset.type;
      const sets = [];
      c.querySelectorAll('.set-row').forEach(r => {
        const wRaw = +r.querySelector('.weight')?.value || 0;
        const w = displayToKg(wRaw) || 0;
        const durSec = +r.querySelector('.duration')?.value || 0;
        const durMin = +r.querySelector('.duration-min')?.value || 0;
        const dist = +r.querySelector('.distance')?.value || null;
        const reps = +r.querySelector('.reps')?.value || 0;
        const rpe = +r.querySelector('.rpe')?.value || null;
        const note = r.querySelector('.set-note')?.value.trim() || '';

        if (type === 'cardio') {
          if (!durMin) return;
          sets.push({ w: 0, reps: 0, rpe, duration_sec: durMin * 60, distance_km: dist, note });
        } else if (type === 'time' && durSec) {
          sets.push({ w: 0, reps: 0, rpe, duration_sec: durSec, distance_km: null, note });
        } else if (type !== 'time' && (w || reps)) {
          sets.push({ w, reps, rpe, duration_sec: null, distance_km: null, note });
        }
      });
      if (sets.length) blocks.push({ name, sets });
    });
    if (!blocks.length) return alert('Agrega al menos un ejercicio con una serie válida.');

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
    } catch (e) {
      alert('Error guardando: ' + e.message);
      console.error(e);
    }
  };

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

export function renderWorkout() {
  updateWorkoutSummary();
}

export function checkWorkoutDraft() {
  checkDraftBanner();
}

export function hideWorkoutDraft() {
  hideDraftBanner();
}

export function newWorkout() {
  $('#workoutName').value = 'Entrenamiento ' + fmtDate(new Date());
  $('#exerciseLog').innerHTML = '';
  updateWorkoutSummary();
  hideDraftBanner();
}

export function addExerciseRow(name = '', opts = {}) {
  const exercise = findExercise(name);
  if (!exercise && name) return;

  const prefill = opts.prefill ?? true;
  const lastSets = exercise && prefill ? SB.lastPerformanceFor(exercise.name, state.db.workouts) : null;

  const box = document.createElement('div');
  box.className = 'exercise-card';
  box.dataset.exercise = exercise ? exercise.name : '';
  box.dataset.type = exercise ? exercise.type : 'weight';

  const setsHtml = lastSets
    ? lastSets.map(s => setRowHtml(s, exercise?.type)).join('')
    : setRowHtml({}, exercise?.type);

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
        <div class="ex-meta">
          ${exercise?.muscle_group ? `<span class="tag">${esc(exercise.muscle_group)}</span>` : ''}
          ${exercise?.type ? `<span class="tag tag-alt">${typeLabel(exercise.type)}</span>` : ''}
        </div>
      </div>
      <button class="danger remove-ex" aria-label="Eliminar ejercicio">×</button>
    </div>
    <div class="sets">${setsHtml}</div>
    <button class="secondary add-set">+ Serie</button>`;

  $('#exerciseLog').appendChild(box);

  box.querySelector('.add-set').onclick = () => {
    const ex = findExercise(box.dataset.exercise);
    box.querySelector('.sets').insertAdjacentHTML('beforeend', setRowHtml({}, ex?.type));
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
    setsContainer.innerHTML = last
      ? last.map(s => setRowHtml(s, newEx?.type)).join('')
      : setRowHtml({}, newEx?.type);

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
  newWorkout();
  $('#workoutName').value = w.name + ' — ' + fmtDate(new Date());
  (w.ex || []).forEach(block => {
    addExerciseRow(block.name, { prefill: false });
    const card = [...$$('#exerciseLog .exercise-card')].pop();
    const ex = findExercise(block.name);
    const setsContainer = card.querySelector('.sets');
    setsContainer.innerHTML = block.sets.map(s => setRowHtml(s, ex?.type)).join('');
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

function setRowHtml(s = {}, exerciseType = 'weight') {
  const isCardio = exerciseType === 'cardio';
  const isTime   = exerciseType === 'time';

  const reps = s.reps ?? '';
  const weight = s.w != null && s.w !== '' ? kgToDisplay(s.w) : '';
  const rpe = s.rpe ?? '';
  const durSec = isCardio && s.duration_sec ? Math.round(s.duration_sec / 60) : (s.duration_sec ?? '');
  const dist = s.distance_km ?? '';
  const note = s.note ?? '';
  const hasNote = !!note;

  if (isCardio) {
    return `
      <div class="set-row cardio-row ${hasNote ? 'has-note' : ''}">
        <span class="set-num"></span>
        <input class="input duration-min" type="number" inputmode="numeric" enterkeyhint="next" placeholder="min" value="${durSec}">
        <input class="input distance" type="number" step="0.01" inputmode="decimal" enterkeyhint="next" placeholder="km (opc.)" value="${dist}">
        <input class="input rpe" type="number" step="0.5" inputmode="decimal" enterkeyhint="done" placeholder="RPE" value="${rpe}">
        <button class="note-toggle" type="button" aria-label="Añadir nota" title="Nota">${hasNote ? '✎' : '+'}</button>
        <button class="danger del-set" aria-label="Eliminar serie">×</button>
        <input class="input set-note ${hasNote ? '' : 'hidden'}" type="text" enterkeyhint="done" placeholder="nota (sensaciones, clima...)" value="${esc(note)}" maxlength="40">
      </div>`;
  }

  return `
    <div class="set-row ${hasNote ? 'has-note' : ''}">
      <span class="set-num"></span>
      ${isTime
        ? `<input class="input duration" type="number" inputmode="numeric" enterkeyhint="next" placeholder="seg" value="${durSec}">`
        : `<input class="input weight" type="number" step="0.5" inputmode="decimal" enterkeyhint="next" placeholder="${unitLabel()}" value="${weight}">`
      }
      <input class="input reps" type="number" inputmode="numeric" enterkeyhint="next" placeholder="reps" value="${reps}">
      <input class="input rpe" type="number" step="0.5" inputmode="decimal" enterkeyhint="done" placeholder="RPE" value="${rpe}">
      <button class="note-toggle" type="button" aria-label="Añadir nota" title="Nota">${hasNote ? '✎' : '+'}</button>
      <button class="danger del-set" aria-label="Eliminar serie">×</button>
      <input class="input set-note ${hasNote ? '' : 'hidden'}" type="text" enterkeyhint="done" placeholder="nota (fallo, drop set, ...)" value="${esc(note)}" maxlength="40">
    </div>`;
}

function bindSetEvents(box) {
  box.querySelectorAll('.set-row .del-set').forEach(btn => {
    btn.onclick = () => {
      btn.closest('.set-row').remove();
      renumberSets(box);
      updateWorkoutSummary();
    };
  });
  box.querySelectorAll('.set-row .note-toggle').forEach(btn => {
    btn.onclick = () => {
      const row = btn.closest('.set-row');
      const input = row.querySelector('.set-note');
      const hidden = input.classList.toggle('hidden');
      if (!hidden) input.focus();
      btn.textContent = hidden ? '+' : '✎';
    };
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
    const sets = c.querySelectorAll('.set-row');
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
