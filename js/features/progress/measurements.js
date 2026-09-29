// =========================================================
// js/features/progress/measurements.js
// Medidas corporales: silueta interactiva + lista + gráfica.
// =========================================================
import { $, $$, esc, fmtDate, todayLocalISO } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { saveLocal } from '../../core/persistence.js';
import { drawLineChart } from '../../charts/line.js';
import { USE_SUPABASE } from '../../../config.js';
import * as SB from '../../../supabase-client.js';

// Definición de medidas y zonas de la silueta.
// Hotspot: coordenadas en viewBox 0 0 200 500.
const MEASURES = [
  { key:'neck',      label:'Cuello',      spots:[{ x:100, y:78 }] },
  { key:'shoulders', label:'Hombros',     spots:[{ x:100, y:112 }] },
  { key:'chest',     label:'Pecho',       spots:[{ x:100, y:150 }] },
  { key:'abdomen',   label:'Abdomen',     spots:[{ x:100, y:200 }] },
  { key:'waist',     label:'Cintura',     spots:[{ x:100, y:222 }] },
  { key:'hips',      label:'Cadera',      spots:[{ x:100, y:250 }] },
  { key:'biceps',    label:'Bíceps',      spots:[{ x:52, y:175 }, { x:148, y:175 }], bilateral:true },
  { key:'forearm',   label:'Antebrazo',   spots:[{ x:42, y:225 }, { x:158, y:225 }], bilateral:true },
  { key:'thigh',     label:'Muslo',       spots:[{ x:82, y:320 }, { x:118, y:320 }], bilateral:true },
  { key:'calf',      label:'Pantorrilla', spots:[{ x:82, y:420 }, { x:118, y:420 }], bilateral:true }
];

let _onDataChanged = null;

export function initMeasurements({ onDataChanged } = {}) {
  _onDataChanged = onDataChanged || null;
}

export function renderMeasurementsCard() {
  renderSilhouette();
  renderMeasurementsList();
  renderMeasurementsChart();
}

// =========================================================
// Silueta + hotspots
// =========================================================
function renderSilhouette() {
  const svg = $('#bodySvg');
  if (!svg) return;

  const spotsHtml = MEASURES.flatMap(m => m.spots.map((s, i) => {
    const side = m.bilateral ? (i === 0 ? 'l' : 'r') : '';
    return `<circle class="body-spot" cx="${s.x}" cy="${s.y}" r="7"
              data-measure="${m.key}" data-side="${side}" data-label="${esc(m.label)}">
              <title>${esc(m.label)}${side ? (side === 'l' ? ' izq' : ' der') : ''}</title>
            </circle>`;
  })).join('');

  svg.innerHTML = `
    <g class="body-shape">
      <!-- Cabeza -->
      <circle cx="100" cy="42" r="22" />
      <!-- Cuello -->
      <rect x="92" y="62" width="16" height="14" rx="4"/>
      <!-- Torso -->
      <path d="M 70,80 Q 100,72 130,80 L 140,150 Q 100,165 60,150 Z" />
      <path d="M 60,150 Q 100,165 140,150 L 135,240 Q 100,255 65,240 Z" />
      <!-- Brazos -->
      <path d="M 70,82 L 50,180 L 44,240 L 38,240 L 44,175 L 62,82 Z" />
      <path d="M 130,82 L 150,180 L 156,240 L 162,240 L 156,175 L 138,82 Z" />
      <!-- Piernas -->
      <path d="M 65,242 L 82,410 L 78,470 L 66,470 L 70,410 L 60,242 Z" />
      <path d="M 135,242 L 118,410 L 122,470 L 134,470 L 130,410 L 140,242 Z" />
    </g>
    ${spotsHtml}
  `;

  svg.querySelectorAll('.body-spot').forEach(spot => {
    spot.onclick = () => {
      const key = spot.dataset.measure;
      const side = spot.dataset.side || '';
      const label = spot.dataset.label + (side ? (side === 'l' ? ' izq.' : ' der.') : '');
      openMeasureInput(key, side, label);
    };
  });
}

