// =========================================================
// js/features/progress/measurements.js
// Medidas corporales: modal de registro por zona general.
// =========================================================
import { $, esc, todayLocalISO } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { saveLocal } from '../../core/persistence.js';
import { GENERAL_ZONES } from '../body/general-zones.js';
import { USE_SUPABASE } from '../../../config.js';
import * as SB from '../../../supabase-client.js';

let _onDataChanged = null;

export function initMeasurements({ onDataChanged } = {}) {
  _onDataChanged = onDataChanged || null;
}

// ---------------------------------------------------------
// Etiquetas de las medidas
// ---------------------------------------------------------
const MEASURE_LABELS = {
  neck: 'Cuello',
  shoulders: 'Hombros',
  chest: 'Pecho',
  abdomen: 'Abdomen',
  waist: 'Cintura',
  hips: 'Cadera',
  biceps_l: 'Bíceps izq.',
  biceps_r: 'Bíceps der.',
  forearm_l: 'Antebrazo izq.',
  forearm_r: 'Antebrazo der.',
  thigh_l: 'Muslo izq.',
  thigh_r: 'Muslo der.',
  calf_l: 'Pantorrilla izq.',
  calf_r: 'Pantorrilla der.'
};

export function measureLabel(key) {
  return MEASURE_LABELS[key] || key;
}

export function isGeneralZoneMeasurable(generalZoneId) {
  return (GENERAL_ZONES[generalZoneId]?.measure || []).length > 0;
}

export function lastMeasureValue(measureKey) {
  const sorted = [...state.db.body_measurements]
    .filter(m => m[measureKey] != null)
    .sort((a,b) => b.date.localeCompare(a.date));
  return sorted[0]?.[measureKey] ?? null;
}

// ---------------------------------------------------------
// Abre el modal para registrar medida de una zona general
// ---------------------------------------------------------
export function openMeasureInput(generalZoneId, onSaved) {
  const zoneDef = GENERAL_ZONES[generalZoneId];
  if (!zoneDef || !zoneDef.measure.length) return;

  const today = todayLocalISO();
  const existing = state.db.body_measurements.find(m => m.date === today) || {};

  const inputsHtml = zoneDef.measure.map(key => {
    const last = lastMeasureValue(key);
    const current = existing[key] ?? last ?? '';
    return `
      <div class="form-row">
        <label class="muted">${esc(measureLabel(key))}</label>
        <input class="input measure-input" data-key="${key}" type="number" step="0.1" inputmode="decimal" value="${current}" placeholder="cm">
      </div>`;
  }).join('');

  const modalEl = document.createElement('div');
  modalEl.className = 'measure-modal';
  modalEl.style.zIndex = '200';
  modalEl.innerHTML = `
    <div class="measure-modal-box">
      <div class="panel-head">
        <h2>${esc(zoneDef.label)}</h2>
        <button class="close" type="button" data-close>×</button>
      </div>
      <div class="form">
        <label class="muted">Fecha</label>
        <input id="mmDate" class="input" type="date" value="${today}">
        ${inputsHtml}
        <button class="primary" id="mmSave" type="button">Guardar</button>
      </div>
    </div>`;
  document.body.appendChild(modalEl);

  modalEl.querySelector('[data-close]').onclick = () => modalEl.remove();
  modalEl.onclick = e => { if (e.target === modalEl) modalEl.remove(); };

  modalEl.querySelector('#mmSave').onclick = async () => {
    const date = modalEl.querySelector('#mmDate').value || today;
    const existingRow = state.db.body_measurements.find(m => m.date === date) || {};
    const patch = { ...existingRow, date };

    modalEl.querySelectorAll('.measure-input').forEach(inp => {
      const v = inp.value.trim();
      patch[inp.dataset.key] = v === '' ? null : +v;
    });

    try {
      if (USE_SUPABASE) {
        await SB.upsertMeasurement(date, patch);
      } else {
        const idx = state.db.body_measurements.findIndex(m => m.date === date);
        if (idx >= 0) Object.assign(state.db.body_measurements[idx], patch);
        else state.db.body_measurements.push({ id: Date.now(), ...patch });
        saveLocal();
      }
      modalEl.remove();
      if (_onDataChanged) await _onDataChanged();
      if (onSaved) onSaved();
    } catch (e) { alert('Error: ' + e.message); }
  };
}
