// =========================================================
// js/features/progress/bodyweight.js
// Peso corporal + métricas derivadas (IMC, TMB, TDEE, etc.)
// Solo pinta en los contenedores del nuevo layout.
// =========================================================
import { $, $$, fmtDateLong, todayLocalISO, kgToDisplay, unitLabel } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { saveLocal } from '../../core/persistence.js';
import { drawLineChart } from '../../charts/line.js';
import { USE_SUPABASE } from '../../../config.js';
import * as SB from '../../../supabase-client.js';
import {
  calcBMI, bmiCategoryForActivity,
  calcTMI, tmiCategory,
  calcBMR, calcTDEE, calcNavyBodyFat, ageFromBirthdate,
  waistRisk, waistRiskLabel
} from '../../core/body-metrics.js';

export function renderBodyweightCard(onDataChanged) {
  const logs = [...state.db.bodyweight].sort((a,b) => a.date.localeCompare(b.date));
  const last = logs[logs.length - 1];
  const goal = state.db.userGoals?.target_weight_kg;
  const unit = unitLabel();

  // Cabecera del historial
  const lastEl = $('#bwLast');
  const dateEl = $('#bwDate');
  if (lastEl) lastEl.textContent = last ? `${kgToDisplay(last.weight)} ${unit}` : '—';
  if (dateEl) {
    let txt = last ? fmtDateLong(last.date) : 'Sin registros';
    if (last && goal) {
      const diff = kgToDisplay(last.weight - goal);
      const sign = diff > 0 ? '+' : '';
      txt += ` · objetivo ${kgToDisplay(goal)} ${unit} (${sign}${diff})`;
    }
    dateEl.textContent = txt;
  }

  // Métricas derivadas
  const profile = state.db.userProfile || {};
  const age = ageFromBirthdate(profile.birthdate);

  if (last && profile.height_cm) {
    const bmi = calcBMI(last.weight, profile.height_cm);
    const el = $('#metricBMI');
    if (el) el.textContent = bmi != null
      ? `${bmi} (${bmiCategoryForActivity(bmi, profile.activity_level)})`
      : '—';
  } else {
    const el = $('#metricBMI'); if (el) el.textContent = '—';
  }

  if (last && profile.height_cm) {
    const tmi = calcTMI(last.weight, profile.height_cm);
    const el = $('#metricTMI');
    if (el) el.textContent = tmi != null
      ? `${tmi} (${tmiCategory(tmi)})`
      : '—';
  } else {
    const el = $('#metricTMI'); if (el) el.textContent = '—';
  }

  if (last && profile.height_cm && age != null && profile.sex) {
    const bmr = calcBMR(last.weight, profile.height_cm, age, profile.sex);
    const elBMR = $('#metricBMR'); if (elBMR) elBMR.textContent = bmr != null ? `${bmr} kcal` : '—';
    const tdee = calcTDEE(bmr, profile.activity_level);
    const elTDEE = $('#metricTDEE'); if (elTDEE) elTDEE.textContent = tdee != null ? `${tdee} kcal` : '—';
  } else {
    const elBMR = $('#metricBMR'); if (elBMR) elBMR.textContent = '—';
    const elTDEE = $('#metricTDEE'); if (elTDEE) elTDEE.textContent = '—';
  }

  const measures = [...state.db.body_measurements].sort((a,b) => b.date.localeCompare(a.date))[0];
  const bfEl = $('#metricBF');
  if (bfEl) {
    if (measures && profile.height_cm && profile.sex) {
      const bf = calcNavyBodyFat({
        sex: profile.sex,
        heightCm: profile.height_cm,
        neck: measures.neck,
        waist: measures.waist,
        hips: measures.hips
      });
      bfEl.textContent = bf != null ? `${bf}%` : '—';
    } else {
      bfEl.textContent = '—';
    }
  }

  const riskEl = $('#metricWaistRisk');
  if (riskEl) {
    if (measures && measures.waist && profile.sex) {
      const risk = waistRisk(measures.waist, profile.sex);
      riskEl.textContent = waistRiskLabel(risk);
      riskEl.className = 'metric-risk ' + (risk || '');
    } else {
      riskEl.textContent = '—';
      riskEl.className = 'metric-risk';
    }
  }

  // Gráfica
  const displayLogs = logs.map(l => ({ x: l.date, y: kgToDisplay(l.weight) }));
  const displayGoal = goal != null ? kgToDisplay(goal) : null;
  const chartEl = $('#bwChart');
  if (chartEl) {
    chartEl.innerHTML = logs.length >= 2
      ? drawLineChart(displayLogs, {
          color: state.settings.accent,
          target: displayGoal,
          height: 280,
          valueFormat: v => v.toLocaleString('es-CR', { minimumFractionDigits: 1, maximumFractionDigits: 1 }),
          xFormat: d => {
            const date = new Date(d);
            return `${date.getDate()}/${date.getMonth() + 1}`;
          }
        })
      : '<div class="empty" style="padding:20px 0">Registra tu peso 2+ veces para ver la tendencia.</div>';
  }

  // Lista
  const listEl = $('#bwList');
  if (listEl) {
    listEl.innerHTML = [...logs].reverse().slice(0, 15).map(l => `
      <div class="hist-set">
        <span class="hs-num">⚖</span>
        <span class="hs-val">${kgToDisplay(l.weight)} ${unit}</span>
        ${l.body_fat_pct ? `<span class="hs-rpe">${l.body_fat_pct}% grasa</span>` : ''}
        <span class="statline">${fmtDateLong(l.date)}</span>
        <button class="danger" data-del-bw="${l.id}" style="margin-left:auto">×</button>
      </div>
    `).join('') || '<div class="empty">Sin registros todavía.</div>';

    $$('#bwList [data-del-bw]').forEach(b => {
      b.onclick = async () => {
        const id = b.dataset.delBw;
        try {
          if (USE_SUPABASE) await SB.deleteBodyweight(id);
          else {
            state.db.bodyweight = state.db.bodyweight.filter(x => String(x.id) !== String(id));
            saveLocal();
          }
          if (onDataChanged) await onDataChanged();
        } catch (e) { alert('Error: ' + e.message); }
      };
    });
  }
}
