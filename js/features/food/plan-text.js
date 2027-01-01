// =========================================================
// js/features/food/plan-text.js
// Un plan de comida escrito o pegado → días, comidas y alimentos de la app
// (Santiago, 31 dic: "I can send a text list and the app convert to the plan").
//
//   Lunes a viernes
//   Desayuno: 3 huevos, 2 tortillas, 1 banano
//   Almuerzo:
//   - 180 g de pechuga de pollo
//   - 1 taza de arroz
//
// Se lee acá mismo, sin internet. Lo que no se reconoce queda a la vista para
// elegirlo, y una medida aproximada (taza, porción) se marca: nada se adivina
// en silencio. Nada se guarda hasta tocar "Usar este plan" (plan.js).
//
// La app de iPhone hace lo mismo (MealText.swift): si cambia una, cambia la otra
// y `node ios-native/Tests/GymTrackCoreTests/Datos/plan-comida.mjs`.
// =========================================================
import { FOODS, macrosFor, normalizeFood, unitOf } from './foods.js';

export const DAYS = ['lunes', 'martes', 'miercoles', 'jueves', 'viernes', 'sabado', 'domingo'];
const DAY_WORD = { lun: 0, mar: 1, mie: 2, jue: 3, vie: 4, sab: 5, dom: 6 };

// Comidas: cómo se escriben → cómo se llaman acá.
const MEAL_WORDS = [
  ['media manana', 'Media mañana'], ['merienda de la manana', 'Media mañana'], ['merienda am', 'Media mañana'], ['snack am', 'Media mañana'], ['snack de la manana', 'Media mañana'],
  ['desayuno', 'Desayuno'], ['almuerzo', 'Almuerzo'], ['merienda', 'Merienda'], ['cafe de la tarde', 'Merienda'], ['media tarde', 'Merienda'], ['snack', 'Merienda'], ['colacion', 'Merienda'],
  ['cena', 'Cena'], ['comida', 'Almuerzo'], ['pre entreno', 'Pre-entreno'], ['preentreno', 'Pre-entreno'], ['post entreno', 'Post-entreno'], ['postentreno', 'Post-entreno'], ['antes de dormir', 'Antes de dormir'],
  ['breakfast', 'Desayuno'], ['lunch', 'Almuerzo'], ['dinner', 'Cena']
];

// Medidas: gramos de cada una. about: es aproximada, conviene mirarla.
const MEASURES = [
  [/^(?:kg|kilos?|kilogramos?)$/, 1000], [/^(?:g|gr|grs|gramos?)$/, 1], [/^(?:ml|mililitros?|cc)$/, 1], [/^(?:l|litros?)$/, 1000],
  [/^(?:oz|onzas?)$/, 28.35], [/^(?:lb|lbs|libras?)$/, 453.6],
  [/^(?:cucharaditas?|cdtas?|cditas?|tsp)$/, 5, true], [/^(?:cucharadas?|cdas?|tbsp)$/, 15, true],
  [/^(?:tazas?|cups?)$/, 160, true], [/^(?:vasos?)$/, 250, true], [/^(?:punos?|punados?)$/, 30, true],
  [/^(?:rebanadas?|tajadas?|lonjas?|latas?|unidades?|unidad|uds?|piezas?|porcion|porciones|filetes?|scoops?|medidas?)$/, 0]
];
const NUMBER_WORDS = { un: 1, una: 1, uno: 1, dos: 2, tres: 3, cuatro: 4, cinco: 5, seis: 6, siete: 7, ocho: 8, nueve: 9, diez: 10, medio: 0.5, media: 0.5 };
const FRACTIONS = { '½': ' 1/2 ', '¼': ' 1/4 ', '¾': ' 3/4 ', '⅓': ' 1/3 ', '⅔': ' 2/3 ' };
// Palabras que no cambian qué alimento es.
const SKIP = new Set(('de del la el los las con sin y o a al en un una unos unas para por mas tipo estilo plancha horno vapor hervido hervida hervidos hervidas cocido cocida cocidos cocidas ' +
  'asado asada asados asadas fresco fresca frescos frescas natural naturales picado picada picados picadas mediano mediana medianos medianas grande grandes pequeno pequena pequenos pequenas ' +
  'rallado rallada sal limon gusto opcional aprox aproximadamente cada').split(' '));

