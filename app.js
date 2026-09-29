// =========================================================
// GymTrack — app.js (Fase 1: refactor base)
// =========================================================
import { USE_SUPABASE } from './config.js';
import * as SB from './supabase-client.js';

import { state, defaults } from './js/core/state.js';
import {
  $, $$, esc,
  fmtDate, fmtDateLong, fmtDateTime,
  todayLocalISO,
  KG_TO_LB,
  kgToDisplay, displayToKg, unitLabel
} from './js/core/utils.js';
import {
  applyTheme, applyAccent, applyAllSettings,
  loadLocalSettings, saveLocalSettings, saveSettings
} from './js/core/theme.js';
import { initNav, nav, currentPage, updateCalcFab } from './js/core/nav.js';
import { initCalculator } from './js/features/calculator.js';
import { drawLineChart } from './js/charts/line.js';
import { loadLocal, saveLocal } from './js/core/persistence.js';
import { modal, closeModal, initUI } from './js/core/ui.js';
import { initHistory, openHistoryDrawer, closeHistoryDrawer, renderDrawerContent } from './js/features/history.js';
import { initExercises, renderExercises, openExerciseModal } from './js/features/exercises.js';
import { initRoutines, renderRoutines, openRoutineModal } from './js/features/routines.js';

const KEY = 'gymtrack_v1';

// =========================================================
// Carga (modo local)
// =========================================================


// =========================================================
// Borrador del workout (auto-save local)
// =========================================================
const DRAFT_KEY = 'gymtrack_draft_v1';

function saveDraft() {
  try {
    const cards = $$('#exerciseLog .exercise-card');
    if (!cards.length) {
      localStorage.removeItem(DRAFT_KEY);
      return;
    }

    const blocks = [];
    cards.forEach(c => {
      const name = c.dataset.exercise;
      const type = c.dataset.type;
      const sets = [];
      c.querySelectorAll('.set-row').forEach(r => {
        const w = r.querySelector('.weight')?.value || '';
        const durSec = r.querySelector('.duration')?.value || '';
        const durMin = r.querySelector('.duration-min')?.value || '';
        const dist = r.querySelector('.distance')?.value || '';
        const reps = r.querySelector('.reps')?.value || '';
        const rpe = r.querySelector('.rpe')?.value || '';
        const note = r.querySelector('.set-note')?.value || '';
        if (w || durSec || durMin || reps) {
          sets.push({ w, durSec, durMin, dist, reps, rpe, note });
        }
      });
      if (name) blocks.push({ name, type, sets });
    });

    if (!blocks.length) {
      localStorage.removeItem(DRAFT_KEY);
      return;
    }

    localStorage.setItem(DRAFT_KEY, JSON.stringify({
      name: $('#workoutName').value || '',
      blocks,
      savedAt: new Date().toISOString()
    }));
  } catch (e) {
    console.warn('saveDraft error', e);
  }
}

function clearDraft() {
  localStorage.removeItem(DRAFT_KEY);
  hideDraftBanner();
}

function getDraft() {
  try {
    const raw = localStorage.getItem(DRAFT_KEY);
    return raw ? JSON.parse(raw) : null;
  } catch { return null; }
}

function restoreDraft(draft) {
  $('#workoutName').value = draft.name || ('Entrenamiento ' + fmtDate(new Date()));
  $('#exerciseLog').innerHTML = '';

  draft.blocks.forEach(block => {
    addExerciseRow(block.name, { prefill: false });
    const card = [...$$('#exerciseLog .exercise-card')].pop();
    if (!card) return;
    const ex = findExercise(block.name);
    const setsContainer = card.querySelector('.sets');
    setsContainer.innerHTML = block.sets.map(s => setRowHtml({
      w: s.w !== '' ? +s.w : 0,
      reps: s.reps !== '' ? +s.reps : 0,
      rpe: s.rpe !== '' ? +s.rpe : null,
      duration_sec: s.durMin ? (+s.durMin) * 60 : (s.durSec ? +s.durSec : null),
      distance_km: s.dist !== '' ? +s.dist : null,
      note: s.note || ''
    }, ex?.type)).join('') || setRowHtml({}, ex?.type);

    bindSetEvents(card);
    renumberSets(card);
  });

  updateWorkoutSummary();
  hideDraftBanner();
}

