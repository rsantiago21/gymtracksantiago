// =========================================================
// js/features/apnea/plan.js
// Días de apnea de la semana y qué tabla toca. Sin DOM.
//
// Santiago (30 dic): elige cuántas veces por semana y la app reparte los
// días; puede cambiar un día tocándolo. Va una tabla por día, alternando
// CO2 y O2 según la última que terminó: si se salta un día, no pierde el turno.
// =========================================================
import { DAY_KEYS } from '../../core/state.js';

// Lunes a domingo, como en Rutinas.
export const WEEK_DAYS = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];

// Reparto por veces por semana (posiciones en WEEK_DAYS), con el descanso
// lo más parejo posible.
const SPREAD = {
  1: [0],
  2: [0, 3],
  3: [0, 2, 4],
  4: [0, 2, 4, 5],
  5: [0, 1, 3, 4, 5],
  6: [0, 1, 2, 3, 4, 5],
  7: [0, 1, 2, 3, 4, 5, 6]
};

export function spreadDays(times) {
  return (SPREAD[times] || []).map(i => WEEK_DAYS[i]);
}

export function normalizePlan(p) {
  const days = Array.isArray(p?.days) ? p.days : [];
  return { days: WEEK_DAYS.filter(d => days.includes(d)), at: Number(p?.at) || 0 };
}

// De dos copias (nube y teléfono) vale la que se cambió de última.
export function newestPlan(a, b) {
  const x = normalizePlan(a), y = normalizePlan(b);
  return y.at >= x.at ? y : x;
}

const isTable = s => s.type === 'co2' || s.type === 'o2';
const other = type => (type === 'co2' ? 'o2' : 'co2');

const finishedTables = data => (data.sessions || []).filter(s => isTable(s) && !s.stopped);

// La tabla que sigue, haya días elegidos o no.
export function nextTable(data) {
  const done = finishedTables(data);
  return done.length ? other(done[done.length - 1].type) : 'co2';
}

// null si no hay días elegidos. Si los hay:
//   { today: 'co2'|'o2'|null, done: 'co2'|'o2'|null, next: { type, inDays, day } }
// Una tabla que se cortó antes de terminar no cuenta como hecha.
export function planStatus(data, now = new Date()) {
  const days = normalizePlan(data.plan).days;
  if (!days.length) return null;
  const finished = finishedTables(data);
  const last = finished[finished.length - 1];
  const turn = nextTable(data);
  const doneToday = last && new Date(last.date).toDateString() === now.toDateString() ? last.type : null;
  const dow = now.getDay();
  const today = !doneToday && days.includes(DAY_KEYS[dow]) ? turn : null;
  let next = null;
  for (let i = 1; i <= 7 && !next; i++) {
    const day = DAY_KEYS[(dow + i) % 7];
    if (days.includes(day)) next = { type: today ? other(turn) : turn, inDays: i, day };
  }
  return { today, done: doneToday, next };
}