// Una palabra sola que nombra varios: el de siempre. Un suplemento no está en la lista.
const USUAL = { pollo: 'pollo-pechuga-cocida', carne: 'res-magra-cocida', bistec: 'res-magra-cocida', pescado: 'tilapia-cocida', atun: 'atun-agua', avena: 'avena', queso: 'queso-fresco', leche: 'leche-entera', yogur: 'yogur-natural', jamon: 'jamon-pavo', pan: 'pan-blanco' };
const NOT_FOOD = ['proteina', 'protein', 'whey', 'batido', 'suplemento'];
// Cuánto pesa uno, pelado, si el alimento no lo dice. Es aproximado.
const ONE = { aguacate: 150, 'papa-cocida': 150, 'papa-horno': 170, camote: 130, tomate: 120, 'platano-maduro': 150, naranja: 130, mandarina: 90, pera: 170, kiwi: 70, melocoton: 150, ciruela: 65, zanahoria: 60, guayaba: 90, 'chile-dulce': 120 };

const tokens = s => normalizeFood(s).split(/[^a-z0-9]+/).filter(Boolean);
const same = (a, b) => a === b || a + 's' === b || b + 's' === a || a + 'es' === b || b + 'es' === a;
const near = (a, b) => same(a, b) || (a.length > 3 && b.length > 3 && /[aeo]s?$/.test(a) && a.replace(/[aeo]s?$/, '') === b.replace(/[aeo]s?$/, ''));
const has = (list, w) => list.some(x => near(x, w));

// Para buscar por lo escrito. own: los productos propios, que van primero.
export function foodIndex(own = []) {
  return [...own, ...FOODS].map((f, at) => ({ f, at, own: at < own.length, name: tokens(f.n), brand: tokens((f.n.match(/\(([^)]*)\)/) || [])[1] || ''), all: [...new Set(tokens(`${f.n} ${f.k || ''}`))] })).filter(x => x.name.length);
}

// { food, sure } o null. sure: todo lo escrito está en ese alimento.
export function findFood(words, index) {
  const raw = tokens(words), want = raw.filter(w => !SKIP.has(w) && !/^\d+$/.test(w));
  if (!want.length) return null;
  if (want.every(w => NOT_FOOD.includes(w))) index = index.filter(x => x.own);     // solo si agregó el suyo
  const usual = want.length === 1 && Object.keys(USUAL).find(w => same(w, want[0])), common = usual && index.find(x => x.f.id === USUAL[usual]);
  if (common && !raw.some(w => /^crud[oa]s?$/.test(w))) return { food: common.f, sure: true };
  const isRaw = raw.some(w => w === 'crudo' || w === 'cruda' || w === 'crudos' || w === 'crudas');
  let best = null, top = 0;
  for (const x of index) {
    const hit = want.filter(w => has(x.all, w)).length;
    if (!hit || (hit < want.length && !has(x.all, want[0]))) continue;   // a medias, solo con la primera palabra
    const inName = want.filter(w => has(x.name, w)).length, first = near(x.name[0], want[0]) ? 1 : 0;
    const rawFood = has(x.name, 'crudo') || has(x.name, 'cruda');
    // Gana el que tiene más de lo escrito; después el nombre más justo, sin marca si no la
    // escribió, y el primero de la lista, que son los más comunes.
    const score = 1000 * hit + 60 * inName + 40 * first - 4 * x.name.length - (rawFood !== isRaw && rawFood ? 30 : 0)
      - (x.brand.length && !want.some(w => has(x.brand, w)) ? 50 : 0) - x.at / 10;
    if (score > top) { top = score; best = { food: x.f, hit }; }
  }
  if (!best || best.hit * 2 < want.length) return null;       // menos de la mitad de las palabras: no es
  return { food: best.food, sure: best.hit === want.length };
}

