// =========================================================
// js/features/food/data.js
// Comida: lo que se guarda en el teléfono y las cuentas (sin pantalla).
// La pantalla del día está en index.js y la ventana de un tiempo de
// comida en meal.js.
//
// Los alimentos se agrupan por tiempo de comida (Desayuno, Almuerzo,
// Merienda, Cena u otro nombre), con total por tiempo y por día. Un tiempo
// se puede guardar en "Mis comidas" para repetirlo.
//
// Por ahora los datos viven en este teléfono (localStorage), así
// funciona sin cambios en la base de datos. sql/2026-12-17-comida.sql deja
// lista una tabla en Supabase para guardarlos en la cuenta.
// =========================================================
import { todayLocalISO } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { effectiveGoals } from './targets.js';
import { unitOf } from './foods.js';

const KEY_PREFIX = 'gymtrack_food_v1';

// Atajo de iPhone que anota los números en la app Salud.
// El nombre tiene que ser exactamente este en la app Atajos.
export const HEALTH_SHORTCUT = 'GymTrack Salud';

// ---------- Datos ----------
function storageKey() {
  const uid = state.session?.user?.id || 'local';
  return `${KEY_PREFIX}:${uid}`;
}

export function loadFood() {
  try {
    const raw = JSON.parse(localStorage.getItem(storageKey()) || 'null');
    return {
      entries: Array.isArray(raw?.entries) ? raw.entries : [],
      goals: raw?.goals || { protein_g: null, kcal: null },
      // Lo ya enviado a Salud por día: { 'AAAA-MM-DD': { protein_g, kcal, prev } }
      health: raw?.health && typeof raw.health === 'object' ? raw.health : {},
      // Comidas guardadas para repetir: [{ id, name, items: [...], created_at }]
      saved: Array.isArray(raw?.saved) ? raw.saved : [],
      // Productos propios, de una etiqueta (label.js)
      foods: Array.isArray(raw?.foods) ? raw.foods.filter(f => f?.id && f.n) : []
    };
  } catch {
    return { entries: [], goals: { protein_g: null, kcal: null }, health: {}, saved: [], foods: [] };
  }
}

export function saveFood(data) {
  localStorage.setItem(storageKey(), JSON.stringify(data));
}

export function newId() {
  return 'f' + Date.now().toString(36) + Math.random().toString(36).slice(2, 6);
}

// ---------- Tiempos de comida ----------
// "at" es la hora típica, solo para ordenar los tiempos en el día.
export const MEALS = [
  { name: 'Desayuno', at: 8 },
  { name: 'Almuerzo', at: 12.5 },
  { name: 'Merienda', at: 16 },
  { name: 'Cena', at: 19.5 }
];

const hourOf = ts => { const d = ts ? new Date(ts) : new Date(); return d.getHours() + d.getMinutes() / 60; };

// Tiempo según la hora (para lo anotado antes de que existieran los tiempos)
export function guessMeal(ts) {
  const h = hourOf(ts);
  if (h < 4) return 'Cena';
  if (h < 10.5) return 'Desayuno';
  if (h < 15) return 'Almuerzo';
  if (h < 18) return 'Merienda';
  return 'Cena';
}

export const cleanMeal = name => {
  const v = String(name || '').trim().replace(/\s+/g, ' ').slice(0, 30);
  return v.charAt(0).toLocaleUpperCase('es') + v.slice(1);
};

export function mealOf(e) {
  const m = cleanMeal(e?.meal);
  if (!m) return guessMeal(e?.created_at);
  const std = MEALS.find(x => x.name.toLowerCase() === m.toLowerCase());
  return std ? std.name : m;
}

export const sameMeal = (a, b) => String(a || '').toLowerCase() === String(b || '').toLowerCase();

// Para los botones: "Añadir cena"; un nombre propio queda como se escribió
export function mealWord(name) {
  return MEALS.some(m => m.name === name) ? name.toLowerCase() : name;
}

// Agrupa los alimentos del día por tiempo, en orden del día
export function groupByMeal(dayEntries) {
  const groups = new Map();
  dayEntries.forEach(e => {
    const name = mealOf(e);
    const key = name.toLowerCase();
    if (!groups.has(key)) groups.set(key, { name, items: [] });
    groups.get(key).items.push(e);
  });
  const sum = (items, k) => items.reduce((s, e) => s + (+e[k] || 0), 0);
  return [...groups.values()].map(g => {
    const std = MEALS.find(x => x.name === g.name);
    const first = Math.min(...g.items.map(e => e.created_at || Infinity));
    return {
      ...g,
      // Algo anotado de madrugada va al final del día
      at: std ? std.at : (Number.isFinite(first) ? (h => h < 4 ? h + 24 : h)(hourOf(first)) : 24),
      protein_g: sum(g.items, 'protein_g'),
      kcal: sum(g.items, 'kcal')
    };
  }).sort((a, b) => a.at - b.at);
}

