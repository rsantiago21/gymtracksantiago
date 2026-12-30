// =========================================================
// js/core/stage-widgets.js
// Teléfono: datos rápidos y botones alrededor de la silueta fija, distintos
// en cada sección (Inicio, Entrenar, Progreso, Rutinas). Van en cuatro
// lugares que la silueta deja libres: al lado de la cabeza (arriba) y al
// lado de las piernas (abajo).
// Los botones solo tocan botones que ya existen en la pantalla, así hacen
// exactamente lo mismo que antes.
// =========================================================
import { icon } from './icons.js';
import { esc, kgToDisplay, unitLabel, lastNDays, inRange, startOfWeek, daysBetween } from './utils.js';
import { state, todayDayKey } from './state.js';
import { workSets } from './set-kind.js';
import { foodDaySummary, foodLastDays, openFoodLog } from '../features/food/index.js';
import { bodyGoals, fmtGoal, openGoals } from '../features/progress/goals.js';

const SLOTS = ['tl', 'tr', 'ml', 'mr', 'bl', 'br'];
let lastPage = 'dashboard';
let summary = { totalSets: 0, totalVol: 0 };

const click = (sel) => () => document.querySelector(sel)?.click();

// ---------------------------------------------------------
// Piezas
// ---------------------------------------------------------
// Un valor largo (p. ej. el nombre de una rutina) va más chico; completo se ve
// al tocarlo, en el globo.
// Entrenando: el ejercicio actual (el que marca el cuadro de abajo)
function currentCard() {
  const cards = [...document.querySelectorAll('#exerciseLog .exercise-card')];
  return cards.find(c => c.classList.contains('is-current-card'))
    || cards.find(c => c.querySelector('.set-row:not(.done)')) || null;
}

// Lo que sigue en la rutina
function nextExerciseStat() {
  const cards = [...document.querySelectorAll('#exerciseLog .exercise-card')];
  if (!cards.length) return null;
  const cur = currentCard();
  const from = cur ? cards.indexOf(cur) + 1 : 0;
  const next = cards.slice(from).find(c => c.querySelector('.set-row:not(.done)'));
  if (!next) return stat('Sigue', '—', cur ? 'es el último' : 'todo hecho');
  const sets = next.querySelectorAll('.set-row').length;
  return stat('Sigue', next.dataset.exercise || 'Ejercicio', `${sets} ${sets === 1 ? 'serie' : 'series'}`);
}

// Lo que levantaste la última vez en el ejercicio actual (la mejor serie)
function lastTimeStat() {
  const cur = currentCard();
  if (!cur) return null;
  const prevs = [...cur.querySelectorAll('.set-row')].map(r => {
    try { return r.dataset.prev ? JSON.parse(r.dataset.prev) : null; } catch { return null; }
  }).filter(p => p && (p.w || p.reps || p.duration_sec));
  const ago = cur.dataset.prevAgo || '';
  if (!prevs.length) return stat('La última vez', '—', 'sin registro');
  const best = prevs.reduce((a, b) => ((+b.w || 0) * (+b.reps || 1) > (+a.w || 0) * (+a.reps || 1) ? b : a), prevs[0]);
  let value;
  if (best.w) value = `${String(kgToDisplay(best.w)).replace('.', ',')} × ${best.reps || '—'}`;
  else if (best.reps) value = `${best.reps} reps`;
  else value = `${best.duration_sec} s`;
  return stat('La última vez', value, best.w ? `${unitLabel()}${ago ? ' · ' + ago : ''}` : (ago || ''));
}

// "Peso" junto a la silueta: se toca para registrar el peso de hoy
function weightSpot(value, sub) {
  const s = stat('Peso', value, sub);
  s.html = s.html.replace('</span>', ` <i class="sw-add">${icon('plus', 12)}</i></span>`);
  delete s.detail;
  s.onTap = () => document.dispatchEvent(new CustomEvent('gymtrack:addWeight'));
  return s;
}

function stat(label, value, sub = '') {
  const v = String(value);
  const long = v.length > 7 ? ' is-long' : '';
  return {
    html: `<span class="sw-label">${esc(label)}</span><b class="sw-val${long}">${esc(v)}</b>${sub ? `<small class="sw-sub">${esc(sub)}</small>` : ''}`,
    detail: { title: label, value: v, sub }
  };
}

