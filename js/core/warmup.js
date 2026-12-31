// =========================================================
// js/core/warmup.js
// Series de calentamiento para llegar al peso de trabajo.
// Solo las cuentas (sin pantalla). Lo mismo en la app nativa:
// GymTrackCore/Entreno/Warmup.swift.
//
//  - Con barra: primero la barra sola y después subidas a la mitad, a poco
//    más de dos tercios y, si el peso es grande, a un 85 %. Las reps bajan
//    para llegar fresco.
//  - Sin barra (mancuernas, polea, máquina): una o dos series más livianas.
//  - Cada peso se redondea hacia abajo a uno que se pueda armar, y nunca
//    queda pegado al de trabajo ni al anterior.
// =========================================================
import { normKind } from './set-kind.js';

const BAR = { kg: 20, lb: 45 };
const STEP = { kg: 2.5, lb: 5 };        // el disco más chico, uno por lado
const NO_BAR = /mancuerna|dumbbell|polea|cable|m[aá]quina|machine|smith|multipower|kettlebell|pesa rusa|prensa|hack|goblet|copa|banda|jal[oó]n|pec ?deck|peso corporal|bodyweight|landmine|b[uú]lgara|split|pistol/i;
const WITH_BAR = /barra|barbell|sentadilla|squat|peso muerto|deadlift|press de banca|bench press|press militar|press plano|hip thrust|cargada|clean|arranque|snatch/i;
// Con barra pero chica o que no parte de 20 kg: se calienta como los demás.
const SMALL_BAR = /barra z|barra ez|ez bar|curl|franc[eé]s|skull|extensi/i;

export function usesBar(name, equipment = '') {
  const n = String(name || ''), e = String(equipment || '');
  if (NO_BAR.test(n) || SMALL_BAR.test(n)) return false;
  if (/barra|barbell/i.test(e)) return !NO_BAR.test(e);
  if (e.trim() && NO_BAR.test(e)) return false;
  return WITH_BAR.test(n);
}

const down = (v, step) => Math.round(Math.floor(v / step + 1e-6) * step * 100) / 100;

// work: peso de la serie de trabajo, en la unidad que se muestra.
// Devuelve [{ w, reps }] en esa misma unidad, o [] si no hace falta.
export function warmupSets(work, { unit = 'kg', bar = false } = {}) {
  const u = unit === 'lb' ? 'lb' : 'kg', b = BAR[u], step = STEP[u], w = +work || 0;
  let plan;
  if (bar) {
    if (w < b * 1.5) return [];
    plan = [[b, 10]];
    if (w >= b * 2.5) plan.push([w * 0.5, 5], [w * 0.7, 3]);
    else plan.push([w * 0.7, 4]);
    if (w >= b * 4) plan.push([w * 0.85, 1]);
  } else {
    if (w < b) return [];
    plan = w >= b * 2 ? [[w * 0.5, 8], [w * 0.75, 4]] : [[w * 0.5, 8]];
  }
  const out = [];
  for (const [raw, reps] of plan) {
    const v = bar ? Math.max(b, down(raw, step)) : down(raw, step);
    const last = out[out.length - 1];
    if (v > 0 && v <= w * 0.9 && (!last || v >= last.w + w * 0.1)) out.push({ w: v, reps });
  }
  return out;
}

// ¿Este ejercicio ya entra caliente? Sus músculos trabajaron en series hechas
// de otros ejercicios del mismo entreno. shares: { zona: fracción que suma 1 }
export function alreadyWarm(shares, doneShares) {
  return (doneShares || []).some(o => overlap(shares, o) >= 0.5);
}

// Cuánto se parecen dos ejercicios por sus músculos: 0 nada, 1 iguales.
export function overlap(a, b) {
  if (!a || !b) return 0;
  return Object.entries(a).reduce((s, [z, v]) => s + Math.min(v, b[z] || 0), 0);
}

export const hasWarmup = kinds => (kinds || []).some(k => normKind(k) === 'warmup');
