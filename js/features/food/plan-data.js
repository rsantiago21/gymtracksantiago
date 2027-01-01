// =========================================================
// js/features/food/plan-data.js
// Plan de comida: qué se come cada día para llegar a tus calorías y proteína,
// con los alimentos de la app (Santiago, 31 dic). Solo cuentas, sin pantalla.
//
//  - Cada comida sale de una lista de platos (DISHES). Cambian según el día.
//  - Las cantidades se ajustan de a poco hasta que el día completo da la meta.
//  - No se guardan los platos de cada día: salen siempre iguales de la fecha y de
//    lo elegido, así el plan cambia solo si cambian las metas. Lo que se guarda
//    son las respuestas y los cambios de plato (plan.js).
//
// La app de iPhone hace lo mismo (MealPlan.swift): si cambia una, cambia la otra
// y `node ios-native/Tests/GymTrackCoreTests/Datos/plan-comida.mjs`.
// =========================================================
import { FOODS, foodById, macrosFor, normalizeFood, unitOf } from './foods.js';

// Qué comidas hay y qué parte de las calorías lleva cada una.
// kind: D desayuno, F almuerzo o cena, M merienda.
export const PLAN_MEALS = {
  2: [['Almuerzo', 'F', 0.5], ['Cena', 'F', 0.5]],
  3: [['Desayuno', 'D', 0.28], ['Almuerzo', 'F', 0.39], ['Cena', 'F', 0.33]],
  4: [['Desayuno', 'D', 0.25], ['Almuerzo', 'F', 0.32], ['Merienda', 'M', 0.15], ['Cena', 'F', 0.28]],
  5: [['Desayuno', 'D', 0.22], ['Media mañana', 'M', 0.12], ['Almuerzo', 'F', 0.3], ['Merienda', 'M', 0.12], ['Cena', 'F', 0.24]]
};

// Lo que alguien puede no comer. words: palabras del nombre o de las
// palabras de búsqueda, para que los alimentos nuevos también entren. except: no cuenta
// si además lleva esa palabra (la leche de soya no es un lácteo).
export const AVOID = [
  { id: 'res', label: 'Res', words: 'res carne' },
  { id: 'cerdo', label: 'Cerdo', words: 'cerdo chancho jamon tocino chorizo salchicha chicharron' },
  { id: 'pollo', label: 'Pollo', words: 'pollo pavo' },
  { id: 'pescado', label: 'Pescado', words: 'pescado atun salmon sardina' },
  { id: 'mariscos', label: 'Mariscos', words: 'mariscos camaron' },
  { id: 'huevo', label: 'Huevo', words: 'huevo clara' },
  { id: 'lacteos', label: 'Lácteos', words: 'leche yogur queso natilla whey', except: 'soya' },
  { id: 'gluten', label: 'Gluten', words: 'pan pasta avena trigo harina galleta cereal granola bagel croissant pancakes' },
  { id: 'legumbres', label: 'Frijoles y otros granos', words: 'frijoles lentejas garbanzos arvejas soya tofu hummus' },
  { id: 'semillas', label: 'Maní y semillas', words: 'mani almendras almendra semillas nueces maranon pistachos macadamia' }
];

