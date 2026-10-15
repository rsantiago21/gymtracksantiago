// =========================================================
// js/features/workout/draft.js
// Autosave del entreno activo. Sin banners, sin prompts.
// Se carga automáticamente al arrancar o al entrar a Entrenar.
// =========================================================
import { $, $$, fmtDate } from '../../core/utils.js';
import { state } from '../../core/state.js';

const DRAFT_KEY = 'gymtrack_draft_v2';

let _addExerciseRow = null;
let _setRowHtml = null;
let _bindSetEvents = null;
let _renumberSets = null;
let _updateSummary = null;

function _findExercise(name) {
  return state.db.exercises.find(e => e.name.toLowerCase() === name.toLowerCase());
}

function _currentUserId() {
  return state.session?.user?.id || null;
}

export function initDraft({ addExerciseRow, setRowHtml, bindSetEvents, renumberSets, updateSummary } = {}) {
  _addExerciseRow = addExerciseRow;
  _setRowHtml = setRowHtml;
  _bindSetEvents = bindSetEvents;
  _renumberSets = renumberSets;
  _updateSummary = updateSummary;
}

// ---------------------------------------------------------
// Guardar
// ---------------------------------------------------------
export function saveDraft() {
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
      const notes = c.querySelector('.exercise-notes')?.value || '';
      const sets = [];
      c.querySelectorAll('.set-row').forEach(r => {
        const w = r.querySelector('.weight')?.value || '';
        const durSec = r.querySelector('.duration')?.value || '';
        const durMin = r.querySelector('.duration-min')?.value || '';
        const dist = r.querySelector('.distance')?.value || '';
        const reps = r.querySelector('.reps')?.value || '';
        const done = r.classList.contains('done');
        if (w || durSec || durMin || reps || done) {
          sets.push({ w, durSec, durMin, dist, reps, done });
        }
      });
      if (name) blocks.push({ name, type, notes, sets });
    });

    if (!blocks.length) {
      localStorage.removeItem(DRAFT_KEY);
      return;
    }

    localStorage.setItem(DRAFT_KEY, JSON.stringify({
      userId: _currentUserId(),
      name: $('#workoutName').value || '',
      blocks,
      savedAt: new Date().toISOString()
    }));
  } catch (e) {
    console.warn('saveDraft error', e);
  }
}

// ---------------------------------------------------------
// Leer / borrar
// ---------------------------------------------------------
export function getDraft() {
  try {
    const raw = localStorage.getItem(DRAFT_KEY);
    if (!raw) return null;
    const draft = JSON.parse(raw);
    // Si el draft es de otro usuario, ignorar
    if (draft.userId && draft.userId !== _currentUserId()) return null;
    return draft;
  } catch { return null; }
}

export function clearDraft() {
  localStorage.removeItem(DRAFT_KEY);
}

// ---------------------------------------------------------
// Restaurar
// ---------------------------------------------------------
export function restoreDraft(draft) {
  if (!draft || !draft.blocks?.length) return false;

  $('#workoutName').value = draft.name || ('Entrenamiento ' + fmtDate(new Date()));
  $('#exerciseLog').innerHTML = '';

  draft.blocks.forEach(block => {
    _addExerciseRow(block.name, { prefill: false });
    const card = [...$$('#exerciseLog .exercise-card')].pop();
    if (!card) return;
    const ex = _findExercise(block.name);
    const notesInput = card.querySelector('.exercise-notes');
    if (notesInput && block.notes) notesInput.value = block.notes;

    const setsContainer = card.querySelector('.sets');
    setsContainer.innerHTML = block.sets.map(s => _setRowHtml({
      w: s.w !== '' ? +s.w : 0,
      reps: s.reps !== '' ? +s.reps : 0,
      duration_sec: s.durMin ? (+s.durMin) * 60 : (s.durSec ? +s.durSec : null),
      distance_km: s.dist !== '' ? +s.dist : null,
      note: ''
    }, ex?.type)).join('') || _setRowHtml({}, ex?.type);

    const rows = setsContainer.querySelectorAll('.set-row');
    block.sets.forEach((s, i) => {
      if (s.done && rows[i]) rows[i].classList.add('done');
    });

    _bindSetEvents(card);
    _renumberSets(card);
  });

  _updateSummary();
  return true;
}
