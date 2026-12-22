// =========================================================
// js/features/body/strength-score.js
// Puntaje de fuerza por grupo muscular (0–100).
//
// Cómo se calcula:
// 1. Por ejercicio: el mejor máximo de 1 repetición estimado (Epley) de los
//    últimos 90 días. Reps topadas en 12 (en ejercicios con tu peso, en 30)
//    porque con muchas reps la fórmula exagera.
// 2. Ese máximo se divide entre tu peso corporal (el último registrado) y se
//    compara con el nivel "intermedio" de ese ejercicio (STANDARDS, abajo).
//    Nivel 1 = intermedio. Puntaje: 0,5 → 20, 0,75 → 40, 1 → 60, 1,5 → 80,
//    2 → 100 (élite).
// 3. Por grupo muscular: promedio de los ejercicios que lo trabajan,
//    pesado por cuánto lo trabaja cada uno (mismos porcentajes que el mapa
//    de calor). Un ejercicio cuenta para un grupo si le da ≥ 15 % del trabajo.
// 4. Puntaje general: promedio de los grupos con datos.
//
// Las referencias son aproximadas, sacadas de tablas públicas de fuerza
// (hombre, nivel intermedio, peso relativo al corporal). Para mujeres se
// usan ×0,65 en tren superior y ×0,75 en tren inferior. Mancuernas: peso de
// UNA mancuerna. Sin peso corporal no hay nivel: solo se comparan tus grupos
// entre sí.
// =========================================================
import { lastNDays, inRange } from '../../core/utils.js';
import { workSets } from '../../core/set-kind.js';
import { exerciseShares } from './heatmap.js';
import { guideFor } from '../workout/exercise-guide.js';

export const STRENGTH_DAYS = 90;

// key de la guía → { r: 1RM/peso corporal intermedio, lower?: tren inferior,
//   bw?: fracción del peso corporal que mueves (ejercicios con tu peso),
//   assist?: el peso anotado es asistencia (se resta) }
export const STANDARDS = {
  // Pecho
  bench: { r: 1.0 }, bench_incline: { r: 0.85 }, bench_incline_smith: { r: 0.85 },
  bench_decline: { r: 1.05 }, bench_machine: { r: 0.95 }, bench_close: { r: 0.85 },
  bench_db: { r: 0.37 }, bench_incline_db: { r: 0.32 },
  fly_machine: { r: 0.7 }, fly_cable: { r: 0.25 }, fly_db: { r: 0.22 }, fly_incline: { r: 0.2 },
  pushup: { r: 1.15, bw: 0.65 }, dips: { r: 1.45, bw: 1 },
  // Espalda
  pullup: { r: 1.35, bw: 1 }, chinup: { r: 1.4, bw: 1 }, pullup_assist: { r: 1.35, bw: 1, assist: true },
  row_inverted: { r: 0.75, bw: 0.5 },
  pulldown: { r: 0.85 }, pulldown_close: { r: 0.85 }, pulldown_straight: { r: 0.4 }, pullover: { r: 0.35 },
  row_bb: { r: 0.9 }, row_tbar: { r: 0.9 }, row_cable: { r: 0.85 }, row_machine: { r: 0.85 }, row_db: { r: 0.45 },
  shrug: { r: 1.4 }, row_upright: { r: 0.5 },
  deadlift: { r: 1.75, lower: true }, deadlift_sumo: { r: 1.75, lower: true },
  deadlift_romanian: { r: 1.25, lower: true }, goodmorning: { r: 0.7, lower: true },
  // Piernas
  squat: { r: 1.4, lower: true }, squat_front: { r: 1.15, lower: true }, squat_smith: { r: 1.4, lower: true },
  squat_hack: { r: 1.6, lower: true }, squat_goblet: { r: 0.5, lower: true }, squat_bulgarian: { r: 0.35, lower: true },
  legpress: { r: 2.6, lower: true }, lunge: { r: 0.35, lower: true }, stepup: { r: 0.3, lower: true },
  legext: { r: 1.0, lower: true }, legcurl: { r: 0.75, lower: true }, legcurl_seated: { r: 0.8, lower: true },
  calf: { r: 1.5, lower: true }, calf_seated: { r: 1.0, lower: true },
  hipthrust: { r: 1.6, lower: true }, glutebridge: { r: 1.4, lower: true },
  abductor: { r: 1.1, lower: true }, adductor: { r: 1.1, lower: true },
  abductor_cable: { r: 1.1, lower: true }, adductor_cable: { r: 1.1, lower: true },
  // Hombros
  ohp: { r: 0.65 }, ohp_machine: { r: 0.6 }, ohp_db: { r: 0.27 }, arnold: { r: 0.25 },
  lateral: { r: 0.15 }, frontraise: { r: 0.17 }, reardelt: { r: 0.15 }, facepull: { r: 0.45 },
  // Brazos
  curl: { r: 0.5 }, curl_cable: { r: 0.45 }, curl_preacher: { r: 0.42 }, curl_db: { r: 0.22 },
  curl_hammer: { r: 0.24 }, curl_concentration: { r: 0.2 }, curl_incline: { r: 0.18 }, wristcurl: { r: 0.5 },
  tri_pushdown: { r: 0.55 }, tri_rope: { r: 0.45 }, tri_overhead: { r: 0.4 }, tri_skull: { r: 0.45 },
  tri_kickback: { r: 0.12 },
  // Abdomen
  crunch_cable: { r: 0.8 }, crunch_machine: { r: 0.8 }
};

