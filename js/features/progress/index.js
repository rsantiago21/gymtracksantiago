// =========================================================
// js/features/progress/index.js
// Progreso: un solo lugar para seguir todo: Cuerpo / Ejercicios / Comida / Apnea.
// =========================================================
import { $, $$, esc, todayLocalISO, parseNum, kgToDisplay, displayToKg, unitLabel } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { saveLocal } from '../../core/persistence.js';
import { renderBodyweightCard } from './bodyweight.js';
import { bodyGoals, fmtGoal } from './goals.js';
import { initMeasurements } from './measurements.js';
import { initProfile, openProfileModal } from './profile.js';
import { initPhotos, photosCardHtml, renderPhotosCard } from './photos.js';
import { renderSilhouette } from '../body/silhouette.js';
import { openZoneModal } from '../body/zone-modal.js';
import { generalZoneForMuscle, GENERAL_ZONES } from '../body/general-zones.js';
import { computeHeat } from '../body/heatmap.js';
import { updateCalcFab } from '../../core/nav.js';
import { USE_SUPABASE } from '../../../config.js';
import * as SB from '../../../supabase-client.js';
import { renderApneaProgress } from '../apnea/index.js';
import { renderRecordsPanel } from './records.js';
import { setPageLens } from '../body/hero.js';
import { refreshStageWidgets } from '../../core/stage-widgets.js';

let _onDataChanged = null;
let _onRepeatWorkout = null;
let progressView = 'front';
const moreOpen = { metrics: false, history: false };

export function initProgress({ onDataChanged, onRepeatWorkout } = {}) {
  _onDataChanged = onDataChanged || null;
  _onRepeatWorkout = onRepeatWorkout || null;

  initMeasurements({ onDataChanged });
  initProfile({ onDataChanged });
  initPhotos({ onDataChanged });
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

  // Resumen de la semana (también se abre solo los domingos)
  const weekBtn = $('#weekRecapBtn');
  if (weekBtn) weekBtn.onclick = () => import('../body/recap.js').then(m => m.showWeekRecap());

  // Perfil
  const profileBtn = $('#openProfile');
  if (profileBtn) profileBtn.onclick = () => openProfileModal();

  // Contenido
  const mode = state.settings.progressMode || 'cuerpo';
  setProgressLens(mode);
  if (mode === 'cuerpo') renderCuerpo();
  else if (mode === 'apnea') renderApneaProgress($('#progressBody'));
  else if (mode === 'comida') {
    const { renderFoodHub } = await import('../food/overview.js');
    renderFoodHub($('#progressBody'));
  }
  else renderEjercicios();

  updateCalcFab();
  // Los datos alrededor de la silueta cambian según la pestaña
  refreshStageWidgets('progress');
}

// Al anotar o cerrar Comida, Progreso → Comida se actualiza solo
document.addEventListener('gymtrack:food', () => {
  if ((state.settings.progressMode || 'cuerpo') === 'comida' && $('#progress')?.classList.contains('active')) renderProgress();
});