// id, nombre, clase, fácil (sin cocinar, o se consigue en cualquier soda),
// alimentos: [id, lo normal, mínimo, máximo] en gramos; con 'u', en unidades.
export const DISHES = [
  ['pinto', 'Gallo pinto con huevo', 'D', 1, [['arroz-cocido', 120, 50, 300], ['frijoles-negros', 100, 50, 200], ['huevo', 2, 1, 5, 'u'], ['queso-fresco', 1, 0, 2, 'u'], ['papaya', 150, 100, 200]]],
  ['avena-huevo', 'Avena con banano y huevo', 'D', 0, [['avena', 50, 30, 120], ['leche-descremada', 250, 150, 400], ['banano', 1, 0, 2, 'u'], ['huevo', 2, 1, 5, 'u']]],
  ['yogur-avena', 'Yogur con avena y banano', 'D', 1, [['yogur-griego', 250, 150, 500], ['avena', 40, 20, 110], ['banano', 1, 0, 2, 'u'], ['almendras', 15, 10, 40]]],
  ['tostadas', 'Tostadas con huevo y aguacate', 'D', 0, [['pan-integral', 2, 1, 5, 'u'], ['huevo', 2, 1, 5, 'u'], ['clara', 2, 0, 6, 'u'], ['aguacate', 50, 20, 100], ['papaya', 150, 100, 200]]],
  ['tortillas-huevo', 'Tortillas con huevo y queso', 'D', 1, [['tortilla-maiz', 3, 1, 6, 'u'], ['huevo', 2, 1, 5, 'u'], ['queso-fresco', 1, 1, 3, 'u'], ['frijoles-negros', 80, 40, 200]]],
  ['pan-mani', 'Pan con mantequilla de maní y banano', 'D', 1, [['pan-integral', 2, 1, 5, 'u'], ['mantequilla-mani', 1, 1, 3, 'u'], ['banano', 1, 0, 2, 'u'], ['leche-descremada', 300, 200, 500]]],
  ['huevo-platano', 'Huevos con plátano maduro y queso', 'D', 0, [['huevo', 3, 1, 6, 'u'], ['platano-maduro', 120, 50, 300], ['queso-fresco', 1, 0, 3, 'u']]],
  ['avena-mani', 'Avena con maní y banano', 'D', 0, [['avena', 60, 30, 140], ['banano', 1, 0, 2, 'u'], ['mantequilla-mani', 1, 1, 3, 'u']]],
  ['pinto-aguacate', 'Gallo pinto con aguacate y tortillas', 'D', 1, [['arroz-cocido', 120, 50, 300], ['frijoles-negros', 150, 80, 350], ['aguacate', 60, 20, 120], ['tortilla-maiz', 1, 0, 5, 'u']]],
  ['avena-soya', 'Avena con leche de soya y banano', 'D', 0, [['avena', 50, 30, 120], ['leche-soya', 250, 150, 500], ['banano', 1, 0, 2, 'u'], ['mantequilla-mani', 1, 0, 2, 'u']]],

  ['casado-pollo', 'Casado de pollo', 'F', 1, [['pollo-pechuga-cocida', 150, 80, 320], ['arroz-cocido', 160, 50, 400], ['frijoles-negros', 100, 40, 250], ['tomate', 100, 100, 150], ['platano-maduro', 60, 40, 200]]],
  ['pasta-res', 'Pasta con carne molida', 'F', 0, [['pasta-cocida', 200, 80, 450], ['res-molida-cocida', 120, 70, 250], ['tomate', 100, 100, 150], ['brocoli', 100, 100, 150]]],
  ['casado-pescado', 'Casado de pescado', 'F', 1, [['tilapia-cocida', 170, 90, 350], ['arroz-cocido', 160, 50, 400], ['frijoles-negros', 100, 40, 250], ['tomate', 100, 100, 150], ['platano-maduro', 60, 40, 200]]],
  ['pollo-papa', 'Pollo con papa y brócoli', 'F', 0, [['pollo-pechuga-cocida', 160, 80, 320], ['papa-cocida', 250, 80, 600], ['brocoli', 120, 100, 200], ['aceite', 1, 0, 2, 'u']]],
  ['casado-res', 'Casado de bistec', 'F', 1, [['res-magra-cocida', 150, 80, 320], ['arroz-cocido', 160, 50, 400], ['frijoles-negros', 100, 40, 250], ['tomate', 100, 100, 150], ['platano-maduro', 60, 40, 200]]],
  ['ensalada-atun', 'Ensalada de atún con garbanzos', 'F', 1, [['atun-agua', 1, 1, 2, 'u'], ['garbanzos', 150, 60, 350], ['tomate', 120, 100, 200], ['aguacate', 50, 30, 100], ['pan-integral', 1, 0, 4, 'u']]],
  ['lentejas', 'Lentejas con arroz', 'F', 1, [['lentejas', 250, 120, 500], ['arroz-cocido', 150, 50, 350], ['vegetales-mixtos', 100, 100, 150], ['aguacate', 50, 30, 100]]],
  ['cerdo-arroz', 'Lomito de cerdo con arroz', 'F', 0, [['cerdo-lomito-cocido', 150, 80, 320], ['arroz-cocido', 180, 50, 450], ['vegetales-mixtos', 120, 100, 200], ['aguacate', 40, 30, 100]]],
  ['tortillas-pollo', 'Tortillas de harina con pollo', 'F', 1, [['tortilla-harina', 2, 1, 5, 'u'], ['pollo-pechuga-cocida', 140, 80, 300], ['frijoles-negros', 80, 40, 200], ['aguacate', 50, 30, 100], ['tomate', 80, 80, 120]]],
  ['salmon-camote', 'Salmón con camote', 'F', 0, [['salmon-cocido', 150, 90, 280], ['camote', 220, 60, 550], ['vegetales-mixtos', 120, 100, 200]]],
  ['bistec-papa', 'Bistec con papa y ensalada', 'F', 0, [['res-magra-cocida', 160, 80, 320], ['papa-cocida', 250, 80, 600], ['tomate', 120, 100, 200], ['aceite', 1, 0, 2, 'u']]],
  ['arroz-camarones', 'Arroz con camarones', 'F', 0, [['camarones-cocidos', 180, 100, 350], ['arroz-cocido', 220, 80, 500], ['vegetales-mixtos', 120, 100, 200], ['aceite', 1, 0, 2, 'u']]],
  ['huevo-papa', 'Torta de huevo con papa', 'F', 0, [['huevo', 3, 2, 6, 'u'], ['clara', 3, 0, 8, 'u'], ['papa-cocida', 250, 80, 600], ['tomate', 120, 100, 200]]],
  ['pasta-garbanzos', 'Pasta con garbanzos y brócoli', 'F', 0, [['garbanzos', 200, 100, 400], ['pasta-cocida', 180, 60, 400], ['brocoli', 100, 100, 200], ['aceite', 1, 0, 2, 'u']]],
  ['tofu-arroz', 'Tofu con arroz y vegetales', 'F', 0, [['tofu', 200, 100, 400], ['arroz-cocido', 150, 50, 350], ['vegetales-mixtos', 120, 100, 200], ['aceite', 1, 0, 2, 'u']]],
  ['muslo-camote', 'Muslo de pollo con camote', 'F', 0, [['pollo-muslo-cocido', 150, 80, 300], ['camote', 220, 60, 550], ['vegetales-mixtos', 120, 100, 200]]],

  ['yogur-fruta', 'Yogur con banano y almendras', 'M', 1, [['yogur-griego', 200, 100, 400], ['banano', 1, 0, 2, 'u'], ['almendras', 15, 10, 40]]],
  ['sandwich-pollo', 'Sándwich de pollo', 'M', 1, [['pan-integral', 2, 2, 4, 'u'], ['pollo-pechuga-cocida', 80, 50, 200], ['tomate', 50, 50, 80]]],
  ['batido', 'Batido de banano y avena', 'M', 0, [['leche-descremada', 300, 200, 500], ['banano', 1, 1, 2, 'u'], ['avena', 30, 20, 80], ['mantequilla-mani', 1, 0, 2, 'u']]],
  ['tortilla-atun', 'Tortillas con atún', 'M', 1, [['atun-agua', 1, 1, 2, 'u'], ['tortilla-maiz', 2, 0, 5, 'u'], ['tomate', 50, 50, 80]]],
  ['manzana-mani', 'Manzana con mantequilla de maní', 'M', 1, [['manzana', 1, 1, 2, 'u'], ['mantequilla-mani', 1, 1, 3, 'u']]],
  ['huevos-duros', 'Huevos duros con fruta', 'M', 1, [['huevo', 2, 1, 4, 'u'], ['manzana', 1, 0, 2, 'u']]],
  ['pan-queso', 'Pan con queso y tomate', 'M', 1, [['pan-integral', 2, 1, 4, 'u'], ['queso-fresco', 1, 1, 3, 'u'], ['tomate', 50, 50, 80]]],
  ['almendras-fruta', 'Fruta con almendras', 'M', 1, [['almendras', 25, 10, 50], ['banano', 1, 0, 2, 'u'], ['papaya', 150, 100, 250]]],
  ['tortilla-frijoles', 'Tortillas con frijoles', 'M', 1, [['tortilla-maiz', 2, 1, 5, 'u'], ['frijoles-negros', 100, 50, 250], ['tomate', 50, 50, 80]]]
].map(([id, name, kind, easy, foods]) => ({
  id, name, kind, easy: !!easy,
  foods: foods.map(([food, base, min, max, u]) => ({ food, base, min, max, unit: u === 'u' }))
}));

