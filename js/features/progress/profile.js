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

// Límite razonable de series por semana para cada grupo
const GOAL_MAX_SETS = 30;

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
          <option value="m" ${(p.sex || (body === 'female' ? 'f' : 'm')) === 'm' ? 'selected' : ''}>Hombre</option>
          <option value="f" ${(p.sex || (body === 'female' ? 'f' : 'm')) === 'f' ? 'selected' : ''}>Mujer</option>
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

        <div class="profile-section-title pf-goal-title">
          <span>Meta semanal (series por grupo)</span>
          <button type="button" class="pf-goal-edit-btn" id="pfGoalEdit">Editar</button>
        </div>
        <div class="pf-goal-view" id="pfGoalView"></div>
        <div class="pf-goal-edit hidden" id="pfGoalEditBox">
          ${Object.keys(MUSCLE_LABELS).map(k => `
            <label class="muted">${MUSCLE_LABELS[k]}</label>
            <input class="input training-goal" data-group="${k}" type="number" min="0" max="${GOAL_MAX_SETS}" step="1" inputmode="numeric" value="${goals[k] ?? ''}">
          `).join('')}
          <p class="pf-goal-note">Entre 0 y ${GOAL_MAX_SETS} series por semana en cada grupo.</p>
          <button type="button" class="secondary pf-goal-reset" id="pfGoalReset">Volver a las del objetivo</button>
        </div>

        <button class="primary" id="pfSave" type="button">Guardar</button>
      </div>
    </div>`;
  document.body.appendChild(modal);
  segmentSelect(modal.querySelector('#pfSex'));
  modal.querySelector('[data-close]').onclick = () => modal.remove();
  modal.onclick = e => { if (e.target === modal) modal.remove(); };

  // Meta semanal: se ve como lista; «Editar» abre los números (con límite)
  const goalInputs = () => [...modal.querySelectorAll('.training-goal')];
  const clampGoal = inp => {
    if (inp.value === '') return;
    const v = Math.round(+inp.value);
    inp.value = isNaN(v) ? '' : String(Math.max(0, Math.min(GOAL_MAX_SETS, v)));
  };
  const paintGoalView = () => {
    const rows = goalInputs().map(inp => {
      const label = MUSCLE_LABELS[inp.dataset.group];
      const v = inp.value === '' ? '—' : `${inp.value} ${+inp.value === 1 ? 'serie' : 'series'}`;
      return `<div class="pf-goal-row"><span>${label}</span><b>${v}</b></div>`;
    }).join('');
    modal.querySelector('#pfGoalView').innerHTML = rows;
  };
  const applyGoalDefaults = () => {
    const sug = DEFAULT_GOALS_BY_OBJ[modal.querySelector('#pfGoal').value];
    if (!sug) return;
    goalInputs().forEach(inp => { inp.value = sug[inp.dataset.group] ?? ''; });
    paintGoalView();
  };
  goalInputs().forEach(inp => {
    inp.onchange = () => { clampGoal(inp); paintGoalView(); };
    inp.onblur = () => { clampGoal(inp); paintGoalView(); };
  });
  modal.querySelector('#pfGoalEdit').onclick = () => {
    const box = modal.querySelector('#pfGoalEditBox');
    const editing = box.classList.toggle('hidden') === false;
    modal.querySelector('#pfGoalView').classList.toggle('hidden', editing);
    modal.querySelector('#pfGoalEdit').textContent = editing ? 'Listo' : 'Editar';
    if (!editing) { goalInputs().forEach(clampGoal); paintGoalView(); }
  };
  modal.querySelector('#pfGoalReset').onclick = applyGoalDefaults;
  paintGoalView();

  // Al cambiar el objetivo, poner las metas del objetivo
  modal.querySelector('#pfGoal').onchange = applyGoalDefaults;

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
      clampGoal(inp);
      if (inp.value === '') return;
      const v = +inp.value;
      if (!isNaN(v) && v >= 0) newGoals[inp.dataset.group] = v;
    });
    state.settings.trainingGoals = newGoals;
    // Un solo ajuste: el sexo decide también la silueta
    state.settings.silhouette = modal.querySelector('#pfSex').value === 'f' ? 'female' : 'male';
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
