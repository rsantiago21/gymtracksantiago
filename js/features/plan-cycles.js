// =========================================================
// js/features/plan-cycles.js
// Ciclos listos para "Planificar por ciclos". Sin DOM.
//
// Cada semana es un ciclo del plan (cycleDays 7). Una semana es una lista de
// días [series, reps, % del peso de referencia]; el primero va en el ciclo y los
// demás en "more". El mismo formato que usa la app nativa (ReadyCycle.swift).
//
// De dónde salen:
// - 5×5: el método general (5 series de 5 con el mismo peso, subiendo poco a
//   poco). Los porcentajes y las semanas fáciles son nuestros. Bajar series y
//   peso cada 5 o 6 semanas es lo habitual (Rogerson y col., 2024: 5,6 en promedio).
// - Texas: volumen 5×5 al 90 % del 5RM, 2×5 al 80 % de ese peso y un 5RM; el 5RM
//   ronda el 85 % del máximo (Coach).
// - Ruso: series, reps y porcentajes como los publica Lift Vault.
// - Smolov: el que ya hizo Santiago. Tabla de Dragon Door (artículo que lo dio a
//   conocer en inglés), igual a la de smolovjr.com. Liftosaur y Powerlifting
//   Technique difieren en dos días de la fase intensa: semana 9, primer día, la
//   última serie al 90 % (acá 85) y semana 12, tercer día, 3×4 al 80 % (acá 95).
//   La fase de cambio no tiene tabla: lo de las semanas 7 y 8 es de Liftosaur.
//   Los aumentos son +10 y +15 kg (en libras se publican como +20 y +30).
// - Smolov Junior: Lift Vault; sube 5 y 10 kg, y termina con descanso y máximo.
//   (Powerlifting Technique pone 5×7 el segundo día; acá 7×5.)
// - Muscle & Strength aconseja en los dos usar un 90 % del máximo real.
//
// Campos de un día: sets 0 = ese día no toca; reps y pct aceptan "3/4/5"; add =
// kilos fijos de más. newMax en una semana = antes de seguir, pedir el máximo nuevo.
// =========================================================
const n = v => String(v).replace('.', ',');
const REST = [0, '', ''];
const plus = (kg, ...days) => w(...days).map(d => ({ ...d, add: kg }));
const max = days => { days[0].newMax = true; return days; };
const w = (...days) => days.map(([sets, reps, pct]) => ({ sets, reps: n(reps), pct: n(pct) }));

const SMOLOV_DAYS = 'monday,wednesday,friday,saturday';
const SMOLOV_CARE = 'Mientras dure, sin otros ejercicios de pierna y con cardio corto y suave. Usá el 90 % de tu máximo y soltá el ciclo si algo te duele.';

