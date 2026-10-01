// =========================================================
// js/features/progress/index.js
// Progreso: toggle Cuerpo / Ejercicios.
// =========================================================
import { $, $$, esc, todayLocalISO, fmtDate } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { saveLocal } from '../../core/persistence.js';
import { renderBodyweightCard } from './bodyweight.js';
import { initMeasurements } from './measurements.js';
import { initProfile, openProfileModal } from './profile.js';
import { renderSilhouette } from '../body/silhouette.js';
import { openZoneModal } from '../body/zone-modal.js';
import { generalZoneForMuscle, GENERAL_ZONES } from '../body/general-zones.js';
import { computeHeat } from '../body/heatmap.js';
import { updateCalcFab } from '../../core/nav.js';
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
}

export async function renderProgress() {
  // Toggle
  $$('#progress [data-progress-mode]').forEach(btn => {
    const active = (state.settings.progressMode || 'cuerpo') === btn.dataset.progressMode;
    btn.classList.toggle('active', active);
    btn.onclick = async () => {
      state.settings.progressMode = btn.dataset.progressMode;
      await saveProgressMode();
      renderProgress();
    };
  });

  // Perfil
  const profileBtn = $('#openProfile');
  if (profileBtn) profileBtn.onclick = () => openProfileModal();

  // Contenido
  const mode = state.settings.progressMode || 'cuerpo';
  if (mode === 'cuerpo') renderCuerpo();
  else renderEjercicios();

  // Ocultar calc FAB al estar en Progreso
  updateCalcFab();
}

async function saveProgressMode() {
  const { saveSettings } = await import('../../core/theme.js');
  await saveSettings();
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
      <button class="ghost-btn" id="openAddWeight" type="button">
        <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
          <line x1="12" y1="5" x2="12" y2="19"/>
          <line x1="5" y1="12" x2="19" y2="12"/>
        </svg>
        <span>Añadir peso</span>
      </button>
      <button class="ghost-btn" id="openGoalWeight" type="button">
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
  renderBodyweightCard(_onDataChanged);

  // Bind con delegación (onclick sobre el contenedor)
  // Se reemplaza cada vez, así no se acumulan listeners.
  container.onclick = (e) => {
    const btn = e.target.closest('button');
    if (!btn) return;
    if (btn.id === 'openAddWeight') openAddWeightModal();
    if (btn.id === 'openGoalWeight') openGoalWeightModal();
  };
}

function renderSilhouetteCuerpo() {
  const container = document.getElementById('progressSilhouette');
  if (!container) return;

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

  const general = {};
  Object.entries(rawHeat).forEach(([muscleId, value]) => {
    const generalId = generalZoneForMuscle(muscleId);
    if (!generalId) return;
    general[generalId] = Math.max(general[generalId] || 0, value);
  });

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
      <input id="progressSearch" class="
