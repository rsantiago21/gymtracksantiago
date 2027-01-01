// =========================================================
// js/features/food/label.js
// Productos propios: pasa lo escrito de una etiqueta (por porción o por
// 100 g, en kcal o kJ) a un alimento con valores por 100 g, y avisa si los
// números no cuadran. Sin pantalla; la ventana está en product.js.
// La app nativa hace lo mismo en GymTrackCore/Comida/Product.swift.
//
// Producto guardado: { id: 'propio-…', n, p, c, f, kcal, u?: ['1 paquete', g],
//   src, label: { per, unit } } (label = cómo se escribió, para editarlo igual)
// =========================================================
import { parseNum } from '../../core/utils.js';

export const OWN_SOURCE = 'De la etiqueta, lo agregaste vos';
export const OWN_UNITS = ['porción', 'paquete', 'unidad', 'barra', 'lata', 'botella', 'rebanada'];
const KJ = 4.184;
const round = (n, d) => Math.round(n * 10 ** d) / 10 ** d;
const text = (n, d = 1) => n == null ? '' : String(round(n, d)).replace('.', ',');

// Lo que se ve en los cuadros, todo texto. per: 'portion' | '100'
export const emptyLabel = () => ({
  name: '', per: 'portion', serving: '', energy: '', kj: false, p: '', c: '', f: '', unit: 'porción', unitG: ''
});

// { food } listo para guardar, o { error, field } con lo que falta (missing) o no
// puede ser. warn avisa de algo raro, pero deja guardar.
export function readLabel(form) {
  const num = k => parseNum(form[k]);
  const fail = (error, field) => ({ error, field, missing: error.startsWith('Poné') });
  const portion = form.per !== '100', base = portion ? num('serving') : 100;
  const energy = num('energy'), p = num('p') || 0, c = num('c') || 0, f = num('f') || 0;
  const kcal = form.kj ? energy / KJ : energy;
  const name = String(form.name || '').trim().replace(/\s+/g, ' ').slice(0, 60);
  if (!name) return fail('Poné el nombre del producto.', 'name');
  if (!(base > 0)) return fail('Poné cuánto pesa la porción, en gramos.', 'serving');
  if (energy == null) return fail('Poné las calorías.', 'energy');
  if (p + c + f > base * 1.03 + 1) return fail(`Proteína, carbos y grasa suman más de ${text(base)} g. Revisá ${portion ? 'el peso de la porción' : 'los números'}.`, portion ? 'serving' : 'p');
  const warn = labelWarning(form.kj, energy, 4 * p + 4 * c + 9 * f);
  if (kcal / base * 100 > 950) return fail(/kJ/.test(warn) ? warn : `Son demasiadas calorías para ${text(base)} g. Revisá ${portion ? 'el peso de la porción' : 'los números'} y si son kcal o kJ.`, 'energy');

  const k = 100 / base;
  const food = { n: name, p: round(p * k, 2), c: round(c * k, 2), f: round(f * k, 2), kcal: round(kcal * k, 1), src: OWN_SOURCE };
  // Sin peso de la unidad, se anota por porción
  const g = num('unitG');
  if (g > 0) food.u = [`1 ${OWN_UNITS.includes(form.unit) ? form.unit : 'porción'}`, round(g, 1)];
  else if (portion) food.u = ['1 porción', round(base, 1)];
  food.label = { per: portion ? round(base, 1) : 100 };
  return { food, warn };
}

// Las calorías salen de la proteína, los carbos y la grasa. Si no dan ni
// cerca, algo se leyó o se escribió mal.
function labelWarning(kj, energy, est) {
  const kcal = kj ? energy / KJ : energy;
  const near = (a, b) => Math.abs(a - b) <= Math.max(0.2 * Math.max(a, b), 10);
  if (near(kcal, est)) return '';
  if (!kj && near(energy / KJ, est)) return 'Ese número parece estar en kJ. Si la etiqueta dice kJ, tocá “kJ”.';
  if (kj && near(energy, est)) return 'Ese número parece estar en kcal. Si la etiqueta dice kcal, tocá “kcal”.';
  return `No cuadra: con esa proteína, carbos y grasa darían cerca de ${Math.round(est)} kcal. Revisalo con la etiqueta.`;
}

// Un producto guardado, otra vez en los cuadros (como se escribió)
export function labelForm(food) {
  const per = +food.label?.per || 100, portion = per !== 100, k = per / 100;
  const unit = /^1 (\S+)/.exec(food.u?.[0] || '')?.[1] || 'porción';
  const same = portion && unit === 'porción' && +food.u?.[1] === per;
  return {
    ...emptyLabel(), name: food.n, per: portion ? 'portion' : '100', serving: portion ? text(per) : '',
    energy: text(food.kcal * k, 0), p: text(food.p * k), c: text(food.c * k), f: text(food.f * k),
    unit, unitG: food.u && !same ? text(+food.u[1]) : ''
  };
}

// Lo que leyó la función leer-etiqueta: solo números con sentido, el resto
// queda vacío para escribirlo.
export function formFromReading(r, form = emptyLabel()) {
  const n = (v, max) => typeof v === 'number' && v >= 0 && v <= max ? v : null;
  const serving = n(r?.serving_g, 2000);
  const portion = r?.per === 'portion' || (r?.per !== '100g' && serving > 0);
  const kcal = n(r?.kcal, 9000), kj = n(r?.kj, 38000), unitG = n(r?.package_g, 20000);
  return {
    ...form,
    name: form.name || (typeof r?.name === 'string' ? r.name.trim().slice(0, 60) : ''),
    per: portion ? 'portion' : '100', serving: serving ? text(serving) : '',
    energy: text(kcal ?? kj), kj: kcal == null && kj != null,
    p: text(n(r?.protein_g, 1000)), c: text(n(r?.carbs_g, 1000)), f: text(n(r?.fat_g, 1000)),
    // Una bolsa grande no se come entera: ahí conviene anotar por porción
    ...(unitG && unitG <= 120 ? { unit: 'paquete', unitG: text(unitG) } : { unit: 'porción', unitG: portion || !serving ? '' : text(serving) })
  };
}
export const readingHasNumbers = r => [r?.kcal, r?.kj, r?.protein_g, r?.carbs_g, r?.fat_g].filter(v => typeof v === 'number').length >= 2;