function showDraftBanner(draft) {
  hideDraftBanner();
  const banner = document.createElement('div');
  banner.id = 'draftBanner';
  banner.className = 'draft-banner';
  const ago = Math.round((Date.now() - new Date(draft.savedAt).getTime()) / 60000);
  const when = ago < 1 ? 'hace unos segundos' : `hace ${ago} min`;
  banner.innerHTML = `
    <span>📝 Tienes un borrador sin guardar (${when})</span>
    <div>
      <button class="secondary" id="draftDiscard">Descartar</button>
      <button class="primary" id="draftRestore">Recuperar</button>
    </div>`;
  const target = $('#workout .panel');
  if (target) target.insertBefore(banner, target.firstChild);

  $('#draftRestore').onclick = () => restoreDraft(draft);
  $('#draftDiscard').onclick = () => {
    if (confirm('¿Descartar el borrador? Se perderá lo que tenías.')) clearDraft();
  };
}

function hideDraftBanner() {
  const b = $('#draftBanner');
  if (b) b.remove();
}

function checkDraftBanner() {
  const draft = getDraft();
  if (!draft || !draft.blocks?.length) {
    hideDraftBanner();
    return;
  }
  showDraftBanner(draft);
}

async function loadRemote() {
  const data = await SB.fetchAll();
  state.db = {
    exercises: data.exercises,
    routines: data.routines,
    workouts: data.workouts,
    bodyweight: data.bodyweight,
    userGoals: data.userGoals
  };
  if (data.userSettings && Object.keys(data.userSettings).length) {
    state.settings = { ...state.settings, ...data.userSettings };
  }
}
async function refresh() {
  if (USE_SUPABASE) await loadRemote();
  else state.db = loadLocal();
  renderAll();
}








// =========================================================
// Workout UI
// =========================================================
$('#quickStart').onclick = () => {
  const draft = getDraft();
  if (!draft || !draft.blocks?.length) {
    nav('workout');
    newWorkout();
  } else {
    nav('workout');
  }
};

function newWorkout() {
  $('#workoutName').value = 'Entrenamiento ' + fmtDate(new Date());
  $('#exerciseLog').innerHTML = '';
  updateWorkoutSummary();
  hideDraftBanner();
}

function findExercise(name) {
  return state.db.exercises.find(e => e.name.toLowerCase() === name.toLowerCase());
}

