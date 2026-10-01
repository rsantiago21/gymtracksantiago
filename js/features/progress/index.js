// =========================================================
// js/features/progress/index.js
// Progreso: silueta interactiva + peso corporal.
// =========================================================
import { $, esc, fmtDate, kgToDisplay, unitLabel, todayLocalISO } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { saveLocal } from '../../core/persistence.js';
import { drawLineChart } from '../../charts/line.js';
import { renderBodyweightCard } from './bodyweight.js';
import { initMeasurements } from './measurements.js';
import { initProfile, openProfileModal } from './profile.js';
import { renderSilhouette } from '../body/silhouette.js';
import { openZoneModal } from '../body/zone-modal.js';
import { USE_SUPABASE } from '../../../config.js';
import * as SB from '../../../supabase-client.js';

let _onDataChanged = null;
let _onRepeatWorkout = null;
let progressView = 'front';

export function initProgress({ onDataChanged, onRepeatWorkout } = {}) {
  _onDataChanged = onDataChanged || null;
  _onRepeatWorkout = onRepeatWorkout || null;

  initMeasurements({ onDataChanged });
  initProfile({ onDataChanged });

  $('#openProfile').onclick = () => openProfileModal();
  $('#openAddWeight').onclick = () => openAddWeightModal();
  $('#openGoalWeight').onclick = () => openGoalWeightModal();
}

export function renderProgress() {
  renderSilhouetteProgress();
  renderBodyweightCard(_onDataChanged);
}

// =========================================================
// Silueta interactiva
// =========================================================
function renderSilhouetteProgress() {
  const container = document.getElementById('progressSilhouette');
  if (!container) return;

  renderSilhouette(container, {
    view: progressView,
    mode: 'picker',
    onZoneTap: (zoneId, pieceLabel) => openZoneModal(zoneId, pieceLabel),
    onViewChange: (v) => {
      progressView = v;
      renderSilhouetteProgress();
    }
  });
}

// =========================================================
// Modal: añadir peso
// =========================================================
function openAddWeightModal() {
  const today = todayLocalISO();
  const existing = state.db.bodyweight.find(b => b.date === today) || {};

  const modal = document.createElement('div');
  modal.className = 'measure-modal';
  modal.innerHTML = `
    <div class="measure-modal-box">
      <div class="panel-head">
        <h2>Añadir peso</h2>
        <button class="close" type="button" data-close>×</button>
      </div>
      <div class="form">
        <label class="muted">Fecha</label>
        <input id="awDate" class="input" type="date" value="${today}">
        <label class="muted">Peso (kg)</label>
        <input id="awWeight" class="input" type="number" step="0.1" inputmode="decimal" value="${existing.weight ?? ''}">
        <label class="muted">% grasa (opcional)</label>
        <input id="awFat" class="input" type="number" step="0.1" inputmode="decimal" value="${existing.body_fat_pct ?? ''}">
        <button class="primary" id="awSave" type="button">Guardar</button>
      </div>
    </div>`;
  document.body.appendChild(modal);

  modal.querySelector('[data-close]').onclick = () => modal.remove();
  modal.onclick = e => { if (e.target === modal) modal.remove(); };

  modal.querySelector('#awSave').onclick = async () => {
    const date = modal.querySelector('#awDate').value || today;
    const weight = +modal.querySelector('#awWeight').value;
    const fatRaw = modal.querySelector('#awFat').value.trim();
    const fat = fatRaw === '' ? null : +fatRaw;
    if (!weight) return;

    try {
      if (USE_SUPABASE) {
        await SB.upsertBodyweight(weight, date, fat);
      } else {
        const idx = state.db.bodyweight.findIndex(b => b.date === date);
        const row = { id: idx >= 0 ? state.db.bodyweight[idx].id : Date.now(), weight, body_fat_pct: fat, date, note: '' };
        if (idx >= 0) state.db.bodyweight[idx] = row;
        else state.db.bodyweight.push(row);
        saveLocal();
      }
      modal.remove();
      if (_onDataChanged) await _onDataChanged();
    } catch (e) { alert('Error: ' + e.message); }
  };
}

// =========================================================
// Modal: peso meta
// =========================================================
function openGoalWeightModal() {
  const g = state.db.userGoals || {};

  const modal = document.createElement('div');
  modal.className = 'measure-modal';
  modal.innerHTML = `
    <div class="measure-modal-box">
      <div class="panel-head">
        <h2>Peso meta</h2>
        <button class="close" type="button" data-close>×</button>
      </div>
      <div class="form">
        <label class="muted">Peso objetivo (kg)</label>
        <input id="gwWeight" class="input" type="number" step="0.1" inputmode="decimal" value="${g.target_weight_kg ?? ''}">
        <label class="muted">% grasa objetivo (opcional)</label>
        <input id="gwFat" class="input" type="number" step="0.1" inputmode="decimal" value="${g.target_body_fat_pct ?? ''}">
        <button class="primary" id="gwSave" type="button">Guardar</button>
      </div>
    </div>`;
  document.body.appendChild(modal);

  modal.querySelector('[data-close]').onclick = () => modal.remove();
  modal.onclick = e => { if (e.target === modal) modal.remove(); };

  modal.querySelector('#gwSave').onclick = async () => {
    const weightRaw = modal.querySelector('#gwWeight').value.trim();
    const fatRaw = modal.querySelector('#gwFat').value.trim();
    const weight = weightRaw === '' ? null : +weightRaw;
    const fat = fatRaw === '' ? null : +fatRaw;

    try {
      if (USE_SUPABASE) {
        await SB.upsertGoals(weight, fat);
      } else {
        state.db.userGoals = { target_weight_kg: weight, target_body_fat_pct: fat };
        saveLocal();
      }
      modal.remove();
      if (_onDataChanged) await _onDataChanged();
    } catch (e) { alert('Error: ' + e.message); }
  };
}