export const READY_CYCLES = [
  { id: 'volver', name: '5×5 para volver', days: 2, level: 'Suave', source: 'Método 5×5; porcentajes de GymTrack',
    text: 'Un día 5×5 y otro más liviano. La semana 6 es fácil.',
    weeks: [
      w([5, 5, 60], [3, 5, 50]), w([5, 5, 65], [3, 5, 55]), w([5, 5, 67.5], [3, 5, 57.5]),
      w([5, 5, 70], [3, 5, 60]), w([5, 5, 72.5], [3, 5, 62.5]), w([3, 5, 60], [2, 5, 50])
    ] },
  { id: 'sube', name: '5×5 que sube', days: 2, level: 'Medio', source: 'Método 5×5; porcentajes de GymTrack',
    text: 'Como el anterior, con más peso. La semana 6 es fácil.',
    weeks: [
      w([5, 5, 67.5], [3, 5, 57.5]), w([5, 5, 70], [3, 5, 60]), w([5, 5, 72.5], [3, 5, 62.5]),
      w([5, 5, 75], [3, 5, 65]), w([5, 5, 77.5], [3, 5, 67.5]), w([3, 5, 60], [2, 5, 50])
    ] },
  { id: 'texas', name: 'Método Texas', days: 3, level: 'Medio', source: 'Coach (coachweb.com)',
    text: 'Volumen, día liviano y un 5 pesado. Cada semana te pregunta si subís.',
    weeks: [w([5, 5, 76.5], [2, 5, 61], [1, 5, 85])] },
  { id: 'ruso', name: 'Ciclo ruso', days: 3, level: 'Duro', source: 'Lift Vault', once: true,
    text: 'Para quien ya tiene buena base: casi todo al 80 % o más. Termina probando un máximo nuevo.',
    weeks: [
      w([6, 2, 80], [6, 3, 80], [6, 2, 80]), w([6, 4, 80], [6, 2, 80], [6, 5, 80]), w([6, 2, 85], [6, 6, 80], [6, 2, 80]),
      w([5, 5, 85], [6, 2, 80], [4, 4, 90]), w([6, 2, 80], [3, 3, 95], [6, 2, 80]), w([2, 2, 100], [6, 2, 80], [1, 1, 105])
    ] },
  { id: 'smolovjr', name: 'Smolov Junior', days: 4, level: 'Muy duro', source: 'Lift Vault', once: true, weekdays: SMOLOV_DAYS,
    text: 'Tres semanas de mucha sentadilla y una de descanso con prueba de máximo.', care: SMOLOV_CARE,
    weeks: [
      max(w([6, 6, 70], [7, 5, 75], [8, 4, 80], [10, 3, 85])),
      plus(5, [6, 6, 70], [7, 5, 75], [8, 4, 80], [10, 3, 85]),
      plus(10, [6, 6, 70], [7, 5, 75], [8, 4, 80], [10, 3, 85]),
      w(REST, REST, [1, 1, 100], REST)
    ] },
  { id: 'smolov', name: 'Smolov', days: 4, level: 'Muy duro', source: 'Dragon Door y smolovjr.com', once: true, weekdays: SMOLOV_DAYS,
    text: 'Trece semanas: entrada, base, cambio, fase intensa y prueba de máximo.', care: SMOLOV_CARE,
    weeks: [
      // Entrada
      max(w([7, '8/8/8/5/2/2/1', '65/65/65/70/75/75/80'], [7, '8/8/8/5/2/2/1', '65/65/65/70/75/75/80'], [8, '5/5/5/5/3/2/2/1', '70/70/70/70/75/80/80/90'], REST)),
      w([1, 5, 80], [1, 5, 82.5], [1, 5, 85], REST),
      // Base
      w([4, 9, 70], [5, 7, 75], [7, 5, 80], [10, 3, 85]),
      plus(10, [4, 9, 70], [5, 7, 75], [7, 5, 80], [10, 3, 85]),
      plus(15, [4, 9, 70], [5, 7, 75], [7, 5, 80], [10, 3, 85]),
      w(REST, REST, [1, 1, 100], REST),
      // Cambio: liviano y rápido, ya con el máximo nuevo
      max(w([6, 2, 50], [6, 2, 55], [5, 3, 55], REST)),
      w([5, 3, 55], [5, 2, 60], [4, 2, 60], REST),
      // Intensa: lunes, miércoles y sábado
      w([6, '3/4/4/4/4/5', '65/75/85/85/85/85'], [6, '3/3/4/3/5/5', '60/70/80/90/85/85'], REST, [7, 4, '65/70/80/80/80/80/80']),
      w([6, '4/4/4/3/4/4', '60/70/80/90/90/90'], [7, 3, '65/75/85/90/90/90/95'], REST, [7, '3/3/4/5/5/5/5', '65/75/85/90/90/90/90']),
      w([8, '3/3/3/5/5/5/5/5', '60/70/80/90/90/90/90/90'], [5, 3, '60/70/80/95/95'], REST, [7, 3, '65/75/85/95/95/95/95']),
      w([7, '3/4/5/5/5/5/5', '70/80/90/90/90/90/90'], [6, 3, '70/80/95/95/95/95'], REST, [5, '3/4/4/4/4', '75/90/95/95/95']),
      // Afinar y probar
      w([7, '3/3/5/5/4/4/4', '70/80/90/90/95/95/95'], [5, 4, '75/85/85/85/85'], REST, [1, 1, 100])
    ] }
];

export const cycleById = id => READY_CYCLES.find(c => c.id === id) || null;

// Series de los demás ejercicios mientras corre un ciclo: una más en las semanas
// antes del final y una menos en la última, que es la fácil.
export function othersFor(weeks) {
  if (weeks < 3) return null;
  const more = Math.floor(weeks / 3);
  return Array.from({ length: weeks }, (_, i) => i === weeks - 1 ? -1 : i >= weeks - 1 - more ? 1 : 0);
}

// Las semanas de un ciclo listo, como las guarda el plan.
export function cyclePhases(cycle) {
  return cycle.weeks.map(([first, ...more]) => ({ ...first, ...(more.length ? { more: more.map(d => ({ ...d })) } : {}) }));
}
