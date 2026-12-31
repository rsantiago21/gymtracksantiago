// =========================================================
// js/features/plan-match.js
// Del nombre que dice un plan al ejercicio de tu catálogo.
//
// "Sentadilla" es la sentadilla con barra atrás, nunca la Zercher, la sumo ni la
// de cajón (le pasó a Santiago el 31 dic: la guía "Sentadilla" también reconoce
// esas variantes para mostrar el dibujo). Por eso un ejercicio solo sirve si cada
// palabra de su nombre está en el plan, en la guía o es una forma usual de decir
// lo mismo (USUAL). Ante la duda no se elige: se crea el que pide el plan.
// =========================================================
import { state } from '../core/state.js';
import { activeExercises, findExerciseByName } from '../core/utils.js';
import { norm, matchGuide, guideFor } from './workout/exercise-guide.js';

export const plain = s => norm(s).trim();
const typeOf = e => e?.type || 'weight';
export const fits = (ex, goal) => goal.kind === 'cardio' ? typeOf(ex) === 'cardio'
  : goal.kind === 'time' ? typeOf(ex) === 'time'
  : ['weight', 'reps'].includes(typeOf(ex));

const words = s => plain(s).split(' ').filter(Boolean);
// Palabras que no cambian el ejercicio
const FILLER = new Set(words('de del en con a al la el los las para y o the with on of in for ejercicio clasico clasica estandar standard normal convencional tradicional basico basica regular gym'));
// Otras formas usuales de nombrar el mismo ejercicio, por guía
const USUAL = {
  squat: 'squat squats barra barbell bar trasera trasero atras back libre espalda alta baja high low completa full profunda',
  bench: 'barra barbell bar plano flat horizontal chest pecho',
  bench_machine: 'bench chest press machine sentado seated plano flat horizontal convergente',
  fly_cable: 'cable cables crossover cross over fly chest pecho standing pie media medio',
  tri_rope: 'triceps pushdown push down extension cable rope alta press',
  stepup: 'step up box cajon banco mancuerna mancuernas dumbbell',
  legpress: 'leg press machine maquina 45',
  legext: 'leg extension machine maquina sentado seated pierna piernas quad quads quadriceps',
  calf: 'calf raise standing pie machine maquina gemelos talon talones pantorrilla pantorrillas',
  pulldown: 'lat pull down pulldown polea cable frente frontal ancho wide grip agarre maquina machine dorsal dorsales prono',
  pulldown_straight: 'straight arm arms pulldown pull down cable polea alta barra bar cuerda rope standing pie lat',
  row_machine: 'machine row seated sentado pecho apoyado chest supported hammer strength espalda',
  facepull: 'face pull cable polea cuerda rope cara',
  curl_hammer: 'hammer curl curls mancuerna mancuernas dumbbell biceps alterno alternado alternating',
  curl: 'barra barbell bar biceps',
  hipthrust: 'barbell barra bar empuje cadera gluteo gluteos banco',
  legcurl: 'leg curl curls lying acostado tumbado maquina machine isquiotibial isquiotibiales isquios hamstring hamstrings',
  abductor: 'hip abduction abductor machine maquina sentado seated cadera thigh abrir piernas',
  adductor: 'hip adduction adductor machine maquina sentado seated cadera thigh cerrar piernas',
  ohp_machine: 'shoulder press machine maquina sentado seated hombros militar military overhead',
  lateral: 'lateral side raise raises mancuerna mancuernas dumbbell hombro hombros standing pie',
  reardelt: 'rear delt delts deltoid fly flye flyes raise reverse mancuerna mancuernas dumbbell posterior deltoide deltoides hombro inclinado bent over sentado seated',
  hyperext: 'back extension extensions hyperextension hyperextensions espalda lumbar lumbares banco 45',
  ohp: 'barra barbell bar hombro hombros overhead shoulder military standing pie',
  pullup: 'pull up pullup pullups prono pronas',
  pushup: 'push up pushup pushups lagartijas',
  deadlift: 'deadlift barra barbell bar',
  deadlift_romanian: 'barra barbell bar romanian rdl deadlift'
};
// El nombre que tiene cada uno en el catálogo general de GymTrack (la lista la pasó
// Santiago el 31 dic). Así "Jalón al pecho" encuentra "Jalón al Pecho en Polea Alta".
const CATALOG = {
  bench: 'Press de Banca Plano con Barra', bench_db: 'Press de Banca Plano con Mancuernas',
  bench_machine: 'Press de Banca en Máquina Hammer Horizontal', bench_incline: 'Press Inclinado con Barra (30°)',
  bench_incline_db: 'Press Inclinado con Mancuernas (30°)', bench_close: 'Press de Banca con Agarre Cerrado',
  fly_cable: 'Cruces de Poleas Medias', fly_machine: 'Pec Deck / Contractor de Pecho', fly_db: 'Aperturas Planas con Mancuernas',
  pushup: 'Flexiones de Brazos Clásicas', dips: 'Fondos en Paralelas (Enfoque Pecho)', dips_bench: 'Fondos entre Bancos (Dips)',
  pullup: 'Dominadas Pronas (Pull-ups)', chinup: 'Dominadas Supinas (Chin-ups)',
  pulldown: 'Jalón al Pecho en Polea Alta', pulldown_close: 'Jalón al Pecho con Agarre Cerrado V', pulldown_straight: 'Pullover en Polea Alta (Brazos Rígidos)',
  row_bb: 'Remo con Barra', row_db: 'Remo con Mancuerna a una Mano', row_cable: 'Remo Sentado en Polea con Agarre Cerrado', row_machine: 'Remo en Máquina Hammer para Espalda',
  facepull: 'Face Pulls', hyperext: 'Hiperextensiones Lumbares', shrug: 'Encogimientos de Hombros con Mancuerna',
  deadlift: 'Peso Muerto Convencional', deadlift_romanian: 'Peso Muerto Rumano con Barra', deadlift_sumo: 'Peso Muerto Tipo Sumo',
  ohp: 'Press Militar de Pie con Barra', ohp_db: 'Press de Hombro Sentado con Mancuerna', ohp_machine: 'Press de Hombro Convergente Hammer',
  lateral: 'Elevaciones Laterales con Mancuernas', frontraise: 'Elevaciones Frontales con Mancuerna', reardelt: 'Pájaros con Mancuernas (Sentado)',
  curl: 'Curl de Bíceps con Barra Recta', curl_db: 'Curl con Mancuernas Alterno', curl_hammer: 'Curl Martillo',
  tri_pushdown: 'Extensiones en Polea Alta con Barra Recta', tri_rope: 'Extensiones en Polea con Cuerda', tri_skull: 'Press Francés con Barra Z (Skullcrushers)',
  squat: 'Sentadilla Trasera con Barra (Back Squat)', squat_front: 'Sentadilla Frontal con Barra (Front Squat)', squat_bulgarian: 'Sentadilla Búlgara con Mancuernas',
  legpress: 'Prensa de Piernas a 45 Grados', legext: 'Extensiones de Cuádriceps en Máquina', lunge: 'Zancadas Caminando con Mancuerna (Lunges)', stepup: 'Step-ups con Mancuernas (Subidas al Cajón)',
  legcurl: 'Curl de Pierna Acostado (Lying Leg Curl)', legcurl_seated: 'Curl de Pierna Sentado', hipthrust: 'Hip Thrust con Barra (Empuje de Cadera)',
  abductor: 'Abducción de Cadera Sentado (Máquina)', calf: 'Elevación de Talones de Pie en Máquina', calf_seated: 'Elevación de Talones Sentado en Máquina'
};
// Los de tiempo, por lo que dice el plan
const CATALOG_TIME = {
  'plancha': 'Plancha Isométrica Frontal (Plank)', 'plancha sobre antebrazos': 'Plancha Isométrica Frontal (Plank)', 'plancha lateral': 'Plancha Lateral Estática',
  'estirar pecho': 'Estiramiento de Pecho en Pared', 'estirar espalda': 'Estiramiento de Dorsal en Barra', 'estirar hombros': 'Estiramiento de Hombro Cruzado',
  'estirar cuadriceps': 'Estiramiento de Cuádriceps de Pie', 'estirar isquios': 'Estiramiento de Isquios Sentado', 'estirar cadera': 'Estiramiento de Flexor de Cadera (Zancada)',
  'estirar gluteos': 'Estiramiento de Glúteo (Figura 4)', 'estirar pantorrillas': 'Estiramiento de Gemelos en Pared'
};
const same = (a, b) => a === b || a.replace(/e?s$/, '') === b.replace(/e?s$/, '');

