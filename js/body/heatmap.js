// =========================================================
// js/features/body/heatmap.js
// Cálculo del heatmap muscular: intensidad por zona
// en los últimos N días.
// =========================================================
import { lastNDays, inRange } from '../../js/core/utils.js';

// ---------------------------------------------------------
// Calcula la intensidad semanal por zona.
//
// Fórmula:
//   por cada set de los últimos N días:
//     busca las zonas del ejercicio vía exercise_id
//     suma (intensity / 100) al contador de la zona
//   normaliza dividiendo por el máximo entre zonas
//
// Devuelve { zoneId: 0..1 }
// ---------------------------------------------------------
export function computeHeat(workouts, exerciseZones, { days = 7 } = {}) {
  if (!workouts?.length || !exerciseZones?.length) return {};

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
      const exId = block.exercise_id;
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
// Fallback: cuenta sets por zona sin ponderar por intensidad.
// Útil si exercise_zones aún no está cargado.
// ---------------------------------------------------------
export function computeHeatFallback(workouts, exercises, { days = 7 } = {}) {
  if (!workouts?.length || !exercises?.length) return {};

  const { desde, hasta } = lastNDays(days);
  const relevant = workouts.filter(w => inRange(w.date, desde, hasta));
  if (!relevant.length) return {};

  const exById = {};
  exercises.forEach(e => { exById[e.id] = e; });

  const totals = {};
  relevant.forEach(w => {
    (w.ex || []).forEach(block => {
      const ex = exById[block.exercise_id];
      const zone = legacyGroupToZone(ex?.muscle_group);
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

// ---------------------------------------------------------
// Utilidad: resumen por zona para el modal de progreso.
// Devuelve { zoneId: { sets, volume } }
// ---------------------------------------------------------
export function zoneSummary(workouts, exercises, exerciseZones, { days = 30 } = {}) {
  if (!workouts?.length) return {};

  const { desde, hasta } = lastNDays(days);
  const relevant = workouts.filter(w => inRange(w.date, desde, hasta));

  const zonesByExercise = {};
  (exerciseZones || []).forEach(row => {
    if (!zonesByExercise[row.exercise_id]) zonesByExercise[row.exercise_id] = [];
    zonesByExercise[row.exercise_id].push(row.zone_id);
  });

  const exById = {};
  exercises.forEach(e => { exById[e.id] = e; });

  const out = {};
  relevant.forEach(w => {
    (w.ex || []).forEach(block => {
      const exId = block.exercise_id;
      const ex = exById[exId];
      let zones = zonesByExercise[exId];
      if (!zones || !zones.length) {
        const legacy = legacyGroupToZone(ex?.muscle_group);
        if (legacy) zones = [legacy];
      }
      if (!zones?.length) return;

      const sets = block.sets?.length || 0;
      const volume = block.sets.reduce((a, s) => a + (s.w || 0) * (s.reps || 0), 0);

      zones.forEach(z => {
        if (!out[z]) out[z] = { sets: 0, volume: 0 };
        out[z].sets += sets;
        out[z].volume += volume;
      });
    });
  });
  return out;
}
