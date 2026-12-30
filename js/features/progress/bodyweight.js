// =========================================================
// js/features/progress/bodyweight.js
// Peso corporal + métricas derivadas (IMC, TMB, TDEE, etc.)
// Solo pinta en los contenedores del nuevo layout.
// =========================================================
import { icon } from '../../core/icons.js';
import { bodyFatInfo, bodyGoals, fmtGoal, openGoals } from './goals.js';
import { $, $$, esc, fmtDateLong, todayLocalISO, kgToDisplay, unitLabel } from '../../core/utils.js';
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

  // Resumen rápido arriba (peso, metas de peso y grasa, ritmo)
  renderSummary(logs, goal, unit);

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
          valueFormat: v => `${fmt1(v)}`,
          tipDateFormat: t => `${fmtDateLong(t)}`,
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
    const countEl = $('#bwCount');
    if (countEl) countEl.textContent = logs.length ? `${logs.length} registros` : '';
    listEl.innerHTML = [...logs].reverse().map(l => `
      <div class="hist-set">
        <span class="hs-num">${icon('scale', 18)}</span>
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

// ---------------------------------------------------------
// Resumen rápido
// ---------------------------------------------------------
const DAY = 24 * 60 * 60 * 1000;

function fmt1(v) {
  return (+v).toLocaleString('es-CR', { minimumFractionDigits: 1, maximumFractionDigits: 1 });
}
function fmtSigned(v) {
  const r = Math.round(v * 10) / 10;
  if (r === 0) return '0,0';
  return (r > 0 ? '+' : '−') + fmt1(Math.abs(r));
}
function fmtShort(d) {
  return new Date(d).toLocaleDateString('es-CR', { day: 'numeric', month: 'short' });
}
function time(d) { return new Date(d).getTime(); }

// Pendiente (kg por día) con mínimos cuadrados
function slopePerDay(points) {
  if (points.length < 2) return null;
  const t0 = time(points[0].date);
  const xs = points.map(p => (time(p.date) - t0) / DAY);
  const ys = points.map(p => +p.weight);
  const n = xs.length;
  const mx = xs.reduce((a, b) => a + b, 0) / n;
  const my = ys.reduce((a, b) => a + b, 0) / n;
  let num = 0, den = 0;
  for (let i = 0; i < n; i++) { num += (xs[i] - mx) * (ys[i] - my); den += (xs[i] - mx) ** 2; }
  return den ? num / den : null;
}

// Tendencia de las últimas semanas (kg por semana), o null si no hay datos suficientes
function weeklyTrend(logs) {
  if (logs.length < 2) return null;
  const lastT = time(logs[logs.length - 1].date);
  for (const days of [28, 56, 120]) {
    const win = logs.filter(l => time(l.date) >= lastT - days * DAY);
    const span = (lastT - time(win[0].date)) / DAY;
    if (win.length >= 3 && span >= 10) {
      const s = slopePerDay(win);
      return s == null ? null : { perWeek: s * 7, days };
    }
  }
  return null;
}

function renderSummary(logs, goal, unit) {
  const el = $('#bwSummary');
  if (!el) return;
  const last = logs[logs.length - 1];
  if (!last) {
    el.innerHTML = `<button type="button" class="bw-sum-empty bw-add-tap">Registrá tu peso para ver tu resumen <span class="bw-add-chip">+ Registrar peso</span></button>`;
    el.querySelector('.bw-add-tap').onclick = () => document.dispatchEvent(new CustomEvent('gymtrack:addWeight'));
    return;
  }

  const lastT = time(last.date);
  const u = unit;

  // Cambio en ~30 días (contra el registro más cercano a hace 30 días)
  const ref30 = [...logs].reverse().find(l => time(l.date) <= lastT - 30 * DAY);
  const refPoint = ref30 || (logs.length > 1 ? logs[0] : null);
  let changeHint = 'Primer registro';
  if (refPoint && refPoint !== last) {
    const delta = kgToDisplay(last.weight) - kgToDisplay(refPoint.weight);
    changeHint = ref30
      ? `${fmtSigned(delta)} ${u} en 30 días`
      : `${fmtSigned(delta)} ${u} desde ${fmtShort(refPoint.date)}`;
  }

  // Ritmo
  const trend = weeklyTrend(logs);
  let paceVal = '—', paceHint = 'Faltan datos (2+ semanas)';
  if (trend) {
    const w = kgToDisplay(Math.abs(trend.perWeek)) * Math.sign(trend.perWeek);
    paceVal = `${fmtSigned(w)} ${u}/sem`;
    paceHint = Math.abs(trend.perWeek) < 0.05
      ? `Estable · últimas ${Math.round(trend.days / 7)} semanas`
      : `${trend.perWeek < 0 ? 'Bajando' : 'Subiendo'} · últimas ${Math.round(trend.days / 7)} semanas`;
  }

  // A este ritmo, cuándo llega al peso meta (o si se aleja)
  if (goal != null && trend && Math.abs(trend.perWeek) >= 0.05 && Math.abs(goal - last.weight) >= 0.3) {
    const remainingKg = goal - last.weight;
    if (Math.sign(trend.perWeek) === Math.sign(remainingKg)) {
      const weeks = Math.abs(remainingKg / trend.perWeek);
      const eta = new Date(lastT + weeks * 7 * DAY);
      paceHint += weeks > 104
        ? ' · meta en más de 2 años a este ritmo'
        : ` · meta en ~${Math.max(1, Math.round(weeks))} sem a este ritmo (${eta.toLocaleDateString('es-CR', { month: 'short', year: 'numeric' })})`;
    } else paceHint += ' · a este ritmo te alejás de la meta';
  }

  // Metas: cada una con lo de hoy y lo que falta. Tocarlas abre la ventana.
  const goals = bodyGoals();
  const bf = bodyFatInfo();
  let bfNote = '';
  if (bf) {
    bfNote = `${bf.main.method} · ${fmtShort(bf.main.date)}`;
    if (bf.other && Math.abs(bf.other.value - bf.main.value) >= 2) {
      bfNote += ` (${bf.other.method === 'US Navy (medidas)' ? 'Navy' : 'registrado'}: ${fmt1(bf.other.value)} %)`;
    }
  }
  const goalCell = (label, g, noNow, note = '') => `
      <button type="button" class="bw-sum-cell bw-goal${g.done ? ' good' : ''}" data-goals aria-label="${esc([
        label, g.goal != null ? `${fmtGoal(g.goal)} ${g.unit}` : 'poner meta', g.goal != null && g.now != null ? g.say : '',
        g.now != null ? `hoy ${fmtGoal(g.now)} ${g.unit}` : noNow
      ].filter(Boolean).join(', '))}">
        <span>${label}</span>
        ${g.goal != null ? `<b>${fmtGoal(g.goal)} ${esc(g.unit)}</b>` : '<em>Poner meta</em>'}
        ${g.goal != null && g.now != null ? `<em class="bw-left">${esc(g.text)}</em>` : ''}
        <small>${g.now != null ? `hoy ${fmtGoal(g.now)} ${esc(g.unit)}` : noNow}${note ? ` · ${esc(note)}` : ''}</small>
      </button>`;

  el.innerHTML = `
    <div class="bw-sum-main">
      <button type="button" class="bw-add-tap" aria-label="Registrar peso de hoy">
        <span class="bw-sum-label">Peso actual <span class="bw-add-chip">+ Registrar</span></span>
        <b class="bw-sum-weight">${fmt1(kgToDisplay(last.weight))} <small>${u}</small></b>
      </button>
      <div class="bw-sum-side">
        <span>${esc(changeHint)}</span>
        <small class="muted">${fmtShort(last.date)}</small>
      </div>
    </div>
    <div class="bw-sum-grid">
${goalCell('Meta de peso', goals.weight, 'sin peso anotado')}
      ${goalCell('Meta de grasa', goals.fat, 'sin medir todavía', bfNote)}
      <div class="bw-sum-cell bw-pace">
        <span>Ritmo</span><b>${esc(paceVal)}</b><small>${esc(paceHint)}</small>
      </div>
    </div>`;
  el.querySelector('.bw-add-tap').onclick = () => document.dispatchEvent(new CustomEvent('gymtrack:addWeight'));
  el.querySelectorAll('[data-goals]').forEach(b => { b.onclick = openGoals; });
}
