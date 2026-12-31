// =========================================================
// js/features/workout/draft.js
// Autosave del entreno activo. Sin banners, sin prompts.
// Se carga automáticamente al arrancar o al entrar a Entrenar.
// =========================================================
import { $, $$, fmtDate, findExerciseByName, displayToKg } from '../../core/utils.js';
import { state } from '../../core/state.js';

const DRAFT_KEY = 'gymtrack_draft_v2';

let _addExerciseRow = null;
let _setRowHtml = null;
let _bindSetEvents = null;
let _renumberSets = null;
let _updateSummary = null;
let _startedAt = null;   // ms; cuándo empezó el entreno activo
let _pausedMs = 0;       // ms acumulados en pausa (no cuentan en la duración)
let _pausedAt = null;    // ms; desde cuándo está en pausa (null = corriendo)
let _lastSets = null;    // (name) => series de la última sesión, para "Anterior"

// Hora de inicio del entreno activo (para el reloj y la duración guardada).
export function getStartedAt() { return _startedAt; }
export function startSession(ts = Date.now()) { _startedAt = ts; _pausedMs = 0; _pausedAt = null; }

// Pausa del entreno completo: el reloj se detiene y la duración guardada
// no cuenta el tiempo en pausa.
export function isPaused() { return _pausedAt != null; }
export function pauseSession() {
  if (!_startedAt || _pausedAt != null) return;
  _pausedAt = Date.now();
}
export function resumeSession() {
  if (_pausedAt == null) return;
  _pausedMs += Math.max(0, Date.now() - _pausedAt);
  _pausedAt = null;
}
// Tiempo de entreno sin contar las pausas.
export function getElapsedMs() {
  if (!_startedAt) return 0;
  const now = _pausedAt != null ? _pausedAt : Date.now();
  return Math.max(0, now - _startedAt - _pausedMs);
}

function _findExercise(name) {
  return findExerciseByName(name);
}

function _currentUserId() {
  return state.session?.user?.id || null;
}

export function initDraft({ addExerciseRow, setRowHtml, bindSetEvents, renumberSets, updateSummary, lastSets } = {}) {
  _lastSets = lastSets || null;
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
        const kind = r.dataset.kind || '';   // calentamiento, drop, al fallo
        // Con plan se guardan también las series vacías, para que cada una
        // conserve su posición (y lo que toca en ella) al restaurar.
        if (w || durSec || durMin || reps || done || kind || c.dataset.targets) {
          sets.push(kind ? { w, durSec, durMin, dist, reps, done, kind } : { w, durSec, durMin, dist, reps, done });
        }
      });
      if (!name) return;
      const block = { name, type, notes, sets };
      // Lo que toca según el plan, para no perderlo si se cierra la app.
      if (c.dataset.targets) {
        try { block.targets = JSON.parse(c.dataset.targets); } catch {}
      }
      if (c.dataset.planInfo) block.planInfo = c.dataset.planInfo;
      blocks.push(block);
    });

    if (!blocks.length) {
      localStorage.removeItem(DRAFT_KEY);
      return;
    }

    if (!_startedAt) _startedAt = Date.now();
    localStorage.setItem(DRAFT_KEY, JSON.stringify({
      userId: _currentUserId(),
      startedAt: new Date(_startedAt).toISOString(),
      pausedMs: _pausedMs,
      pausedAt: _pausedAt ? new Date(_pausedAt).toISOString() : null,
      name: $('#workoutTitle').value || '',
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
  _startedAt = null;
  _pausedMs = 0;
  _pausedAt = null;
  // Avisar al panel: el entreno terminó (guardado, descartado o nuevo),
  // así corta el descanso y su alarma.
  try { document.dispatchEvent(new CustomEvent('gymtrack:workout-cleared')); } catch {}
}

// ---------------------------------------------------------
// Restaurar
// ---------------------------------------------------------
export function restoreDraft(draft) {
  if (!draft || !draft.blocks?.length) return false;

  $('#workoutTitle').value = draft.name || ('Entrenamiento ' + fmtDate(new Date()));
  _startedAt = Date.parse(draft.startedAt || draft.savedAt) || Date.now();
  _pausedMs = +draft.pausedMs || 0;
  _pausedAt = draft.pausedAt ? (Date.parse(draft.pausedAt) || null) : null;
  $('#exerciseLog').innerHTML = '';

  draft.blocks.forEach(block => {
    const targets = Array.isArray(block.targets) && block.targets.length ? block.targets : null;
    _addExerciseRow(block.name, targets
      ? { prefill: false, targets, planInfo: block.planInfo }
      : { prefill: false, planInfo: block.planInfo });
    const card = [...$$('#exerciseLog .exercise-card')].pop();
    if (!card) return;
    const ex = _findExercise(block.name);
    const notesInput = card.querySelector('.exercise-notes');
    if (notesInput && block.notes) notesInput.value = block.notes;

    // Recuperar la columna "Anterior" (antes se perdía al restaurar).
    const prev = _lastSets ? _lastSets(ex ? ex.name : block.name) : null;
    const setsContainer = card.querySelector('.sets');
    // Con plan o series puestas en la rutina se guardan también las vacías:
    // se rehacen las mismas filas (si quitaste o agregaste alguna, queda así).
    const n = block.sets.length || (targets ? targets.length : 0);
    const tgFor = i => targets ? (targets[i] || targets[targets.length - 1]) : null;
    setsContainer.innerHTML = Array.from({ length: n }, (_, i) => {
      const s = block.sets[i] || { w: '', reps: '', durSec: '', durMin: '', dist: '' };
      return _setRowHtml({
        // El borrador guarda lo escrito (kg o lb); la fila espera kg.
        w: s.w !== '' ? displayToKg(+String(s.w).replace(',', '.')) : 0,
        reps: s.reps !== '' ? +s.reps : '',
        duration_sec: s.durMin ? (+s.durMin) * 60 : (s.durSec ? +s.durSec : null),
        distance_km: s.dist !== '' ? +s.dist : null,
        note: '',
        kind: s.kind
      }, ex?.type, prev ? prev[i] : null, tgFor(i));
    }).join('') || _setRowHtml({}, ex?.type, prev ? prev[0] : null);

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