// ¿Son el mismo ejercicio? Toda palabra de uno tiene que estar en el otro, en la guía
// o en USUAL: así "Sentadilla" no es "Sentadilla Zercher", ni "Sentadilla con pausa" la normal.
export function sameExercise(planName, name) {
  const g = matchGuide(planName), usual = [...words(g?.name), ...words(USUAL[g?.key])], a = words(planName), b = words(name);
  const inside = (list, other) => list.every(w => FILLER.has(w) || [...usual, ...other].some(k => same(k, w)));
  return inside(b, a) && inside(a, b);
}
// Solo la segunda mitad: el plan no pide nada que ese nombre no diga.
function covers(planName, name) {
  const g = matchGuide(planName);
  return words(planName).every(w => FILLER.has(w) || [...words(g?.name), ...words(USUAL[g?.key]), ...words(name)].some(k => same(k, w)));
}

export function findInCatalog(name, goal) {
  const all = activeExercises().filter(e => fits(e, goal));
  const mine = list => list.find(e => e.user_id != null) || list[0] || null;
  const alias = e => state.settings.exerciseAliases?.[e.id];
  const exact = mine(all.filter(e => plain(e.name) === plain(name))) || mine(all.filter(e => alias(e) && plain(alias(e)) === plain(name)));
  const named = n => n ? mine(all.filter(e => plain(e.name) === plain(n))) : null;
  // Lo de tiempo y cardio no se busca por parecido: "Correr" no es "Caminadora".
  if (exact || goal.kind !== 'reps') return exact || (goal.kind === 'time' && named(CATALOG_TIME[plain(name)])) || null;
  const key = matchGuide(name)?.key;
  if (!key) return null;
  const like = all.filter(e => guideFor(e)?.key === key && sameExercise(name, e.name));
  // El mismo ejercicio: el que ya usás, el tuyo, el del catálogo general o el de nombre más corto.
  const used = like.find(e => (state.db.workouts || []).some(w => (w.ex || []).some(b => String(b.exercise_id) === String(e.id))));
  return used || like.find(e => e.user_id != null) || (CATALOG[key] && covers(name, CATALOG[key]) && named(CATALOG[key]))
    || mine([...like].sort((a, b) => a.name.length - b.name.length));
}

