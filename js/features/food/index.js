// =========================================================
// js/features/food/index.js
// Comida (prueba): anotar comidas con proteína y calorías y ver
// el total del día. Se abre solo desde un botón en Progreso.
//
// Buscar un alimento (lista propia o base de USDA por internet) y poner
// los gramos calcula proteína, calorías, carbohidratos y grasa.
//
// Los alimentos se agrupan por tiempo de comida (Desayuno, Almuerzo,
// Merienda, Cena u otro nombre), con total por tiempo y por día. Un tiempo
// se puede guardar en "Mis comidas" para repetirlo con un toque.
//
// Por ahora los datos viven en este teléfono (localStorage), así
// funciona sin cambios en la base de datos. Si la prueba gusta,
// sql/2026-12-17-comida.sql deja lista una tabla en Supabase para guardarlos
// en la cuenta.
// =========================================================
import { icon } from '../../core/icons.js';
import { esc, parseNum, todayLocalISO } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { BUILTIN_SOURCE, foodById as FOOD_BY_ID, macrosFor, searchFoods } from './foods.js';
import { getUsdaKey, searchUsda, setUsdaKey } from './usda.js';
import { IS_NATIVE, nativeCall } from '../../core/native.js';
import { effectiveGoals, targetsCardHtml, openTargets } from './targets.js';

const KEY_PREFIX = 'gymtrack_food_v1';

// Atajo de iPhone que anota los números en la app Salud.
// El nombre tiene que ser exactamente este en la app Atajos.
export const HEALTH_SHORTCUT = 'GymTrack Salud';

// ---------- Datos ----------
function storageKey() {
  const uid = state.session?.user?.id || 'local';
  return `${KEY_PREFIX}:${uid}`;
}

function loadFood() {
  try {
    const raw = JSON.parse(localStorage.getItem(storageKey()) || 'null');
    return {
      entries: Array.isArray(raw?.entries) ? raw.entries : [],
      goals: raw?.goals || { protein_g: null, kcal: null },
      // Lo ya enviado a Salud por día: { 'AAAA-MM-DD': { protein_g, kcal, prev } }
      health: raw?.health && typeof raw.health === 'object' ? raw.health : {},
      // Comidas guardadas para repetir: [{ id, name, items: [...], created_at }]
      saved: Array.isArray(raw?.saved) ? raw.saved : []
    };
  } catch {
    return { entries: [], goals: { protein_g: null, kcal: null }, health: {}, saved: [] };
  }
}

function saveFood(data) {
  localStorage.setItem(storageKey(), JSON.stringify(data));
}