function addExerciseRow(name = '', opts = {}) {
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

$('#addExercise').onclick = () => {
  modal(
    'Añadir ejercicio',
    `<div class="form">
       <select id="pickEx" class="input">
         <option value="">Seleccionar ejercicio</option>
         ${state.db.exercises.map(e =>
           `<option value="${esc(e.name)}">${esc(e.name)}${e.muscle_group ? ' · ' + esc(e.muscle_group) : ''}</option>`
         ).join('')}
       </select>
       <label class="muted"><input type="checkbox" id="prefillEx" checked> Usar la última sesión como base</label>
       <button class="primary" id="ok">Añadir</button>
     </div>`,
    () => {
      $('#ok').onclick = () => {
        const name = $('#pickEx').value;
        if (!name) return;
        addExerciseRow(name, { prefill: $('#prefillEx').checked });
        $('#modal').classList.add('hidden');
      };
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
    await refresh();
    openHistoryDrawer('workout');
  } catch (e) {
    alert('Error guardando: ' + e.message);
    console.error(e);
  }
};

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
document.addEventListener('input', e => {
  if (e.target.closest('#exerciseLog')) updateWorkoutSummary();
});

// =========================================================
// Dashboard
// =========================================================
function renderDashboard() {
  const ws = state.db.workouts;
  $('#statWorkouts').textContent = ws.length;

  const vol = ws.reduce((a,w) => a + (w.ex || []).reduce((x,e) =>
    x + e.sets.reduce((z,s) => z + (s.w || 0) * (s.reps || 0), 0), 0), 0);
  $('#statVolume').textContent = Math.round(kgToDisplay(vol)).toLocaleString() + ' ' + unitLabel();

  const exSet = new Set();
  ws.forEach(w => (w.ex || []).forEach(e => exSet.add(e.name)));
  $('#statExercises').textContent = exSet.size;

  let prs = 0;
  for (const ex of state.db.exercises) {
    let best = 0;
    ws.flatMap(w => (w.ex || []).filter(e => e.name === ex.name)).forEach(e =>
      e.sets.forEach(s => {
        const est = (s.w || 0) * (1 + (s.reps || 0) / 30);
        if (est > best) best = est;
      })
    );
    if (best) prs++;
  }
  $('#statPRs').textContent = prs;

  $('#recent').innerHTML = ws.slice(0,5).map(w => {
    const cardioMin = (w.ex || []).reduce((a,e) =>
      a + e.sets.reduce((z,s) => z + (s.duration_sec ? Math.round(s.duration_sec / 60) : 0), 0), 0);
    const totalSets = (w.ex || []).reduce((a,e) => a + e.sets.length, 0);
    const hasCardio = (w.ex || []).some(e => {
      const ex = findExercise(e.name);
      return ex?.type === 'cardio';
    });

    return `<div class="row">
       <div>
         <b>${esc(w.name)}</b>
         <div class="statline">
           ${w.ex.length} ejercicios · ${totalSets} series${hasCardio ? ` · ${cardioMin} min cardio` : ''}
         </div>
       </div>
       <span class="date">${fmtDateLong(w.date)}</span>
     </div>`;
  }).join('') || '<div class="empty">Todavía no hay entrenamientos.</div>';

  const now = new Date(), days = [];
  for (let i = 6; i >= 0; i--) {
    const d = new Date(now); d.setDate(now.getDate() - i);
    const count = ws.filter(w => new Date(w.date).toDateString() === d.toDateString()).length;
    days.push({ d, count });
  }
  const mx = Math.max(1, ...days.map(x => x.count));
  $('#week').innerHTML = days.map(x =>
    `<div class="day">
       <div class="bar" style="height:${10 + x.count / mx * 105}px"></div>
       <span>${x.d.toLocaleDateString('es-CR',{weekday:'short'}).slice(0,2)}</span>
     </div>`
  ).join('');
}

// =========================================================
// Historial (drawer)
// =========================================================
$('#openHistory').onclick = () => openHistoryDrawer(currentPage());





function loadWorkoutIntoLog(w) {
  nav('workout');
  $('#exerciseLog').innerHTML = '';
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

// =========================================================
// Rutinas
// =========================================================


// =========================================================
// PROGRESO
// =========================================================
function renderProgress() {
  renderBodyweightCard();
  renderProgressExercise();
}

function renderBodyweightCard() {
  const logs = [...state.db.bodyweight].sort((a,b) => a.date.localeCompare(b.date));
  const last = logs[logs.length - 1];
  const goal = state.db.userGoals?.target_weight_kg;
  const unit = unitLabel();

  $('#bwLast').textContent = last ? `${kgToDisplay(last.weight)} ${unit}` : '—';
  $('#bwDate').textContent = last ? fmtDateLong(last.date) : 'Sin registros';

  if (last && goal) {
    const diff = kgToDisplay(last.weight - goal);
    const sign = diff > 0 ? '+' : '';
    $('#bwDate').textContent += ` · objetivo ${kgToDisplay(goal)} ${unit} (${sign}${diff})`;
  }

  const today = todayLocalISO();
  $('#bwInput').value = '';
  $('#bwFatInput').value = '';
  $('#bwDateInput').value = today;
  $('#goalWeight').value = goal != null ? kgToDisplay(goal) : '';
  $('#goalFat').value = state.db.userGoals?.target_body_fat_pct ?? '';
  $('#bwInput').placeholder = unit;
  $('#goalWeight').placeholder = `${unit} objetivo`;

  $('#bwSave').onclick = async () => {
    const weightDisplay = +$('#bwInput').value;
    const weight = displayToKg(weightDisplay);
    const fat = +$('#bwFatInput').value || null;
    const date = $('#bwDateInput').value || today;
    if (!weight) return;
    try {
      if (USE_SUPABASE) {
        await SB.upsertBodyweight(weight, date, fat);
      } else {
        const existing = state.db.bodyweight.find(b => b.date === date);
        if (existing) { existing.weight = weight; existing.body_fat_pct = fat; }
        else state.db.bodyweight.push({ id: Date.now(), weight, body_fat_pct: fat, date, note: '' });
        saveLocal();
      }
      await refresh();
    } catch (e) { alert('Error: ' + e.message); }
  };

  $('#goalSave').onclick = async () => {
    const gwDisplay = +$('#goalWeight').value || null;
    const gw = gwDisplay != null ? displayToKg(gwDisplay) : null;
    const gf = +$('#goalFat').value || null;
    try {
      if (USE_SUPABASE) {
        await SB.upsertGoals(gw, gf);
      } else {
        state.db.userGoals = { target_weight_kg: gw, target_body_fat_pct: gf };
        saveLocal();
      }
      await refresh();
    } catch (e) { alert('Error: ' + e.message); }
  };

  const displayLogs = logs.map(l => ({ x: l.date, y: kgToDisplay(l.weight) }));
  const displayGoal = goal != null ? kgToDisplay(goal) : null;

  $('#bwChart').innerHTML = logs.length >= 2
    ? drawLineChart(displayLogs, {
        color:'#7cc4ff', unit, target: displayGoal, height: 200
      })
    : '<div class="empty" style="padding:20px 0">Registra tu peso 2+ veces para ver la tendencia.</div>';

  $('#bwList').innerHTML = [...logs].reverse().slice(0,10).map(l => `
    <div class="hist-set">
      <span class="hs-num">⚖</span>
      <span class="hs-val">${kgToDisplay(l.weight)} ${unit}</span>
      ${l.body_fat_pct ? `<span class="hs-rpe">${l.body_fat_pct}% grasa</span>` : ''}
      <span class="statline">${fmtDateLong(l.date)}</span>
      <button class="danger" data-del-bw="${l.id}" style="margin-left:auto">×</button>
    </div>
  `).join('') || '';

  $$('#bwList [data-del-bw]').forEach(b => {
    b.onclick = async () => {
      const id = b.dataset.delBw;
      try {
        if (USE_SUPABASE) await SB.deleteBodyweight(id);
        else {
          state.db.bodyweight = state.db.bodyweight.filter(x => String(x.id) !== String(id));
          saveLocal();
        }
        await refresh();
      } catch (e) { alert('Error: ' + e.message); }
    };
  });
}

function renderProgressExercise() {
  const selectEl = $('#progressExercise');
  const usedNames = new Set(state.db.workouts.flatMap(w => (w.ex || []).map(e => e.name)));
  const available = state.db.exercises.filter(e => usedNames.has(e.name));

  if (!available.length) {
    $('#progressChart').innerHTML = '<div class="empty">Registra entrenamientos para ver tu progreso.</div>';
    $('#progressStats').innerHTML = '';
    $('#progressList').innerHTML = '';
    selectEl.innerHTML = '<option value="">Sin datos aún</option>';
    return;
  }

  if (!state.progressExercise || !available.find(e => e.name === state.progressExercise)) {
    state.progressExercise = available[0].name;
  }

  selectEl.innerHTML = available.map(e =>
    `<option value="${esc(e.name)}" ${e.name === state.progressExercise ? 'selected' : ''}>${esc(e.name)}</option>`
  ).join('');
  selectEl.onchange = () => { state.progressExercise = selectEl.value; renderProgressExercise(); };

  const sessions = [];
  state.db.workouts.forEach(w => {
    const block = (w.ex || []).find(e => e.name === state.progressExercise);
    if (!block) return;
    const best1RM = Math.max(...block.sets.map(s =>
      (s.w || 0) * (1 + (s.reps || 0) / 30)), 0);
    const volume = block.sets.reduce((a,s) => a + (s.w || 0) * (s.reps || 0), 0);
    const totalDuration = block.sets.reduce((a,s) => a + (s.duration_sec || 0), 0);
    const totalDistance = block.sets.reduce((a,s) => a + (s.distance_km || 0), 0);
    sessions.push({ date: w.date, name: w.name, block, best1RM, volume, totalDuration, totalDistance });
  });
  sessions.sort((a,b) => new Date(a.date) - new Date(b.date));

  if (!sessions.length) {
    $('#progressChart').innerHTML = '<div class="empty">Sin datos para este ejercicio.</div>';
    return;
  }

  const ex = findExercise(state.progressExercise);
  const isCardio = ex?.type === 'cardio';
  const unit = unitLabel();

  const allSets = sessions.flatMap(s => s.block.sets);
  const best1RM = Math.max(...sessions.map(s => s.best1RM));
  const bestSet = allSets.reduce((best, s) =>
    ((s.w || 0) > (best.w || 0) ? s : best), { w:0, reps:0 });
  const totalVol = sessions.reduce((a,s) => a + s.volume, 0);
  const totalSessions = sessions.length;

  if (isCardio) {
    const totalMin = sessions.reduce((a,s) => a + Math.round(s.totalDuration / 60), 0);
    const totalKm = sessions.reduce((a,s) => a + s.totalDistance, 0);
    const maxMin = Math.max(...sessions.map(s => Math.round(s.totalDuration / 60)));
    $('#progressStats').innerHTML = `
      <div class="pstat"><span>Mejor sesión</span><b>${maxMin} min</b></div>
      <div class="pstat"><span>Tiempo total</span><b>${totalMin} min</b></div>
      <div class="pstat"><span>Distancia total</span><b>${totalKm.toFixed(1)} km</b></div>
      <div class="pstat"><span>Sesiones</span><b>${totalSessions}</b></div>
    `;
  } else {
    $('#progressStats').innerHTML = `
      <div class="pstat"><span>PR estimado</span><b>${kgToDisplay(best1RM)} ${unit}</b></div>
      <div class="pstat"><span>Mejor serie</span><b>${kgToDisplay(bestSet.w || 0)} ${unit} × ${bestSet.reps || 0}</b></div>
      <div class="pstat"><span>Volumen total</span><b>${(kgToDisplay(totalVol)/1000).toFixed(1)} t</b></div>
      <div class="pstat"><span>Sesiones</span><b>${totalSessions}</b></div>
    `;
  }

  const points = sessions.map(s => ({
    x: s.date,
    y: isCardio
      ? (state.progressMode === '1rm' ? Math.round(s.totalDuration / 60) : s.totalDistance)
      : (state.progressMode === '1rm' ? kgToDisplay(s.best1RM) : kgToDisplay(s.volume))
  }));
  const chartUnit = isCardio
    ? (state.progressMode === '1rm' ? 'min' : 'km')
    : (state.progressMode === '1rm' ? unit : `${unit}·rep`);
  const color = state.progressMode === '1rm' ? state.settings.accent : '#ff9f4a';

  const toggleLabels = isCardio
    ? ['Minutos', 'Distancia']
    : ['1RM estimado', 'Volumen'];
  $$('.toggle').forEach((t, i) => {
    t.textContent = toggleLabels[i];
    t.dataset.mode = i === 0 ? '1rm' : 'volume';
  });

  $('#progressChart').innerHTML = points.length >= 2
    ? drawLineChart(points, { color, unit: chartUnit, height: 260 })
    : '<div class="empty" style="padding:20px 0">Necesitas 2+ sesiones para ver la gráfica.</div>';

  const recent = [...sessions].reverse().slice(0,5);
  $('#progressList').innerHTML = recent.map(s => {
    const sets = s.block.sets.map(x => {
      if (isCardio) return `${Math.round((x.duration_sec || 0) / 60)}min${x.distance_km ? `/${x.distance_km}km` : ''}`;
      return x.duration_sec ? `${x.duration_sec}s` : `${kgToDisplay(x.w || 0)}×${x.reps || 0}`;
    }).join(' · ');
    const isPR = !isCardio && Math.abs(s.best1RM - best1RM) < 0.01;
    return `
      <div class="hist-set">
        <span class="statline">${fmtDate(s.date)}</span>
        <span class="hs-val" style="flex:1">${sets}</span>
        ${!isCardio ? `<span class="hs-rpe">1RM ${kgToDisplay(s.best1RM)}</span>` : ''}
        ${isPR ? '<span class="tag">PR</span>' : ''}
        <button class="secondary" style="padding:6px 10px;min-height:32px" data-rep-date="${s.date}">↻</button>
      </div>`;
  }).join('');

  $$('#progressList [data-rep-date]').forEach(b => {
    b.onclick = () => {
      const date = b.dataset.repDate;
      const w = state.db.workouts.find(x => x.date === date);
      if (!w) return;
      loadWorkoutIntoLog(w);
    };
  });

  $$('.toggle').forEach(t => {
    t.classList.toggle('active', t.dataset.mode === state.progressMode);
    t.onclick = () => {
      state.progressMode = t.dataset.mode;
      renderProgressExercise();
    };
  });
}



// =========================================================
// Modal genérico
// =========================================================

// =========================================================
// Modal de rutina (crear / editar)
// =========================================================
$('#newRoutine').onclick = () => openRoutineModal();

function openRoutineModal(existing = null, index = -1) {
  const isEdit = !!existing;
  const initialEx = isEdit
    ? existing.ex.map(e => typeof e === 'string' ? e : e.name)
    : [];

  modal(
    isEdit ? 'Editar rutina' : 'Nueva rutina',
    `<div class="form">
       <label class="muted">Nombre</label>
       <input id="rtName" class="input" placeholder="Ej. Upper A" value="${esc(existing?.name || '')}" autocomplete="off">

       <label class="muted">Ejercicios <span id="rtCount" class="muted" style="font-weight:400"></span></label>
       <div id="rtList" class="routine-builder"></div>

       <div class="rt-add">
         <input id="rtSearch" class="input" placeholder="Buscar ejercicio para añadir..." autocomplete="off">
         <div id="rtResults" class="rt-results hidden"></div>
       </div>

       <div class="actions" style="margin-top:6px">
         <button class="secondary" id="cancelRt" type="button">Cancelar</button>
         <button class="primary" id="ok" type="button">${isEdit ? 'Guardar cambios' : 'Crear rutina'}</button>
       </div>
     </div>`,
    () => {
      const localState = [...initialEx];

      const renderBuilder = () => {
        const list = $('#rtList');
        if (!localState.length) {
          list.innerHTML = '<div class="empty" style="padding:14px 0;font-size:13px">Aún no has añadido ejercicios.</div>';
        } else {
          list.innerHTML = localState.map((name, i) => {
            const ex = findExercise(name);
            return `
              <div class="rt-item" data-idx="${i}">
                <span class="rt-num">${i + 1}</span>
                <span class="rt-name">${esc(name)}</span>
                ${ex?.muscle_group ? `<span class="tag">${esc(ex.muscle_group)}</span>` : ''}
                <div class="rt-item-actions">
                  <button class="rt-move" data-dir="up" data-idx="${i}" ${i === 0 ? 'disabled' : ''} title="Subir">▲</button>
                  <button class="rt-move" data-dir="down" data-idx="${i}" ${i === localState.length - 1 ? 'disabled' : ''} title="Bajar">▼</button>
                  <button class="danger rt-remove" data-idx="${i}" title="Quitar">×</button>
                </div>
              </div>`;
          }).join('');
        }
        $('#rtCount').textContent = localState.length ? `(${localState.length})` : '';

        $$('#rtList .rt-move').forEach(btn => {
          btn.onclick = () => {
            const i = +btn.dataset.idx;
            const dir = btn.dataset.dir;
            const j = dir === 'up' ? i - 1 : i + 1;
            if (j < 0 || j >= localState.length) return;
            [localState[i], localState[j]] = [localState[j], localState[i]];
            renderBuilder();
          };
        });
        $$('#rtList .rt-remove').forEach(btn => {
          btn.onclick = () => {
            localState.splice(+btn.dataset.idx, 1);
            renderBuilder();
          };
        });
      };

      const renderResults = (query) => {
        const q = query.trim().toLowerCase();
        const results = $('#rtResults');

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

        $$('#rtResults .rt-result').forEach(btn => {
          btn.onclick = () => {
            const name = btn.dataset.name;
            if (!localState.includes(name)) localState.push(name);
            $('#rtSearch').value = '';
            renderResults('');
            renderBuilder();
            $('#rtSearch').focus();
          };
        });
      };

      $('#rtSearch').oninput = (e) => renderResults(e.target.value);
      $('#rtSearch').onfocus = (e) => renderResults(e.target.value);

      $('#cancelRt').onclick = () => $('#modal').classList.add('hidden');

      $('#ok').onclick = async () => {
        const name = $('#rtName').value.trim();
        if (!name) return alert('Ponle un nombre a la rutina.');
        if (!localState.length) return alert('Añade al menos un ejercicio.');

        try {
          if (USE_SUPABASE) {
            if (isEdit) {
              await SB.updateRoutine(existing.id, name, localState, state.db.exercises);
            } else {
              await SB.addRoutine(name, localState, state.db.exercises);
            }
          } else {
            if (isEdit) {
              state.db.routines[index].name = name;
              state.db.routines[index].ex = localState;
            } else {
              state.db.routines.push({ name, ex: localState });
            }
            saveLocal();
          }
          $('#modal').classList.add('hidden');
          await refresh();
        } catch (e) { alert('Error: ' + e.message); }
      };

      renderBuilder();
      setTimeout(() => $('#rtName').focus(), 100);
    }
  );
}

// =========================================================
// Modal de ejercicio (crear / editar)
// =========================================================
function openExerciseModal(existing = null, index = -1) {
  const isEdit = !!existing;
  const muscles = ['Pecho','Espalda','Hombros','Bíceps','Tríceps','Piernas','Glúteos','Core','Cardio','Otro'];

  modal(
    isEdit ? 'Editar ejercicio' : 'Nuevo ejercicio',
    `<div class="form">
       <label class="muted">Nombre</label>
       <input id="exName" class="input" placeholder="Ej. Press banca" value="${esc(existing?.name || '')}">

       <label class="muted">Grupo muscular</label>
       <input id="exMuscle" class="input" list="muscleList" placeholder="Ej. Pecho" value="${esc(existing?.muscle_group || '')}">
       <datalist id="muscleList">${muscles.map(m => `<option value="${m}">`).join('')}</datalist>

       <label class="muted">Tipo de registro</label>
       <select id="exType" class="input">
         <option value="weight" ${existing?.type === 'weight' ? 'selected' : ''}>Peso × reps</option>
         <option value="reps"   ${existing?.type === 'reps'   ? 'selected' : ''}>Solo reps</option>
         <option value="time"   ${existing?.type === 'time'   ? 'selected' : ''}>Por tiempo (seg)</option>
         <option value="cardio" ${existing?.type === 'cardio' ? 'selected' : ''}>Cardio (min + km)</option>
       </select>

       <label class="muted">Notas (opcional)</label>
       <input id="exNotes" class="input" placeholder="Técnica, tempo, etc." value="${esc(existing?.notes || '')}">

       <button class="primary" id="ok">${isEdit ? 'Guardar cambios' : 'Crear ejercicio'}</button>
     </div>`,
    () => {
      $('#ok').onclick = async () => {
        const payload = {
          name: $('#exName').value.trim(),
          muscle_group: $('#exMuscle').value.trim(),
          type: $('#exType').value,
          notes: $('#exNotes').value.trim()
        };
        if (!payload.name) return;
        try {
          if (USE_SUPABASE) {
            if (isEdit) await SB.updateExercise(existing.id, payload);
            else await SB.addExercise(payload);
          } else {
            if (isEdit) Object.assign(state.db.exercises[index], payload);
            else if (!state.db.exercises.some(e => e.name.toLowerCase() === payload.name.toLowerCase()))
              state.db.exercises.push({ id: Date.now(), ...payload });
            saveLocal();
          }
          $('#modal').classList.add('hidden');
          await refresh();
        } catch (e) { alert('Error: ' + e.message); }
      };
    }
  );
}
$('#newExercise').onclick = () => openExerciseModal();

// =========================================================
// Auth UI
// =========================================================
function showAuthScreen() {
  $('#auth').classList.remove('hidden');
  $('.app').style.display = 'none';
}
function hideAuthScreen() {
  $('#auth').classList.add('hidden');
  $('.app').style.display = '';
}
function updateUserBadge() {
  const email = state.session?.user?.email || '';
  $('#userEmail').textContent = email;
  $('#logoutBtn').style.display = state.session ? 'inline-block' : 'none';
}

$('#loginForm').onsubmit = async e => {
  e.preventDefault();
  const email = $('#authEmail').value.trim();
  const password = $('#authPassword').value;
  const isSignup = $('#authMode').textContent.includes('Crear');
  $('#authMsg').textContent = '';
  try {
    if (isSignup) await SB.signUp(email, password, email.split('@')[0]);
    else await SB.signIn(email, password);
    $('#authMsg').textContent = isSignup ? 'Revisa tu correo si se requiere confirmación.' : '';
  } catch (e) {
    $('#authMsg').textContent = 'Error: ' + e.message;
  }
};
$('#toggleAuth').onclick = () => {
  const t = $('#authMode');
  t.textContent = t.textContent.includes('Crear') ? 'Iniciar sesión' : 'Crear cuenta';
  $('#authSubmit').textContent = t.textContent;
};
$('#logoutBtn').onclick = async () => { await SB.signOut(); };

// =========================================================
// Auto-guardado del borrador
// =========================================================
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

// =========================================================
// Init
// =========================================================
function renderAll() {
  renderDashboard();
  renderRoutines();
  renderExercises();
  if ($('#progress').classList.contains('active')) renderProgress();
  if ($('#workout').classList.contains('active')) updateWorkoutSummary();
  updateCalcFab();
}

function hideSplash() {
  const s = $('#splash');
  if (s) {
    s.classList.add('hidden');
    setTimeout(() => s.remove(), 400);
  }
}

(async function init() {
  initUI();

  initNav({
    onPageChange: (page, opts = {}) => {
      if (page === 'progress') renderProgress();
      if (page === 'workout') checkDraftBanner();
      else hideDraftBanner();
      if (opts.rerenderAll) {
        renderAll();
        if (page === 'progress') renderProgress();
      }
    }
  });

  initCalculator();

  initHistory({
    onRepeatWorkout: loadWorkoutIntoLog,
    onDataChanged: refresh
  });

  initExercises({
    onDataChanged: refresh
  });

  initRoutines({
    onDataChanged: refresh,
    onUseRoutine: (routine) => {
      nav('workout');
      $('#exerciseLog').innerHTML = '';
      $('#workoutName').value = routine.name + ' — ' + fmtDate(new Date());
      routine.ex.forEach(ex => {
        const name = typeof ex === 'string' ? ex : ex.name;
        addExerciseRow(name, { prefill: true });
      });
    }
  });

  const logEl = $('#exerciseLog');
  if (logEl) draftObserver.observe(logEl, { childList: true, subtree: true });

  if (!USE_SUPABASE) {
    state.settings = loadLocalSettings();
  }
  applyAllSettings();

  const splashStart = Date.now();
  const finishInit = () => {
    const elapsed = Date.now() - splashStart;
    const wait = Math.max(0, 500 - elapsed);
    setTimeout(hideSplash, wait);
  };

  if (!USE_SUPABASE) {
    state.db = loadLocal();
    hideAuthScreen();
    updateUserBadge();
    renderAll();
    nav('dashboard');
    finishInit();
    return;
  }

  SB.onAuthChange(async (s) => {
    state.session = s;
    updateUserBadge();
    if (s) {
      hideAuthScreen();
      try {
        await refresh();
        applyAllSettings();
        nav('dashboard');
      } catch (e) { console.error(e); }
    } else {
      showAuthScreen();
    }
  });

  state.session = await SB.getSession();
  if (state.session) {
    hideAuthScreen();
    await refresh();
    applyAllSettings();
    nav('dashboard');
    finishInit();
  } else {
    showAuthScreen();
    finishInit();
  }
})();