// ---------------------------------------------------------
// Crear el que falta
// ---------------------------------------------------------
const GROUPS = [
  ['shoulders', 'Hombros', /^(row_upright|arnold|ohp|lateral|frontraise|reardelt|facepull)/],
  ['arms', 'Brazos', /^(curl|wristcurl|tri_|dips_bench|bench_close)/],
  ['chest', 'Pecho', /^(bench|fly|pushup|dips|pullover)/],
  ['back', 'Espalda', /^(chinup|pullup|pulldown|row_|deadlift$|hyperext|shrug)/],
  ['legs', 'Piernas', /^(squat|deadlift|goodmorning|leg(press|ext|curl)|lunge|stepup|calf|hipthrust|glute|abductor|adductor|swing)/],
  ['core', 'Core', /^(plank|legraise|russian|abwheel|crunch|oblique|mountain|superman)/]
];
const BODYWEIGHT = /^(pushup|dips|chinup|pullup|squat_bw|legraise|russian|abwheel|crunch$|oblique|mountain|superman|burpee|jacks)/;

// El ejercicio nuevo que pide el plan, con el músculo de su guía.
export function newExercise(name, goal) {
  const base = { isNew: true, name, type: goal.kind, muscle_group: goal.kind === 'cardio' ? 'Cardio' : 'Otro', radar_group: null };
  if (goal.kind !== 'reps') return base;
  const key = matchGuide(name)?.key || '';
  base.type = BODYWEIGHT.test(key) && !goal.phases ? 'reps' : 'weight';
  const [radar, label] = GROUPS.find(g => g[2].test(key)) || [];
  if (!radar) return base;
  // El mismo nombre de grupo que ya usa tu catálogo
  const count = {};
  (state.db.exercises || []).forEach(e => { if (e.radar_group === radar && e.muscle_group) count[e.muscle_group] = (count[e.muscle_group] || 0) + 1; });
  const usual = Object.entries(count).sort((a, b) => b[1] - a[1])[0]?.[0];
  return { ...base, radar_group: radar, muscle_group: usual || label };
}

// Un nombre libre: puede estar tomado por un ejercicio de otro tipo o archivado.
export function freeName(name, goal) {
  if (!findExerciseByName(name)) return name;
  return `${name} (${goal.kind === 'time' ? 'tiempo' : goal.kind === 'cardio' ? 'cardio' : 'plan'})`;
}