// Silueta fija (teléfono): en Progreso pinta lo mismo que la silueta de
// esta pantalla y al tocar un músculo abre su progreso.
function setProgressLens(mode) {
  const heatSig = (h) => Object.entries(h).map(([z, v]) => z + ':' + (+v).toFixed(2)).join(',');
  if (mode === 'cuerpo') {
    const heat = computeGeneralHeat();
    setPageLens('progress', {
      key: 'cuerpo|' + heatSig(heat),
      label: 'Tocá una zona para ver tus medidas',
      opts: {
        mode: 'heat',
        heat,
        onZoneTap: (zone, _l, sub) => {
          const generalId = generalZoneForMuscle(sub || zone) || generalZoneForMuscle(zone);
          if (generalId) openZoneModal(generalId, null, { mode: 'cuerpo' });
        }
      }
    });
  } else if (mode === 'ejercicios') {
    const heat = computeHeat(state.db.workouts, state.db.exerciseAnatomy, state.db.exercises, { days: 7 });
    setPageLens('progress', {
      key: 'ejercicios|' + heatSig(heat),
      label: 'Tocá un músculo para ver sus ejercicios',
      opts: {
        mode: 'heat',
        heat,
        onZoneTap: (zone, _l, sub) => openZoneModal(sub || zone, null, { mode: 'ejercicios' })
      }
    });
  } else {
    setPageLens('progress', null);
  }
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
    <div id="bwSummary" class="bw-summary"></div>

    <div class="progress-actions">
      <button class="ghost-btn" id="openAddWeight" type="button">
        <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
          <line x1="12" y1="5" x2="12" y2="19"/>
          <line x1="5" y1="12" x2="19" y2="12"/>
        </svg>
        <span>Registrar peso</span>
      </button>
      <button class="ghost-btn" id="openGoals" type="button">
        <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
          <circle cx="12" cy="12" r="10"/>
          <circle cx="12" cy="12" r="6"/>
          <circle cx="12" cy="12" r="2"/>
        </svg>
        <span>Metas</span>
      </button>
    </div>

    <div id="bwChart" class="chart-wrap"></div>

    ${photosCardHtml()}

    <div class="panel sil-panel" style="margin-top:14px">
      <div id="progressSilhouette" class="sil-container"></div>
    </div>

    <details class="prog-more" id="progMetricsMore"${moreOpen.metrics ? ' open' : ''}>
      <summary><span>Métricas del cuerpo</span><small>IMC, TMB, TDEE, cintura</small></summary>
      <div class="metrics-grid">
        <div class="metric"><span>IMC</span><b id="metricBMI">—</b><small class="metric-hint">Índice de masa corporal</small></div>
        <div class="metric"><span>TMI</span><b id="metricTMI">—</b><small class="metric-hint">Índice de masa triponderal</small></div>
        <div class="metric"><span>TMB</span><b id="metricBMR">—</b><small class="metric-hint">kcal en reposo (Mifflin)</small></div>
        <div class="metric"><span>TDEE</span><b id="metricTDEE">—</b><small class="metric-hint">kcal con actividad</small></div>
        <div class="metric"><span>% grasa (US Navy)</span><b id="metricBF">—</b><small class="metric-hint">Calculado con tus medidas</small></div>
        <div class="metric"><span>Riesgo cintura</span><b id="metricWaistRisk" class="metric-risk">—</b></div>
      </div>
    </details>

    <details class="prog-more" id="progHistoryMore"${moreOpen.history ? ' open' : ''}>
      <summary><span>Historial de peso</span><small id="bwCount"></small></summary>
      <div id="bwList" class="scroll-list"></div>
    </details>
  `;

  // Recordar qué secciones quedaron abiertas al volver a pintar
  $('#progMetricsMore')?.addEventListener('toggle', e => { moreOpen.metrics = e.target.open; });
  $('#progHistoryMore')?.addEventListener('toggle', e => { moreOpen.history = e.target.open; });

  renderSilhouetteCuerpo();
  renderBodyweightCard(_onDataChanged);
  renderPhotosCard();

  container.onclick = (e) => {
    const btn = e.target.closest('button');
    if (!btn) return;
    if (btn.id === 'openAddWeight') openAddWeightModal();
    if (btn.id === 'openGoals') openGoalsModal();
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
    <div id="progressRecords"></div>
  `;

  renderSilhouetteEjercicios();
  renderRecordsPanel(document.getElementById('progressRecords'));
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

// =========================================================
// Modal: añadir peso
// =========================================================
// Cualquier parte de la app puede pedir anotar el peso corporal
// (el dato "Peso" junto a la silueta, el "Peso actual" del resumen).
document.addEventListener('gymtrack:addWeight', () => openAddWeightModal());

export function openAddWeightModal() {
  const today = todayLocalISO();
  const existing = state.db.bodyweight.find(b => b.date === today) || {};

  const modal = document.createElement('div');
  modal.className = 'measure-modal';
  modal.innerHTML = `
    <div class="measure-modal-box">
      <div class="panel-head">
        <h2>Registrar peso</h2>
        <button class="close" type="button" data-close>×</button>
      </div>
      <div class="form">
        <label class="muted">Fecha</label>
        <input id="awDate" class="input" type="date" value="${today}">
        <label class="muted">Peso (kg)</label>
        <input id="awWeight" class="input" type="number" step="0.01" inputmode="decimal" value="${existing.weight ?? ''}">
        <label class="muted">% grasa (opcional)</label>
        <input id="awFat" class="input" type="number" step="0.01" inputmode="decimal" value="${existing.body_fat_pct ?? ''}">
        <button class="primary" id="awSave" type="button">Guardar</button>
      </div>
    </div>`;
  document.body.appendChild(modal);

  modal.querySelector('[data-close]').onclick = () => modal.remove();
  modal.onclick = e => { if (e.target === modal) modal.remove(); };
  setTimeout(() => { try { modal.querySelector('#awWeight').focus(); } catch {} }, 60);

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
// Modal: metas de peso y % de grasa (cada una opcional)
// =========================================================
// Se abre con el botón Metas, tocando una meta del resumen o "Metas" al lado
// de la silueta (también en Inicio).
document.addEventListener('gymtrack:goals', () => openGoalsModal());

export function openGoalsModal() {
  document.getElementById('goalsModal')?.remove();
  const g = state.db.userGoals || {};
  const now = bodyGoals();
  const unit = unitLabel();
  const weightTxt = g.target_weight_kg != null ? String(kgToDisplay(g.target_weight_kg)) : '';
  const fatTxt = g.target_body_fat_pct != null ? String(g.target_body_fat_pct) : '';
  const field = (id, label, val, unitTxt, today) => `
    <label class="goal-field" for="${id}">
      <span><b>${label}</b><small>${today}</small></span>
      <span class="goal-input"><input id="${id}" type="text" inputmode="decimal" data-numeric="decimal" autocomplete="off" placeholder="—" value="${val}"><i>${unitTxt}</i></span>
    </label>`;

  const modal = document.createElement('div');
  modal.className = 'measure-modal';
  modal.id = 'goalsModal';
  modal.innerHTML = `
    <div class="measure-modal-box">
      <div class="panel-head">
        <h2>Metas</h2>
        <button class="close" type="button" data-close aria-label="Cerrar">×</button>
      </div>
      <div class="form">
        ${field('gwWeight', 'Peso', weightTxt, unit, now.weight.now != null ? `hoy ${fmtGoal(now.weight.now)} ${unit}` : 'sin peso anotado')}
        ${field('gwFat', 'Grasa', fatTxt, '%', now.fat.now != null ? `hoy ${fmtGoal(now.fat.now)} %` : 'sin medir todavía')}
        <p class="goal-note">Podés poner solo una. Vacía = sin meta.</p>
        <p class="goal-error" role="alert" hidden></p>
        <button class="primary" id="gwSave" type="button">Guardar</button>
      </div>
    </div>`;
  document.body.appendChild(modal);

  modal.querySelector('[data-close]').onclick = () => modal.remove();
  modal.onclick = e => { if (e.target === modal) modal.remove(); };

  const fail = msg => { const el = modal.querySelector('.goal-error'); el.textContent = msg; el.hidden = false; };
  const save = modal.querySelector('#gwSave');
  save.onclick = async () => {
    const wTxt = modal.querySelector('#gwWeight').value.trim();
    const fTxt = modal.querySelector('#gwFat').value.trim();
    const w = parseNum(wTxt), fat = parseNum(fTxt);
    if (wTxt && !(w > 0)) { fail('Revisá el peso.'); return; }
    if (fTxt && !(fat > 0 && fat < 70)) { fail('Revisá el % de grasa.'); return; }
    // Sin cambios se guarda el valor exacto que ya estaba (sin redondeos)
    const weightKg = wTxt === weightTxt ? g.target_weight_kg ?? null : displayToKg(w);

    save.disabled = true;
    try {
      if (USE_SUPABASE) {
        await SB.upsertGoals(weightKg, fat);
      } else {
        state.db.userGoals = { target_weight_kg: weightKg, target_body_fat_pct: fat };
        saveLocal();
      }
      modal.remove();
      if (_onDataChanged) await _onDataChanged();
    } catch (e) { save.disabled = false; fail('No se pudo guardar: ' + e.message); }
  };
  modal.addEventListener('keydown', e => {
    if (e.key === 'Enter' && e.target.tagName === 'INPUT') { e.preventDefault(); save.click(); }
  });
}
