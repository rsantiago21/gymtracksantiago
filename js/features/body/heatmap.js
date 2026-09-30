// =========================================================
// js/features/body/heatmap.js
// Cálculo del heatmap muscular: intensidad por zona
// en los últimos N días.
// =========================================================
import { lastNDays, inRange } from '../../core/utils.js';

// ---------------------------------------------------------
// Calcula la intensidad semanal por zona.
//
// Fórmula:
//   por cada set de los últimos N días:
//     busca las zonas del ejercicio (exercise_zones)
//     suma intensity/100 * 1 al contador de la zona
//   normaliza dividiendo por el máximo entre zonas
//
// Devuelve { zoneId: 0..1 }
// ---------------------------------------------------------
export function computeHeat(workouts, exerciseZones, { days = 7 } = {}) {
  if (!workouts?.length || !exerciseZones) return {};

  const { desde, hasta } = lastNDays(days);
  const relevant = workouts.filter(w => inRange(w.date, desde, hasta));
  if (!relevant.length) return {};

  // Mapa exercise_id → array de { zone_id, intensity }
  const zonesByExercise = {};
  exerciseZones.forEach(row => {
    if (!zonesByExercise[row.exercise_id]) zonesByExercise[row.exercise_id] = [];
    zonesByExercise[row.exercise_id].push({
      zone: row.zone_id,
      intensity: row.intensity
    });
  });

  // Acumular por zona
  const totals = {};
  relevant.forEach(w => {
    (w.ex || []).forEach(block => {
      // block puede tener exercise_id o solo name. Usamos id si está.
      const exId = block.exercise_id || block.exerciseId || null;
      if (!exId) return;
      const zones = zonesByExercise[exId];
      if (!zones) return;

      const setCount = block.sets?.length || 0;
      if (!setCount) return;

      zones.forEach(({ zone, intensity }) => {
        totals[zone] = (totals[zone] || 0) + (intensity / 100) * setCount;
      });
    });
  });

  // Normalizar
  const max = Math.max(0, ...Object.values(totals));
  if (max <= 0) return {};

  const out = {};
  Object.entries(totals).forEach(([zone, value]) => {
    out[zone] = value / max;
  });
  return out;
}

// ---------------------------------------------------------
// Variante simple: cuenta sets por zona sin ponderar por intensidad.
// Útil como fallback si no hay exercise_zones cargadas.
// ---------------------------------------------------------
export function computeHeatFallback(workouts, exercises, { days = 7 } = {}) {
  if (!workouts?.length) return {};

  const { desde, hasta } = lastNDays(days);
  const relevant = workouts.filter(w => inRange(w.date, desde, hasta));
  if (!relevant.length) return {};

  const exByName = {};
  exercises.forEach(e => { exByName[e.name.toLowerCase()] = e; });

  const totals = {};
  relevant.forEach(w => {
    (w.ex || []).forEach(block => {
      const ex = exByName[(block.name || '').toLowerCase()];
      const muscle = ex?.muscle_group?.toLowerCase();
      const zone = legacyGroupToZone(muscle);
      if (!zone) return;
      const setCount = block.sets?.length || 0;
      totals[zone] = (totals[zone] || 0) + setCount;
    });
  });

  const max = Math.max(0, ...Object.values(totals));
  if (max <= 0) return {};
  const out = {};
  Object.entries(totals).forEach(([zone, value]) => { out[zone] = value / max; });
  return out;
}

function legacyGroupToZone(muscle) {
  if (!muscle) return null;
  const k = muscle.toLowerCase();
  if (k === 'pecho') return 'chest';
  if (k === 'espalda') return 'lats';
  if (k === 'hombros') return 'front_delts';
  if (k === 'bíceps' || k === 'biceps') return 'biceps_long';
  if (k === 'tríceps' || k === 'triceps') return 'triceps_long';
  if (k === 'piernas') return 'quads';
  if (k === 'glúteos' || k === 'gluteos') return 'glutes';
  if (k === 'core') return 'abs';
  return null;
}
