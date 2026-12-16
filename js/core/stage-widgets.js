// =========================================================
// js/core/stage-widgets.js
// Teléfono: datos rápidos y botones alrededor de la silueta fija, distintos
// en cada sección (Inicio, Entrenar, Progreso, Rutinas). Van en cuatro
// lugares que la silueta deja libres: al lado de la cabeza (arriba) y al
// lado de las piernas (abajo).
// Los botones solo tocan botones que ya existen en la pantalla, así hacen
// exactamente lo mismo que antes.
// =========================================================
import { esc, kgToDisplay, unitLabel, lastNDays, inRange, startOfWeek, daysBetween } from './utils.js';
import { state, todayDayKey } from './state.js';
import { workSets } from './set-kind.js';

const SLOTS = ['tl', 'tr', 'bl', 'br'];
let lastPage = 'dashboard';
let summary = { totalSets: 0, totalVol: 0 };

const click = (sel) => () => document.querySelector(sel)?.click();

// ---------------------------------------------------------
// Piezas
// ---------------------------------------------------------
function stat(label, value, sub = '') {
  return { html: `<span class="sw-label">${esc(label)}</span><b class="sw-val">${esc(String(value))}</b>${sub ? `<small class="sw-sub">${esc(sub)}</small>` : ''}` };
}

function ring(label, current, goal) {
  const size = 46, stroke = 5, r = (size - stroke) / 2, c = 2 * Math.PI * r;
  const pct = Math.min(1, current / Math.max(1, goal));
  return {
    html: `<svg class="sw-ring" width="${size}" height="${size}" viewBox="0 0 ${size} ${size}" aria-hidden="true">
        <circle cx="${size / 2}" cy="${size / 2}" r="${r}" fill="none" stroke="var(--line)" stroke-width="${stroke}"/>
        <circle cx="${size / 2}" cy="${size / 2}" r="${r}" fill="none" stroke="var(--accent)" stroke-width="${stroke}"
          stroke-dasharray="${pct * c} ${c}" stroke-linecap="round" transform="rotate(-90 ${size / 2} ${size / 2})"/>
        <text x="50%" y="53%" text-anchor="middle" dominant-baseline="middle" fill="currentColor" font-size="13" font-weight="700">${current}</text>
      </svg><span class="sw-label">${esc(label)}</span><small class="sw-sub">${current} de ${goal}</small>`,
    aria: `${label}: ${current} de ${goal}`
  };
}

function bars(label, values, sub = '') {
  const max = Math.max(1, ...values);
  return {
    html: `<span class="sw-label">${esc(label)}</span>
      <span class="sw-bars" aria-hidden="true">${values.map(v => `<i style="height:${Math.max(6, Math.round((v / max) * 100))}%" class="${v ? 'on' : ''}"></i>`).join('')}</span>
      ${sub ? `<small class="sw-sub">${esc(sub)}</small>` : ''}`,
    aria: `${label}: ${values.join(', ')}`
  };
}

function button(icon, label, onClick, primary = false) {
  return { html: `<span class="sw-ico" aria-hidden="true">${icon}</span><span class="sw-btn-label">${esc(label)}</span>`, onClick, button: true, primary };
}

// ---------------------------------------------------------
// Datos
// ---------------------------------------------------------
const workouts = () => state.db.workouts || [];

function setsOf(w) {
  return (w.ex || []).reduce((a, b) => a + workSets(b).length, 0);
}

function setsPerDay(days) {
  const out = [];
  for (let i = days - 1; i >= 0; i--) {
    const d = new Date(); d.setHours(0, 0, 0, 0); d.setDate(d.getDate() - i);
    const e = new Date(d); e.setHours(23, 59, 59, 999);
    out.push(workouts().filter(w => inRange(w.date, d, e)).reduce((a, w) => a + setsOf(w), 0));
  }
  return out;
}

function setsPerWeek(weeks) {
  const out = [];
  const start = startOfWeek(new Date());
  for (let i = weeks - 1; i >= 0; i--) {
    const d = new Date(start); d.setDate(d.getDate() - 7 * i);
    const e = new Date(d); e.setDate(e.getDate() + 6); e.setHours(23, 59, 59, 999);
    out.push(workouts().filter(w => inRange(w.date, d, e)).reduce((a, w) => a + setsOf(w), 0));
  }
  return out;
}

function streakWeeks() {
  const ws = workouts();
  if (!ws.length) return 0;
  let streak = 0;
  const cursor = startOfWeek(new Date());
  if (!ws.some(w => new Date(w.date) >= cursor)) cursor.setDate(cursor.getDate() - 7);
  while (streak < 520) {
    const end = new Date(cursor); end.setDate(end.getDate() + 6); end.setHours(23, 59, 59, 999);
    if (!ws.some(w => { const t = new Date(w.date); return t >= cursor && t <= end; })) break;
    streak++;
    cursor.setDate(cursor.getDate() - 7);
  }
  return streak;
}

function ago(date) {
  const d = daysBetween(date, new Date());
  return d <= 0 ? 'hoy' : d === 1 ? 'ayer' : `hace ${d} días`;
}

function todayRoutines() {
  const key = todayDayKey();
  return (state.db.routines || []).filter(r =>
    r.scheduled_day && String(r.scheduled_day).split(',').map(s => s.trim()).includes(key));
}

function fmtVol(kg) {
  const v = Math.round(kgToDisplay(kg) || 0);
  return v >= 10000 ? `${(v / 1000).toFixed(1)}k` : v.toLocaleString();
}

