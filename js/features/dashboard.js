// =========================================================
// js/features/dashboard.js
// Dashboard: silueta (body/hero.js) + resumen de la semana + 4 tarjetas principales + radar muscular + 4 tarjetas tipo Hevy + series por grupo + últimos entrenos.
// =========================================================
import { $, esc, fmtDateLong, kgToDisplay, unitLabel, lastNDays, inRange, daysBetween, startOfWeek } from '../core/utils.js';
import { workSets } from '../core/set-kind.js';
import { weekSummary } from '../core/progression.js';
import { findExerciseByName } from '../core/utils.js';
import { displayName } from './workout/exercise-guide.js';
import { state } from '../core/state.js';
import { drawRadar } from '../charts/radar.js';
import { renderSilHero } from './body/hero.js';

const RADAR_LABELS = {
  chest:'Pecho', back:'Espalda', legs:'Piernas',
  core:'Core', arms:'Brazos', shoulders:' Hombros'
};
const RADAR_ORDER = ['back','chest','legs','core','arms','shoulders'];

export function renderDashboard() {
  renderSilHero();   // la silueta, pieza central de Inicio
  renderWeekSummary();
  renderTopCards();
  renderRadar();
  renderStatsCards();
  renderSetsByGroup();
  renderRecent();
}

// =========================================================
// Resumen de la semana: lunes → ahora, contra la semana pasada hasta
// el mismo momento (así un martes no se compara con una semana entera).
// =========================================================
function deltaHtml(cur, prev, { pct = false } = {}) {
  if (!cur && !prev) return '<small>&nbsp;</small>';
  if (pct) {
    if (!prev) return '<small class="up">nuevo</small>';
    const p = Math.round((cur / prev - 1) * 100);
    const cls = p > 0 ? 'up' : p < 0 ? 'down' : '';
    return `<small class="${cls}">${p > 0 ? '↑' : p < 0 ? '↓' : '='} ${Math.abs(p)}%</small>`;
  }
  const d = cur - prev;
  const cls = d > 0 ? 'up' : d < 0 ? 'down' : '';
  return `<small class="${cls}">${d > 0 ? '↑' : d < 0 ? '↓' : '='} ${Math.abs(d)}</small>`;
}

function shortName(name) {
  const ex = findExerciseByName(name);
  return ex ? displayName(ex) : name;
}

function renderWeekSummary() {
  const box = document.getElementById('weekSummary');
  if (!box) return;
  const sum = weekSummary(state.db.workouts);
  const { current: c, previous: p, records } = sum;
  const unit = unitLabel();
  const since = sum.start.toLocaleDateString('es-CR', { weekday: 'short', day: 'numeric' });

  if (!c.count && !p.count) {
    box.innerHTML = `
      <div class="week-sum-head"><h2>Tu semana</h2><small>desde el ${esc(since)}</small></div>
      <p class="week-sum-note">Todavía no entrenaste esta semana.</p>`;
    return;
  }

  const vol = Math.round(kgToDisplay(c.volume) || 0);
  const recText = records.length
    ? `Récords: ${records.slice(0, 2).map(r =>
        `<b>${esc(shortName(r.name))}</b> ${esc(String(kgToDisplay(r.w)).replace('.', ','))} ${unit} × ${r.reps}`
      ).join(' · ')}${records.length > 2 ? ` · y ${records.length - 2} más` : ''}`
    : (c.count ? 'Sin récords nuevos esta semana.' : `Todavía no entrenaste esta semana. La pasada a esta altura llevabas ${p.count}.`);

  box.innerHTML = `
    <div class="week-sum-head"><h2>Tu semana</h2><small>desde el ${esc(since)} · vs. semana pasada a esta altura</small></div>
    <div class="week-sum-stats">
      <div class="week-sum-stat"><span>Entrenos</span><b>${c.count}</b>${deltaHtml(c.count, p.count)}</div>
      <div class="week-sum-stat"><span>Series</span><b>${c.sets}</b>${deltaHtml(c.sets, p.sets)}</div>
      <div class="week-sum-stat"><span>Volumen</span><b>${vol.toLocaleString('es-CR')} ${unit}</b>${deltaHtml(c.volume, p.volume, { pct: true })}</div>
    </div>
    <p class="week-sum-note">${recText}</p>`;
}