// Platos sin carne, huevo ni lácteos: traen poca proteína, así que con dos o tres
// comidas al día solo van si no queda otra cosa.
export const PLANT = ['avena-mani', 'pinto-aguacate', 'lentejas', 'pasta-garbanzos', 'manzana-mani', 'almendras-fruta', 'tortilla-frijoles', 'tofu-arroz', 'avena-soya'];
// Estos, solo para quien no come nada de eso.
export const VEGAN = ['tofu-arroz', 'avena-soya'];

// ---------- Lo que no se come ----------
// "tomates" y "tomate" son lo mismo.
const sameWord = (a, b) => a === b || a === b + 's' || b === a + 's' || a === b + 'es' || b === a + 'es';
const tokens = s => normalizeFood(s).split(/[^a-z0-9]+/).filter(Boolean);
const known = new Map();
const wordsOf = f => known.get(f) || known.set(f, tokens(`${f.n} ${f.k || ''}`)).get(f);

// Lo escrito en "Otros", separado por comas: [{ text, foods }]. Sin foods, no
// coincide con nada de la lista y hay que decirlo.
export function avoidWords(text, foods = FOODS) {
  return String(text || '').split(/[,;\n]+/).map(t => t.trim()).filter(Boolean).map(t => {
    const ws = tokens(t).filter(w => !['de', 'la', 'el', 'con', 'y', 'los', 'las'].includes(w));
    return { text: t, foods: ws.length ? foods.filter(f => { const h = wordsOf(f); return ws.every(w => h.some(x => sameWord(x, w))); }) : [] };
  });
}

