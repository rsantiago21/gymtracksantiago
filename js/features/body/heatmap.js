// =========================================================
// js/features/body/heatmap.js
// Heatmap muscular basado en anatomía teórica × volumen real.
// =========================================================
import { lastNDays, inRange } from '../../core/utils.js';
import { LEGACY_GROUP_TO_ZONES } from './muscle-map.js';

// ---------------------------------------------------------
// Calcula la intensidad semanal por zona.
//
// Fórmula:
//   para cada set:
//     volumen = kg × reps (o 1 si no hay kg)
//     por cada fila de anatomía del ejercicio:
//       volumen_zona += volumen × (estimate_percent / 100)
//   normaliza al máximo
//
// Devuelve { zoneId: 0..1 }
// ---------------------------------------------------------
export function computeHeat(workouts, anatomy, exercises, { days = 7 } = {}) {
  if (!workouts?.length) return {};

  const { desde, hasta } = lastNDays(days);
  const relevant = workouts.filter(w => inRange(w.date, desde, hasta));
  if (!relevant.length) return {};

  // Mapa exercise_id → array de { zone_id, estimate_percent }
  const anatomyByEx = {};
  (anatomy || []).forEach(row => {
    if (!anatomyByEx[row.exercise_id]) anatomyByEx[row.exercise_id] = [];
    anatomyByEx[row.exercise_id].push({
      zone: row.zone_id,
      pct: row.estimate_percent
    });
  });

  // Mapa exercises por id para fallback
  const exById = {};
  (exercises || []).forEach(e => { exById[e.id] = e; });

  const totals = {};

  relevant.forEach(w => {
    (w.ex || []).forEach(block => {
      const exId = block.exercise_id;
      if (!exId) return;

      // Volumen del bloque
      const setsArr = block.sets || [];
      let volumen = 0;
      setsArr.forEach(s => {
        volumen += (s.w || 0) * (s.reps || 0);
      });
      // Si no hay kg, contar sets (para ejercicios de peso corporal)
      if (volumen === 0) volumen = setsArr.length;

      // Anatomía del ejercicio
      const rows = anatomyByEx[exId];
      if (rows?.length) {
        rows.forEach(({ zone, pct }) => {
          if (!zone) return;
          totals[zone] = (totals[zone] || 0) + volumen * (pct / 100);
        });
      } else {
        // Fallback: usar muscle_group legacy
        const ex = exById[exId];
        const zones = LEGACY_GROUP_TO_ZONES[ex?.muscle_group] || [];
        if (zones.length) {
          const share = volumen / zones.length;
          zones.forEach(z => {
            totals[z] = (totals[z] || 0) + share;
          });
        }
      }
    });
  });

  const max = Math.max(0, ...Object.values(totals));
  if (max <= 0) return {};

  const out = {};
  Object.entries(totals).forEach(([zone, value]) => {
    out[zone] = value / max;
  });
  return out;
}

// ---------------------------------------------------------
// Resumen por zona para el modal de progreso
// ---------------------------------------------------------
export function zoneSummary(workouts, anatomy, exercises, { days = 30 } = {}) {
  if (!workouts?.length) return {};

  const { desde, hasta } = lastNDays(days);
  const relevant = workouts.filter(w => inRange(w.date, desde, hasta));

  const anatomyByEx = {};
  (anatomy || []).forEach(row => {
    if (!anatomyByEx[row.exercise_id]) anatomyByEx[row.exercise_id] = [];
    anatomyByEx[row.exercise_id].push(row.zone_id);
  });

  const exById = {};
  (exercises || []).forEach(e => { exById[e.id] = e; });

  const out = {};
  relevant.forEach(w => {
    (w.ex || []).forEach(block => {
      const exId = block.exercise_id;
      const ex = exById[exId];
      let zones = anatomyByEx[exId];
      if (!zones?.length) zones = LEGACY_GROUP_TO_ZONES[ex?.muscle_group] || [];
      if (!zones?.length) return;

      const sets = block.sets?.length || 0;
      const volume = (block.sets || []).reduce((a, s) => a + (s.w || 0) * (s.reps || 0), 0);

      zones.forEach(z => {
        if (!out[z]) out[z] = { sets: 0, volume: 0 };
        out[z].sets += sets;
        out[z].volume += volume;
      });
    });
  });
  return out;
}