function ring(label, current, goal) {
  const size = 64, stroke = 7, r = (size - stroke) / 2, c = 2 * Math.PI * r;
  const pct = Math.min(1, current / Math.max(1, goal));
  return {
    html: `<svg class="sw-ring" width="${size}" height="${size}" viewBox="0 0 ${size} ${size}" aria-hidden="true">
        <circle cx="${size / 2}" cy="${size / 2}" r="${r}" fill="none" stroke="var(--line)" stroke-width="${stroke}"/>
        <circle cx="${size / 2}" cy="${size / 2}" r="${r}" fill="none" stroke="var(--accent)" stroke-width="${stroke}"
          stroke-dasharray="${pct * c} ${c}" stroke-linecap="round" transform="rotate(-90 ${size / 2} ${size / 2})"/>
        <text x="50%" y="53%" text-anchor="middle" dominant-baseline="middle" fill="currentColor" font-size="19" font-weight="800">${current}</text>
      </svg><span class="sw-label">${esc(label)}</span><small class="sw-sub">${current} de ${goal}</small>`,
    aria: `${label}: ${current} de ${goal}`,
    detail: { title: label, value: `${current} de ${goal}`, sub: current >= goal ? '¡Meta cumplida esta semana!' : `Te faltan ${goal - current} esta semana` }
  };
}

function bars(label, values, sub = '', names = []) {
  const max = Math.max(1, ...values);
  return {
    html: `<span class="sw-label">${esc(label)}</span>
      <span class="sw-bars" aria-hidden="true">${values.map(v => `<i style="height:${Math.max(6, Math.round((v / max) * 100))}%" class="${v ? 'on' : ''}"></i>`).join('')}</span>
      ${sub ? `<small class="sw-sub">${esc(sub)}</small>` : ''}`,
    aria: `${label}: ${values.join(', ')}`,
    detail: { title: label, sub, lines: values.map((v, i) => [names[i] || String(i + 1), v]) }
  };
}

// Comida de hoy: proteína grande, calorías abajo y una barrita por meta.
// Tocarla abre Comida.
const fnum = n => Math.round(+n || 0).toLocaleString('es-CR');
function foodSpot() {
  let s;
  try { s = foodDaySummary(); } catch { return null; }
  const g = s.goals || {};
  const pct = (v, goal) => goal ? Math.min(100, Math.round((v / goal) * 100)) : 0;
  const mini = (v, goal) => goal ? `<span class="sw-food-bar"><i style="width:${pct(v, goal)}%"></i></span>` : '';
  return {
    html: `<span class="sw-label">Comida hoy</span>
      <b class="sw-val">${fnum(s.protein_g)}<small class="sw-unit"> g</small></b>
      ${mini(s.protein_g, g.protein_g)}
      <small class="sw-sub">${fnum(s.kcal)}${g.kcal ? ` de ${fnum(g.kcal)}` : ''} kcal</small>
      ${mini(s.kcal, g.kcal)}`,
    aria: `Comida hoy: ${fnum(s.protein_g)} gramos de proteína y ${fnum(s.kcal)} kcal. Tocá para ver el día y anotar`,
    onTap: () => openFoodLog()
  };
}

