// =========================================================
// js/features/body/muscle-sheet.js
// Sheet de selección de ejercicios por zona muscular.
// Reutilizable: callback configurable al elegir un ejercicio.
// =========================================================
import { enableExerciseInfo } from '../workout/exercise-info.js';
import { $, esc } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { renderSilhouette } from './silhouette.js';
import { LEGACY_GROUP_TO_ZONES, zoneLabel } from './muscle-map.js';

let _onPick = null;
let _onZone = null;      // si está, tocar un músculo avisa la zona en vez de abrir la lista
let _pickerView = 'front';

// ---------------------------------------------------------
// Abre el modal con la silueta
// ---------------------------------------------------------
export function openMusclePicker({ onPick } = {}) {
  _onPick = onPick || null;
  _onZone = null;

  const modal = $('#musclePickerModal');
  if (!modal) return;
  modal.classList.remove('hidden');

  renderPickerSilhouette();
}

function renderPickerSilhouette() {
  const container = document.getElementById('musclePickerModalSilhouette');
  if (!container) return;

  renderSilhouette(container, {
    view: _pickerView,
    mode: 'picker',
    activeZones: [],
    onZoneTap: (zoneId, pieceLabel) => {
      if (_onZone) {
        const cb = _onZone;
        _onZone = null;
        $('#musclePickerModal')?.classList.add('hidden');
        cb(zoneId, pieceLabel || zoneLabel(zoneId));
        return;
      }
      openMuscleSheetForZone(zoneId, pieceLabel);
    },
    onViewChange: (v) => {
      _pickerView = v;
      renderPickerSilhouette();
    }
  });
}

// ---------------------------------------------------------
// Silueta para filtrar: tocar un músculo devuelve su zona (selector de ejercicios)
// ---------------------------------------------------------
export function openMuscleZonePicker({ onZone } = {}) {
  const modal = $('#musclePickerModal');
  if (!modal) return;
  _onPick = null;
  _onZone = onZone || null;
  modal.classList.remove('hidden');
  renderPickerSilhouette();
}

// Nombres de los ejercicios que trabajan una zona (y su zona hermana)
export function zoneExerciseNames(zoneId) {
  const allEx = state.db.exercises || [];
  const anatomy = state.db.exerciseAnatomy || [];
  const hits = allEx.filter(ex => {
    const rows = anatomy.filter(a => a.exercise_id === ex.id);
    if (rows.length) return rows.some(a => a.zone_id === zoneId);
    return (LEGACY_GROUP_TO_ZONES[ex.muscle_group] || []).includes(zoneId);
  });
  return [...new Set([...hits, ...getSiblingZones(zoneId)].map(ex => ex.name))];
}

// ---------------------------------------------------------
// Abre directo la lista de ejercicios de una zona (silueta fija)
// ---------------------------------------------------------
export function openZoneExercises(zoneId, label, onPick) {
  _onPick = onPick || null;
  openMuscleSheetForZone(zoneId, label);
}

// ---------------------------------------------------------
// Sheet con los ejercicios de esa zona
// ---------------------------------------------------------
function openMuscleSheetForZone(zoneId, pieceLabel) {
  const title = pieceLabel || zoneLabel(zoneId);
  $('#muscleSheetTitle').textContent = title;

  const allEx = state.db.exercises || [];
  const anatomy = state.db.exerciseAnatomy || [];

  const direct = allEx.filter(ex => {
    const rows = anatomy.filter(a => a.exercise_id === ex.id);
    if (rows.length) return rows.some(a => a.zone_id === zoneId);
    const legacyZones = LEGACY_GROUP_TO_ZONES[ex.muscle_group] || [];
    return legacyZones.includes(zoneId);
  });

  const siblings = getSiblingZones(zoneId);
  const body = $('#muscleSheetBody');

  if (!direct.length && !siblings.length) {
    body.innerHTML = `<div class="empty">No hay ejercicios para esta zona todavía.</div>`;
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
  if (!body.dataset.lp) { body.dataset.lp = '1'; enableExerciseInfo(body, '.muscle-ex-item'); }

  body.querySelectorAll('.muscle-ex-item').forEach(item => {
    item.onclick = () => {
      const name = item.dataset.name;
      if (_onPick) _onPick(name);
      $('#muscleSheet').classList.add('hidden');
      $('#musclePickerModal')?.classList.add('hidden');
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
        </div>
      </div>
      <span class="muscle-ex-action">＋</span>
    </button>`;
}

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

// ---------------------------------------------------------
// Cerrar
// ---------------------------------------------------------
export function closeMusclePicker() {
  $('#musclePickerModal')?.classList.add('hidden');
  $('#muscleSheet')?.classList.add('hidden');
}

// ---------------------------------------------------------
// Init: engancha los botones de cerrar
// ---------------------------------------------------------
export function initMusclePicker() {
  const modal = $('#musclePickerModal');
  if (!modal) return;

  modal.querySelectorAll('[data-close-muscle-picker]').forEach(el => {
    el.onclick = () => modal.classList.add('hidden');
  });

  modal.onclick = (e) => {
    if (e.target === modal) modal.classList.add('hidden');
  };

  document.querySelectorAll('[data-close-muscle-sheet]').forEach(el => {
    el.onclick = () => $('#muscleSheet').classList.add('hidden');
  });
}
