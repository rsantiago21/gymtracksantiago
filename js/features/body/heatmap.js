// =========================================================
// js/features/body/heatmap.js
// Heatmap muscular: series hechas × reparto de músculos de cada ejercicio.
//
// Cómo se calcula:
// - La unidad es la SERIE, no los kilos × reps. Los estudios de crecimiento
//   muscular miden el volumen en series, y con kilos × reps las piernas
//   (prensa, sentadilla) tapaban todo lo demás y los ejercicios con tu peso
//   corporal (dominadas, fondos) casi no se veían.
// - Cada serie se reparte entre músculos según los porcentajes del ejercicio
//   (tabla exercise_anatomy). Si esos porcentajes no suman 100, se
//   reescalan para que cada serie cuente una vez en total.
// - Si el ejercicio no tiene porcentajes, se usa el reparto de referencia
//   de su guía (reference-anatomy.js) y, si tampoco hay, su grupo muscular
//   repartido en partes iguales.
// =========================================================
import { lastNDays, inRange } from '../../core/utils.js';
import { workSets } from '../../core/set-kind.js';
import { LEGACY_GROUP_TO_ZONES, zoneLabel } from './muscle-map.js';
import { muscleDetail } from './muscle-names.js';
import { referenceFor } from './reference-anatomy.js';
import { guideFor } from '../workout/exercise-guide.js';

// Índice exercise_id → [{ zone, pct }]
export function indexAnatomy(anatomy) {
  const out = {};
  (anatomy || []).forEach(row => {
    if (!row || !row.zone_id) return;
    const pct = +row.estimate_percent;
    if (!(pct > 0)) return;
    (out[row.exercise_id] ||= []).push({ zone: row.zone_id, pct, text: row.muscle_text || '' });
  });
  return out;
}

// Cómo se reparte el pecho entre superior, medio e inferior: por el nombre
// guardado ("Pectoral Superior" / "Pectoral Inferior") o, si no lo dice
// ("Pectoral Mayor"), por el ejercicio: inclinado carga más arriba,
// declinado y fondos más abajo, el resto sobre todo el medio.
function chestParts(text, key) {
  const t = (text || '').toLowerCase();
  if (/superior|clavicular|alto/.test(t)) return { chest_upper: 1 };
  if (/inferior|bajo|abdominal/.test(t)) return { chest_lower: 1 };
  const k = (key || '').toLowerCase();
  if (/incline/.test(k)) return { chest_upper: 0.5, chest_mid: 0.4, chest_lower: 0.1 };
  if (/decline|dips/.test(k)) return { chest_upper: 0.05, chest_mid: 0.35, chest_lower: 0.6 };
  return { chest_upper: 0.2, chest_mid: 0.6, chest_lower: 0.2 };
}

// Reparto de un ejercicio: { zona: fracción } que suma 1, o null.
export function exerciseShares(exId, ex, anatomyByEx) {
  let raw = null;

  let guideKey;
  const keyOf = () => {
    if (guideKey === undefined) {
      try { guideKey = (ex && guideFor(ex)?.key) || null; } catch { guideKey = null; }
    }
    return guideKey;
  };
  const add = (zone, v, text) => {
    if (zone === 'chest') {
      Object.entries(chestParts(text, keyOf())).forEach(([z, f]) => {
        raw[z] = (raw[z] || 0) + v * f;
      });
      return;
    }
    raw[zone] = (raw[zone] || 0) + v;
  };

  const rows = anatomyByEx[exId];
  if (rows?.length) {
    raw = {};
    rows.forEach(({ zone, pct, text }) => add(zone, pct, text));
  }

  if (!raw && ex) {
    const ref = referenceFor(keyOf());
    if (ref) {
      raw = {};
      Object.entries(ref).forEach(([zone, v]) => add(zone, v, ''));
    }
  }

  if (!raw) {
    const zones = LEGACY_GROUP_TO_ZONES[ex?.muscle_group] || [];
    if (zones.length) {
      raw = {};
      zones.forEach(z => add(z, 1, ''));
    }
  }

  if (!raw) return null;
  const total = Object.values(raw).reduce((a, b) => a + b, 0);
  if (!(total > 0)) return null;
  const out = {};
  Object.entries(raw).forEach(([z, v]) => { out[z] = v / total; });
  return out;
}

