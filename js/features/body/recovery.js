// =========================================================
// js/features/body/recovery.js
// Recuperación muscular: después de entrenar un músculo, pasa de rojo
// (recién entrenado) a verde (listo) en 2 a 3 días.
//
// Cómo se calcula:
// - Se miran los entrenos de los últimos 7 días. Cada serie se reparte
//   entre músculos igual que en el mapa de series (heatmap.js).
// - Músculos grandes (pecho, espalda, piernas, glúteos, lumbares) tardan
//   72 h; los demás 48 h. Cambiá los números en RECOVERY_HOURS.
// - Si en un entreno el músculo trabajó poco (pocas series efectivas),
//   se recupera más rápido (VOLUME_STEPS). Las series se cuentan por
//   músculo completo (p. ej. las dos cabezas del bíceps juntas).
// - Si lo entrenaste varias veces, cuenta el entreno que lo deja listo
//   más tarde.
// =========================================================
import { lastNDays, inRange } from '../../core/utils.js';
import { workSets } from '../../core/set-kind.js';
import { indexAnatomy, exerciseShares } from './heatmap.js';
import { ZONES } from './muscle-map.js';

export const RECOVERY_HOURS = { big: 72, small: 48 };
const BIG_ZONES = new Set([
  'chest', 'chest_upper', 'chest_mid', 'chest_lower',
  'quads', 'hamstrings', 'glutes', 'lats', 'lower_back'
]);
// Series efectivas del músculo en ese entreno → parte del tiempo de recuperación
const VOLUME_STEPS = [
  { min: 3, factor: 1 },
  { min: 1.5, factor: 0.8 },
  { min: 0.75, factor: 0.6 }
];
const LOOKBACK_DAYS = 7;
const MIN_SHARE = 0.1;   // menos de esto es solo ayuda y no cansa el músculo

export function recoveryHoursFor(zone) {
  return BIG_ZONES.has(zone) ? RECOVERY_HOURS.big : RECOVERY_HOURS.small;
}

// Fechas viejas guardadas sin hora ("2026-12-20"): se toman al mediodía local
function workoutTime(date) {
  if (typeof date === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(date)) {
    const [y, m, d] = date.split('-').map(Number);
    return new Date(y, m - 1, d, 12, 0, 0).getTime();
  }
  return new Date(date).getTime();
}

// El pecho se pinta como una sola pieza: sus partes cuentan como "chest"
const zoneKey = z => (z.startsWith('chest_') ? 'chest' : z);
const familyOf = z => ZONES[z]?.muscle || z;

function volumeFactor(eff) {
  const step = VOLUME_STEPS.find(s => eff >= s.min);
  return step ? step.factor : 0;
}

// { zona: { last: Date, readyAt: Date, hours, left, pct } }
// pct: 0 = recién entrenado, 1 = listo. left: horas que faltan.
export function computeRecovery(workouts, anatomy, exercises, now = new Date()) {
  const out = {};
  if (!workouts?.length) return out;
  const { desde, hasta } = lastNDays(LOOKBACK_DAYS);
  const anatomyByEx = indexAnatomy(anatomy);
  const exById = {};
  (exercises || []).forEach(e => { exById[e.id] = e; });
  const sharesCache = {};
  const nowMs = now.getTime();

  workouts.forEach(w => {
    if (!inRange(w.date, desde, hasta)) return;
    const t = workoutTime(w.date);
    if (!(t <= nowMs)) return;
    const eff = {};   // zona → series efectivas en este entreno
    (w.ex || []).forEach(block => {
      const exId = block.exercise_id;
      if (exId == null) return;
      const sets = workSets(block).length;
      if (!sets) return;
      if (!(exId in sharesCache)) {
        const ex = exById[exId] || (block.name ? { id: exId, name: block.name, muscle_group: block.muscle_group } : null);
        sharesCache[exId] = exerciseShares(exId, ex, anatomyByEx);
      }
      const shares = sharesCache[exId];
      if (!shares) return;
      Object.entries(shares).forEach(([zone, f]) => {
        if (f < MIN_SHARE) return;
        const z = zoneKey(zone);
        eff[z] = (eff[z] || 0) + sets * f;
      });
    });
    const fam = {};
    Object.entries(eff).forEach(([z, v]) => { fam[familyOf(z)] = (fam[familyOf(z)] || 0) + v; });
    Object.keys(eff).forEach(zone => {
      const factor = volumeFactor(fam[familyOf(zone)]);
      if (!factor) return;
      const hours = recoveryHoursFor(zone) * factor;
      const readyAt = t + hours * 3600e3;
      const cur = out[zone];
      if (!cur || readyAt > cur.readyAt.getTime()) {
        out[zone] = { last: new Date(t), readyAt: new Date(readyAt), hours };
      } else if (t > cur.last.getTime()) {
        cur.last = new Date(t);
      }
    });
  });

  Object.values(out).forEach(r => {
    const left = Math.max(0, (r.readyAt.getTime() - nowMs) / 3600e3);
    r.left = left;
    r.pct = Math.max(0, Math.min(1, 1 - left / r.hours));
  });
  return out;
}

// { zona: 0..1 } para pintar la silueta
export function recoveryLevels(rec) {
  const out = {};
  Object.entries(rec || {}).forEach(([z, r]) => { out[z] = r.pct; });
  return out;
}

// "Listo", "Listo en 5 h", "Listo en 1,5 días"
export function readyText(r) {
  if (!r || r.left <= 0) return 'Listo';
  if (r.left < 1) return 'Listo en menos de 1 h';
  if (r.left < 24) return `Listo en ${Math.ceil(r.left)} h`;
  const days = Math.ceil((r.left / 24) * 2) / 2;
  return `Listo en ${String(days).replace('.', ',')} ${days === 1 ? 'día' : 'días'}`;
}

// Color de un nivel (rojo → amarillo → verde), igual que en la silueta
export function recoveryColor(pct) {
  const p = Math.max(0, Math.min(1, +pct || 0));
  return `hsl(${Math.round(p * 120)} 72% 48%)`;
}
