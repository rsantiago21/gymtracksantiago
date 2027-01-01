// =========================================================
// js/features/body/reference-anatomy.js
// Reparto de referencia del trabajo de cada ejercicio entre músculos.
//
// Cada entrada suma 100 y usa las zonas de muscle-map.js. Las claves son
// las de las guías de ejercicios (exercise-guide.js), que reconocen cada
// ejercicio por su nombre.
//
// Son ESTIMACIONES. Ningún estudio da "porcentajes" exactos: la EMG mide
// activación de cada músculo por separado (% de su contracción máxima), no
// un reparto del trabajo. Las cifras combinan esa EMG con estudios de
// crecimiento muscular (resonancia), y siguen la idea de las "series
// fraccionadas": el músculo principal recibe la mayor parte y los
// sinérgicos cerca de la mitad o menos (Pelland y col., 2024).
//
// Fuentes principales:
// - Rodríguez-Ridao y col., 2020 (IJERPH 17:7339): EMG del press según la
//   inclinación del banco. 30° = más pecho alto; más de 45° = más deltoides
//   frontal; el tríceps casi no cambia.
// - Kubo y col., 2019 (Eur J Appl Physiol 119:1933): la sentadilla hace
//   crecer cuádriceps, aductores y glúteo, pero NO los isquios.
// - Plotkin y col., 2023 (Front Physiol 14:1279170): hip thrust y
//   sentadilla dan un crecimiento de glúteo parecido; la sentadilla además
//   cuádriceps y aductores.
// - Maeo y col., 2023 (Eur J Sport Sci): la extensión sobre la cabeza hace
//   crecer más la cabeza larga del tríceps que la polea.
// - Pelland y col., 2024 (SportRxiv, meta-regresión): contar las series
//   indirectas como media serie es lo que mejor explica el crecimiento.
//
// La silueta no tiene zona de aductores; en sentadillas y peso muerto sumo
// ese trabajo queda fuera del reparto.
// =========================================================

import { crossfitAnatomy } from '../workout/crossfit-moves.js';