const num = s => { const f = s.match(/^(\d+)\s*\/\s*(\d+)$/); return f ? +f[1] / +f[2] : parseFloat(s.replace(',', '.')); };
const N = '(\\d+\\s*\\/\\s*\\d+|\\d+(?:[.,]\\d+)?)';
const LEAD = new RegExp(`^${N}(?:\\s+(\\d+\\s*\\/\\s*\\d+))?(?:\\s*(?:-|–|a)\\s*${N}(?![\\w/]))?\\s*([a-zñáéíóú]+\\.?)?`, 'i');
const TAIL = new RegExp(`[\\s:(,–-]+${N}\\s*(kg|kilos?|g|grs?|gramos?|ml|oz|onzas?|lbs?|libras?|tazas?|cucharadas?|cdas?|cucharaditas?|cdtas?|unidades|unidad|uds?|rebanadas?|tajadas?|latas?|vasos?)\\.?\\)?\\s*$`, 'i');

function measure(word) {
  const w = normalizeFood(word || '').replace(/\.$/, '');
  return w ? MEASURES.find(m => m[0].test(w)) || null : null;
}

// Separa la cantidad del nombre: { clean, rest, amount, unit, about }.
function readAmount(text) {
  const clean = String(text).replace(/^[\s\-•*·–—>]+/, '').replace(/\*\*|__/g, '').trim();
  let t = clean.replace(/[½¼¾⅓⅔]/g, c => FRACTIONS[c]).replace(/\(?~?\s*\d+(?:[.,]\d+)?\s*k?cal(?:or[ií]as)?\.?\)?/gi, ' ').replace(/\s+/g, ' ').trim();
  t = t.replace(/^([a-z]+)(?=\s)/i, w => { const n = NUMBER_WORDS[w.toLowerCase()]; return n == null ? w : String(n); });
  let m = t.match(TAIL);
  if (m) {
    let rest = t.slice(0, m.index);
    const l = rest.match(LEAD);                                    // "1 yogur griego 200 g": manda el peso
    if (l && !measure(l[4])) rest = rest.slice(l[0].length - (l[4]?.length || 0));
    return { clean, rest, amount: num(m[1]), unit: measure(m[2]), about: false };
  }
  m = t.match(LEAD);
  if (!m) return { clean, rest: t, amount: null, unit: null, about: false };
  let amount = num(m[1]) + (m[2] ? num(m[2]) : 0);
  if (m[3]) amount = (amount + num(m[3])) / 2;                      // "150-200 g": la mitad
  const unit = measure(m[4]);
  return { clean, rest: t.slice(m[0].length - (m[4] && !unit ? m[4].length : 0)), amount, unit, about: !!m[3] };
}

// Un alimento escrito: "180 g de pechuga de pollo", "3 huevos", "arroz (200 g)".
// { text, food, sure, grams, qty, about } — grams null: falta la cantidad.
export function readFood(text, index) {
  const a = readAmount(text), hit = findFood(a.rest, index);
  return withFood(a, hit?.food || null, !!hit?.sure);
}
// Lo mismo, con el alimento elegido a mano.
export const chooseFood = (text, food) => withFood(readAmount(text), food, true);

function withFood(a, food, sure) {
  const out = { text: a.clean, food, sure, grams: null, qty: null, about: a.about };
  if (food && a.amount > 0) setAmount(out, a.amount, a.unit, food);
  return out;
}

const r1 = n => Math.round(n * 10) / 10;
function setAmount(out, amount, unit, food) {
  const own = food.u ? { word: normalizeFood(food.u[0]).replace(/^\d+(?:\/\d+)?\s+/, '').split(' ')[0], g: +food.u[1], per: /^1\/2/.test(food.u[0]) ? 2 : 1 } : null;
  const u = unitOf(food);
  if (unit && unit[1]) {
    const name = ['taza', 'cucharada', 'vaso'].find(w => unit[0].test(w));
    // La taza de arroz pesa 160 g: si el alimento dice su medida, vale esa.
    if (name && own?.word === name) { out.grams = r1(amount * own.g * own.per); if (u) out.qty = amount; } else { out.grams = r1(amount * unit[1]); out.about = out.about || !!unit[2]; }
    return;
  }
  // Por cantidad: "3 huevos", "2 rebanadas de pan"
  if (own && own.word !== 'taza' && own.word !== 'cucharada') { out.grams = r1(amount * own.g); if (u) out.qty = amount; }
  else if (amount < 20 && ONE[food.id] && (!unit || !unit[1])) { out.grams = r1(amount * ONE[food.id]); out.about = true; }
  else if (!unit && amount >= 20) { out.grams = r1(amount); out.about = true; }        // "150 arroz": serán gramos
}

