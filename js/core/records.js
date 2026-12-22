// =========================================================
// js/core/records.js
// Récords por ejercicio. Funciones puras (sin DOM).
//
// Reglas:
//  - Solo cuentan series de trabajo (sin calentamientos) con reps > 0.
//  - Más peso: la serie más pesada que hiciste (si hay empate, la de más reps).
//  - Más reps: la serie con más repeticiones (si hay empate, la más pesada).
//  - 1RM estimado: peso × (1 + reps / 30), como en Progreso.
//  - Una serie nueva es récord si ninguna serie anterior la iguala o supera
//    a la vez en peso y en reps. Si además pesa más que todo lo anterior es
//    "récord de peso"; si no, "récord de reps" (más reps con ese peso o más).
//  - La primera vez que haces un ejercicio no cuenta como récord.
// =========================================================
import { normKind } from './set-kind.js';

const isWarm = k => normKind(k) === 'warmup';
export const nameKey = n => String(n || '').trim().toLowerCase();
export const e1rm = (w, reps) => (+w || 0) * (1 + (+reps || 0) / 30);
const workSet = s => s && !isWarm(s.kind) && (+s.reps || 0) > 0;
const time = d => { const t = new Date(d).getTime(); return Number.isFinite(t) ? t : 0; };

// Series de trabajo de un ejercicio en todos los entrenos guardados
export function workSetsOf(workouts, name) {
  const key = nameKey(name);
  const out = [];
  (workouts || []).forEach(w => (w.ex || []).forEach(b => {
    if (nameKey(b.name) !== key) return;
    (b.sets || []).forEach(s => { if (workSet(s)) out.push({ w: +s.w || 0, reps: +s.reps || 0 }); });
  }));
  return out;
}

// ¿Esta serie es récord frente a las anteriores? Devuelve null o
// { type: 'weight' | 'reps', prevW, prevReps } con la marca que supera.
export function classifyRecord(w, reps, previous) {
  w = +w || 0; reps = +reps || 0;
  if (!(reps > 0) || !previous?.length) return null;
  const beaten = previous.some(p => p.w >= w - 0.001 && p.reps >= reps);
  if (beaten) return null;
  const maxW = Math.max(...previous.map(p => p.w));
  if (w > maxW + 0.001) {
    const top = previous.filter(p => Math.abs(p.w - maxW) < 0.001);
    return { type: 'weight', prevW: maxW, prevReps: Math.max(...top.map(p => p.reps)) };
  }
  // Más reps que nunca con este peso o más
  // (la mejor serie anterior con este peso o más, para mostrar "antes")
  const heavier = previous.filter(p => p.w >= w - 0.001)
    .sort((a, b) => b.reps - a.reps || a.w - b.w);
  const top = heavier[0] || { w, reps: 0 };
  return { type: 'reps', prevW: top.w, prevReps: top.reps };
}

const mark = (r, cur) => { if (cur.t >= r.lastRecordAt) { r.lastRecordAt = cur.t; r.lastRecordDate = cur.date; } };

// Lista de récords: uno por ejercicio que tenga series de trabajo.
export function exerciseRecords(workouts) {
  const map = new Map();
  [...(workouts || [])].sort((a, b) => time(a.date) - time(b.date)).forEach(wk => {
    const t = time(wk.date);
    (wk.ex || []).forEach(b => {
      const key = nameKey(b.name);
      if (!key) return;
      (b.sets || []).forEach(s => {
        if (!workSet(s)) return;
        const w = +s.w || 0, reps = +s.reps || 0, e = e1rm(w, reps);
        let r = map.get(key);
        if (!r) {
          r = { name: b.name, key, heaviest: null, mostReps: null, best1rm: null, lastRecordAt: 0, lastRecordDate: null, sets: 0 };
          map.set(key, r);
        }
        r.name = b.name;   // el nombre más reciente
        r.sets++;
        const cur = { w, reps, date: wk.date, t };
        if (!r.heaviest || w > r.heaviest.w + 0.001 || (Math.abs(w - r.heaviest.w) < 0.001 && reps > r.heaviest.reps)) {
          r.heaviest = cur; mark(r, cur);
        }
        if (!r.mostReps || reps > r.mostReps.reps || (reps === r.mostReps.reps && w > r.mostReps.w + 0.001)) {
          r.mostReps = cur; mark(r, cur);
        }
        if (w > 0 && (!r.best1rm || e > r.best1rm.e + 0.01)) {
          r.best1rm = { ...cur, e }; mark(r, cur);
        }
      });
    });
  });
  return [...map.values()].sort((a, b) => b.lastRecordAt - a.lastRecordAt || a.name.localeCompare(b.name));
}