function newId() {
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

const cleanMeal = name => {
  const v = String(name || '').trim().replace(/\s+/g, ' ').slice(0, 30);
  return v.charAt(0).toLocaleUpperCase('es') + v.slice(1);
};

export function mealOf(e) {
  const m = cleanMeal(e?.meal);
  if (!m) return guessMeal(e?.created_at);
  const std = MEALS.find(x => x.name.toLowerCase() === m.toLowerCase());
  return std ? std.name : m;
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

// Lo que se copia de un alimento al guardar o repetir una comida
function itemCopy(e) {
  return {
    name: e.name, grams: e.grams ?? null, protein_g: +e.protein_g || 0, kcal: +e.kcal || 0,
    carbs_g: e.carbs_g ?? null, fat_g: e.fat_g ?? null, food: e.food || null
  };
}

// ---------- Resúmenes (Inicio y Progreso) ----------
// Totales de un día y metas del día (calculadas o a mano)
export function foodDaySummary(day = todayLocalISO()) {
  const data = loadFood();
  const items = data.entries.filter(e => e.date === day)
    .sort((a, b) => (a.created_at || 0) - (b.created_at || 0));
  const sum = k => items.reduce((s, e) => s + (+e[k] || 0), 0);
  const goals = effectiveGoals(data.goals || {});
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

// Anota de nuevo un alimento reciente (mismos gramos) o una comida guardada
export function quickAdd({ entryId, savedId, meal, day = todayLocalISO() }) {
  const data = loadFood();
  const m = cleanMeal(meal) || guessMeal(Date.now());
  const now = Date.now();
  let items = [];
  if (entryId) {
    const e = data.entries.find(x => x.id === entryId);
    if (e) items = [itemCopy(e)];
  } else if (savedId) {
    const t = data.saved.find(x => x.id === savedId);
    if (t) items = t.items.map(itemCopy);
  }
  if (!items.length) return 0;
  items.forEach((it, i) => data.entries.push({ id: newId(), date: day, ...it, meal: m, created_at: now + i }));
  saveFood(data);
  notifyFood();
  return items.length;
}

function notifyFood() {
  document.dispatchEvent(new CustomEvent('gymtrack:food'));
}

// ---------- Salud (Apple Health) ----------
const r1 = n => Math.round((+n || 0) * 10) / 10;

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
function shortcutUrl(pending) {
  const text = JSON.stringify({ protein: pending.protein_g, kcal: pending.kcal });
  return 'shortcuts://run-shortcut?name=' + encodeURIComponent(HEALTH_SHORTCUT) +
    '&input=text&text=' + encodeURIComponent(text);
}

// ---------- Fechas ----------
function shiftDate(iso, days) {
  const [y, m, d] = iso.split('-').map(Number);
  const dt = new Date(y, m - 1, d + days);
  const mm = String(dt.getMonth() + 1).padStart(2, '0');
  const dd = String(dt.getDate()).padStart(2, '0');
  return `${dt.getFullYear()}-${mm}-${dd}`;
}

function dateLabel(iso) {
  const today = todayLocalISO();
  if (iso === today) return 'Hoy';
  if (iso === shiftDate(today, -1)) return 'Ayer';
  const [y, m, d] = iso.split('-').map(Number);
  return new Date(y, m - 1, d).toLocaleDateString('es-CR', {
    weekday: 'short', day: 'numeric', month: 'short'
  });
}

function fmtNum(n) {
  const v = Math.round((+n || 0) * 10) / 10;
  return Number.isInteger(v) ? String(v) : v.toFixed(1).replace('.', ',');
}

function fmtTime(ts) {
  if (!ts) return '';
  return new Date(ts).toLocaleTimeString('es-CR', { hour: 'numeric', minute: '2-digit' });
}

// Comidas recientes distintas (para repetir rápido)
function recentFoods(entries, limit = 6) {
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

// ---------- Modal ----------
export function openFoodLog(opts = {}) {
  document.getElementById('foodModal')?.remove();

  let day = todayLocalISO();
  let editingId = null;
  let goalsOpen = false;
  let pendingDel = null;     // primer toque en × pide confirmar
  let mode = 'search';       // 'search' | 'manual'
  let query = '';
  let picked = null;         // alimento elegido (valores por 100 g)
  let grams = '';
  let usda = { state: 'idle', query: '', foods: [], error: '' };
  let usdaAbort = null;
  let meal = opts.meal ? mealOf({ meal: opts.meal }) : guessMeal(Date.now()); // tiempo donde se anota lo próximo
  let mealOther = false;     // escribiendo un tiempo con otro nombre
  let savingMeal = null;     // tiempo que se está guardando en "Mis comidas"
  let savedEdit = false;     // modo borrar en "Mis comidas"
  let menuOpen = false;      // ⋯: metas, Salud y anotar a mano

  const modal = document.createElement('div');
  modal.className = 'measure-modal food-modal';
  modal.id = 'foodModal';
  modal.innerHTML = `
    <div class="measure-modal-box food-box">
      <div class="panel-head food-head">
        <h2>Comida</h2>
        <div class="food-head-btns">
          <button class="food-menu-btn" type="button" data-menu aria-label="Más opciones: metas, Salud, anotar a mano">⋯</button>
          <button class="close" type="button" data-close aria-label="Cerrar">×</button>
        </div>
      </div>
      <div id="foodContent"></div>
    </div>`;
  document.body.appendChild(modal);

  const close = () => { usdaAbort?.abort(); modal.remove(); notifyFood(); };
  modal.querySelector('[data-close]').onclick = close;
  modal.querySelector('[data-menu]').onclick = () => { menuOpen = !menuOpen; goalsOpen = false; render(); };
  modal.onclick = e => { if (e.target === modal) close(); };

  const content = modal.querySelector('#foodContent');

  function resetForm() {
    editingId = null; mode = 'search'; query = ''; picked = null; grams = '';
    usdaAbort?.abort();
    usda = { state: 'idle', query: '', foods: [], error: '' };
  }

  // ---------- Partes del formulario ----------
  function pickedHtml(editing) {
    const m = macrosFor(picked, parseNum(grams) || 0);
    const unit = picked.u;
    return `
      <div class="food-picked">
        <div class="food-picked-head">
          <div>
            <b>${esc(picked.n)}</b>
            <small class="muted">Por 100 g: ${fmtNum(picked.p)} g proteína · ${fmtNum(picked.kcal)} kcal</small>
            <small class="muted food-src">Fuente: ${esc(picked.src || BUILTIN_SOURCE)}${picked.note ? ' · ' + esc(picked.note) : ''}</small>
          </div>
          ${editing ? '' : '<button type="button" class="food-link" data-act="unpick">Cambiar</button>'}
        </div>
        <div class="food-grams">
          <span class="muted">¿Cuántos gramos comiste?</span>
          <div class="food-stepper">
            <button type="button" class="food-step" data-step="-10" aria-label="10 gramos menos">−</button>
            <input id="fpGrams" class="input" type="text" inputmode="decimal" data-numeric="decimal" placeholder="100" value="${esc(grams)}" aria-label="Gramos">
            <span class="food-step-unit muted">g</span>
            <button type="button" class="food-step" data-step="10" aria-label="10 gramos más">+</button>
          </div>
        </div>
        <div class="food-chips">
          ${unit ? `<button type="button" class="food-chip" data-grams="${unit[1]}">${esc(unit[0])} (${unit[1]} g)</button>` : ''}
          ${[50, 100, 150, 200, 250].map(gm => `<button type="button" class="food-chip" data-grams="${gm}">${gm} g</button>`).join('')}
        </div>
        <div class="food-calc" id="fpCalc">${calcHtml(m)}</div>
      </div>`;
  }

  function calcHtml(m) {
    return `
      <div><b>${fmtNum(m.protein_g)} g</b><span>proteína</span></div>
      <div><b>${fmtNum(m.kcal)}</b><span>kcal</span></div>
      <div><b>${fmtNum(m.carbs_g)} g</b><span>carbos</span></div>
      <div><b>${fmtNum(m.fat_g)} g</b><span>grasa</span></div>`;
  }

  function resultsHtml() {
    const q = query.trim();
    if (!q) return '';
    const local = searchFoods(q, 8);
    const row = (f) => `
      <button type="button" class="food-result" data-pick="${esc(f.id)}">
        <span>${esc(f.n)}</span>
        <small class="muted">${fmtNum(f.p)} g prot · ${fmtNum(f.kcal)} kcal /100 g</small>
      </button>`;
    let html = local.length ? `<div class="food-results">${local.map(row).join('')}</div>`
      : '<p class="muted food-hint">No está en la lista rápida.</p>';

    if (usda.state === 'idle' || usda.query !== q) {
      html += `<button type="button" class="secondary food-usda-btn" data-act="usda">Buscar «${esc(q)}» en USDA (internet)</button>`;
    } else if (usda.state === 'loading') {
      html += '<p class="muted food-hint">Buscando en USDA…</p>';
    } else if (usda.state === 'error') {
      html += `<p class="food-error">${esc(usda.error)}</p>
        <button type="button" class="secondary food-usda-btn" data-act="usda">Intentar de nuevo</button>`;
    } else {
      html += `<div class="food-usda-head muted">USDA · buscado como “${esc(usda.en)}”</div>`;
      html += usda.foods.length
        ? `<div class="food-results">${usda.foods.map(row).join('')}</div>`
        : '<p class="muted food-hint">USDA no encontró nada. Probá con otra palabra o en inglés.</p>';
    }
    html += '<button type="button" class="food-link" data-act="toManual">¿No aparece? Escribí proteína y calorías a mano</button>';
    return html;
  }

  function formHtml(editing) {
    if (mode === 'manual') {
      return `
        <input id="ffName" class="input" type="text" placeholder="Ej. Batido de proteína" maxlength="80" value="${esc(editing?.name || '')}">
        <div class="food-form-row">
          <label><span class="muted">Proteína (g)</span>
            <input id="ffProt" class="input" type="text" inputmode="decimal" data-numeric="decimal" placeholder="0" value="${editing ? esc(editing.protein_g ?? '') : ''}"></label>
          <label><span class="muted">Calorías (kcal)</span>
            <input id="ffKcal" class="input" type="text" inputmode="numeric" data-numeric="integer" placeholder="0" value="${editing ? esc(editing.kcal ?? '') : ''}"></label>
        </div>
        <p class="food-error" id="ffError" hidden></p>
        <div class="food-form-actions">
          ${editing ? '<button type="button" class="secondary" data-act="cancelEdit">Cancelar</button>'
                    : '<button type="button" class="secondary" data-act="toSearch">Buscar alimento</button>'}
          <button type="button" class="primary" data-act="save">${editing ? 'Guardar cambios' : 'Añadir'}</button>
        </div>`;
    }
    if (picked) {
      return `
        ${pickedHtml(editing)}
        <p class="food-error" id="ffError" hidden></p>
        <div class="food-form-actions">
          ${editing ? '<button type="button" class="secondary" data-act="cancelEdit">Cancelar</button>' : ''}
          <button type="button" class="primary" data-act="save">${editing ? 'Guardar cambios' : 'Añadir'}</button>
        </div>`;
    }
    return `
      <input id="fsQuery" class="input food-search" type="search" placeholder="Buscar: bistec, arroz, huevo…" autocomplete="off" value="${esc(query)}">
      <div id="fsResults">${resultsHtml()}</div>`;
  }

  // "Añadir a [Desayuno ▾]": el tiempo se elige en una lista del teléfono
  function mealRowHtml(groups) {
    if (mealOther) {
      return `
        <span class="food-meals" id="fmMeals">
          <input id="fmOther" class="input" type="text" maxlength="30" placeholder="Nombre, ej. Pre-entreno" autocomplete="off">
          <button type="button" class="primary" data-act="otherOk">OK</button>
          <button type="button" class="food-link" data-act="otherCancel" aria-label="Cancelar">×</button>
        </span>`;
    }
    const names = MEALS.map(m => m.name);
    const has = n => names.some(x => x.toLowerCase() === n.toLowerCase());
    groups.forEach(g => { if (!has(g.name)) names.push(g.name); });
    if (!has(meal)) names.push(meal);
    return `
      <span class="food-meal-pick" id="fmMeals">
        <select id="fmSelect" aria-label="Tiempo de comida">
          ${names.map(n => `<option value="${esc(n)}"${n.toLowerCase() === meal.toLowerCase() ? ' selected' : ''}>${esc(n)}</option>`).join('')}
          <option value="__other">Otro…</option>
        </select><span class="food-meal-caret" aria-hidden="true">▾</span>
      </span>`;
  }

  function updateMealRow() {
    const box = content.querySelector('#fmMeals');
    if (!box) return;
    const groups = groupByMeal(loadFood().entries.filter(e => e.date === day));
    box.outerHTML = mealRowHtml(groups);
  }

  function itemHtml(e) {
    return `
      <div class="food-item${e.id === editingId ? ' editing' : ''}">
        <button type="button" class="food-item-info" data-edit="${esc(e.id)}" aria-label="Editar ${esc(e.name || 'alimento')}">
          <b>${esc(e.name || 'Comida')}</b>
          <small class="muted">${e.grams ? fmtNum(e.grams) + ' g · ' : ''}${fmtNum(e.protein_g)} g proteína · ${fmtNum(e.kcal)} kcal</small>
        </button>
        <div class="food-item-actions">
          ${pendingDel === e.id
            ? `<button type="button" class="food-link food-del confirm" data-del="${esc(e.id)}">¿Borrar?</button>`
            : `<button type="button" class="food-link food-del" data-del="${esc(e.id)}" aria-label="Borrar">×</button>`}
        </div>
      </div>`;
  }

  function groupHtml(g) {
    const key = g.name.toLowerCase();
    const delKey = 'meal:' + key;
    return `
      <section class="food-meal">
        <div class="food-meal-head">
          <div class="food-meal-title">
            <b>${esc(g.name)}</b>
            <small class="muted">${fmtNum(g.protein_g)} g proteína · ${fmtNum(g.kcal)} kcal</small>
          </div>
          <div class="food-item-actions">
            <button type="button" class="food-link" data-save-meal="${esc(g.name)}">Guardar</button>
            ${pendingDel === delKey
              ? `<button type="button" class="food-link food-del confirm" data-del-meal="${esc(g.name)}">¿Borrar todo?</button>`
              : `<button type="button" class="food-link food-del" data-del-meal="${esc(g.name)}" aria-label="Borrar ${esc(g.name)} completo">×</button>`}
            <button type="button" class="food-plus" data-add-meal="${esc(g.name)}" aria-label="Añadir a ${esc(g.name)}">+</button>
          </div>
        </div>
        ${savingMeal === key ? `
          <div class="food-save-meal">
            <label><span class="muted">Guardar en “Mis comidas” para repetirla otro día</span>
              <input id="fsmName" class="input" type="text" maxlength="40" value="${esc(g.name)}"></label>
            <div class="food-form-actions">
              <button type="button" class="secondary" data-act="saveMealCancel">Cancelar</button>
              <button type="button" class="primary" data-act="saveMealOk" data-meal-name="${esc(g.name)}">Guardar</button>
            </div>
          </div>` : ''}
        ${g.items.map(itemHtml).join('')}
      </section>`;
  }

  function savedHtml(saved) {
    if (!saved.length) return '';
    return `
      <div class="food-recent food-saved">
        <span class="muted">Mis comidas:</span>
        ${saved.map(t => {
          const kcal = Math.round(t.items.reduce((s, i) => s + (+i.kcal || 0), 0));
          if (!savedEdit) return `<button type="button" class="food-chip saved" data-use-tpl="${esc(t.id)}">${icon('star', 14)} ${esc(t.name)} · ${kcal} kcal</button>`;
          const k = 'tpl:' + t.id;
          return pendingDel === k
            ? `<button type="button" class="food-chip food-del confirm" data-del-tpl="${esc(t.id)}" data-label="${esc(t.name)} ×">¿Borrar ${esc(t.name)}?</button>`
            : `<button type="button" class="food-chip food-del" data-del-tpl="${esc(t.id)}" data-label="${esc(t.name)} ×">${esc(t.name)} ×</button>`;
        }).join('')}
        <button type="button" class="food-link food-saved-edit" data-act="savedEdit">${savedEdit ? 'Listo' : 'Editar'}</button>
      </div>`;
  }

  function render() {
    const data = loadFood();
    const today = todayLocalISO();
    const dayEntries = data.entries
      .filter(e => e.date === day)
      .sort((a, b) => (a.created_at || 0) - (b.created_at || 0));
    const sum = k => dayEntries.reduce((s, e) => s + (+e[k] || 0), 0);
    const totP = sum('protein_g'), totK = sum('kcal'), totC = sum('carbs_g'), totF = sum('fat_g');
    const hasMacros = dayEntries.some(e => e.carbs_g != null || e.fat_g != null);
    // Metas calculadas (targets.js) si están en automático; si no, las manuales
    const g = effectiveGoals(data.goals || {});
    const editing = editingId ? data.entries.find(e => e.id === editingId) : null;
    if (editingId && !editing) resetForm();

    const bar = (val, goal) => {
      if (!goal) return '';
      const pct = Math.min(100, Math.round((val / goal) * 100));
      return `<div class="food-bar"><span style="width:${pct}%"></span></div>`;
    };

    const recent = recentFoods(data.entries);
    const groups = groupByMeal(dayEntries);
    const idle = !editing && !picked && mode === 'search' && !query;

    if (menuOpen) { content.innerHTML = menuHtml(data, g, today); return; }

    const pend = day === today ? healthPending(data, today) : null;
    const line = (label, val, goal, unit) => `
      <div class="food-sum-item">
        <div class="food-sum-top"><b>${fmtNum(val)}</b><span class="muted">${goal ? ` / ${fmtNum(goal)}` : ''} ${unit}</span></div>
        ${goal ? bar(val, goal) : ''}
        <small class="muted">${label}</small>
      </div>`;

    content.innerHTML = `
      <div class="food-daynav">
        <button type="button" class="food-navbtn" data-day="-1" aria-label="Día anterior">‹</button>
        <button type="button" class="food-daylabel" data-day="today">${esc(dateLabel(day))}</button>
        <button type="button" class="food-navbtn" data-day="1" aria-label="Día siguiente" ${day >= today ? 'disabled' : ''}>›</button>
      </div>

      <div class="food-sum">
        ${line('proteína', totP, g.protein_g, 'g')}
        ${line('calorías', totK, g.kcal, 'kcal')}
      </div>
      ${hasMacros ? `<p class="muted food-macros">Carbohidratos ${fmtNum(totC)} g · Grasa ${fmtNum(totF)} g</p>` : ''}
      ${!g.protein_g && !g.kcal ? '<button type="button" class="food-link food-center" data-act="openMenuGoals">Poner metas del día</button>' : ''}
      ${pend && (pend.protein_g > 0 || pend.kcal > 0) ? `<button type="button" class="food-link food-center" data-act="health">Enviar a Salud ›</button>` : ''}

      <div class="food-form" id="foodForm">
        <div class="food-add-head"><span>${editing ? 'Editar en' : 'Añadir a'}</span>${mealRowHtml(groups)}</div>
        ${formHtml(editing)}
      </div>
      ${idle ? savedHtml(data.saved) : ''}
      ${idle && recent.length ? `
        <div class="food-recent">
          <span class="muted">Repetir:</span>
          ${recent.map(r => `<button type="button" class="food-chip" data-recent="${esc(r.id)}">${esc(r.name)}${r.grams ? ' · ' + fmtNum(r.grams) + ' g' : ''}</button>`).join('')}
        </div>` : ''}

      <div class="food-list">
        ${groups.length ? groups.map(groupHtml).join('')
          : `<p class="muted food-empty">Todavía no anotaste nada ${day === today ? 'hoy' : 'este día'}.</p>`}
      </div>
    `;
  }

  // ⋯: lo que no se usa en cada comida
  function menuHtml(data, g, today) {
    return `
      <div class="food-menu">
        <button type="button" class="food-link food-back" data-act="closeMenu">‹ Volver</button>
        <h3>Metas del día</h3>
        ${targetsCardHtml(data.goals || {})}
        <button type="button" class="food-menu-row" data-act="goals">
          ${g.auto ? 'Poner metas a mano' : g.protein_g || g.kcal ? 'Cambiar metas a mano' : 'Poner metas a mano'}<span>›</span>
        </button>
        ${goalsOpen ? `
          <div class="food-form food-goals">
            <label><span class="muted">Meta proteína (g)</span>
              <input id="fgProt" class="input" type="text" inputmode="decimal" data-numeric="decimal" value="${g.protein_g ?? ''}"></label>
            <label><span class="muted">Meta calorías (kcal)</span>
              <input id="fgKcal" class="input" type="text" inputmode="numeric" data-numeric="integer" value="${g.kcal ?? ''}"></label>
            <label><span class="muted">Clave USDA propia (opcional, gratis en api.data.gov)</span>
              <input id="fgUsda" class="input" type="text" autocomplete="off" spellcheck="false" placeholder="Sin clave usa la de prueba" value="${esc(getUsdaKey())}"></label>
            <button type="button" class="primary" data-act="saveGoals">Guardar</button>
          </div>` : ''}
        ${day === today ? `<h3>Salud de iPhone</h3>${healthHtml(data)}` : ''}
        <h3>Otras formas de anotar</h3>
        <button type="button" class="food-menu-row" data-act="toManual">Escribir proteína y calorías a mano<span>›</span></button>
        <p class="muted food-menu-note">Por ahora todo se guarda en este teléfono.</p>
      </div>`;
  }

  function healthHtml(data) {
    const pend = healthPending(data, todayISO());
    const sent = pend.sent;
    const sentAny = (+sent.protein_g || 0) > 0 || (+sent.kcal || 0) > 0;
    const hasPending = pend.protein_g > 0 || pend.kcal > 0;
    let note = '';
    if (pend.over) note = 'Borraste o bajaste algo después de enviarlo. Salud no deja restar desde acá: corregilo en la app Salud.';
    else if (sentAny && !hasPending) note = `Todo enviado a Salud (${fmtNum(sent.protein_g)} g · ${fmtNum(sent.kcal)} kcal).`;
    else if (sentAny) note = `Ya en Salud: ${fmtNum(sent.protein_g)} g · ${fmtNum(sent.kcal)} kcal.`;
    else if (!hasPending) note = 'Cuando anotes comida de hoy, la podés enviar a Salud.';
    return `
      <div class="food-health">
        ${hasPending ? `<button type="button" class="secondary food-health-btn" data-act="health">
          Enviar a Salud · ${fmtNum(pend.protein_g)} g · ${fmtNum(pend.kcal)} kcal</button>` : ''}
        ${note ? `<p class="muted food-health-note">${esc(note)}</p>` : ''}
        ${sent.prev ? '<button type="button" class="ghost-btn-sm food-health-undo" data-act="healthUndo">No llegó a Salud, volver a enviar</button>' : ''}
      </div>`;
  }

  function todayISO() { return todayLocalISO(); }

  function sendToHealth() {
    const data = loadFood();
    const d = todayISO();
    const pend = healthPending(data, d);
    if (!(pend.protein_g > 0 || pend.kcal > 0)) { render(); return; }
    // En la app de iPhone se anota directo en Salud (HealthKit), sin atajo,
    // y solo se marca como enviado cuando Salud lo aceptó.
    if (IS_NATIVE) {
      nativeCall('healthSave', { date: d, protein_g: pend.protein_g, kcal: pend.kcal })
        .then(r => {
          if (!r?.ok) throw new Error(r?.error || 'Salud no aceptó los datos');
          markHealthSent(loadFood(), d, pend, false);
        })
        .catch(e => window.alert('No se pudo anotar en Salud: ' + (e?.message || e)));
      return;
    }
    // Se marca como enviado al abrir el atajo (la app no puede saber si terminó).
    // "prev" permite deshacer si el atajo falló.
    markHealthSent(data, d, pend, true);
    window.location.href = shortcutUrl(pend);
  }

  function markHealthSent(data, d, pend, keepPrev) {
    const before = data.health[d] || { protein_g: 0, kcal: 0 };
    data.health = { ...data.health };
    data.health[d] = {
      protein_g: r1((+before.protein_g || 0) + pend.protein_g),
      kcal: Math.round((+before.kcal || 0) + pend.kcal)
    };
    if (keepPrev) data.health[d].prev = { protein_g: +before.protein_g || 0, kcal: +before.kcal || 0 };
    // Solo se guarda una semana de este registro
    const cutoff = shiftDate(d, -7);
    Object.keys(data.health).forEach(k => { if (k < cutoff) delete data.health[k]; });
    saveFood(data);
    render();
  }

  function undoHealth() {
    const data = loadFood();
    const d = todayISO();
    const cur = data.health?.[d];
    if (!cur?.prev) return;
    data.health = { ...data.health, [d]: { protein_g: cur.prev.protein_g, kcal: cur.prev.kcal } };
    saveFood(data);
    render();
  }

  function showError(msg) {
    const el = content.querySelector('#ffError');
    if (!el) return;
    el.textContent = msg;
    el.hidden = !msg;
  }

  function focusSoon(sel) {
    setTimeout(() => content.querySelector(sel)?.focus(), 0);
  }

  async function runUsda() {
    const q = query.trim();
    if (!q) return;
    usdaAbort?.abort();
    usdaAbort = new AbortController();
    usda = { state: 'loading', query: q, foods: [], error: '' };
    updateResults();
    try {
      const r = await searchUsda(q, { signal: usdaAbort.signal });
      if (usda.query !== q) return;
      usda = { state: 'done', query: q, en: r.query, foods: r.foods, error: '' };
    } catch (err) {
      if (err.name === 'AbortError') return;
      usda = {
        state: 'error', query: q, foods: [],
        error: err.code === 'limit'
          ? 'USDA pausó las búsquedas con la clave de prueba. Probá en un rato o poné tu clave propia en “metas del día”.'
          : (navigator.onLine === false ? 'Sin internet. La lista rápida sí funciona sin señal.' : 'No se pudo conectar con USDA.')
      };
    }
    updateResults();
  }

  function updateResults() {
    const box = content.querySelector('#fsResults');
    if (box) box.innerHTML = resultsHtml();
  }

  // ---------- Eventos ----------
  content.addEventListener('change', (e) => {
    if (e.target.id !== 'fmSelect') return;
    if (e.target.value === '__other') { mealOther = true; updateMealRow(); focusSoon('#fmOther'); return; }
    meal = mealOf({ meal: e.target.value });
  });

  content.addEventListener('input', (e) => {
    if (e.target.id === 'fsQuery') {
      query = e.target.value;
      updateResults();
    } else if (e.target.id === 'fpGrams') {
      grams = e.target.value;
      const calc = content.querySelector('#fpCalc');
      if (calc && picked) calc.innerHTML = calcHtml(macrosFor(picked, parseNum(grams) || 0));
    }
  });

  content.onclick = (e) => {
    const btn = e.target.closest('button');
    if (!btn) return;

    // Cualquier otro toque cancela el "¿Borrar?" pendiente
    // (sin volver a pintar, para no borrar lo escrito en el formulario)
    const dk = delKeyOf(btn);
    if (pendingDel && dk !== pendingDel) {
      const c = content.querySelector('.food-del.confirm');
      if (c) { c.classList.remove('confirm'); c.textContent = c.dataset.label || '×'; }
      pendingDel = null;
    }

    if (btn.dataset.meal) {
      meal = mealOf({ meal: btn.dataset.meal });
      mealOther = false;
      updateMealRow();
      return;
    }

    if (btn.dataset.addMeal) {
      if (editingId) resetForm();
      meal = mealOf({ meal: btn.dataset.addMeal });
      mealOther = false;
      render();
      content.querySelector('#foodForm')?.scrollIntoView({ block: 'start', behavior: 'smooth' });
      focusSoon(picked ? '#fpGrams' : mode === 'manual' ? '#ffName' : '#fsQuery');
      return;
    }

    if (btn.dataset.saveMeal) {
      savingMeal = btn.dataset.saveMeal.toLowerCase();
      render();
      focusSoon('#fsmName');
      return;
    }

    if (btn.dataset.useTpl) {
      const data = loadFood();
      const t = data.saved.find(x => x.id === btn.dataset.useTpl);
      if (!t) return;
      const now = Date.now();
      t.items.forEach((it, i) => {
        data.entries.push({ id: newId(), date: day, ...itemCopy(it), meal, created_at: now + i });
      });
      saveFood(data);
      render();
      return;
    }

    if (btn.dataset.delTpl || btn.dataset.delMeal) {
      if (pendingDel !== dk) { pendingDel = dk; render(); return; }
      pendingDel = null;
      const data = loadFood();
      if (btn.dataset.delTpl) {
        data.saved = data.saved.filter(x => x.id !== btn.dataset.delTpl);
        if (!data.saved.length) savedEdit = false;
      } else {
        const key = btn.dataset.delMeal.toLowerCase();
        const gone = data.entries.filter(x => x.date === day && mealOf(x).toLowerCase() === key).map(x => x.id);
        data.entries = data.entries.filter(x => !gone.includes(x.id));
        if (gone.includes(editingId)) resetForm();
        if (savingMeal === key) savingMeal = null;
      }
      saveFood(data);
      render();
      return;
    }

    if (btn.dataset.day) {
      const today = todayLocalISO();
      if (btn.dataset.day === 'today') day = today;
      else {
        const next = shiftDate(day, +btn.dataset.day);
        day = next > today ? today : next;
      }
      if (editingId) resetForm();
      render();
      return;
    }

    if (btn.dataset.pick) {
      const id = btn.dataset.pick;
      const f = id.startsWith('usda-') ? usda.foods.find(x => x.id === id) : FOOD_BY_ID(id);
      if (!f) return;
      picked = { ...f };
      grams = picked.u ? String(picked.u[1]) : '100';
      render();
      focusSoon('#fpGrams');
      return;
    }

    if (btn.dataset.step) {
      const cur = parseNum(grams) || 0;
      const next = Math.max(0, Math.round((cur + +btn.dataset.step) / 5) * 5);
      grams = String(next);
      const inp = content.querySelector('#fpGrams');
      if (inp) inp.value = grams;
      const calc = content.querySelector('#fpCalc');
      if (calc && picked) calc.innerHTML = calcHtml(macrosFor(picked, next));
      return;
    }

    if (btn.dataset.grams) {
      grams = btn.dataset.grams;
      const inp = content.querySelector('#fpGrams');
      if (inp) inp.value = grams;
      const calc = content.querySelector('#fpCalc');
      if (calc && picked) calc.innerHTML = calcHtml(macrosFor(picked, +grams));
      return;
    }

    if (btn.dataset.recent) {
      // Un toque lo anota igual que la última vez, en el tiempo elegido.
      // Si hay que cambiar los gramos, se toca Editar en la lista.
      if (quickAdd({ entryId: btn.dataset.recent, meal, day })) { render(); return; }
      const r = loadFood().entries.find(x => x.id === btn.dataset.recent);
      if (!r) return;
      if (r.food) {
        picked = { ...r.food };
        grams = String(r.grams ?? 100);
        mode = 'search';
        render();
        focusSoon('#fpGrams');
      } else {
        mode = 'manual';
        render();
        content.querySelector('#ffName').value = r.name || '';
        content.querySelector('#ffProt').value = r.protein_g ?? '';
        content.querySelector('#ffKcal').value = r.kcal ?? '';
      }
      return;
    }

    if (btn.dataset.edit) {
      const item = loadFood().entries.find(x => x.id === btn.dataset.edit);
      if (!item) return;
      resetForm();
      editingId = item.id;
      meal = mealOf(item);
      mealOther = false;
      if (item.food) {
        picked = { ...item.food };
        grams = String(item.grams ?? 100);
        render();
        focusSoon('#fpGrams');
      } else {
        mode = 'manual';
        render();
        focusSoon('#ffName');
      }
      return;
    }

    if (btn.dataset.del) {
      const data = loadFood();
      const item = data.entries.find(x => x.id === btn.dataset.del);
      if (!item) return;
      if (pendingDel !== item.id) { pendingDel = item.id; render(); return; }
      pendingDel = null;
      data.entries = data.entries.filter(x => x.id !== item.id);
      saveFood(data);
      if (editingId === item.id) resetForm();
      render();
      return;
    }

    const act = btn.dataset.act;
    if (act === 'goals') { goalsOpen = !goalsOpen; render(); return; }
    if (act === 'closeMenu') { menuOpen = false; goalsOpen = false; render(); return; }
    if (act === 'openMenuGoals') { menuOpen = true; goalsOpen = false; render(); return; }
    if (act === 'targets') {
      openTargets({
        isAuto: () => effectiveGoals(loadFood().goals || {}).auto,
        onUse: () => { const d = loadFood(); d.goals = { ...d.goals, auto: true }; saveFood(d); },
        onClose: render
      });
      return;
    }
    if (act === 'cancelEdit') { resetForm(); render(); return; }
    if (act === 'unpick') { picked = null; grams = ''; render(); focusSoon('#fsQuery'); return; }
    if (act === 'toManual') { menuOpen = false; mode = 'manual'; picked = null; render(); focusSoon('#ffName'); return; }
    if (act === 'toSearch') { mode = 'search'; render(); focusSoon('#fsQuery'); return; }
    if (act === 'usda') { runUsda(); return; }
    if (act === 'otherMeal') { mealOther = true; updateMealRow(); focusSoon('#fmOther'); return; }
    if (act === 'otherCancel') { mealOther = false; updateMealRow(); return; }
    if (act === 'otherOk') {
      const v = cleanMeal(content.querySelector('#fmOther')?.value);
      if (v) meal = mealOf({ meal: v });
      mealOther = false;
      updateMealRow();
      return;
    }
    if (act === 'savedEdit') { savedEdit = !savedEdit; render(); return; }
    if (act === 'saveMealCancel') { savingMeal = null; render(); return; }
    if (act === 'saveMealOk') { saveMealTemplate(btn.dataset.mealName); return; }
    if (act === 'health') { sendToHealth(); return; }
    if (act === 'healthUndo') { undoHealth(); return; }

    if (act === 'saveGoals') {
      const data = loadFood();
      const p = parseNum(content.querySelector('#fgProt').value);
      const k = parseNum(content.querySelector('#fgKcal').value);
      const newP = p && p > 0 ? p : null, newK = k && k > 0 ? Math.round(k) : null;
      // Si las metas eran las calculadas y no se cambiaron, siguen en automático
      const eff = effectiveGoals(data.goals || {});
      const keepAuto = eff.auto && newP === eff.protein_g && newK === eff.kcal;
      data.goals = { protein_g: newP, kcal: newK, auto: keepAuto };
      saveFood(data);
      setUsdaKey(content.querySelector('#fgUsda').value);
      goalsOpen = false;
      menuOpen = false;
      render();
      return;
    }

    if (act === 'save') saveEntry();
  };

  function delKeyOf(btn) {
    if (btn.dataset.del) return btn.dataset.del;
    if (btn.dataset.delTpl) return 'tpl:' + btn.dataset.delTpl;
    if (btn.dataset.delMeal) return 'meal:' + btn.dataset.delMeal.toLowerCase();
    return null;
  }

  // Guarda los alimentos de un tiempo del día en "Mis comidas".
  // Si ya hay una con el mismo nombre, se reemplaza.
  function saveMealTemplate(groupName) {
    const data = loadFood();
    const key = String(groupName || '').toLowerCase();
    const items = data.entries
      .filter(e => e.date === day && mealOf(e).toLowerCase() === key)
      .sort((a, b) => (a.created_at || 0) - (b.created_at || 0))
      .map(itemCopy);
    if (!items.length) { savingMeal = null; render(); return; }
    const name = (content.querySelector('#fsmName')?.value || '').trim().replace(/\s+/g, ' ').slice(0, 40) || groupName;
    const tpl = { id: newId(), name, items, created_at: Date.now() };
    const others = data.saved.filter(t => t.name.toLowerCase() !== name.toLowerCase());
    data.saved = [tpl, ...others].slice(0, 20);
    saveFood(data);
    savingMeal = null;
    render();
  }

  function saveEntry() {
    const data = loadFood();
    let row;

    if (mode !== 'manual' && picked) {
      const gm = parseNum(grams);
      if (!gm || gm <= 0) { showError('Poné cuántos gramos comiste.'); return; }
      const m = macrosFor(picked, gm);
      const food = { id: picked.id, n: picked.n, p: picked.p, c: picked.c, f: picked.f, kcal: picked.kcal,
        src: picked.src || BUILTIN_SOURCE, ...(picked.u ? { u: picked.u } : {}), ...(picked.note ? { note: picked.note } : {}) };
      row = { name: picked.n, grams: Math.round(gm * 10) / 10, ...m, food };
    } else if (mode === 'manual') {
      const name = content.querySelector('#ffName').value.trim();
      const prot = parseNum(content.querySelector('#ffProt').value);
      const kcal = parseNum(content.querySelector('#ffKcal').value);
      if (!name && prot == null && kcal == null) { showError('Escribí qué comiste o sus números.'); return; }
      if ((prot != null && prot < 0) || (kcal != null && kcal < 0)) { showError('Los números no pueden ser negativos.'); return; }
      row = { name: name || 'Comida', protein_g: prot ?? 0, kcal: kcal != null ? Math.round(kcal) : 0,
        grams: null, carbs_g: null, fat_g: null, food: null };
    } else {
      return;
    }

    row.meal = cleanMeal(meal) || guessMeal(Date.now());

    if (editingId) {
      const idx = data.entries.findIndex(x => x.id === editingId);
      if (idx >= 0) data.entries[idx] = { ...data.entries[idx], ...row };
    } else {
      data.entries.push({ id: newId(), date: day, ...row, created_at: Date.now() });
    }
    saveFood(data);
    resetForm();
    render();
  }

  // Enter = buscar en USDA (en el buscador) o Añadir / Guardar
  content.addEventListener('keydown', (e) => {
    if (e.key !== 'Enter') return;
    if (e.target.id === 'fsQuery') {
      e.preventDefault();
      if (query.trim()) runUsda();
      return;
    }
    if (e.target.id === 'fmOther') { e.preventDefault(); content.querySelector('[data-act="otherOk"]')?.click(); return; }
    if (e.target.id === 'fsmName') { e.preventDefault(); content.querySelector('[data-act="saveMealOk"]')?.click(); return; }
    if (!e.target.closest('#foodForm')) return;
    e.preventDefault();
    content.querySelector('[data-act="save"]')?.click();
  });

  render();
  if (opts.focus === 'search') focusSoon('#fsQuery');
}
