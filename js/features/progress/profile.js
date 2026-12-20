// =========================================================
// js/features/progress/profile.js
// Modal de perfil (sexo, edad, altura, actividad, objetivo) + metas musculares.
// =========================================================
import { $ } from '../../core/utils.js';
import { segmentSelect } from '../../core/ui.js';
import { state } from '../../core/state.js';
import { saveLocal } from '../../core/persistence.js';
import { saveSettings } from '../../core/theme.js';
import { silhouetteBody } from '../body/silhouette.js';
import { USE_SUPABASE } from '../../../config.js';
import * as SB from '../../../supabase-client.js';
import { ACTIVITY_LABELS } from '../../core/body-metrics.js';

const GOAL_OPTIONS = [
  { key:'lose_fat',        label:'Perder grasa' },
  { key:'maintain',        label:'Mantener' },
  { key:'build_muscle',    label:'Hipertrofia' },
  { key:'gain_strength',   label:'Fuerza' },
  { key:'powerbuilding',   label:'Powerbuilding' },
  { key:'recomp',          label:'Recomposición' },
  { key:'endurance',       label:'Resistencia' },
  { key:'general_fitness', label:'Salud general' },
  { key:'health',          label:'Salud / longevidad' },
  { key:'mobility',        label:'Movilidad' }
];

const DEFAULT_GOALS_BY_OBJ = {
  lose_fat:        { chest:10, back:10, legs:10, shoulders:6, core:6, arms:4 },
  maintain:        { chest:12, back:12, legs:12, shoulders:6, core:6, arms:4 },
  build_muscle:    { chest:16, back:16, legs:16, shoulders:8, core:8, arms:6 },
  gain_strength:   { chest:10, back:10, legs:10, shoulders:6, core:6, arms:4 },
  powerbuilding:   { chest:12, back:12, legs:12, shoulders:8, core:6, arms:6 },
  recomp:          { chest:12, back:12, legs:12, shoulders:6, core:6, arms:4 },
  endurance:       { chest:8,  back:8,  legs:8,  shoulders:4, core:4, arms:2 },
  general_fitness: { chest:10, back:10, legs:10, shoulders:6, core:6, arms:4 },
  health:          { chest:8,  back:8,  legs:8,  shoulders:4, core:4, arms:2 },
  mobility:        { chest:6,  back:6,  legs:6,  shoulders:3, core:3, arms:2 }
};

const MUSCLE_LABELS = {
  chest:'Pecho', back:'Espalda', legs:'Piernas',
  shoulders:'Hombros', core:'Core', arms:'Brazos'
};

let _onDataChanged = null;

export function initProfile({ onDataChanged } = {}) {
  _onDataChanged = onDataChanged || null;
}

