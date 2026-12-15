// =========================================================
// js/core/progression.js
// Lo que hiciste la vez anterior, cuándo subir el peso y el resumen
// de la semana. Funciones puras (sin DOM) para poder probarlas solas.
//
// Reglas:
//  - "La vez anterior" de un ejercicio es el entreno más reciente que lo
//    tiene (por fecha, no por el orden de la lista).
//  - Cada serie se compara con la del mismo tipo: el 1.er calentamiento con
//    el 1.er calentamiento, la serie de trabajo 2 con la serie de trabajo 2.
//    Así un calentamiento de más no corre todo una fila.
//  - Sugerencia de subir: solo en ejercicios de peso × reps, sin plan por
//    ciclos. Si la vez anterior todas las series de trabajo (sin
//    calentamientos ni drop sets) fueron con el mismo peso y ninguna bajó
//    de las reps de la primera, se sugiere el siguiente salto de peso.
//    El salto es el más chico que ya usaste en ese ejercicio (entre 1 y
//    5 kg); si no hay historial, 2,5 kg (5 lb).
// =========================================================
import { normKind } from './set-kind.js';

const KG_TO_LB = 2.20462;

function nameKey(n) {
  return String(n || '').trim().toLowerCase();
}

function time(d) {
  const t = Date.parse(d);
  return isNaN(t) ? 0 : t;
}

// { date, sets } del entreno más reciente con ese ejercicio (o null).
// beforeTime: ignora entrenos de esa hora en adelante (opcional).
export function previousSession(exerciseName, workouts, { beforeTime = Infinity } = {}) {
  const key = nameKey(exerciseName);
  let best = null;
  for (const w of workouts || []) {
    const t = time(w.date);
    if (t >= beforeTime) continue;
    const block = (w.ex || []).find(b => nameKey(b.name) === key);
    if (!block || !block.sets?.length) continue;
    if (!best || t > best.t) best = { t, date: w.date, sets: block.sets };
  }
  return best ? { date: best.date, sets: best.sets } : null;
}

const isWarm = k => normKind(k) === 'warmup';

// Para cada fila actual (por su tipo), la serie equivalente de la vez anterior.
// kinds: tipos de las filas actuales, en orden. Devuelve un array del mismo largo.
export function matchPrevSets(prevSets, kinds) {
  const prev = prevSets || [];
  const warm = prev.filter(s => isWarm(s.kind));
  const work = prev.filter(s => !isWarm(s.kind));
  let wi = 0, ki = 0;
  return (kinds || []).map(k => (isWarm(k) ? warm[wi++] : work[ki++]) || null);
}

// "hace 3 días", "ayer", "hoy"
export function agoText(date, now = new Date()) {
  const a = new Date(date); a.setHours(0, 0, 0, 0);
  const b = new Date(now); b.setHours(0, 0, 0, 0);
  const d = Math.round((b - a) / 86400000);
  if (d <= 0) return 'hoy';
  if (d === 1) return 'ayer';
  if (d < 14) return `hace ${d} días`;
  if (d < 60) return `hace ${Math.round(d / 7)} semanas`;
  return `hace ${Math.round(d / 30)} meses`;
}

function toUnit(kg, unit) {
  return unit === 'lb' ? Math.round(kg * KG_TO_LB * 10) / 10 : Math.round(kg * 100) / 100;
}
function fromUnit(v, unit) {
  return unit === 'lb' ? Math.round(v / KG_TO_LB * 100) / 100 : v;
}

// Salto de peso que usás en este ejercicio, en la unidad que se muestra.
export function weightStep(exerciseName, workouts, unit = 'kg') {
  const key = nameKey(exerciseName);
  const ws = new Set();
  (workouts || []).forEach(w => (w.ex || []).forEach(b => {
    if (nameKey(b.name) !== key) return;
    (b.sets || []).forEach(s => { if (s.w > 0) ws.add(toUnit(s.w, unit)); });
  }));
  const list = [...ws].sort((a, b) => a - b);
  let gap = Infinity;
  for (let i = 1; i < list.length; i++) {
    const g = Math.round((list[i] - list[i - 1]) * 100) / 100;
    if (g >= 0.5 && g < gap) gap = g;
  }
  const [min, max, def] = unit === 'lb' ? [2.5, 10, 5] : [1, 5, 2.5];
  if (!isFinite(gap)) return def;
  return Math.min(max, Math.max(min, gap));
}

