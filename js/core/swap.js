// =========================================================
// js/core/swap.js
// "La máquina está ocupada": qué ejercicios trabajan los mismos músculos.
// Se comparan los porcentajes de cada ejercicio (exercise_anatomy). Solo las
// cuentas; lo mismo en la app nativa: GymTrackCore/Entreno/Swap.swift.
// =========================================================
import { overlap } from './warmup.js';

// from: { id, type, shares } · all: [{ id, name, type, shares, uses }]
// skip: ids que ya están en el entreno. Devuelve los más parecidos primero,
// con `match` de 0 a 1; a parecido casi igual, primero los que más hiciste.
export function similarExercises(from, all, { skip = [], min = 0.5, limit = 10 } = {}) {
  if (!from?.shares) return [];
  const out = new Set([from.id, ...skip].map(String));
  return (all || [])
    .filter(e => !out.has(String(e.id)) && (e.type || 'weight') === (from.type || 'weight'))
    .map(e => ({ ...e, match: overlap(from.shares, e.shares) }))
    .filter(e => e.match >= min)
    .sort((a, b) => Math.round(b.match * 10) - Math.round(a.match * 10)
      || (b.uses || 0) - (a.uses || 0) || b.match - a.match || String(a.name).localeCompare(String(b.name), 'es'))
    .slice(0, limit);
}
