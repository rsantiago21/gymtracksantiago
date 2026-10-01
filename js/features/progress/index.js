// =========================================================
// js/features/progress/index.js
// Progreso: toggle Cuerpo / Ejercicios.
// =========================================================
import { $, $$, esc, fmtDate, kgToDisplay, unitLabel, todayLocalISO } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { saveLocal } from '../../core/persistence.js';
import { drawLineChart } from '../../charts/line.js';
import { renderBodyweightCard } from './bodyweight.js';
import { initMeasurements } from './measurements.js';
import { initProfile, openProfileModal } from './profile.js';
import { renderSilhouette } from '../body/silhouette.js';
import { openZoneModal } from '../body/zone-modal.js';
import { generalZoneForMuscle, GENERAL_ZONES } from '../body/general-zones.js';
import { USE_SUPABASE } from '../../../config.js';
import * as SB from '../../../supabase-client.js';
import { computeHeat } from '../body/heatmap.js';

let _onDataChanged = null;
let _onRepeatWorkout = null;
let progressView = 'front';

export function initProgress({ onDataChanged, onRepeatWorkout } = {}) {
  _onDataChanged = onDataChanged || null;
  _onRepeatWorkout = onRepeatWorkout || null;

  initMeasurements({ onDataChanged });
  initProfile({ onDataChanged });
}

export function renderProgress() {
  // Toggle
  $$('#progress [data-progress-mode]').forEach(btn => {
    const active = (state.settings.progressMode || 'cuerpo') === btn.dataset.progressMode;
    btn.classList.toggle('active', active);
    btn.onclick = async () => {
      state.settings.progressMode = btn.dataset.progressMode;
      await saveSettings();
      renderProgress();
    };
  });

  // Perfil
  const profileBtn = $('#openProfile');
  if (profileBtn) profileBtn.onclick = () => openProfileModal();

  // Contenido según modo
  const mode = state.settings.progressMode || 'cuerpo';
  if (mode === 'cuerpo') renderCuerpo();
  else renderEjercicios();
}

// =========================================================
// MODO CUERPO
// =========================================================
function renderCuerpo() {
  const container = $('#progressBody');
  if (!container) return;

  container.innerHTML = `
    <div class="panel sil-panel">
      <div id="progressSilhouette" class="sil-container"></div>
    </div>

    <div class="progress-actions">
      <button class="ghost-btn" id="openAddWeight">
        <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
          <line x1="12" y1="5" x2="12" y2="19"/>
          <line x1="5" y1="12" x2="19" y2="12"/>
        </svg>
        <span>Añadir peso</span>
      </button>
      <button class="ghost-btn" id="openGoalWeight">
        <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
          <circle cx="12" cy="12" r="10"/>
          <circle cx="12" cy="12" r="6"/>
          <circle cx="12" cy="12" r="2"/>
        </svg>
        <span>Peso meta</span>
      </button>
    </div>

    <div class="metrics-grid">
      <div class="metric"><span>IMC</span><b id="metricBMI">—</b><small class="metric-hint">Índice de masa corporal</small></div>
      <div class="metric"><span>TMI</span><b id="metricTMI">—</b><small class="metric-hint">Índice de masa triponderal</small></div>
      <div class="metric"><span>TMB</span><b id="metricBMR">—</b><small class="metric-hint">kcal en reposo (Mifflin)</small></div>
      <div class="metric"><span>TDEE</span><b id="metricTDEE">—</b><small class="metric-hint">kcal con actividad</small></div>
      <div class="metric"><span>% grasa (US Navy)</span><b id="metricBF">—</b></div>
      <div class="metric"><span>Riesgo cintura</span><b id="metricWaistRisk" class="metric-risk">—</b></div>
    </div>

    <div id="bwChart" class="chart-wrap"></div>

    <div class="panel-head" style="margin-top:18px">
      <h2 style="font-size:15px">Historial de peso</h2>
      <div class="bw-last">
        <b id="bwLast">—</b>
        <small id="bwDate" class="muted">Sin registros</small>
      </div>
    </div>
    <div id="bwList" class="scroll-list"></div>
  `;

  renderSilhouetteCuerpo();

  // Peso
  renderBodyweightCard(_onDataChanged);

  // Botones
  $('#openAddWeight').onclick = () => openAddWeightModal();
  $('#openGoalWeight').onclick = () => openGoalWeightModal();
}

function renderSilhouetteCuerpo() {
  const container = document.getElementById('progressSilhouette');
  if (!container) return;

  // Heatmap agrupado por zonas generales
  const heat = computeGeneralHeat();

  renderSilhouette(container, {
    view: progressView,
    mode: 'heat',
    heat,
    onViewChange: (v) => {
      progressView = v;
      renderSilhouetteCuerpo();
    },
    onZoneTap: null
  });

  // Después de renderizar, hacemos clicables las zonas generales
  // superponiendo un listener que convierte el zone muscular a general
  setTimeout(() => {
    const svg = container.querySelector('#gymtrack-silhouette');
    if (!svg) return;
    svg.querySelectorAll('.sil-piece[data-zone]').forEach(el => {
      el.style.pointerEvents = 'auto';
      el.style.cursor = 'pointer';
      el.onclick = (ev) => {
        ev.stopPropagation();
        const generalId = generalZoneForMuscle(el.dataset.zone);
        if (generalId) openZoneModal(generalId, null, { mode: 'cuerpo' });
      };
    });
  }, 0);
}