// =========================================================
// 4 tarjetas principales
// =========================================================
function renderTopCards() {
  // Esta semana (últimos 7 días)
  const { desde, hasta } = lastNDays(7);
  const weekWorkouts = state.db.workouts.filter(w => inRange(w.date, desde, hasta));

  // Último entreno
  const last = state.db.workouts[0];

  // Racha: semanas consecutivas con al menos 1 workout
  let streak = 0;
  if (state.db.workouts.length) {
    let cursor = startOfWeek(new Date());
    // Si esta semana no entrenaste, empezamos desde la semana pasada
    const hasThisWeek = state.db.workouts.some(w => new Date(w.date) >= cursor);
    if (!hasThisWeek) cursor.setDate(cursor.getDate() - 7);

    while (true) {
      const weekEnd = new Date(cursor); weekEnd.setDate(weekEnd.getDate() + 6); weekEnd.setHours(23,59,59,999);
      const hasWeek = state.db.workouts.some(w => {
        const t = new Date(w.date);
        return t >= cursor && t <= weekEnd;
      });
      if (!hasWeek) break;
      streak++;
      cursor.setDate(cursor.getDate() - 7);
    }
  }

  // Meta semanal (rueda SVG): sesiones esta semana calendario / objetivo (default 5)
  const weekStart = startOfWeek(new Date());
  const sessionsThisWeek = state.db.workouts.filter(w => new Date(w.date) >= weekStart).length;
  const goal = state.settings.weeklySessionGoal || 5;

  $('#cardWeekVal').textContent = weekWorkouts.length;
   $('#cardLastVal').textContent = last ? esc(last.name) : '—';
  const lastSub = $('#cardLastSub');
  if (lastSub) {
    if (!last) {
      lastSub.textContent = 'Sin registros';
    } else {
      const d = daysBetween(last.date, new Date());
      lastSub.textContent = d === 0 ? 'hoy' : (d === 1 ? 'hace 1 día' : `hace ${d} días`);
    }
  }
  $('#cardStreakVal').textContent = `${streak} sem.`;
  $('#cardGoalRing').innerHTML = drawProgressRing(sessionsThisWeek, goal);
  $('#cardGoalSub').textContent = `${sessionsThisWeek} / ${goal} sesiones`;
}

// Rueda SVG
function drawProgressRing(current, goal) {
  const size = 56, stroke = 6;
  const r = (size - stroke) / 2;
  const c = 2 * Math.PI * r;
  const pct = Math.min(1, current / Math.max(1, goal));
  const dash = pct * c;
  const color = state.settings.accent;
  return `
    <svg width="${size}" height="${size}" viewBox="0 0 ${size} ${size}" class="ring-svg">
      <circle cx="${size/2}" cy="${size/2}" r="${r}" fill="none" stroke="var(--line)" stroke-width="${stroke}"/>
      <circle cx="${size/2}" cy="${size/2}" r="${r}" fill="none" stroke="${color}" stroke-width="${stroke}"
              stroke-dasharray="${dash} ${c}" stroke-linecap="round"
              transform="rotate(-90 ${size/2} ${size/2})"/>
      <text x="50%" y="52%" text-anchor="middle" dominant-baseline="middle"
            fill="currentColor" font-size="13" font-weight="700">${current}</text>
    </svg>`;
}

// =========================================================
// Radar
// =========================================================
function renderRadar() {
  const range = state.progressRange || 30;
  const { desde, hasta } = lastNDays(range);
  const prevHasta = new Date(desde); prevHasta.setDate(prevHasta.getDate() - 1);
  const prevDesde = new Date(prevHasta); prevDesde.setDate(prevDesde.getDate() - (range - 1));

  const curSets = setsByGroup(state.db.workouts.filter(w => inRange(w.date, desde, hasta)));
  const prevSets = setsByGroup(state.db.workouts.filter(w => inRange(w.date, prevDesde, prevHasta)));

  const goals = state.settings.trainingGoals || {};
  const current = RADAR_ORDER.map(g => {
    const goal = goals[g] || 10;
    return Math.min(1, (curSets[g] || 0) / (goal * (range / 7)));
  });
  const previous = RADAR_ORDER.map(g => {
    const goal = goals[g] || 10;
    return Math.min(1, (prevSets[g] || 0) / (goal * (range / 7)));
  });

  $('#radarChart').innerHTML = drawRadar({
    labels: RADAR_ORDER.map(g => RADAR_LABELS[g]),
    current,
    previous,
    color: state.settings.accent,
    previousColor: 'var(--muted)',
    size: 400
  });

  const sel = $('#radarRange');
  if (sel) {
    sel.value = String(range);
    sel.onchange = () => {
      state.progressRange = +sel.value;
      renderDashboard();
    };
  }
}

function setsByGroup(workouts) {
  const out = {};
  workouts.forEach(w => {
    (w.ex || []).forEach(b => {
      const ex = state.db.exercises.find(e => e.name === b.name);
      const rg = ex?.radar_group || autoRadarFromMuscle(ex?.muscle_group);
      if (!rg) return;
      out[rg] = (out[rg] || 0) + workSets(b).length;
    });
  });
  return out;
}

function autoRadarFromMuscle(mg) {
  if (!mg) return null;
  const k = mg.toLowerCase();
  if (k === 'pecho') return 'chest';
  if (k === 'espalda') return 'back';
  if (k === 'hombros') return 'shoulders';
  if (k === 'bíceps' || k === 'biceps' || k === 'tríceps' || k === 'triceps') return 'arms';
  if (k === 'piernas' || k === 'glúteos' || k === 'gluteos') return 'legs';
  if (k === 'core') return 'core';
  return null;
}

