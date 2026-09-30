// =========================================================
// js/features/progress/measurements.js
// Medidas corporales: expone openMeasureInput(zoneId)
// para abrir el modal de registro de medida de una zona.
// =========================================================
import { $, esc, todayLocalISO } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { saveLocal } from '../../core/persistence.js';
import { ZONES } from '../body/muscle-map.js';
import { USE_SUPABASE } from '../../../config.js';
import * as SB from '../../../supabase-client.js';

let _onDataChanged = null;

export function initMeasurements({ onDataChanged } = {}) {
  _onDataChanged = onDataChanged || null;
}

// ---------------------------------------------------------
// Mapeo zona → campos de body_measurements
// ---------------------------------------------------------
const ZONE_MEASURE_FIELDS = {
  neck:              [{ key:'neck',       label:'Cuello',   side:null }],
  front_delts:       [{ key:'shoulders',  label:'Hombros',  side:null }],
  chest:             [{ key:'chest',      label:'Pecho',    side:null }],
  abs:               [{ key:'abdomen',    label:'Abdomen',  side:null }],
  obliques:          [{ key:'waist',      label:'Cintura',  side:null }],
  glutes:            [{ key:'hips',       label:'Cadera',   side:null }],
  biceps_long:       [
    { key:'biceps_l', label:'Bíceps izquierdo', side:'l' },
    { key:'biceps_r', label:'Bíceps derecho',   side:'r' }
  ],
  forearm_flexors:   [
    { key:'forearm_l', label:'Antebrazo izquierdo', side:'l' },
    { key:'forearm_r', label:'Antebrazo derecho',   side:'r' }
  ],
  forearm_extensors: [
    { key:'forearm_l', label:'Antebrazo izquierdo', side:'l' },
    { key:'forearm_r', label:'Antebrazo derecho',   side:'r' }
  ],
  quads:             [
    { key:'thigh_l', label:'Muslo izquierdo', side:'l' },
    { key:'thigh_r', label:'Muslo derecho',   side:'r' }
  ],
  hamstrings:        [
    { key:'thigh_l', label:'Muslo izquierdo', side:'l' },
    { key:'thigh_r', label:'Muslo derecho',   side:'r' }
  ],
  calves:            [
    { key:'calf_l', label:'Pantorrilla izquierda', side:'l' },
    { key:'calf_r', label:'Pantorrilla derecha',   side:'r' }
  ]
};

export function isZoneMeasurable(zoneId) {
  return !!ZONE_MEASURE_FIELDS[zoneId];
}

// ---------------------------------------------------------
// Abre el modal para registrar medida de una zona
// ---------------------------------------------------------
export function openMeasureInput(zoneId) {
  const fields = ZONE_MEASURE_FIELDS[zoneId];
  if (!fields) return;

  const today = todayLocalISO();
  const existing = state.db.body_measurements.find(m => m.date === today) || {};

  const inputsHtml = fields.map(f => {
    const current = existing[f.key] ?? '';
    return `
      <div class="form-row">
        <label class="muted">${esc(f.label)}</label>
        <input class="input measure-input" data-key="${f.key}" type="number" step="0.1" inputmode="decimal" value="${current}" placeholder="cm">
      </div>`;
  }).join('');

  const modalEl = document.createElement('div');
  modalEl.className = 'measure-modal';
  modalEl.innerHTML = `
    <div class="measure-modal-box">
      <div class="panel-head">
        <h2>${esc(ZONES[zoneId]?.label || zoneId)}</h2>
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
    } catch (e) { alert('Error: ' + e.message); }
  };
}

// ---------------------------------------------------------
// Helper: devuelve el último valor de una medida
// ---------------------------------------------------------
export function lastMeasureValue(measureKey) {
  const sorted = [...state.db.body_measurements]
    .filter(m => m[measureKey] != null)
    .sort((a,b) => b.date.localeCompare(a.date));
  return sorted[0]?.[measureKey] ?? null;
}