// Metas de peso y grasa con lo que falta (Inicio y Progreso). Tocarlo abre la
// ventana para cambiarlas. Lo pidió Santiago (30 dic) en lugar de las series por día.
function goalsSpot() {
  const { weight, fat } = bodyGoals();
  const set = [['peso', weight], ['grasa', fat]].filter(([, g]) => g.goal != null);
  if (!set.length) {
    return {
      html: `<span class="sw-label">Metas</span><b class="sw-goal-new">Poner metas</b><small class="sw-sub">peso y grasa</small>`,
      aria: 'Metas: todavía no pusiste. Tocá para poner tu peso y % de grasa',
      onTap: openGoals
    };
  }
  const line = ([name, g]) => `<span class="sw-goal${g.done ? ' done' : ''}"><b>${fmtGoal(g.goal)}<small class="sw-unit"> ${esc(g.unit)}</small></b><small class="sw-sub">${g.done ? '¡cumplida!' : esc(g.text)}</small></span>`;
  return {
    html: `<span class="sw-label">Metas</span>${set.map(line).join('')}${set.length === 1 ? `<small class="sw-sub sw-goal-add">+ ${weight.goal == null ? 'peso' : 'grasa'}</small>` : ''}`,
    aria: `Metas. ${set.map(([name, g]) => `${name}: ${fmtGoal(g.goal)} ${g.unit}, ${g.text}`).join('. ')}. Tocá para cambiarlas`,
    onTap: openGoals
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

const DAY_SHORT = ['Dom', 'Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb'];
function dayNames(days) {
  const out = [];
  for (let i = days - 1; i >= 0; i--) {
    const d = new Date(); d.setDate(d.getDate() - i);
    out.push(i === 0 ? 'Hoy' : DAY_SHORT[d.getDay()]);
  }
  return out;
}
function weekNames(weeks) {
  const out = [];
  const start = startOfWeek(new Date());
  for (let i = weeks - 1; i >= 0; i--) {
    const d = new Date(start); d.setDate(d.getDate() - 7 * i);
    out.push(i === 0 ? 'Esta semana' : `Semana del ${d.getDate()}/${d.getMonth() + 1}`);
  }
  return out;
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
      bl: foodSpot() || stat('Series', per.reduce((a, b) => a + b, 0), 'últimos 7 días'),
      br: goalsSpot()
    };
  }

  if (page === 'workout') {
    const inLog = !document.getElementById('workoutLog')?.classList.contains('hidden');
    if (inLog) {
      const rows = document.querySelectorAll('#exerciseLog .set-row').length;
      const cards = document.querySelectorAll('#exerciseLog .exercise-card').length;
      return {
        tl: nextExerciseStat() || stat('Series', `${summary.totalSets}/${rows}`, `${cards} ejercicios`),
        tr: lastTimeStat() || stat('Volumen', fmtVol(summary.totalVol), unitLabel()),
        bl: button(icon('plus'), 'Ejercicio', click('#addExercise')),
        br: button(icon('check'), 'Terminar', click('#finalizeWorkout'), true)
      };
    }
    // Lo pidió Santiago (Dec 30): a la izquierda Empezar rutina, Rutas y Apnea;
    // a la derecha Cargar rutina, Nueva rutina (entreno en blanco) e Historial.
    const today = todayRoutines();
    const last = workouts()[0];
    const doneToday = last && daysBetween(last.date, new Date()) <= 0 && new Date(last.date).toDateString() === new Date().toDateString();
    const hasToday = today.length && !doneToday;
    return {
      // Sin rutina para hoy, abre la lista para elegir una
      tl: button(icon('play'), 'Empezar rutina', click(hasToday ? '#todayPreview' : '#homeLoad'), true),
      ml: button(icon('route'), 'Rutas', () => import('../features/rutas/index.js').then(m => m.openRutas())),
      bl: button(icon('lungs'), 'Apnea', click('#apneaHomeOpen')),
      tr: button(icon('list'), 'Cargar rutina', click('#homeLoad')),
      mr: button(icon('plus'), 'Nueva rutina', click('#homeRegister')),
      br: button(icon('history'), 'Historial', click('#homeHistory'))
    };
  }

  if (page === 'progress' && state.settings.progressMode === 'comida') {
    const days = foodLastDays(7);
    const s = foodDaySummary();
    const g = s.goals || {};
    const kcalLeft = g.kcal ? Math.round(g.kcal - s.kcal) : null;
    return {
      tl: foodSpot(),
      tr: kcalLeft != null
        ? stat(kcalLeft >= 0 ? 'Te quedan' : 'Te pasaste', fnum(Math.abs(kcalLeft)), 'kcal hoy')
        : stat('Calorías', fnum(s.kcal), 'hoy'),
      bl: button(icon('plus'), 'Anotar comida', () => openFoodLog({ focus: 'search' }), true),
      br: bars('Proteína', days.map(d => Math.round(d.protein_g)), 'g por día', dayNames(7))
    };
  }

  if (page === 'progress') {
    const logs = [...(state.db.bodyweight || [])].sort((a, b) => String(a.date).localeCompare(String(b.date)));
    const lastW = logs[logs.length - 1];
    const { desde, hasta } = lastNDays(30);
    const month = workouts().filter(w => inRange(w.date, desde, hasta)).length;
    const unit = unitLabel();
    let sub = unit;
    if (lastW && logs.length > 1) {
      const delta = (kgToDisplay(lastW.weight) - kgToDisplay(logs[logs.length - 2].weight)).toFixed(1);
      sub = `${delta > 0 ? '+' : ''}${delta} ${unit}`;
    }
    return {
      tl: weightSpot(lastW ? kgToDisplay(lastW.weight) : '—', lastW ? sub : 'tocá para anotar'),
      tr: goalsSpot(),
      bl: stat('Entrenos', month, 'últimos 30 días'),
      br: bars('Series', setsPerWeek(6), 'por semana', weekNames(6))
    };
  }

  if (page === 'routines') {
    const routines = state.db.routines || [];
    const today = todayRoutines();
    const exCount = new Set(routines.flatMap(r => (r.ex || []).map(e => typeof e === 'string' ? e : e.name))).size;
    return {
      tl: stat('Rutinas', routines.length, `${exCount} ejercicios`),
      tr: stat('Hoy', today.length ? today.map(r => r.name).join(' + ') : 'Descanso', today.length ? 'toca' : 'sin rutina'),
      bl: button(icon('plus'), 'Nueva rutina', click('#newRoutine'), true),
      br: null
    };
  }
  return {};
}

