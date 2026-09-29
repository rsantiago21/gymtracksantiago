// =========================================================
// js/features/progress/measurements.js
// Medidas corporales: silueta interactiva (H/M) + lista + gráfica.
// =========================================================
import { $, $$, esc, fmtDate, todayLocalISO } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { saveLocal } from '../../core/persistence.js';
import { drawLineChart } from '../../charts/line.js';
import { USE_SUPABASE } from '../../../config.js';
import * as SB from '../../../supabase-client.js';

// Definición de medidas y hotspots (coordenadas viewBox 0 0 200 500)
const MEASURES = [
  { key:'neck',      label:'Cuello',      spots:[{ x:100, y:82 }] },
  { key:'shoulders', label:'Hombros',     spots:[{ x:100, y:118 }] },
  { key:'chest',     label:'Pecho',       spots:[{ x:100, y:155 }] },
  { key:'abdomen',   label:'Abdomen',     spots:[{ x:100, y:200 }] },
  { key:'waist',     label:'Cintura',     spots:[{ x:100, y:225 }] },
  { key:'hips',      label:'Cadera',      spots:[{ x:100, y:255 }] },
  { key:'biceps',    label:'Bíceps',      spots:[{ x:60, y:170 }, { x:140, y:170 }], bilateral:true },
  { key:'forearm',   label:'Antebrazo',   spots:[{ x:50, y:225 }, { x:150, y:225 }], bilateral:true },
  { key:'thigh',     label:'Muslo',       spots:[{ x:85, y:340 }, { x:115, y:340 }], bilateral:true },
  { key:'calf',      label:'Pantorrilla', spots:[{ x:85, y:430 }, { x:115, y:430 }], bilateral:true }
];

let _onDataChanged = null;
let _profilePromptShown = false;

export function initMeasurements({ onDataChanged } = {}) {
  _onDataChanged = onDataChanged || null;
}

export function renderMeasurementsCard() {
  renderSilhouette();
  renderMeasurementsList();
  renderMeasurementsChart();
  maybePromptProfile();
}

// =========================================================
// Popup "rellena tu perfil"
// =========================================================
function maybePromptProfile() {
  const p = state.db.userProfile || {};
  if (p.sex) return;
  if (_profilePromptShown) return;
  try {
    if (sessionStorage.getItem('profilePromptDismissed') === '1') return;
  } catch {}
  _profilePromptShown = true;

  const modal = document.createElement('div');
  modal.className = 'measure-modal';
  modal.innerHTML = `
    <div class="measure-modal-box">
      <div class="panel-head">
        <h2>Completa tu perfil</h2>
        <button class="close" type="button" data-close>×</button>
      </div>
      <p class="muted">Para tener un control más exacto de tus medidas, completa tus datos de perfil (sexo, altura, etc.).</p>
      <div class="actions" style="margin-top:14px">
        <button class="secondary" id="ppLater" type="button">Ahora no</button>
        <button class="primary" id="ppFill" type="button">Rellenar perfil</button>
      </div>
    </div>`;
  document.body.appendChild(modal);
  modal.querySelector('[data-close]').onclick = dismiss;
  modal.onclick = e => { if (e.target === modal) dismiss(); };
  modal.querySelector('#ppLater').onclick = dismiss;
  modal.querySelector('#ppFill').onclick = () => {
    dismiss();
    import('./profile.js').then(m => m.openProfileModal());
  };

  function dismiss() {
    modal.remove();
    try { sessionStorage.setItem('profilePromptDismissed', '1'); } catch {}
  }
}

// =========================================================
// Silueta SVG (H / M según sexo del perfil)
// =========================================================
function renderSilhouette() {
  const svg = $('#bodySvg');
  if (!svg) return;

  const sex = state.db.userProfile?.sex || 'm';
  const shape = sex === 'f' ? SILHOUETTE_F : SILHOUETTE_M;

  const spotsHtml = MEASURES.flatMap(m => m.spots.map((s, i) => {
    const side = m.bilateral ? (i === 0 ? 'l' : 'r') : '';
    return `<circle class="body-spot" cx="${s.x}" cy="${s.y}" r="7"
              data-measure="${m.key}" data-side="${side}" data-label="${esc(m.label)}">
              <title>${esc(m.label)}${side ? (side === 'l' ? ' izq' : ' der') : ''}</title>
            </circle>`;
  })).join('');

  svg.innerHTML = `
    <g class="body-shape">${shape}</g>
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

// Silueta masculina (frontal, estilizada)
const SILHOUETTE_M = `
  <circle cx="100" cy="42" r="24" />
  <path d="M 88,66 L 90,78 Q 100,82 110,78 L 112,66 Z" />
  <path d="M 76,80 Q 100,74 124,80 L 136,130 Q 130,175 126,200 L 122,240 Q 100,255 78,240 L 74,200 Q 70,175 64,130 Z" />
  <path d="M 76,80 L 66,140 L 60,200 L 54,250 L 50,250 L 56,200 L 62,140 L 72,82 Z" />
  <path d="M 124,80 L 134,140 L 140,200 L 146,250 L 150,250 L 144,200 L 138,140 L 128,82 Z" />
  <path d="M 78,242 L 84,340 L 82,420 L 78,470 L 72,470 L 76,420 L 76,340 L 70,244 Z" />
  <path d="M 122,242 L 116,340 L 118,420 L 122,470 L 128,470 L 124,420 L 124,340 L 130,244 Z" />
`;

// Silueta femenina (frontal, estilizada)
const SILHOUETTE_F = `
  <circle cx="100" cy="42" r="23" />
  <path d="M 89,65 L 91,78 Q 100,81 109,78 L 111,65 Z" />
  <path d="M 78,80 Q 100,74 122,80 L 130,115 Q 122,140 118,155 L 122,200 L 118,240 Q 100,252 82,240 L 78,200 L 82,155 Q 78,140 70,115 Z" />
  <path d="M 78,80 L 70,140 L 64,200 L 58,250 L 54,250 L 60,200 L 66,140 L 74,82 Z" />
  <path d="M 122,80 L 130,140 L 136,200 L 142,250 L 146,250 L 140,200 L 134,140 L 126,82 Z" />
  <path d="M 82,242 Q 82,290 84,340 L 82,420 L 78,470 L 72,470 L 76,420 L 78,340 L 76,244 Z" />
  <path d="M 118,242 Q 118,290 116,340 L 118,420 L 122,470 L 128,470 L 124,420 L 122,340 L 124,244 Z" />
`;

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
    ? drawLineChart(points, {
        color: state.settings.accent,
        height: 280,
        valueFormat: v => v.toLocaleString('es-CR', { minimumFractionDigits: 1, maximumFractionDigits: 1 }),
        xFormat: d => {
          const date = new Date(d);
          return `${date.getDate()}/${date.getMonth() + 1}`;
        }
      })
    : '<div class="empty" style="padding:20px 0">Registra la misma medida 2+ veces para ver la evolución.</div>';
}
