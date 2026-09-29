// =========================================================
// js/features/workout/draft.js
// Borrador del workout (auto-save local).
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

export function initDraft({ addExerciseRow, setRowHtml, bindSetEvents, renumberSets, updateSummary } = {}) {
  _addExerciseRow = addExerciseRow;
  _setRowHtml = setRowHtml;
  _bindSetEvents = bindSetEvents;
  _renumberSets = renumberSets;
  _updateSummary = updateSummary;
}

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
      name: $('#workoutName').value || '',
      blocks,
      savedAt: new Date().toISOString()
    }));
  } catch (e) {
    console.warn('saveDraft error', e);
  }
}

export function clearDraft() {
  localStorage.removeItem(DRAFT_KEY);
  hideDraftBanner();
}

export function getDraft() {
  try {
    const raw = localStorage.getItem(DRAFT_KEY);
    return raw ? JSON.parse(raw) : null;
  } catch { return null; }
}

export function restoreDraft(draft) {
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

    // Restaurar estado done
    const rows = setsContainer.querySelectorAll('.set-row');
    block.sets.forEach((s, i) => {
      if (s.done && rows[i]) rows[i].classList.add('done');
    });

    _bindSetEvents(card);
    _renumberSets(card);
  });

  _updateSummary();
  hideDraftBanner();
}

export function showDraftBanner(draft) {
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
  const target = $('#workoutLog') || $('#workout .panel');
  if (target) target.insertBefore(banner, target.firstChild);

  $('#draftRestore').onclick = () => restoreDraft(draft);
  $('#draftDiscard').onclick = () => {
    if (confirm('¿Descartar el borrador? Se perderá lo que tenías.')) clearDraft();
  };
}

export function hideDraftBanner() {
  const b = $('#draftBanner');
  if (b) b.remove();
}

export function checkDraftBanner() {
  const draft = getDraft();
  if (!draft || !draft.blocks?.length) {
    hideDraftBanner();
    return;
  }
  showDraftBanner(draft);
}