// ---------------------------------------------------------
// Qué va en cada sección
// ---------------------------------------------------------
function widgetsFor(page) {
  if (page === 'dashboard') {
    const weekStart = startOfWeek(new Date());
    const thisWeek = workouts().filter(w => new Date(w.date) >= weekStart).length;
    const goal = state.settings.weeklySessionGoal || 5;
    const per = setsPerDay(7);
    const streak = streakWeeks();
    return {
      tl: ring('Meta semanal', thisWeek, goal),
      tr: stat('Racha', `${streak}`, streak === 1 ? 'semana' : 'semanas'),
      bl: stat('Series', per.reduce((a, b) => a + b, 0), 'últimos 7 días'),
      br: bars('Esta semana', per, 'series por día')
    };
  }

  if (page === 'workout') {
    const inLog = !document.getElementById('workoutLog')?.classList.contains('hidden');
    if (inLog) {
      const rows = document.querySelectorAll('#exerciseLog .set-row').length;
      const cards = document.querySelectorAll('#exerciseLog .exercise-card').length;
      return {
        tl: stat('Series', `${summary.totalSets}/${rows}`, `${cards} ejercicios`),
        tr: stat('Volumen', fmtVol(summary.totalVol), unitLabel()),
        bl: button('＋', 'Ejercicio', click('#addExercise')),
        br: button('✓', 'Terminar', click('#finalizeWorkout'), true)
      };
    }
    const today = todayRoutines();
    const last = workouts()[0];
    const doneToday = last && daysBetween(last.date, new Date()) <= 0 && new Date(last.date).toDateString() === new Date().toDateString();
    return {
      tl: (today.length && !doneToday)
        ? button('▶', 'Empezar rutina', click('#todayStart'), true)
        : button('＋', 'Entreno libre', click('#homeRegister'), true),
      tr: button('▦', 'Cargar rutina', click('#homeLoad')),
      bl: last ? stat('Último', last.name || 'Entreno', ago(last.date)) : stat('Último', '—', 'sin registros'),
      br: button('◷', 'Historial', click('#homeHistory'))
    };
  }

  if (page === 'progress') {
    const logs = [...(state.db.bodyweight || [])].sort((a, b) => String(a.date).localeCompare(String(b.date)));
    const lastW = logs[logs.length - 1];
    const goal = state.db.userGoals?.target_weight_kg;
    const { desde, hasta } = lastNDays(30);
    const month = workouts().filter(w => inRange(w.date, desde, hasta)).length;
    const unit = unitLabel();
    let sub = unit;
    if (lastW && logs.length > 1) {
      const delta = (kgToDisplay(lastW.weight) - kgToDisplay(logs[logs.length - 2].weight)).toFixed(1);
      sub = `${delta > 0 ? '+' : ''}${delta} ${unit}`;
    }
    return {
      tl: stat('Peso', lastW ? kgToDisplay(lastW.weight) : '—', lastW ? sub : 'sin registros'),
      tr: stat('Meta', goal ? kgToDisplay(goal) : '—', goal ? unit : 'sin meta'),
      bl: stat('Entrenos', month, 'últimos 30 días'),
      br: bars('Series', setsPerWeek(6), 'por semana')
    };
  }

  if (page === 'routines') {
    const routines = state.db.routines || [];
    const today = todayRoutines();
    const exCount = new Set(routines.flatMap(r => (r.ex || []).map(e => typeof e === 'string' ? e : e.name))).size;
    return {
      tl: stat('Rutinas', routines.length, `${exCount} ejercicios`),
      tr: stat('Hoy', today.length ? today.map(r => r.name).join(' + ') : 'Descanso', today.length ? 'toca' : 'sin rutina'),
      bl: button('＋', 'Nueva rutina', click('#newRoutine'), true),
      br: null
    };
  }
  return {};
}

// ---------------------------------------------------------
// Pintar
// ---------------------------------------------------------
export function renderStageWidgets(page = lastPage) {
  lastPage = page;
  const box = document.getElementById('stageWidgets');
  if (!box) return;
  let w = {};
  try { w = widgetsFor(page); } catch (e) { console.warn(e); }
  SLOTS.forEach(slot => {
    const el = box.querySelector(`[data-slot="${slot}"]`);
    if (!el) return;
    const def = w[slot];
    if (!def) { el.hidden = true; el.innerHTML = ''; el.onclick = null; return; }
    el.hidden = false;
    el.className = `stage-widget ${slot}${def.button ? ' is-btn' : ''}${def.primary ? ' is-primary' : ''}`;
    el.innerHTML = def.html;
    if (def.button) {
      el.setAttribute('role', 'button');
      el.tabIndex = 0;
      el.onclick = (e) => { e.stopPropagation(); def.onClick(); };
      el.onkeydown = (e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); def.onClick(); } };
    } else {
      el.removeAttribute('role');
      el.removeAttribute('tabindex');
      el.onclick = (e) => e.stopPropagation();
      el.onkeydown = null;
    }
    if (def.aria) el.setAttribute('aria-label', def.aria); else el.removeAttribute('aria-label');
  });
}

document.addEventListener('gymtrack:summary', e => {
  summary = { ...summary, ...(e.detail || {}) };
  if (lastPage === 'workout') renderStageWidgets('workout');
});
document.addEventListener('gymtrack:focus', () => { if (lastPage === 'workout') renderStageWidgets('workout'); });

// Repinta solo si esa sección es la que se ve
export function refreshStageWidgets(page) {
  if (!page || page === lastPage) renderStageWidgets(lastPage);
}