// Series que cuentan de un bloque: las que tienen algo registrado.
function countSets(block) {
  const sets = workSets(block);   // el calentamiento no cuenta
  const done = sets.filter(s =>
    (s.reps || 0) > 0 || (s.w || 0) > 0 || (s.duration_sec || 0) > 0 || (s.distance_km || 0) > 0
  ).length;
  return done || sets.length;
}

// Series por zona (fraccionadas) en los últimos `days` días.
export function setsByZone(workouts, anatomy, exercises, { days = 7 } = {}) {
  if (!workouts?.length) return {};

  const { desde, hasta } = lastNDays(days);
  const relevant = workouts.filter(w => inRange(w.date, desde, hasta));
  if (!relevant.length) return {};

  const anatomyByEx = indexAnatomy(anatomy);
  const exById = {};
  (exercises || []).forEach(e => { exById[e.id] = e; });

  const sharesCache = {};
  const totals = {};

  relevant.forEach(w => {
    (w.ex || []).forEach(block => {
      const exId = block.exercise_id;
      if (exId == null) return;
      const sets = countSets(block);
      if (!sets) return;

      if (!(exId in sharesCache)) {
        const ex = exById[exId] || (block.name ? { id: exId, name: block.name, muscle_group: block.muscle_group } : null);
        sharesCache[exId] = exerciseShares(exId, ex, anatomyByEx);
      }
      const shares = sharesCache[exId];
      if (!shares) return;

      Object.entries(shares).forEach(([zone, f]) => {
        totals[zone] = (totals[zone] || 0) + sets * f;
      });
    });
  });
  return totals;
}

// Series por zona (fraccionadas) de unos bloques { exercise_id, name, sets }.
// Sirve para entrenos ya hechos y para lo planeado (bloques con series vacías).
export function setsByZoneForBlocks(blocks, anatomy, exercises) {
  const anatomyByEx = indexAnatomy(anatomy);
  const exById = {};
  (exercises || []).forEach(e => { exById[e.id] = e; });
  const totals = {};
  (blocks || []).forEach(block => {
    const exId = block?.exercise_id;
    if (exId == null) return;
    const sets = countSets(block);
    if (!sets) return;
    const ex = exById[exId] || (block.name ? { id: exId, name: block.name, muscle_group: block.muscle_group } : null);
    const shares = exerciseShares(exId, ex, anatomyByEx);
    if (!shares) return;
    Object.entries(shares).forEach(([zone, f]) => {
      totals[zone] = (totals[zone] || 0) + sets * f;
    });
  });
  return totals;
}

// Pasa totales por zona a { zona: 0..1 }, relativo a la más trabajada.
export function normalizeHeat(totals) {
  const max = Math.max(0, ...Object.values(totals || {}));
  if (max <= 0) return {};
  const out = {};
  Object.entries(totals).forEach(([zone, value]) => { out[zone] = value / max; });
  return out;
}

// { zona: 0..1 }, relativo a la zona más trabajada.
export function computeHeat(workouts, anatomy, exercises, { days = 7 } = {}) {
  const totals = setsByZone(workouts, anatomy, exercises, { days });
  const max = Math.max(0, ...Object.values(totals));
  if (max <= 0) return {};

  const out = {};
  Object.entries(totals).forEach(([zone, value]) => {
    out[zone] = value / max;
  });
  return out;
}

export function zoneSummary(workouts, anatomy, exercises, { days = 30 } = {}) {
  if (!workouts?.length) return {};

  const { desde, hasta } = lastNDays(days);
  const relevant = workouts.filter(w => inRange(w.date, desde, hasta));

  const anatomyByEx = indexAnatomy(anatomy);
  const exById = {};
  (exercises || []).forEach(e => { exById[e.id] = e; });

  const out = {};
  relevant.forEach(w => {
    (w.ex || []).forEach(block => {
      const exId = block.exercise_id;
      const shares = exerciseShares(exId, exById[exId], anatomyByEx);
      if (!shares) return;

      const sets = workSets(block).length;
      const volume = workSets(block).reduce((a, s) => a + (s.w || 0) * (s.reps || 0), 0);

      Object.keys(shares).forEach(z => {
        if (!out[z]) out[z] = { sets: 0, volume: 0 };
        out[z].sets += sets;
        out[z].volume += volume;
      });
    });
  });
  return out;
}