// prefs: { avoid: [ids], words: 'texto' } → ids de alimentos que no se usan.
export function avoidedFoods(prefs, foods = FOODS) {
  const out = new Set();
  AVOID.filter(a => (prefs.avoid || []).includes(a.id)).forEach(a => {
    const ws = a.words.split(' ');
    foods.forEach(f => { const h = wordsOf(f); if (h.some(x => ws.some(w => sameWord(x, w))) && !(a.except && h.includes(a.except))) out.add(f.id); });
  });
  avoidWords(prefs.words, foods).forEach(w => w.foods.forEach(f => out.add(f.id)));
  return out;
}

// Platos de una clase que se pueden comer. El primer alimento de un plato es el
// que manda: si no se come, el plato no va; si es otro, se saca del plato.
export function dishesFor(kind, prefs, bad = avoidedFoods(prefs)) {
  const usable = DISHES.filter(d => d.kind === kind).filter(d => d.foods.slice(0, 2).every(x => foodById(x.food) && !bad.has(x.food)));
  const named = usable.filter(d => d.foods.every(x => !bad.has(x.food)));
  let list = named.length >= 3 ? named : usable;
  const strong = list.filter(d => !(prefs.meals <= 3 ? PLANT : VEGAN).includes(d.id));
  if (strong.length >= 3) list = strong;
  const easy = prefs.easy ? list.filter(d => d.easy) : [];
  return easy.length >= 2 ? easy : list;
}

// ---------- Un día ----------
export function dayNumber(iso) {
  const [y, m, d] = iso.split('-').map(Number);
  return Math.round(Date.UTC(y, m - 1, d) / 86400000);
}

