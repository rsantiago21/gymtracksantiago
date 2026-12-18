// =========================================================
// js/features/food/usda.js
// Búsqueda en la base pública de USDA FoodData Central (miles de
// alimentos con datos de laboratorio). La hace el teléfono por internet.
// Usa la clave pública de prueba DEMO_KEY (pocas búsquedas por hora);
// se puede poner una clave propia gratis de api.data.gov.
// Valores devueltos por 100 g.
// =========================================================
import { normalizeFood } from './foods.js';

const API = 'https://api.nal.usda.gov/fdc/v1/foods/search';
const KEY_STORE = 'gymtrack_usda_key';

export function getUsdaKey() {
  try { return localStorage.getItem(KEY_STORE) || ''; } catch { return ''; }
}
export function setUsdaKey(k) {
  try {
    if (k) localStorage.setItem(KEY_STORE, k.trim());
    else localStorage.removeItem(KEY_STORE);
  } catch {}
}

// USDA está en inglés: traducir palabras comunes antes de buscar.
const ES_EN = {
  res: 'beef', carne: 'beef', bistec: 'beef steak', lomo: 'loin', solomo: 'sirloin', molida: 'ground',
  pollo: 'chicken', pechuga: 'breast', muslo: 'thigh', cerdo: 'pork', chancho: 'pork', chuleta: 'chop',
  pavo: 'turkey', jamon: 'ham', tocino: 'bacon', salchicha: 'sausage', pescado: 'fish', atun: 'tuna',
  salmon: 'salmon', camaron: 'shrimp', camarones: 'shrimp', huevo: 'egg', huevos: 'egg', clara: 'egg white',
  leche: 'milk', queso: 'cheese', yogur: 'yogurt', yogurt: 'yogurt', mantequilla: 'butter', natilla: 'sour cream',
  arroz: 'rice', frijol: 'beans', frijoles: 'beans', negros: 'black', rojos: 'red', lentejas: 'lentils',
  garbanzos: 'chickpeas', pan: 'bread', tortilla: 'tortilla', maiz: 'corn', harina: 'flour', avena: 'oats',
  pasta: 'pasta', papa: 'potato', papas: 'potato', camote: 'sweet potato', yuca: 'cassava', platano: 'plantain',
  maduro: 'ripe', verde: 'green', banano: 'banana', manzana: 'apple', naranja: 'orange', pina: 'pineapple',
  papaya: 'papaya', mango: 'mango', fresa: 'strawberries', fresas: 'strawberries', aguacate: 'avocado',
  tomate: 'tomato', lechuga: 'lettuce', zanahoria: 'carrot', brocoli: 'broccoli', cebolla: 'onion',
  mani: 'peanuts', almendras: 'almonds', nueces: 'walnuts', aceite: 'oil', azucar: 'sugar', miel: 'honey',
  cafe: 'coffee', jugo: 'juice', chocolate: 'chocolate', galleta: 'cookie', galletas: 'cookies',
  crudo: 'raw', cruda: 'raw', cocido: 'cooked', cocida: 'cooked', hervido: 'boiled', hervida: 'boiled',
  frito: 'fried', frita: 'fried', asado: 'roasted', asada: 'roasted', plancha: 'grilled', horneado: 'baked',
  horneada: 'baked', integral: 'whole wheat', descremada: 'nonfat', entera: 'whole', blanco: 'white', blanca: 'white'
};
const SKIP = new Set(['de', 'con', 'sin', 'y', 'el', 'la', 'los', 'las', 'en', 'a']);

export function toEnglishQuery(q) {
  return normalizeFood(q).split(/\s+/).filter(w => w && !SKIP.has(w))
    .map(w => ES_EN[w] || w).join(' ')
    .split(' ').filter((w, i, arr) => arr.indexOf(w) === i).join(' ');
}

function nutrient(list, ids, numbers) {
  const hit = list.find(n => ids.includes(n.nutrientId) || numbers.includes(String(n.nutrientNumber)));
  return hit && hit.value != null ? +hit.value : null;
}

function energyKcal(list) {
  const direct = list.find(n =>
    (n.nutrientId === 1008 || String(n.nutrientNumber) === '208') && /kcal/i.test(n.unitName || ''));
  if (direct) return +direct.value;
  // Foundation: energía Atwater
  const atw = list.find(n => (n.nutrientId === 2047 || n.nutrientId === 2048) && /kcal/i.test(n.unitName || ''));
  return atw ? +atw.value : null;
}

const TYPE_LABEL = {
  'Foundation': 'USDA Foundation',
  'SR Legacy': 'USDA SR Legacy',
  'Survey (FNDDS)': 'USDA FNDDS'
};

export function parseUsdaFoods(json) {
  const foods = Array.isArray(json?.foods) ? json.foods : [];
  return foods.map(f => {
    const list = Array.isArray(f.foodNutrients) ? f.foodNutrients : [];
    const p = nutrient(list, [1003], ['203']);
    const fat = nutrient(list, [1004], ['204']);
    const c = nutrient(list, [1005], ['205']);
    let kcal = energyKcal(list);
    if (kcal == null && p != null && fat != null && c != null) kcal = Math.round(p * 4 + c * 4 + fat * 9);
    if (p == null || kcal == null) return null;
    return {
      id: 'usda-' + f.fdcId,
      fdcId: f.fdcId,
      n: String(f.description || 'Alimento USDA'),
      p: Math.round(p * 10) / 10,
      c: Math.round((c ?? 0) * 10) / 10,
      f: Math.round((fat ?? 0) * 10) / 10,
      kcal: Math.round(kcal),
      src: `${TYPE_LABEL[f.dataType] || 'USDA'} #${f.fdcId}`
    };
  }).filter(Boolean);
}

export async function searchUsda(query, { signal } = {}) {
  const en = toEnglishQuery(query);
  if (!en) return { query: en, foods: [] };
  const params = new URLSearchParams({
    api_key: getUsdaKey() || 'DEMO_KEY',
    query: en,
    pageSize: '25'
  });
  params.append('dataType', 'Foundation');
  params.append('dataType', 'SR Legacy');
  params.append('dataType', 'Survey (FNDDS)');
  const res = await fetch(`${API}?${params}`, { signal });
  if (res.status === 429 || res.status === 403) {
    const err = new Error('limit');
    err.code = 'limit';
    throw err;
  }
  if (!res.ok) throw new Error('HTTP ' + res.status);
  return { query: en, foods: parseUsdaFoods(await res.json()) };
}