// 12 grupos, como en el mapa de calor (zonas de muscle-map.js).
export const STRENGTH_GROUPS = [
  { id: 'chest',      label: 'Pecho',        zones: ['chest', 'chest_upper', 'chest_mid', 'chest_lower'] },
  { id: 'back',       label: 'Espalda',      zones: ['lats', 'lower_back'] },
  { id: 'traps',      label: 'Trapecio',     zones: ['traps'] },
  { id: 'shoulders',  label: 'Hombros',      zones: ['front_delts', 'side_delts', 'rear_delts'] },
  { id: 'biceps',     label: 'Bíceps',       zones: ['biceps_long', 'biceps_short'] },
  { id: 'triceps',    label: 'Tríceps',      zones: ['triceps_long', 'triceps_lateral'] },
  { id: 'forearms',   label: 'Antebrazos',   zones: ['forearm_flexors', 'forearm_extensors'] },
  { id: 'abs',        label: 'Abdomen',      zones: ['abs', 'obliques'] },
  { id: 'glutes',     label: 'Glúteos',      zones: ['glutes', 'hip_flexors'] },
  { id: 'quads',      label: 'Cuádriceps',   zones: ['quads'] },
  { id: 'hamstrings', label: 'Femorales',    zones: ['hamstrings'] },
  { id: 'calves',     label: 'Pantorrillas', zones: ['calves', 'tibialis'] }
];

const ZONE_TO_GROUP = {};
STRENGTH_GROUPS.forEach(g => g.zones.forEach(z => { ZONE_TO_GROUP[z] = g.id; }));
export function strengthGroupForZone(zone) { return ZONE_TO_GROUP[zone] || null; }

// Nivel (1 = intermedio) → puntaje 0..100
const CURVE = [[0, 0], [0.5, 20], [0.75, 40], [1, 60], [1.5, 80], [2, 100]];
export function levelToScore(level) {
  if (!(level > 0)) return 0;
  for (let i = 1; i < CURVE.length; i++) {
    const [x1, y1] = CURVE[i];
    const [x0, y0] = CURVE[i - 1];
    if (level <= x1) return y0 + (level - x0) / (x1 - x0) * (y1 - y0);
  }
  return 100;
}

export function scoreLabel(score) {
  if (score >= 100) return 'Élite';
  if (score >= 80) return 'Avanzado';
  if (score >= 60) return 'Intermedio';
  if (score >= 40) return 'Novato';
  return 'Principiante';
}

// Máximo estimado de una serie (kg). Epley; 1 rep = el peso tal cual.
export function estimate1RM(load, reps, repCap = 12) {
  if (!(load > 0) || !(reps > 0)) return 0;
  if (reps === 1) return load;
  return load * (1 + Math.min(reps, repCap) / 30);
}

export function latestBodyweight(logs) {
  const sorted = [...(logs || [])].filter(b => b && +b.weight > 0)
    .sort((a, b) => String(a.date).localeCompare(String(b.date)));
  return sorted.length ? +sorted[sorted.length - 1].weight : null;
}

function indexAnatomy(anatomy) {
  const out = {};
  (anatomy || []).forEach(row => {
    if (!row || !row.zone_id) return;
    const pct = +row.estimate_percent;
    if (!(pct > 0)) return;
    (out[row.exercise_id] ||= []).push({ zone: row.zone_id, pct, text: row.muscle_text || '' });
  });
  return out;
}

function safeGuideKey(ex) {
  try { return guideFor(ex)?.key || null; } catch { return null; }
}

/**
 * Calcula el puntaje.
 * @returns {{
 *   bodyweight: number|null, relative: boolean, overall: number|null,
 *   groups: { [groupId]: { score, label, best: { name, e1rm } } },
 *   exercises: Array<{ exId, name, key, e1rm, level, score }>
 * }}
 * relative = true cuando no hay peso corporal: los puntajes son de 0 a 100
 * comparando tus grupos entre sí (el más fuerte = 100), sin nivel.
 */