// =========================================================
// Input de medida (modal simple)
// =========================================================
function openMeasureInput(key, side, label) {
  const today = todayLocalISO();
  const existing = state.db.body_measurements.find(m => m.date === today) || {};
  const fieldKey = side ? `${key}_${side}` : key;
  const current = existing[fieldKey] ?? '';

  const modal = document.createElement('div');
  modal.className = 'measure-modal';
  modal.innerHTML = `
    <div class="measure-modal-box">
      <div class="panel-head">
        <h2>${esc(label)}</h2>
        <button class="close" type="button" data-close>×</button>
      </div>
      <div class="form">
        <label class="muted">Fecha</label>
        <input id="mmDate" class="input" type="date" value="${today}">
        <label class="muted">Valor (cm)</label>
        <input id="mmValue" class="input" type="number" step="0.1" inputmode="decimal" value="${current}">
        <button class="primary" id="mmSave" type="button">Guardar</button>
      </div>
    </div>`;
  document.body.appendChild(modal);
  modal.querySelector('[data-close]').onclick = () => modal.remove();
  modal.onclick = e => { if (e.target === modal) modal.remove(); };

  modal.querySelector('#mmSave').onclick = async () => {
    const date = modal.querySelector('#mmDate').value || today;
    const value = +modal.querySelector('#mmValue').value || null;

    // Construir patch completo (porque upsert requiere fila completa)
    const currentDateRow = state.db.body_measurements.find(m => m.date === date) || {};
    const patch = { ...currentDateRow, date };
    patch[fieldKey] = value;

    try {
      if (USE_SUPABASE) {
        await SB.upsertMeasurement(date, patch);
      } else {
        const idx = state.db.body_measurements.findIndex(m => m.date === date);
        if (idx >= 0) Object.assign(state.db.body_measurements[idx], patch);
        else state.db.body_measurements.push({ id: Date.now(), ...patch });
        saveLocal();
      }
      modal.remove();
      if (_onDataChanged) await _onDataChanged();
    } catch (e) { alert('Error: ' + e.message); }
  };
}

// =========================================================
// Lista de medidas recientes
// =========================================================
function renderMeasurementsList() {
  const rows = [...state.db.body_measurements].sort((a,b) => b.date.localeCompare(a.date)).slice(0, 10);
  const container = $('#measurementsList');
  if (!container) return;

  if (!rows.length) {
    container.innerHTML = '<div class="empty">Aún no has registrado medidas.</div>';
    return;
  }

  container.innerHTML = rows.map(m => {
    const parts = [];
    MEASURES.forEach(def => {
      if (def.bilateral) {
        if (m[`${def.key}_l`] != null) parts.push(`${def.label} izq: ${m[`${def.key}_l`]} cm`);
        if (m[`${def.key}_r`] != null) parts.push(`${def.label} der: ${m[`${def.key}_r`]} cm`);
      } else {
        if (m[def.key] != null) parts.push(`${def.label}: ${m[def.key]} cm`);
      }
    });
    return `
      <div class="hist-set measure-row">
        <span class="statline">${fmtDate(m.date)}</span>
        <span class="hs-val" style="flex:1">${parts.join(' · ') || '—'}</span>
        <button class="danger" data-del-measure="${m.id}">×</button>
      </div>`;
  }).join('');

  $$('#measurementsList [data-del-measure]').forEach(b => {
    b.onclick = async () => {
      const id = b.dataset.delMeasure;
      try {
        if (USE_SUPABASE) await SB.deleteMeasurement(id);
        else {
          state.db.body_measurements = state.db.body_measurements.filter(x => String(x.id) !== String(id));
          saveLocal();
        }
        if (_onDataChanged) await _onDataChanged();
      } catch (e) { alert('Error: ' + e.message); }
    };
  });
}

// =========================================================
// Gráfica de evolución (medida seleccionada)
// =========================================================
function renderMeasurementsChart() {
  const sel = $('#measureSelect');
  if (!sel) return;

  // Opciones: una por campo (bilateral → izq/der)
  const options = [];
  MEASURES.forEach(def => {
    if (def.bilateral) {
      options.push({ value:`${def.key}_l`, label:`${def.label} izq.` });
      options.push({ value:`${def.key}_r`, label:`${def.label} der.` });
    } else {
      options.push({ value:def.key, label:def.label });
    }
  });

  if (!sel.dataset.init) {
    sel.innerHTML = options.map(o => `<option value="${o.value}">${o.label}</option>`).join('');
    sel.dataset.init = '1';
    sel.onchange = renderMeasurementsChart;
  }

  const key = sel.value || options[0].value;
  const points = [...state.db.body_measurements]
    .filter(m => m[key] != null)
    .sort((a,b) => a.date.localeCompare(b.date))
    .map(m => ({ x:m.date, y:m[key] }));

  $('#measurementsChart').innerHTML = points.length >= 2
    ? drawLineChart(points, { color: state.settings.accent, unit: 'cm', height: 220 })
    : '<div class="empty" style="padding:20px 0">Registra la misma medida 2+ veces para ver la evolución.</div>';
}