export function openProfileModal() {
  const p = state.db.userProfile || {};
  const goals = state.settings.trainingGoals || {};
  const body = silhouetteBody();

  const modal = document.createElement('div');
  modal.className = 'measure-modal';
  modal.innerHTML = `
    <div class="measure-modal-box pf-box">
      <div class="panel-head">
        <h2>Perfil</h2>
        <button class="close" type="button" data-close>×</button>
      </div>
      <div class="form pf-form">
        <label class="muted">Sexo</label>
        <select id="pfSex" class="input">
          <option value="">—</option>
          <option value="m" ${p.sex === 'm' ? 'selected' : ''}>Masculino</option>
          <option value="f" ${p.sex === 'f' ? 'selected' : ''}>Femenino</option>
        </select>

        <label class="muted">Silueta</label>
        <select id="pfBody" class="input">
          <option value="male" ${body === 'male' ? 'selected' : ''}>Masculina</option>
          <option value="female" ${body === 'female' ? 'selected' : ''}>Femenina</option>
        </select>

        <label class="muted">Fecha de nacimiento</label>
        <input id="pfBirth" class="input" type="date" value="${p.birthdate || ''}">

        <label class="muted">Altura (cm)</label>
        <input id="pfHeight" class="input" type="number" step="0.1" inputmode="decimal" value="${p.height_cm ?? ''}">

                <label class="muted">Nivel de actividad</label>
        <select id="pfActivity" class="input">
          <option value="">—</option>
          <option value="sedentary"    ${p.activity_level === 'sedentary'    ? 'selected' : ''}>Sedentario (0 días/sem)</option>
          <option value="light"        ${p.activity_level === 'light'        ? 'selected' : ''}>Ligero (1-3 días/sem)</option>
          <option value="moderate"     ${p.activity_level === 'moderate'     ? 'selected' : ''}>Moderado (3-5 días/sem)</option>
          <option value="active"       ${p.activity_level === 'active'       ? 'selected' : ''}>Activo (6-7 días/sem)</option>
          <option value="very_active"  ${p.activity_level === 'very_active'  ? 'selected' : ''}>Muy activo (2x día)</option>
        </select>

        <label class="muted">Objetivo principal</label>
        <select id="pfGoal" class="input">
          <option value="">—</option>
          ${GOAL_OPTIONS.map(g =>
            `<option value="${g.key}" ${p.goal === g.key ? 'selected' : ''}>${g.label}</option>`
          ).join('')}
        </select>

                <div class="profile-section-title">Meta de sesiones semanales</div>
        <label class="muted">Sesiones por semana</label>
        <input id="pfWeeklySessions" class="input" type="number" min="1" step="1" value="${state.settings.weeklySessionGoal || 5}">

        <div class="profile-section-title">Metas semanales por grupo (series)</div>
        ${Object.keys(MUSCLE_LABELS).map(k => `
          <label class="muted">${MUSCLE_LABELS[k]}</label>
          <input class="input training-goal" data-group="${k}" type="number" min="0" step="1" value="${goals[k] ?? ''}">
        `).join('')}

        <button class="primary" id="pfSave" type="button">Guardar</button>
      </div>
    </div>`;
  document.body.appendChild(modal);
  segmentSelect(modal.querySelector('#pfSex'));
  segmentSelect(modal.querySelector('#pfBody'));
  modal.querySelector('[data-close]').onclick = () => modal.remove();
  modal.onclick = e => { if (e.target === modal) modal.remove(); };

  // Al cambiar el objetivo, sugerir metas por defecto
  modal.querySelector('#pfGoal').onchange = e => {
    const sug = DEFAULT_GOALS_BY_OBJ[e.target.value];
    if (!sug) return;
    modal.querySelectorAll('.training-goal').forEach(inp => {
      inp.value = sug[inp.dataset.group] ?? '';
    });
  };

  modal.querySelector('#pfSave').onclick = async () => {
    const profile = {
      sex: modal.querySelector('#pfSex').value || null,
      birthdate: modal.querySelector('#pfBirth').value || null,
      height_cm: +modal.querySelector('#pfHeight').value || null,
      activity_level: modal.querySelector('#pfActivity').value || null,
      goal: modal.querySelector('#pfGoal').value || null
    };

    const newGoals = {};
    modal.querySelectorAll('.training-goal').forEach(inp => {
      const v = +inp.value;
      if (!isNaN(v) && v >= 0) newGoals[inp.dataset.group] = v;
    });
    state.settings.trainingGoals = newGoals;
    state.settings.silhouette = modal.querySelector('#pfBody').value === 'female' ? 'female' : 'male';
    const weeklyGoal = +modal.querySelector('#pfWeeklySessions').value;
    if (!isNaN(weeklyGoal) && weeklyGoal > 0) {
      state.settings.weeklySessionGoal = weeklyGoal;
    }

    try {
      if (USE_SUPABASE) {
        await SB.upsertUserProfile(profile);
        await saveSettings();
      } else {
        state.db.userProfile = profile;
        saveLocal();
        await saveSettings();
      }
      modal.remove();
      if (_onDataChanged) await _onDataChanged();
    } catch (e) { alert('Error: ' + e.message); }
  };
}