const mod = (a, n) => ((a % n) + n) % n;

// Qué plato va en cada comida. swaps: { 'Almuerzo': 'pollo-papa' } de ese día.
export function dayDishes(day, prefs, swaps = {}) {
  const bad = avoidedFoods(prefs), n = dayNumber(day), used = [], mains = [];
  const seen = {};
  return (PLAN_MEALS[prefs.meals] || PLAN_MEALS[4]).map(([name, kind, share]) => {
    // Con las manías más raras puede no quedar nada de una clase: sirve otra.
    let pool = dishesFor(kind, prefs, bad);
    for (const k of ['F', 'D', 'M']) if (!pool.length) pool = dishesFor(k, prefs, bad);
    if (!pool.length) return { name, kind, share, dish: null, options: 0 };
    const nth = seen[kind] = (seen[kind] ?? -1) + 1;
    const from = mod(n + nth * Math.floor(pool.length / 2), pool.length);
    const turn = pool.map((_, i) => pool[(from + i) % pool.length]);
    // Ni el mismo plato ni la misma carne dos veces en el día, si se puede.
    const dish = pool.find(d => d.id === swaps[name])
      || turn.find(d => !used.includes(d.id) && !mains.includes(d.foods[0].food))
      || turn.find(d => !used.includes(d.id)) || turn[0];
    used.push(dish.id); mains.push(dish.foods[0].food);
    return { name, kind, share, dish, options: pool.length };
  });
}

// El plato que sigue al tocar "Cambiar": el próximo que no esté ya ese día.
export function nextDish(day, prefs, swaps, mealName) {
  const meals = dayDishes(day, prefs, swaps), m = meals.find(x => x.name === mealName);
  if (!m?.dish) return null;
  let pool = dishesFor(m.kind, prefs);
  for (const k of ['F', 'D', 'M']) if (!pool.length) pool = dishesFor(k, prefs);
  const others = meals.filter(x => x !== m && x.dish).map(x => x.dish.id), at = pool.findIndex(d => d.id === m.dish.id);
  for (let i = 1; i < pool.length; i++) {
    const d = pool[(at + i) % pool.length];
    if (!others.includes(d.id)) return d.id;
  }
  return null;
}

// Gramos que cambia cada paso: una unidad, 10 g, o 5 g en lo que va de a poco.
function stepOf(x, unitGrams) {
  if (x.unit) return unitGrams;
  return x.max <= 50 ? 5 : 10;
}

// Ajusta las cantidades para que el día dé las metas. meals: [{ share, dish }].
// goal: lo que falta por comer; full: la meta del día entero.
// Prueba subir o bajar cada alimento un paso, y cambiar uno por otro, y se queda con
// lo que más acerca, hasta que nada mejora.
export function fitDay(meals, goal, full = goal, bad = new Set()) {
  const items = [];
  meals.forEach((m, mi) => m.dish?.foods.forEach(x => {
    const food = foodById(x.food);
    if (!food || bad.has(x.food)) return;
    const g = x.unit ? unitOf(food)?.g || food.u?.[1] || 50 : 1, step = stepOf(x, g);
    items.push({ mi, food, unit: x.unit, unitG: g, step, g: x.base * g, base: x.base * g, min: x.min * g, max: x.max * g });
  }));
  const kOf = i => i.food.kcal * i.g / 100, pOf = i => i.food.p * i.g / 100;
  const all = meals.reduce((a, m) => a + m.share, 0) || 1;
  const K = meals.map(() => 0);
  let P = 0;
  items.forEach(i => { K[i.mi] += kOf(i); P += pOf(i); });
  const cost = () => {
    let k = 0, e = 0;
    for (let m = 0; m < K.length; m++) {
      k += K[m];
      const d = (K[m] - meals[m].share / all * goal.kcal) / full.kcal;
      e += 2 * d * d;
    }
    const dk = (k - goal.kcal) / full.kcal, dp = (P - goal.protein_g) / full.protein_g;
    e += 40 * dk * dk + (dp < 0 ? 20 : 1.5) * dp * dp;
    for (const i of items) { const d = (i.g - i.base) / (i.max - i.min || 1); e += 0.03 * d * d; }
    return e;
  };
  const move = (i, s) => {
    K[i.mi] -= kOf(i); P -= pOf(i);
    i.g += s * i.step;
    K[i.mi] += kOf(i); P += pOf(i);
  };
  const can = (i, s) => { const g = i.g + s * i.step; return g >= i.min - 0.001 && g <= i.max + 0.001; };
  let now = cost();
  for (let round = 0; round < 400; round++) {
    let best = null, low = now - 1e-9;
    const look = list => { const c = cost(); if (c < low) { low = c; best = list; } };
    for (const a of items) for (const s of [1, -1]) {
      if (!can(a, s)) continue;
      move(a, s); look([[a, s]]);
      for (const b of items) {
        if (b === a || !can(b, -s)) continue;
        move(b, -s); look([[a, s], [b, -s]]); move(b, s);
      }
      move(a, -s);
    }
    if (!best) break;
    best.forEach(([i, s]) => move(i, s));
    now = cost();
  }
  return meals.map((m, mi) => items.filter(i => i.mi === mi && i.g > 0.5));
}