// ---------------------------------------------------------
// Pintar
// ---------------------------------------------------------
let mapPreloadAsked = false;
export function renderStageWidgets(page = lastPage) {
  lastPage = page;
  // En Entrenar (donde está el botón Rutas), cargar el mapa por detrás para
  // que Rutas abra rápido. Una sola vez y cuando el teléfono está libre.
  if (page === 'workout' && !mapPreloadAsked) {
    mapPreloadAsked = true;
    const go = () => import('../features/rutas/map.js').then(m => m.preloadMap()).catch(() => {});
    setTimeout(() => ('requestIdleCallback' in window ? requestIdleCallback(go, { timeout: 4000 }) : go()), 2500);
  }
  const box = document.getElementById('stageWidgets');
  if (!box) return;
  closePop();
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
    } else if (def.onTap) {
      el.classList.add('is-tap');
      el.setAttribute('role', 'button');
      el.tabIndex = 0;
      el.onclick = (e) => { e.stopPropagation(); def.onTap(); };
      el.onkeydown = (e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); def.onTap(); } };
    } else if (def.detail) {
      // Un dato se toca para ver el texto completo en un globo.
      el.classList.add('is-tap');
      el.setAttribute('role', 'button');
      el.tabIndex = 0;
      el.onclick = (e) => { e.stopPropagation(); togglePop(el, def.detail); };
      el.onkeydown = (e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); togglePop(el, def.detail); } };
    } else {
      el.removeAttribute('role');
      el.removeAttribute('tabindex');
      el.onclick = (e) => e.stopPropagation();
      el.onkeydown = null;
    }
    if (def.aria) el.setAttribute('aria-label', def.aria); else el.removeAttribute('aria-label');
  });
}

// ---------------------------------------------------------
// Globo con el texto completo de un dato
// ---------------------------------------------------------
let popFor = null;

export function closePop() {
  document.getElementById('swPop')?.remove();
  document.querySelectorAll('.stage-widget.is-open').forEach(w => w.classList.remove('is-open'));
  popFor = null;
}

function togglePop(el, d) {
  if (popFor === el) { closePop(); return; }
  closePop();
  const box = el.parentElement;
  const slot = el.dataset.slot || '';
  const pop = document.createElement('div');
  pop.id = 'swPop';
  pop.className = `sw-pop ${slot.endsWith('r') ? 'from-right' : 'from-left'}`;
  pop.setAttribute('role', 'dialog');
  pop.setAttribute('aria-label', d.title);
  pop.innerHTML = `<span class="sw-pop-title">${esc(d.title)}</span>`
    + (d.value ? `<b class="sw-pop-val">${esc(d.value)}</b>` : '')
    + (d.lines ? `<ul class="sw-pop-list">${d.lines.map(([k, v]) => `<li><span>${esc(k)}</span><b>${esc(String(v))}</b></li>`).join('')}</ul>` : '')
    + (d.sub ? `<small class="sw-pop-sub">${esc(d.sub)}</small>` : '');
  pop.onclick = (e) => { e.stopPropagation(); closePop(); };
  box.appendChild(pop);
  // Debajo del dato si es de arriba; encima si es de abajo.
  const top = slot.startsWith('t');
  if (top) pop.style.top = `${el.offsetTop + el.offsetHeight + 6}px`;
  else pop.style.bottom = `${box.clientHeight - el.offsetTop + 6}px`;
  el.classList.add('is-open');
  popFor = el;
}

// Tocar en cualquier otro lado cierra el globo.
document.addEventListener('click', (e) => {
  if (popFor && !e.target.closest('#swPop, .stage-widget.is-open')) closePop();
}, true);
document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && popFor) closePop(); });

document.addEventListener('gymtrack:summary', e => {
  summary = { ...summary, ...(e.detail || {}) };
  if (lastPage === 'workout') renderStageWidgets('workout');
});
document.addEventListener('gymtrack:focus', () => { if (lastPage === 'workout') renderStageWidgets('workout'); });
// Al anotar comida, se actualiza el dato de Inicio y Progreso
document.addEventListener('gymtrack:food', () => {
  if (lastPage === 'dashboard' || lastPage === 'progress') renderStageWidgets(lastPage);
});

// Repinta solo si esa sección es la que se ve
export function refreshStageWidgets(page) {
  if (!page || page === lastPage) renderStageWidgets(lastPage);
}