// Cuánto se comió, como se anotó: "2 huevos", "150 g" o nada (a mano).
// qty es opcional: solo está en lo anotado por cantidad; grams siempre va.
export const fmtQty = n => String(Math.round((+n || 0) * 100) / 100).replace('.', ',');
export function amountText(e) {
  const u = e.qty ? unitOf(e.food) : null;
  if (u) return `${fmtQty(e.qty)} ${+e.qty <= 1 ? u.one : u.many}`;
  return e.grams ? `${fmtNum(e.grams)} g` : '';
}

// Lo que se copia de un alimento al guardar o repetir una comida
export function itemCopy(e) {
  return {
    name: e.name, grams: e.grams ?? null, protein_g: +e.protein_g || 0, kcal: +e.kcal || 0,
    carbs_g: e.carbs_g ?? null, fat_g: e.fat_g ?? null, food: e.food || null,
    ...('qty' in e ? { qty: e.qty } : {})
  };
}

// ---------- Resúmenes (Inicio y Progreso) ----------
// Totales de un día y metas del día (calculadas o a mano)
export function foodDaySummary(day = todayLocalISO()) {
  const data = loadFood();
  const items = data.entries.filter(e => e.date === day)
    .sort((a, b) => (a.created_at || 0) - (b.created_at || 0));
  const sum = k => items.reduce((s, e) => s + (+e[k] || 0), 0);
  const goals = effectiveGoals(data.goals || {}, day);
  return {
    day, items, meals: groupByMeal(items), goals,
    protein_g: sum('protein_g'), kcal: sum('kcal'), carbs_g: sum('carbs_g'), fat_g: sum('fat_g')
  };
}

// Proteína y kcal de los últimos n días (el último es hoy)
export function foodLastDays(n = 7) {
  const data = loadFood();
  const today = todayLocalISO();
  const out = [];
  for (let i = n - 1; i >= 0; i--) {
    const d = shiftDate(today, -i);
    const items = data.entries.filter(e => e.date === d);
    out.push({
      day: d,
      protein_g: items.reduce((s, e) => s + (+e.protein_g || 0), 0),
      kcal: items.reduce((s, e) => s + (+e.kcal || 0), 0),
      count: items.length
    });
  }
  return out;
}

// Alimentos recientes y comidas guardadas para anotar con un toque
export function foodQuickPicks() {
  const data = loadFood();
  return { recent: recentFoods(data.entries, 8), saved: data.saved };
}

export function notifyFood() {
  document.dispatchEvent(new CustomEvent('gymtrack:food'));
}

// ---------- Salud (Apple Health) ----------
export const r1 = n => Math.round((+n || 0) * 10) / 10;

// Lo que falta mandar a Salud para un día: total del día menos lo ya enviado.
// Salud solo suma, así que nunca se manda negativo.
export function healthPending(data, day) {
  const dayEntries = data.entries.filter(e => e.date === day);
  const totP = dayEntries.reduce((s, e) => s + (+e.protein_g || 0), 0);
  const totK = dayEntries.reduce((s, e) => s + (+e.kcal || 0), 0);
  const sent = data.health?.[day] || { protein_g: 0, kcal: 0 };
  return {
    protein_g: Math.max(0, r1(totP - (+sent.protein_g || 0))),
    kcal: Math.max(0, Math.round(totK - (+sent.kcal || 0))),
    sent,
    over: totP < (+sent.protein_g || 0) - 0.05 || totK < (+sent.kcal || 0) - 0.5
  };
}

// Abre el atajo con lo que falta, en texto JSON: {"protein":25.5,"kcal":400}
export function shortcutUrl(pending) {
  const text = JSON.stringify({ protein: pending.protein_g, kcal: pending.kcal });
  return 'shortcuts://run-shortcut?name=' + encodeURIComponent(HEALTH_SHORTCUT) +
    '&input=text&text=' + encodeURIComponent(text);
}

// ---------- Fechas ----------
export function shiftDate(iso, days) {
  const [y, m, d] = iso.split('-').map(Number);
  const dt = new Date(y, m - 1, d + days);
  const mm = String(dt.getMonth() + 1).padStart(2, '0');
  const dd = String(dt.getDate()).padStart(2, '0');
  return `${dt.getFullYear()}-${mm}-${dd}`;
}

export function dateLabel(iso) {
  const today = todayLocalISO();
  if (iso === today) return 'Hoy';
  if (iso === shiftDate(today, -1)) return 'Ayer';
  const [y, m, d] = iso.split('-').map(Number);
  return new Date(y, m - 1, d).toLocaleDateString('es-CR', {
    weekday: 'short', day: 'numeric', month: 'short'
  });
}

export function fmtNum(n) {
  const v = Math.round((+n || 0) * 10) / 10;
  return Number.isInteger(v) ? String(v) : v.toFixed(1).replace('.', ',');
}

// Comidas recientes distintas (para repetir rápido)
export function recentFoods(entries, limit = 6) {
  const seen = new Set();
  const out = [];
  [...entries]
    .sort((a, b) => (b.created_at || 0) - (a.created_at || 0))
    .forEach(e => {
      const k = (e.name || '').trim().toLowerCase();
      if (!k || seen.has(k)) return;
      seen.add(k);
      out.push(e);
    });
  return out.slice(0, limit);
}