// El día armado. eaten: lo que ya se anotó ese día, { names: [comidas], kcal, protein_g };
// esas comidas ya no se planean y el resto se ajusta a lo que falta.
// { meals: [{ name, title, items: [{ food, grams, qty, …macros }], kcal, protein_g, done, options }], kcal, protein_g, empty }
export function buildDay(day, prefs, goal, swaps = {}, eaten = null) {
  const bad = avoidedFoods(prefs), had = (eaten?.names || []).map(n => n.toLowerCase());
  const list = dayDishes(day, prefs, swaps).map(m => ({ ...m, done: had.includes(m.name.toLowerCase()) }));
  const left = { kcal: Math.max(0, goal.kcal - (eaten?.kcal || 0)), protein_g: Math.max(0, goal.protein_g - (eaten?.protein_g || 0)) };
  const open = list.filter(m => !m.done), fit = fitDay(open, left, goal, bad);
  const meals = list.map(m => {
    const items = m.done ? [] : fit[open.indexOf(m)].map(x => {
      const grams = Math.round(x.g * 10) / 10;
      return { food: x.food, name: x.food.n, grams, ...(unitOf(x.food) ? { qty: x.unit ? Math.round(x.g / x.unitG) : null } : {}), ...macrosFor(x.food, grams) };
    });
    return { name: m.name, title: titleOf(m.dish, bad), dish: m.dish?.id || null, options: m.options, done: m.done, items, ...sums(items) };
  });
  return { meals, ...sums(meals.flatMap(m => m.items)), empty: list.every(m => !m.dish) };
}

// El nombre del plato deja de servir si le falta algo: entonces, sus alimentos.
function titleOf(dish, bad) {
  if (!dish) return '';
  return dish.foods.some(x => bad.has(x.food)) ? '' : dish.name;
}

const r1 = n => Math.round(n * 10) / 10;
export function sums(items) {
  const s = k => items.reduce((a, x) => a + (+x[k] || 0), 0);
  return { kcal: Math.round(s('kcal')), protein_g: r1(s('protein_g')), carbs_g: r1(s('carbs_g')), fat_g: r1(s('fat_g')) };
}

// El plan nunca baja de aquí, aunque la meta puesta a mano sea menor.
export const LEAST_KCAL = 1500;
export const LEAST_KCAL_F = 1200;
export function planGoal(goals, targets) {
  const kcal = +goals.kcal || (targets.ok ? targets.kcal : 0), protein = +goals.protein_g || (targets.ok ? targets.protein : 0);
  if (!kcal || !protein) return null;
  const least = targets.ok ? Math.round(targets.ree / 10) * 10 : targets.profile?.sex === 'f' ? LEAST_KCAL_F : LEAST_KCAL;
  return { kcal: Math.max(kcal, least), protein_g: protein, raised: kcal < least - 5 };
}
