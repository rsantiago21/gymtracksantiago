// =========================================================
// js/features/progress/bodyweight.js
// Tarjeta de peso corporal + métricas derivadas (IMC, TMB, TDEE, etc.)
// =========================================================
import { $, $$, fmtDateLong, todayLocalISO, kgToDisplay, displayToKg, unitLabel } from '../../core/utils.js';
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

  $('#bwLast').textContent = last ? `${kgToDisplay(last.weight)} ${unit}` : '—';
  $('#bwDate').textContent = last ? fmtDateLong(last.date) : 'Sin registros';

  if (last && goal) {
    const diff = kgToDisplay(last.weight - goal);
    const sign = diff > 0 ? '+' : '';
    $('#bwDate').textContent += ` · objetivo ${kgToDisplay(goal)} ${unit} (${sign}${diff})`;
  }

  const today = todayLocalISO();
  $('#bwInput').value = '';
  $('#bwFatInput').value = '';
  $('#bwDateInput').value = today;
  $('#goalWeight').value = goal != null ? kgToDisplay(goal) : '';
  $('#goalFat').value = state.db.userGoals?.target_body_fat_pct ?? '';
  $('#bwInput').placeholder = unit;
  $('#goalWeight').placeholder = `${unit} objetivo`;

  // ---------- Métricas derivadas ----------
   // ---------- Métricas derivadas ----------
  const profile = state.db.userProfile || {};
  const age = ageFromBirthdate(profile.birthdate);

  // IMC (con clasificación ajustada por actividad)
  if (last && profile.height_cm) {
    const bmi = calcBMI(last.weight, profile.height_cm);
    $('#metricBMI').textContent = bmi != null
      ? `${bmi} (${bmiCategoryForActivity(bmi, profile.activity_level)})`
      : '—';
  } else {
    $('#metricBMI').textContent = '—';
  }

  // TMI (con clasificación)
  if (last && profile.height_cm) {
    const tmi = calcTMI(last.weight, profile.height_cm);
    $('#metricTMI').textContent = tmi != null
      ? `${tmi} (${tmiCategory(tmi)})`
      : '—';
  } else {
    $('#metricTMI').textContent = '—';
  }

  // TMB y TDEE
  if (last && profile.height_cm && age != null && profile.sex) {
    const bmr = calcBMR(last.weight, profile.height_cm, age, profile.sex);
    $('#metricBMR').textContent = bmr != null ? `${bmr} kcal` : '—';
    const tdee = calcTDEE(bmr, profile.activity_level);
    $('#metricTDEE').textContent = tdee != null ? `${tdee} kcal` : '—';
  } else {
    $('#metricBMR').textContent = '—';
    $('#metricTDEE').textContent = '—';
  }

  // % grasa US Navy
  const measures = [...state.db.body_measurements].sort((a,b) => b.date.localeCompare(a.date))[0];
  if (measures && profile.height_cm && profile.sex) {
    const bf = calcNavyBodyFat({
      sex: profile.sex,
      heightCm: profile.height_cm,
      neck: measures.neck,
      waist: measures.waist,
      hips: measures.hips
    });
    $('#metricBF').textContent = bf != null ? `${bf}%` : '—';
  } else {
    $('#metricBF').textContent = '—';
  }

  // Riesgo por cintura (semáforo)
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
  // ---------- Handlers de guardar ----------
  $('#bwSave').onclick = async () => {
    const weightDisplay = +$('#bwInput').value;
    const weight = displayToKg(weightDisplay);
    const fat = +$('#bwFatInput').value || null;
    const date = $('#bwDateInput').value || today;
    if (!weight) return;
    try {
      if (USE_SUPABASE) {
        await SB.upsertBodyweight(weight, date, fat);
      } else {
        const existing = state.db.bodyweight.find(b => b.date === date);
        if (existing) { existing.weight = weight; existing.body_fat_pct = fat; }
        else state.db.bodyweight.push({ id: Date.now(), weight, body_fat_pct: fat, date, note: '' });
        saveLocal();
      }
      if (onDataChanged) await onDataChanged();
    } catch (e) { alert('Error: ' + e.message); }
  };

  $('#goalSave').onclick = async () => {
    const gwDisplay = +$('#goalWeight').value || null;
    const gw = gwDisplay != null ? displayToKg(gwDisplay) : null;
    const gf = +$('#goalFat').value || null;
    try {
      if (USE_SUPABASE) {
        await SB.upsertGoals(gw, gf);
      } else {
        state.db.userGoals = { target_weight_kg: gw, target_body_fat_pct: gf };
        saveLocal();
      }
      if (onDataChanged) await onDataChanged();
    } catch (e) { alert('Error: ' + e.message); }
  };

  // ---------- Gráfica ----------
  const displayLogs = logs.map(l => ({ x: l.date, y: kgToDisplay(l.weight) }));
  const displayGoal = goal != null ? kgToDisplay(goal) : null;

   $('#bwChart').innerHTML = logs.length >= 2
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

  $('#bwList').innerHTML = [...logs].reverse().slice(0,10).map(l => `
    <div class="hist-set">
      <span class="hs-num">⚖</span>
      <span class="hs-val">${kgToDisplay(l.weight)} ${unit}</span>
      ${l.body_fat_pct ? `<span class="hs-rpe">${l.body_fat_pct}% grasa</span>` : ''}
      <span class="statline">${fmtDateLong(l.date)}</span>
      <button class="danger" data-del-bw="${l.id}" style="margin-left:auto">×</button>
    </div>
  `).join('') || '';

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