export const REFERENCE_ANATOMY = {
  // ---------- Pecho ----------
  bench:               { chest:55, front_delts:20, triceps_lateral:15, triceps_long:10 },
  bench_db:            { chest:60, front_delts:20, triceps_lateral:12, triceps_long:8 },
  bench_machine:       { chest:55, front_delts:20, triceps_lateral:15, triceps_long:10 },
  bench_incline:       { chest:50, front_delts:30, triceps_lateral:12, triceps_long:8 },
  bench_incline_db:    { chest:50, front_delts:30, triceps_lateral:12, triceps_long:8 },
  bench_incline_smith: { chest:50, front_delts:30, triceps_lateral:12, triceps_long:8 },
  bench_decline:       { chest:65, front_delts:10, triceps_lateral:15, triceps_long:10 },
  bench_close:         { chest:40, front_delts:15, triceps_lateral:25, triceps_long:20 },
  fly_cable:           { chest:85, front_delts:15 },
  fly_machine:         { chest:85, front_delts:15 },
  fly_db:              { chest:85, front_delts:15 },
  fly_incline:         { chest:75, front_delts:25 },
  pushup:              { chest:50, front_delts:20, triceps_lateral:12, triceps_long:8, abs:10 },
  dips:                { chest:40, front_delts:15, triceps_lateral:25, triceps_long:20 },
  dips_bench:          { triceps_lateral:40, triceps_long:35, front_delts:15, chest:10 },
  pullover:            { lats:45, chest:35, triceps_long:20 },

  // ---------- Espalda ----------
  pullup:              { lats:55, biceps_long:10, biceps_short:10, rear_delts:10, forearm_flexors:10, traps:5 },
  pullup_assist:       { lats:55, biceps_long:10, biceps_short:10, rear_delts:10, forearm_flexors:10, traps:5 },
  chinup:              { lats:50, biceps_long:12, biceps_short:13, rear_delts:5, forearm_flexors:10, traps:10 },
  pulldown:            { lats:55, biceps_long:10, biceps_short:10, rear_delts:10, forearm_flexors:10, traps:5 },
  pulldown_close:      { lats:55, biceps_long:12, biceps_short:13, rear_delts:5, forearm_flexors:10, traps:5 },
  pulldown_straight:   { lats:75, triceps_long:15, rear_delts:10 },
  row_cable:           { lats:40, traps:20, rear_delts:15, biceps_long:8, biceps_short:7, forearm_flexors:10 },
  row_machine:         { lats:40, traps:20, rear_delts:15, biceps_long:8, biceps_short:7, forearm_flexors:10 },
  row_tbar:            { lats:40, traps:20, rear_delts:15, biceps_long:7, biceps_short:6, forearm_flexors:7, lower_back:5 },
  row_db:              { lats:45, traps:15, rear_delts:15, biceps_long:8, biceps_short:7, forearm_flexors:10 },
  row_inverted:        { lats:40, traps:20, rear_delts:15, biceps_long:8, biceps_short:7, forearm_flexors:10 },
  row_bb:              { lats:35, traps:20, rear_delts:15, biceps_long:6, biceps_short:6, forearm_flexors:8, lower_back:10 },
  row_upright:         { side_delts:45, traps:35, front_delts:10, biceps_long:5, biceps_short:5 },
  deadlift:            { glutes:25, hamstrings:20, lower_back:20, quads:15, traps:10, forearm_flexors:10 },
  deadlift_romanian:   { hamstrings:45, glutes:30, lower_back:15, forearm_flexors:10 },
  deadlift_sumo:       { glutes:30, quads:25, hamstrings:15, lower_back:15, traps:5, forearm_flexors:10 },
  hyperext:            { lower_back:40, glutes:35, hamstrings:25 },
  goodmorning:         { hamstrings:40, lower_back:30, glutes:30 },
  shrug:               { traps:85, forearm_flexors:15 },

  // ---------- Piernas y glúteo ----------
  squat:               { quads:55, glutes:30, lower_back:10, hamstrings:5 },
  squat_front:         { quads:65, glutes:20, abs:10, lower_back:5 },
  squat_hack:          { quads:70, glutes:30 },
  squat_smith:         { quads:60, glutes:35, hamstrings:5 },
  squat_goblet:        { quads:60, glutes:30, abs:10 },
  squat_bw:            { quads:60, glutes:35, hamstrings:5 },
  squat_sumo:          { quads:45, glutes:45, hamstrings:10 },
  squat_bulgarian:     { quads:50, glutes:40, hamstrings:10 },
  legpress:            { quads:65, glutes:30, hamstrings:5 },
  lunge:               { quads:50, glutes:40, hamstrings:10 },
  stepup:              { quads:50, glutes:45, calves:5 },
  legext:              { quads:100 },
  legcurl:             { hamstrings:90, calves:10 },
  legcurl_seated:      { hamstrings:90, calves:10 },
  calf:                { calves:100 },
  calf_seated:         { calves:100 },
  hipthrust:           { glutes:70, hamstrings:15, quads:15 },
  glutebridge:         { glutes:70, hamstrings:20, quads:10 },
  glutekick:           { glutes:80, hamstrings:20 },
  abductor:            { glutes:100 },
  abductor_cable:      { glutes:100 },

  // ---------- Hombros ----------
  ohp:                 { front_delts:50, side_delts:20, triceps_lateral:15, triceps_long:10, traps:5 },
  ohp_db:              { front_delts:50, side_delts:20, triceps_lateral:15, triceps_long:10, traps:5 },
  ohp_machine:         { front_delts:50, side_delts:20, triceps_lateral:15, triceps_long:10, traps:5 },
  arnold:              { front_delts:45, side_delts:25, triceps_lateral:15, triceps_long:10, traps:5 },
  lateral:             { side_delts:80, front_delts:10, traps:10 },
  frontraise:          { front_delts:80, side_delts:10, chest:10 },
  reardelt:            { rear_delts:75, traps:25 },
  facepull:            { rear_delts:55, traps:30, side_delts:15 },

  // ---------- Brazos ----------
  curl:                { biceps_long:45, biceps_short:45, forearm_flexors:10 },
  curl_db:             { biceps_long:45, biceps_short:45, forearm_flexors:10 },
  curl_cable:          { biceps_long:45, biceps_short:45, forearm_flexors:10 },
  curl_incline:        { biceps_long:60, biceps_short:30, forearm_flexors:10 },
  curl_preacher:       { biceps_long:35, biceps_short:55, forearm_flexors:10 },
  curl_concentration:  { biceps_long:35, biceps_short:55, forearm_flexors:10 },
  curl_hammer:         { biceps_long:25, biceps_short:25, forearm_flexors:50 },
  wristcurl:           { forearm_flexors:100 },
  tri_pushdown:        { triceps_lateral:60, triceps_long:40 },
  tri_rope:            { triceps_lateral:60, triceps_long:40 },
  tri_overhead:        { triceps_long:70, triceps_lateral:30 },
  tri_skull:           { triceps_long:55, triceps_lateral:45 },
  tri_kickback:        { triceps_lateral:55, triceps_long:45 },

  // ---------- Core ----------
  plank:               { abs:65, obliques:25, front_delts:10 },
  plank_side:          { obliques:80, abs:10, glutes:10 },
  legraise:            { abs:55, hip_flexors:35, obliques:10 },
  legraise_hanging:    { abs:50, hip_flexors:35, obliques:10, forearm_flexors:5 },
  russian:             { obliques:65, abs:35 },
  abwheel:             { abs:70, obliques:15, lats:15 },
  crunch:              { abs:85, obliques:15 },
  crunch_cable:        { abs:85, obliques:15 },
  crunch_machine:      { abs:85, obliques:15 },
  oblique:             { obliques:85, abs:15 },
  mountain:            { abs:50, hip_flexors:30, front_delts:10, quads:10 },
  superman:            { lower_back:70, glutes:30 },
  farmer:              { forearm_flexors:45, traps:40, obliques:15 },
  swing:               { glutes:45, hamstrings:30, lower_back:15, forearm_flexors:10 }

  // Aductores y cardio (burpees, saltos, cuerda, caminadora, bicicleta,
  // elíptica, remo) no tienen reparto: la silueta no tiene esas zonas o no
  // tiene sentido repartirlos.
};

// Reparto de referencia para una clave de guía, o null.
export function referenceFor(guideKey) {
  return (guideKey && (REFERENCE_ANATOMY[guideKey] || crossfitAnatomy(guideKey))) || null;
}