// ---------------------------------------------------------
// Lista corta bajo la silueta: los músculos que más se trabajan, con sus
// series aproximadas. Así se lee qué está pintado sin adivinar colores.
// ---------------------------------------------------------
function fmtSets(v, unit = 'series') {
  const r = Math.max(0.5, Math.round(v * 2) / 2);   // de media en media serie
  const u = unit === 'series' && r === 1 ? 'serie' : unit;
  return `${String(r).replace('.', ',')} ${u}`;
}

// En la lista, las cabezas del bíceps y del tríceps van juntas: los datos
// casi nunca las separan bien y "Tríceps" se entiende mejor.
const LIST_GROUP = {
  biceps_long: ['biceps', 'Bíceps'], biceps_short: ['biceps', 'Bíceps'],
  triceps_long: ['triceps', 'Tríceps'], triceps_lateral: ['triceps', 'Tríceps']
};

export function topMuscles(totals, { limit = 6, minShare = 0.2 } = {}) {
  const grouped = {};
  const labels = {};
  const firstZone = {};
  Object.entries(totals || {}).forEach(([zone, v]) => {
    const [key, label] = LIST_GROUP[zone] || [zone, zoneLabel(zone)];
    grouped[key] = (grouped[key] || 0) + v;
    labels[key] = label;
    firstZone[key] ||= zone;
  });
  const max = Math.max(0, ...Object.values(grouped));
  if (max <= 0) return [];
  return Object.entries(grouped)
    .filter(([, v]) => v / max >= minShare)
    .sort((a, b) => b[1] - a[1])
    .slice(0, limit)
    .map(([key, v]) => ({ zone: firstZone[key], label: labels[key], sets: v, heat: v / max }));
}

export function heatSummaryHtml(totals, { unit = 'series', emptyText = '' } = {}) {
  const top = topMuscles(totals);
  if (!top.length) return emptyText ? `<p class="muted sil-empty">${emptyText}</p>` : '';
  return `<ul class="sil-muscles">${top.map(m => `
    <li data-zone="${m.zone}" style="--heat:${m.heat.toFixed(2)}">
      <i class="sil-dot" aria-hidden="true"></i>
      <span>${m.label}${!LIST_GROUP[m.zone] && muscleDetail(m.zone) ? `<small class="sil-sub">(${muscleDetail(m.zone)})</small>` : ''}</span>
      <b>${fmtSets(m.sets, unit)}</b>
    </li>`).join('')}</ul>`;
}

export function zoneSetsText(totals, zone, unit = 'series') {
  if (zone === 'chest' && totals?.chest == null) {
    const parts = [['chest_upper', 'alto'], ['chest_mid', 'medio'], ['chest_lower', 'bajo']];
    const v = parts.reduce((a, [z]) => a + (totals?.[z] || 0), 0);
    if (!(v > 0)) return `${zoneLabel('chest')}: sin series`;
    const total = Object.values(totals || {}).reduce((a, x) => a + (x > 0 ? x : 0), 0);
    const pct = total > 0 ? Math.round((v / total) * 100) : 0;
    const each = parts.filter(([z]) => totals[z] > 0).map(([z, l]) => `${l} ${fmtSets(totals[z], unit)}`).join(', ');
    return `${zoneLabel('chest')}: ${fmtSets(v, unit)} · ${pct}% del trabajo (${each})`;
  }
  let v = totals?.[zone] || 0;
  let label = zoneLabel(zone);
  if (LIST_GROUP[zone]) {
    const [key, l] = LIST_GROUP[zone];
    label = l;
    v = Object.entries(totals || {}).reduce((a, [z, x]) => a + (LIST_GROUP[z]?.[0] === key ? x : 0), 0);
  }
  if (!(v > 0)) return `${label}: sin series`;
  const total = Object.values(totals || {}).reduce((a, x) => a + (x > 0 ? x : 0), 0);
  const pct = total > 0 ? Math.round((v / total) * 100) : 0;
  const detail = !LIST_GROUP[zone] && muscleDetail(zone) ? ` (${muscleDetail(zone)})` : '';
  return `${label}${detail}: ${fmtSets(v, unit)} · ${pct}% del trabajo`;
}