export function computeStrengthScores({
  workouts, anatomy, exercises, bodyweightLogs, sex = null, days = STRENGTH_DAYS
} = {}) {
  const bw = latestBodyweight(bodyweightLogs);
  const female = sex === 'f';
  const { desde, hasta } = lastNDays(days);
  const exById = {};
  (exercises || []).forEach(e => { exById[e.id] = e; });
  const anatomyByEx = indexAnatomy(anatomy);

  // 1. Mejor máximo estimado por ejercicio
  const best = {};   // exId → { ex, key, std, e1rm }
  (workouts || []).forEach(w => {
    if (!inRange(w.date, desde, hasta)) return;
    (w.ex || []).forEach(block => {
      const exId = block.exercise_id;
      if (exId == null) return;
      const ex = exById[exId] || { id: exId, name: block.name, muscle_group: block.muscle_group, type: block.type };
      if (!(exId in best)) {
        const key = safeGuideKey(ex);
        best[exId] = { ex, key, std: key ? STANDARDS[key] : null, e1rm: 0 };
      }
      const item = best[exId];
      const std = item.std;
      if (!std) return;
      workSets(block).forEach(s => {   // sin calentamientos
        const reps = +s.reps || 0;
        const w8 = +s.w || 0;
        let load = w8;
        if (std.bw) {
          if (!bw) return;   // sin peso corporal no se puede saber la carga
          load = std.assist ? bw * std.bw - w8 : bw * std.bw + w8;
        }
        const est = estimate1RM(load, reps, std.bw ? 30 : 12);
        if (est > item.e1rm) item.e1rm = est;
      });
    });
  });

  // 2. Nivel y puntaje por ejercicio
  const list = [];
  Object.entries(best).forEach(([exId, item]) => {
    if (!item.std || !(item.e1rm > 0)) return;
    const sexFactor = female ? (item.std.lower ? 0.75 : 0.65) : 1;
    const ref = item.std.r * sexFactor;
    // Sin peso corporal: "nivel" en kg (solo sirve para comparar entre grupos)
    const level = bw ? item.e1rm / bw / ref : item.e1rm / ref;
    const shares = exerciseShares(exId, item.ex, anatomyByEx);
    list.push({
      exId, name: item.ex.name, key: item.key, e1rm: item.e1rm, level,
      score: bw ? levelToScore(level) : null, shares
    });
  });

  // 3. Por grupo
  const acc = {};
  list.forEach(e => {
    if (!e.shares) return;
    const byGroup = {};
    Object.entries(e.shares).forEach(([zone, f]) => {
      const g = ZONE_TO_GROUP[zone];
      if (g) byGroup[g] = (byGroup[g] || 0) + f;
    });
    Object.entries(byGroup).forEach(([g, f]) => {
      if (f < 0.15) return;
      const a = (acc[g] ||= { sum: 0, wsum: 0, best: null, bestF: 0 });
      a.sum += e.level * f;
      a.wsum += f;
      if (f > a.bestF || (f === a.bestF && e.e1rm > (a.best?.e1rm || 0))) {
        a.bestF = f;
        a.best = { name: e.name, e1rm: e.e1rm };
      }
    });
  });

  const groups = {};
  Object.entries(acc).forEach(([g, a]) => {
    if (!(a.wsum > 0)) return;
    groups[g] = { level: a.sum / a.wsum, best: a.best };
  });

  if (bw) {
    Object.values(groups).forEach(g => {
      g.score = Math.round(levelToScore(g.level));
      g.label = scoreLabel(g.score);
    });
  } else {
    const max = Math.max(0, ...Object.values(groups).map(g => g.level));
    Object.values(groups).forEach(g => {
      g.score = max > 0 ? Math.round(g.level / max * 100) : 0;
      g.label = '';
    });
  }

  const vals = Object.values(groups).map(g => g.score);
  const overall = bw && vals.length ? Math.round(vals.reduce((a, b) => a + b, 0) / vals.length) : null;

  return {
    bodyweight: bw,
    relative: !bw,
    overall,
    overallLabel: overall != null ? scoreLabel(overall) : '',
    groups,
    exercises: list.map(({ shares, ...rest }) => rest)
  };
}

// { zona: 0..1 } para pintar la silueta con el puntaje.
export function strengthHeat(result) {
  const out = {};
  STRENGTH_GROUPS.forEach(g => {
    const s = result?.groups?.[g.id];
    if (!s) return;
    const v = Math.max(0.04, Math.min(1, s.score / 100));
    g.zones.forEach(z => { out[z] = v; });
  });
  return out;
}