// =========================================================
// 4 tarjetas tipo Hevy (debajo del radar)
// =========================================================
function renderStatsCards() {
  const range = state.progressRange || 30;
  const { desde, hasta } = lastNDays(range);
  const prevHasta = new Date(desde); prevHasta.setDate(prevHasta.getDate() - 1);
  const prevDesde = new Date(prevHasta); prevDesde.setDate(prevDesde.getDate() - (range - 1));

  const curWorkouts = state.db.workouts.filter(w => inRange(w.date, desde, hasta));
  const prevWorkouts = state.db.workouts.filter(w => inRange(w.date, prevDesde, prevHasta));

  const curStats = computeStats(curWorkouts);
  const prevStats = computeStats(prevWorkouts);

  const arrow = (cur, prev) => {
    if (!prev && !cur) return '';
    const diff = cur - prev;
    const cls = diff > 0 ? 'up' : diff < 0 ? 'down' : 'flat';
    const sym = diff > 0 ? '↑' : diff < 0 ? '↓' : '·';
    return `<span class="delta ${cls}">${sym} ${Math.abs(diff).toLocaleString()}</span>`;
  };

  $('#statWorkouts').innerHTML = `${curStats.count} ${arrow(curStats.count, prevStats.count)}`;
  $('#statVolume').innerHTML = `${Math.round(kgToDisplay(curStats.volume)).toLocaleString()} ${unitLabel()} ${arrow(Math.round(curStats.volume), Math.round(prevStats.volume))}`;
  $('#statSets').innerHTML = `${curStats.sets} ${arrow(curStats.sets, prevStats.sets)}`;
  $('#statPRs').innerHTML = `${curStats.prs} ${arrow(curStats.prs, prevStats.prs)}`;

  $('#statWorkoutsLabel').textContent = `Entrenos (${range} días)`;
  $('#statVolumeLabel').textContent = `Volumen (${range} días)`;
  $('#statSetsLabel').textContent = `Series (${range} días)`;
  $('#statPRsLabel').textContent = `Récords (${range} días)`;
}

function computeStats(workouts) {
  let volume = 0, sets = 0, prs = 0;
  const bestByExercise = {};
  workouts.forEach(w => {
    (w.ex || []).forEach(b => {
      sets += workSets(b).length;
      workSets(b).forEach(s => {
        volume += (s.w || 0) * (s.reps || 0);
        const est = (s.w || 0) * (1 + (s.reps || 0) / 30);
        if (!bestByExercise[b.name] || est > bestByExercise[b.name]) bestByExercise[b.name] = est;
      });
    });
  });
  Object.entries(bestByExercise).forEach(([name, best]) => {
    const prevBest = state.db.workouts
      .filter(w => !workouts.includes(w))
      .flatMap(w => (w.ex || []).filter(e => e.name === name))
      .flatMap(b => workSets(b))
      .reduce((mx, s) => Math.max(mx, (s.w || 0) * (1 + (s.reps || 0) / 30)), 0);
    if (best > prevBest) prs++;
  });
  return { count: workouts.length, volume, sets, prs };
}

// =========================================================
// Series por grupo (barras horizontales)
// =========================================================
function renderSetsByGroup() {
  const range = state.progressRange || 30;
  const { desde, hasta } = lastNDays(range);
  const cur = setsByGroup(state.db.workouts.filter(w => inRange(w.date, desde, hasta)));
  const goals = state.settings.trainingGoals || {};

  const max = Math.max(1, ...RADAR_ORDER.map(g => cur[g] || 0));

  $('#setsByGroup').innerHTML = RADAR_ORDER.map(g => {
    const v = cur[g] || 0;
    const goal = (goals[g] || 10) * (range / 7);
    const w = (v / max) * 100;
    const gw = Math.min(100, (goal / max) * 100);
    return `
      <div class="bar-row">
        <div class="bar-label">${RADAR_LABELS[g]}</div>
        <div class="bar-track">
          <div class="bar-fill" style="width:${w}%"></div>
          <div class="bar-goal" style="left:${gw}%"></div>
        </div>
        <div class="bar-value">${v}</div>
      </div>`;
  }).join('');
}

// =========================================================
// Últimos entrenos
// =========================================================
function renderRecent() {
  const ws = state.db.workouts.slice(0, 5);
  $('#recent').innerHTML = ws.map(w => {
    const totalSets = (w.ex || []).reduce((a,e) => a + workSets(e).length, 0);
    return `<div class="row">
       <div>
         <b>${esc(w.name)}</b>
         <div class="statline">${w.ex.length} ejercicios · ${totalSets} series</div>
       </div>
       <span class="date">${fmtDateLong(w.date)}</span>
     </div>`;
  }).join('') || '<div class="empty">Todavía no hay entrenamientos.</div>';
}