// Parte un renglón en alimentos: por comas, "+", ";" y, si las dos partes se reconocen, por "y" o "con".
function readLine(line, index) {
  const out = [];
  line.split(/\s*[;+•]\s*|(?<!\d),\s*|,(?!\d)\s*|\.\s+(?=[A-ZÁÉÍÓÚ\d])/).map(s => s.trim()).filter(Boolean).forEach(part => {
    const whole = readFood(part, index);
    if (!whole.sure) {
      for (const m of part.matchAll(/\s+(?:y|con|e|más|mas|and|with)\s+/gi)) {
        const a = readFood(part.slice(0, m.index), index), rest = readLine(part.slice(m.index + m[0].length), index);
        if (a.food && a.sure && rest.length && rest.every(x => x.food && x.sure)) { out.push(a, ...rest); return; }
      }
    }
    // Lo que no tiene letras (un horario, una hora) no es comida
    if (!/[a-záéíóúñ]{2}/i.test(part)) return;
    out.push(whole);
  });
  return out;
}

// "Lunes", "Lunes a viernes", "Martes y jueves", "Todos los días", "Día 2" → { on } o { n }
export function readDay(text) {
  const ws = tokens(text).filter(w => !['el', 'los', 'dia', 'dias', 'y', 'plan', 'menu'].includes(w));
  const t = normalizeFood(text);
  const nth = t.match(/^(?:plan |menu )?(?:dia|opcion)\s*(\d{1,2})\b/);
  if (nth) return { n: +nth[1], rest: tokens(t.slice(nth[0].length)) };
  if (/\btodos los dias\b|\bcada dia\b|\bdiario\b/.test(t)) return { on: [0, 1, 2, 3, 4, 5, 6] };
  if (/\bfin(es)? de semana\b/.test(t) && ws.length <= 4) return { on: [5, 6] };
  if (!ws.length) return null;
  const at = w => { const i = DAY_WORD[w.slice(0, 3)]; return i != null && (w.length === 3 || DAYS[i] === w || DAYS[i] + 's' === w) ? i : null; };
  const on = [];
  for (let i = 0; i < ws.length; i++) {
    const d = at(ws[i]);
    if (d == null) return null;
    if (ws[i + 1] === 'a' && ws[i + 2] && at(ws[i + 2]) != null) {
      const end = at(ws[i + 2]);
      for (let x = d; ; x = (x + 1) % 7) { on.push(x); if (x === end) break; }
      i += 2;
    } else on.push(d);
  }
  return { on: [...new Set(on)].sort((a, b) => a - b) };
}

// "Almuerzo:", "7:00 am - Desayuno", "Comida 2 (12:30)" → { name, rest } o null
export function readMeal(text) {
  let t = text.replace(/^\s*(?:\d+[.)]\s+)?/, '').replace(/^\(?\d{1,2}(?::\d{2}|\s*(?=[ap]\.?\s?m))\s*(?:[ap]\.?\s?m\.?|h|hs)?\)?\s*[-–—:|]?\s*/i, '');
  const cut = t.indexOf(':'), head = cut >= 0 ? t.slice(0, cut) : t;
  // Con la hora adentro "(8:00 am)" los dos puntos son los de después
  const hour = t.match(/^([^:(]+)\((?:[^)]*)\)\s*[:\-–—]?\s*/);
  const name = (hour ? hour[1] : head).trim(), rest = hour ? t.slice(hour[0].length) : cut >= 0 ? t.slice(cut + 1) : '';
  const n = tokens(name).join(' ');
  const nth = n.match(/^comida (\d)$/);
  if (nth) return { name: `Comida ${nth[1]}`, rest: rest.trim() };
  const hit = MEAL_WORDS.find(([w]) => n === w || n === w + 's');
  if (hit) return { name: hit[1], rest: rest.trim() };
  // "Desayuno 3 huevos" o "Desayuno - 3 huevos", sin dos puntos
  const open = MEAL_WORDS.find(([w]) => w !== 'comida' && normalizeFood(t).startsWith(w + ' '));
  if (open && cut < 0) return { name: open[1], rest: t.slice(open[0].length).replace(/^[\s\-–—:]+/, '').trim() };
  return null;
}