function computeGeneralHeat() {
  const rawHeat = computeHeat(
    state.db.workouts,
    state.db.exerciseAnatomy,
    state.db.exercises,
    { days: 7 }
  );

  // Agrupar a zonas generales
  const general = {};
  Object.entries(rawHeat).forEach(([muscleId, value]) => {
    const generalId = generalZoneForMuscle(muscleId);
    if (!generalId) return;
    general[generalId] = Math.max(general[generalId] || 0, value);
  });

  // Aplicar a las piezas del SVG (todas las musculares del grupo)
  const out = {};
  Object.entries(general).forEach(([generalId, value]) => {
    const def = GENERAL_ZONES[generalId];
    if (!def) return;
    def.muscles.forEach(m => { out[m] = value; });
  });

  return out;
}

// =========================================================
// MODO EJERCICIOS
// =========================================================
function renderEjercicios() {
  const container = $('#progressBody');
  if (!container) return;

  container.innerHTML = `
    <div class="panel sil-panel">
      <div id="progressSilhouette" class="sil-container"></div>
    </div>

    <div class="progress-search">
      <label class="muted" style="font-size:12px;margin-bottom:6px;display:block">Buscar ejercicio</label>
      <input id="progressSearch" class="input" placeholder="Ej. Press banca..." autocomplete="off">
      <div id="progressSearchResults" class="rt-results hidden"></div>
    </div>
  `;

  renderSilhouetteEjercicios();
  bindProgressSearch();
}

function renderSilhouetteEjercicios() {
  const container = document.getElementById('progressSilhouette');
  if (!container) return;

  const heat = computeHeat(
    state.db.workouts,
    state.db.exerciseAnatomy,
    state.db.exercises,
    { days: 7 }
  );

  renderSilhouette(container, {
    view: progressView,
    mode: 'heat',
    heat,
    onViewChange: (v) => {
      progressView = v;
      renderSilhouetteEjercicios();
    }
  });

  // Hacer clicables las zonas musculares
  setTimeout(() => {
    const svg = container.querySelector('#gymtrack-silhouette');
    if (!svg) return;
    svg.querySelectorAll('.sil-piece[data-zone]').forEach(el => {
      el.style.pointerEvents = 'auto';
      el.style.cursor = 'pointer';
      el.onclick = (ev) => {
        ev.stopPropagation();
        openZoneModal(el.dataset.zone, null, { mode: 'ejercicios' });
      };
    });
  }, 0);
}

function bindProgressSearch() {
  const input = $('#progressSearch');
  const results = $('#progressSearchResults');
  if (!input || !results) return;

  const renderResults = (query) => {
    const q = query.trim().toLowerCase();
    if (!q) {
      results.classList.add('hidden');
      results.innerHTML = '';
      return;
    }

    const matches = state.db.exercises
      .filter(e => e.name.toLowerCase().includes(q))
      .slice(0, 10);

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

    results.querySelectorAll('.rt-result').forEach(btn => {
      btn.onclick = () => {
        const ex = state.db.exercises.find(e => e.name === btn.dataset.name);
        if (!ex) return;
        // Abrir modal de nivel 2 directamente
        openExerciseModalFromSearch(ex);
        results.classList.add('hidden');
        input.value = '';
      };
    });
  };

  input.oninput = (e) => renderResults(e.target.value);
  input.onfocus = (e) => renderResults(e.target.value);
}

// Abre el modal directamente en el nivel 2 del ejercicio
function openExerciseModalFromSearch(ex) {
  // Reutilizamos openZoneModal con un truco: buscamos la zona principal
  // y forzamos el nivel 2.
  const anatomy = (state.db.exerciseAnatomy || []).filter(a => a.exercise_id === ex.id);
  const primaryZone = anatomy.find(a => a.role === 'primary')?.zone_id
    || anatomy[0]?.zone_id
    || null;

  if (!primaryZone) {
    alert('Este ejercicio no tiene zonas asignadas.');
    return;
  }

  // Abrimos el modal de zona y luego saltamos al nivel 2
  openZoneModal(primaryZone, ex.name, { mode: 'ejercicios' });

  // Saltamos al nivel 2 tras un tick
  setTimeout(() => {
    const modal = document.querySelector('.zone-modal');
    if (!modal) return;
    const exBtn = modal.querySelector(`.zone-ex-item[data-ex-id="${ex.id}"]`);
    if (exBtn) exBtn.click();
  }, 50);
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

// Import diferido para evitar dependencia circular
async function saveSettings() {
  const { saveSettings: ss } = await import('../../core/theme.js');
  await ss();
}