// Sugerencia de subir peso a partir de la vez anterior, o null.
// Devuelve { fromKg, toKg, from, to, reps, sets, step } (from/to/step en la unidad).
export function bumpSuggestion(prevSets, { exerciseName, workouts, unit = 'kg', type = 'weight' } = {}) {
  if (type && type !== 'weight') return null;
  const work = (prevSets || []).filter(s => {
    const k = normKind(s.kind);
    return k !== 'warmup' && k !== 'drop';
  });
  if (!work.length) return null;
  const w0 = +work[0].w || 0;
  const r0 = +work[0].reps || 0;
  if (w0 <= 0 || r0 < 1) return null;
  const sameWeight = work.every(s => Math.abs((+s.w || 0) - w0) < 0.01);
  const allReps = work.every(s => (+s.reps || 0) >= r0);
  if (!sameWeight || !allReps) return null;

  const step = weightStep(exerciseName, workouts, unit);
  const from = toUnit(w0, unit);
  const to = Math.round((from + step) * 100) / 100;
  return { fromKg: w0, toKg: fromUnit(to, unit), from, to, reps: r0, sets: work.length, step };
}

// =========================================================
// Resumen de la semana (lunes → ahora) contra la semana pasada
// hasta el mismo momento.
// =========================================================
function mondayOf(d) {
  const x = new Date(d);
  const day = x.getDay();
  x.setDate(x.getDate() + (day === 0 ? -6 : 1 - day));
  x.setHours(0, 0, 0, 0);
  return x;
}

const e1rm = s => (+s.w || 0) * (1 + (+s.reps || 0) / 30);

function statsOf(workouts) {
  let sets = 0, volume = 0;
  workouts.forEach(w => (w.ex || []).forEach(b => (b.sets || []).forEach(s => {
    if (isWarm(s.kind)) return;
    sets++;
    volume += (+s.w || 0) * (+s.reps || 0);
  })));
  return { count: workouts.length, sets, volume };
}

// Récords: la mejor serie de un ejercicio esta semana supera lo mejor que
// tenías antes de ese entreno (máximo estimado). Un ejercicio nuevo no cuenta.
function recordsIn(weekWorkouts, all) {
  const best = new Map();   // nombre → { s, t }
  weekWorkouts.forEach(w => (w.ex || []).forEach(b => (b.sets || []).forEach(s => {
    if (isWarm(s.kind) || !(s.w > 0) || !(s.reps > 0)) return;
    const k = nameKey(b.name);
    const cur = best.get(k);
    if (!cur || e1rm(s) > e1rm(cur.s)) best.set(k, { name: b.name, s, t: time(w.date) });
  })));
  const out = [];
  best.forEach(({ name, s, t }, k) => {
    let before = 0;
    (all || []).forEach(w => {
      if (time(w.date) >= t) return;
      (w.ex || []).forEach(b => {
        if (nameKey(b.name) !== k) return;
        (b.sets || []).forEach(x => { if (!isWarm(x.kind)) before = Math.max(before, e1rm(x)); });
      });
    });
    if (before > 0 && e1rm(s) > before + 0.01) out.push({ name, w: s.w, reps: s.reps, gain: e1rm(s) / before - 1 });
  });
  return out.sort((a, b) => b.gain - a.gain);
}

export function weekSummary(workouts, now = new Date()) {
  const all = workouts || [];
  const start = mondayOf(now);
  const nowT = now.getTime();
  const prevStart = new Date(start); prevStart.setDate(prevStart.getDate() - 7);
  const prevNow = nowT - 7 * 86400000;

  const cur = all.filter(w => { const t = time(w.date); return t >= start.getTime() && t <= nowT; });
  const prev = all.filter(w => { const t = time(w.date); return t >= prevStart.getTime() && t <= prevNow; });

  return {
    start,
    current: statsOf(cur),
    previous: statsOf(prev),
    records: recordsIn(cur, all)
  };
}