// El texto entero → { days: [{ on: [0-6] | null, label, meals: [{ name, items }] }], count, unknown }
export function readMealPlan(text, index = foodIndex()) {
  const days = [];
  let day = null, meal = null;
  const open = on => { day = { on, label: '', meals: [] }; days.push(day); meal = null; return day; };
  const lines = String(text || '').replace(/\r/g, '').normalize('NFC').split('\n').map(l => l.replace(/^[\s#>]+/, '').replace(/\*\*|__|`/g, '').trim()).filter(Boolean);
  for (const line of lines) {
    const bare = line.replace(/[:.\-–—]+$/, '').trim();
    if (/^(?:total|calor[ií]as|prote[ií]nas?|macros|kcal|nota|notas|objetivo|meta|plan (?:de comida|alimenticio|alimentario|semanal|nutricional))\b/i.test(bare) || /^\W*\d[\d.,\s]*k?cal\b/i.test(bare)) continue;
    const bullet = /^[-•*·–—]/.test(line);
    const d = bullet ? null : readDay(bare);
    if (d) {
      if (d.on) open(d.on); else { open(null).label = `Día ${d.n}`; }
      continue;
    }
    // "Lunes: Desayuno: ..." en el mismo renglón
    let body = line;
    const colon = line.indexOf(':');
    if (!bullet && colon > 0) {
      const d2 = readDay(line.slice(0, colon));
      if (d2) { if (d2.on) open(d2.on); else open(null).label = `Día ${d2.n}`; body = line.slice(colon + 1).trim(); }
    }
    const m = readMeal(body.replace(/^[-•*·–—]+\s*/, ''));
    if (m) {
      if (!day) open(null);
      meal = day.meals.find(x => x.name === m.name);
      if (!meal) { meal = { name: m.name, items: [] }; day.meals.push(meal); }
      body = m.rest;
    }
    if (!body) continue;
    // Un renglón suelto antes de la primera comida es el título
    if (!meal) continue;
    meal.items.push(...readLine(body, index));
  }
  days.forEach(x => { x.meals = x.meals.filter(m => m.items.length); });
  const list = days.filter(x => x.meals.length);
  // Días de la semana y días sueltos mezclados: los sueltos no se sabe cuándo van.
  const named = list.some(x => x.on);
  const out = named ? list.filter(x => x.on) : list;
  const items = out.flatMap(x => x.meals).flatMap(m => m.items);
  return { days: out, count: items.length, unknown: items.filter(i => !i.food).length, missing: items.filter(i => i.food && !(i.grams > 0)).length };
}

// Qué día del plan toca en una fecha. Con días de la semana, el que la nombra (el último
// gana si está dos veces); sin ellos, se repiten en orden desde que empezó.
export function textDay(plan, iso, number) {
  if (!plan?.days?.length) return null;
  if (plan.days.some(d => d.on)) {
    const dow = (number(iso) + 3) % 7;             // 1970-01-01 fue jueves
    return plan.days.filter(d => d.on?.includes(dow)).at(-1) || null;
  }
  const n = plan.days.length, i = ((number(iso) - number(plan.start)) % n + n) % n;
  return plan.days[i];
}

// Lo que se guarda de un alimento ya revisado (igual que lo anotado en Comida).
export function planItem(i) {
  const food = i.food;
  return { food, name: food.n, grams: i.grams, ...(unitOf(food) ? { qty: i.qty ?? null } : {}), ...macrosFor(food, i.grams) };
}

export const dayTitle = d => {
  const N2 = ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];
  if (!d.on) return d.label || 'Todos los días';
  if (d.on.length === 7) return 'Todos los días';
  const run = d.on.length > 2 && d.on.every((x, i) => !i || x === d.on[i - 1] + 1);
  if (run) return `${N2[d.on[0]]} a ${N2[d.on.at(-1)].toLowerCase()}`;
  return d.on.map((x, i) => i ? N2[x].toLowerCase() : N2[x]).join(', ').replace(/, ([^,]*)$/, ' y $1');
};
