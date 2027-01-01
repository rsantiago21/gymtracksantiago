// =========================================================
// js/features/food/plan.js
// Plan de comida (Santiago, 31 dic): comidas de cada día que llegan a tus calorías
// y proteína. La app pregunta cuántas comidas y qué no comés, o lee un plan
// pegado como texto (plan-text.js). Cada comida se cambia o se anota con un toque.
//
// Vive solo en este teléfono, como el resto de la comida, y va en la copia de
// seguridad. Las cuentas están en plan-data.js.
// =========================================================
import { icon } from '../../core/icons.js';
import { esc, parseNum, todayLocalISO } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { FOODS, searchFoods, unitOf } from './foods.js';
import { computeTargets, cutText, effectiveGoals, openTargets } from './targets.js';
import { MEALS, amountText, dateLabel, fmtNum, loadFood, mealOf, mealWord, newId, notifyFood, sameMeal, saveFood, shiftDate } from './data.js';
import { AVOID, PLAN_MEALS, avoidWords, buildDay, dayNumber, nextDish, planGoal, sums } from './plan-data.js';
import { chooseFood, dayTitle, foodIndex, planItem, readMealPlan, textDay } from './plan-text.js';

const KEY = 'gymtrack_mealplan_v1', DRAFT = 'gymtrack_plan_comida_texto', AHEAD = 6;
const big = n => Math.round(+n || 0).toLocaleString('es-CR');

// ---------- Guardado ----------
// { kind: 'auto' | 'text', meals, avoid, words, easy, swaps: { día: { comida: plato } },
//   text: { start, days: [{ on, label, meals: [{ name, items }] }] } }
const storageKey = () => `${KEY}:${state.session?.user?.id || 'local'}`;
export function loadPlan() {
  try { const p = JSON.parse(localStorage.getItem(storageKey()) || 'null'); return p && (p.kind === 'auto' || p.kind === 'text') ? p : null; } catch { return null; }
}
export function savePlan(p) {
  // Los cambios de plato de días que ya pasaron no hacen falta
  const today = todayLocalISO();
  if (p?.swaps) p = { ...p, swaps: Object.fromEntries(Object.entries(p.swaps).filter(([d]) => d >= today)) };
  localStorage.setItem(storageKey(), JSON.stringify(p));
}

// ---------- El plan de un día ----------
// { meals: [{ name, title, items, kcal, protein_g, done, options }], eaten, goal, kcal, protein_g } o { missing } o null
export function planDay(day = todayLocalISO(), plan = loadPlan()) {
  if (!plan) return null;
  const data = loadFood(), today = todayLocalISO();
  const logged = data.entries.filter(e => e.date === day);
  const eaten = { names: [...new Set(logged.map(mealOf))], ...sums(logged) };
  const targets = computeTargets({ day }), goal = planGoal(effectiveGoals(data.goals || {}, day), targets);
  let out;
  if (plan.kind === 'text') {
    const d = textDay(plan.text, day, dayNumber);
    const meals = (d?.meals || []).map(m => ({ ...m, title: '', options: 0, done: eaten.names.some(n => sameMeal(n, m.name)), ...sums(m.items) }));
    out = { meals, ...sums(meals.filter(m => !m.done).flatMap(m => m.items)), empty: !meals.length };
  } else {
    if (!goal) return { missing: targets.missing, meals: [] };
    out = buildDay(day, plan, goal, plan.swaps?.[day], day <= today ? eaten : null);
  }
  return { ...out, eaten, goal, targets, total: { kcal: out.kcal + eaten.kcal, protein_g: Math.round((out.protein_g + eaten.protein_g) * 10) / 10 } };
}

const titleOf = m => m.title || m.items.map(i => i.name.split(',')[0]).join(', ');

// La comida que toca ahora: la de esta hora si falta, la que sigue, o la última que faltó.
export function nextPlanned(d, now = new Date()) {
  const h = now.getHours() + now.getMinutes() / 60;
  const known = { ...Object.fromEntries(MEALS.map(m => [m.name, m.at])), 'Media mañana': 10.5 };
  let at = 0;
  const open = d.meals.map(m => ({ m, at: at = known[m.name] ?? at + 0.1 })).filter(x => !x.m.done && x.m.items.length);
  return (open.find(x => x.at >= h - 2.5) || open.at(-1))?.m || null;
}

// Anota una comida del plan en el día de hoy. Devuelve los ids, para deshacer.
function logMeal(m) {
  const data = loadFood(), now = Date.now(), day = todayLocalISO();
  const rows = m.items.map((i, n) => ({
    id: newId(), date: day, name: i.name, grams: i.grams ?? null, protein_g: i.protein_g, kcal: i.kcal, carbs_g: i.carbs_g ?? null, fat_g: i.fat_g ?? null,
    food: i.food ? foodCopy(i.food) : null, ...('qty' in i ? { qty: i.qty } : {}), meal: m.name, created_at: now + n
  }));
  data.entries.push(...rows);
  saveFood(data);
  return rows.map(r => r.id);
}
const foodCopy = ({ id, n, p, c, f, kcal, src, u, note }) => ({ id, n, p, c, f, kcal, src: src || 'USDA FoodData Central (SR Legacy), redondeado', ...(u ? { u } : {}), ...(note ? { note } : {}) });

let added = null;            // lo último anotado desde el plan: { ids, name, day }
function addFromPlan(name) {
  // Un segundo toque muy seguido caería sobre la comida que sigue: se ignora
  if (added && Date.now() - added.at < 800) return;
  const d = planDay(), m = d?.meals.find(x => x.name === name);
  if (!m || m.done || !m.items.length) return;
  try { added = { ids: logMeal(m), name: m.name, day: todayLocalISO(), at: Date.now() }; } catch { window.alert('No se pudo guardar en el teléfono. Puede que no quede espacio.'); return; }
  notifyFood();
}
function undoAdd() {
  if (!added) return;
  const data = loadFood(), ids = new Set(added.ids);
  data.entries = data.entries.filter(e => !ids.has(e.id));
  saveFood(data);
  added = null;
  notifyFood();
}
const undoHtml = () => `<p class="mp-added" role="status">${icon('check', 16)}<span>Quedó anotado: ${esc(mealWord(added.name))}.</span><button type="button" class="fm-link" data-mp="undo">Deshacer</button></p>`;
const addedStill = () => added?.day === todayLocalISO() && loadFood().entries.some(e => e.id === added.ids[0]);

// ---------- La tarjeta dentro de Comida ----------
export function planCardHtml() {
  const plan = loadPlan();
  if (!plan) {
    return `<button type="button" class="mp-card mp-new" data-mp="open"><span><b>Plan de comida</b><small>Comidas para cada día que llegan a tu meta</small></span><i>${icon('right', 18)}</i></button>`;
  }
  const d = planDay(), m = d.missing ? null : nextPlanned(d);
  const sub = d.missing ? 'Faltan datos para tu meta' : m ? `${titleOf(m)} · ${big(m.kcal)} kcal` : d.empty ? 'Nada para hoy' : 'Ya anotaste todo lo de hoy';
  return `
    ${addedStill() ? undoHtml() : ''}
    <div class="mp-card">
      <button type="button" class="mp-card-open" data-mp="open"><span><b>${m ? `Plan: ${esc(mealWord(m.name))}` : 'Plan de comida'}</b><small>${esc(sub)}</small></span></button>
      ${m ? `<button type="button" class="fd-edit glass" data-mp="add" data-name="${esc(m.name)}" aria-label="Añadir ${esc(mealWord(m.name))} del plan">Añadir</button>` : `<i>${icon('right', 18)}</i>`}
    </div>`;
}
// Devuelve true si el toque era de la tarjeta. redraw: volver a pintar donde está.
export function planCardTap(btn, redraw) {
  const act = btn.dataset.mp;
  if (!act) return false;
  if (act === 'open') openMealPlan({ onClose: redraw });
  else { if (act === 'add') addFromPlan(btn.dataset.name); else if (act === 'undo') undoAdd(); redraw(); }
  return true;
}

// ---------- La ventana ----------
export function openMealPlan({ onClose } = {}) {
  document.getElementById('mealPlanModal')?.remove();
  let plan = loadPlan(), day = todayLocalISO();
  let view = plan ? 'day' : 'start';
  let ask = { meals: plan?.meals || 4, avoid: [...(plan?.avoid || [])], words: plan?.words || '', easy: !!plan?.easy };
  let review = null;          // lo leído de un texto, para revisar
  let pick = null;            // alimento que se está eligiendo: { item, q, hand }
  let error = '';

  const modal = document.createElement('div');
  modal.className = 'measure-modal food-modal mp-modal';
  modal.id = 'mealPlanModal';
  modal.innerHTML = `
    <div class="measure-modal-box food-box">
      <div class="panel-head food-head"><h2>Plan de comida</h2><button class="close" type="button" data-close aria-label="Cerrar">×</button></div>
      <div id="mpBody"></div>
    </div>`;
  document.body.appendChild(modal);
  const body = modal.querySelector('#mpBody'), box = modal.querySelector('.food-box');
  const close = () => { modal.remove(); added = null; onClose?.(); };
  modal.querySelector('[data-close]').onclick = close;
  modal.onclick = e => { if (e.target === modal) close(); };
  const go = v => { view = v; error = ''; pick = null; render(); box.scrollTop = 0; };
  const backTo = v => `<button type="button" class="food-link food-back" data-go="${v}">‹ Volver</button>`;

  function startHtml() {
    return `
      ${plan ? backTo('day') : ''}
      <p class="mp-lead">¿Cómo querés armarlo?</p>
      <button type="button" class="mp-way" data-go="ask"><b>Según mi meta</b><small>La app elige las comidas y las cantidades</small></button>
      <button type="button" class="mp-way" data-go="text"><b>Pegar un plan</b><small>Un texto con los días, las comidas y los alimentos</small></button>`;
  }

  // ---------- Preguntas ----------
  function goalHtml() {
    const goals = effectiveGoals(loadFood().goals || {}), t = computeTargets(), g = planGoal(goals, t);
    if (!g) return `<div class="mp-goal"><span><b>Falta tu meta</b><small>${esc(t.missing.join(', '))}</small></span><button type="button" class="fd-edit glass" data-act="targets">Completar</button></div>`;
    return `<div class="mp-goal"><span><b>${big(g.kcal)} kcal · ${big(g.protein_g)} g proteína</b><small>${goals.auto ? esc(cutText(t) || `Tu meta: ${t.goal.short}`) : 'Tu meta, puesta a mano'}</small></span><button type="button" class="fd-edit glass" data-act="targets">Cambiar</button></div>`;
  }
  function askHtml() {
    const pill = (on, attr, label) => `<button type="button" class="mp-pill${on ? ' on' : ''}" ${attr} aria-pressed="${on}">${esc(label)}</button>`;
    return `
      ${backTo('start')}
      ${goalHtml()}
      <h3 class="mp-q">¿Cuántas comidas hacés al día?</h3>
      <div class="mp-pills mp-row" role="group">${Object.keys(PLAN_MEALS).map(n => pill(ask.meals === +n, `data-meals="${n}"`, n)).join('')}</div>
      <h3 class="mp-q">¿Qué no comés?</h3>
      <div class="mp-pills" role="group">${AVOID.map(a => pill(ask.avoid.includes(a.id), `data-avoid="${a.id}"`, a.label)).join('')}</div>
      <input id="mpWords" class="input" type="text" maxlength="200" placeholder="Otros: aguacate, tomate…" autocomplete="off" aria-label="Otros alimentos que no comés" value="${esc(ask.words)}">
      <p class="mp-hint" id="mpWordsNote" role="status"></p>
      <h3 class="mp-q">¿Cómo comés estos días?</h3>
      <div class="mp-pills mp-row" role="group">${pill(!ask.easy, 'data-easy="0"', 'Cocino')}${pill(ask.easy, 'data-easy="1"', 'Ando fuera')}</div>
      ${error ? `<p class="fm-error" role="alert">${esc(error)}</p>` : ''}
      <button type="button" class="primary mp-main" data-act="make">Ver mi plan</button>
      <p class="muted mp-hint">Si tenés una alergia, revisá cada comida antes de comerla.</p>`;
  }
  // Qué se saca con lo escrito, o que no está en la lista
  function wordsNote() {
    const el = body.querySelector('#mpWordsNote');
    if (!el) return;
    const list = avoidWords(ask.words), lost = list.filter(w => !w.foods.length).map(w => `«${w.text}»`), out = [...new Set(list.flatMap(w => w.foods.map(f => f.n.split(',')[0])))];
    el.textContent = [out.length ? `No se usa: ${out.slice(0, 6).join(', ')}${out.length > 6 ? ` y ${out.length - 6} más` : ''}.` : '', lost.length ? `${lost.join(', ')} no está en los alimentos de la app.` : ''].filter(Boolean).join(' ');
  }

  // ---------- Un día ----------
  function dayHtml() {
    const today = todayLocalISO(), isToday = day === today, d = planDay(day, plan);
    const nav = `
      <div class="food-daynav">
        <button type="button" class="food-navbtn" data-day="-1" aria-label="Día anterior" ${isToday ? 'disabled' : ''}>‹</button>
        <button type="button" class="food-daylabel" data-day="today">${esc(day === shiftDate(today, 1) ? 'Mañana' : dateLabel(day))}</button>
        <button type="button" class="food-navbtn" data-day="1" aria-label="Día siguiente" ${day >= shiftDate(today, AHEAD) ? 'disabled' : ''}>›</button>
      </div>`;
    const foot = '<button type="button" class="food-link food-center mp-change" data-go="start">Cambiar el plan</button>';
    if (d.missing) return `${nav}${goalHtml()}${foot}`;
    if (d.empty) return `${nav}<p class="mp-empty">${plan.kind === 'text' ? 'Tu plan no tiene comidas para este día.' : 'Con todo lo que no comés no alcanza para armar un plan.'}</p>${foot}`;
    const bar = (label, v, goal, unit) => `
      <div class="food-sum-item">
        <div class="food-sum-top"><b>${big(v)}</b><span class="muted">${goal ? ` / ${big(goal)}` : ''} ${unit}</span></div>
        ${goal ? `<div class="food-bar"><span style="width:${Math.min(100, Math.round(v / goal * 100))}%"></span></div>` : ''}
        <small class="muted">${label}</small>
      </div>`;
    const t = d.targets, auto = effectiveGoals(loadFood().goals || {}, day).auto;
    const notes = [
      auto && t.ok && cutText(t),
      d.goal?.raised && `Tu meta a mano está por debajo de tu gasto en reposo: el plan usa ${big(d.goal.kcal)} kcal.`,
      plan.kind === 'auto' && d.total.kcal < d.goal.kcal * 0.93 && `Con ${plan.meals} comidas el plan no llega a tus calorías. Probá con más comidas al día.`,
      plan.kind === 'auto' && d.total.protein_g < d.goal.protein_g * 0.9 && 'Con lo que comés, el plan se queda corto de proteína.'
    ].filter(Boolean).map(x => `<p class="muted mp-hint">${esc(x)}</p>`).join('');
    return `
      ${nav}
      <div class="food-sum">${bar(isToday && d.eaten.names.length ? 'proteína, con lo anotado' : 'proteína del plan', d.total.protein_g, d.goal?.protein_g, 'g')}${bar(isToday && d.eaten.names.length ? 'calorías, con lo anotado' : 'calorías del plan', d.total.kcal, d.goal?.kcal, 'kcal')}</div>
      ${notes}
      ${addedStill() ? undoHtml() : ''}
      <div class="mp-meals">${d.meals.map(m => mealHtml(m, isToday)).join('')}</div>
      ${foot}
      <p class="muted mp-hint mp-end">Son estimaciones, no una indicación médica.</p>`;
  }
  function mealHtml(m, isToday) {
    if (m.done) {
      const had = loadFood().entries.filter(e => e.date === day && sameMeal(mealOf(e), m.name));
      return `<div class="mp-meal done"><div class="mp-meal-head"><span><b>${esc(m.name)}</b><small>${icon('check', 14)} Anotado: ${esc(had.map(e => e.name.split(',')[0]).join(', '))}</small></span></div></div>`;
    }
    return `
      <div class="mp-meal">
        <div class="mp-meal-head">
          <span><b>${esc(m.name)}</b><small>${m.title ? `${esc(m.title)} · ` : ''}${big(m.kcal)} kcal · ${big(m.protein_g)} g proteína</small></span>
          ${isToday && m.items.length ? `<button type="button" class="fd-edit glass" data-add="${esc(m.name)}" aria-label="Añadir ${esc(mealWord(m.name))} a lo de hoy">Añadir</button>` : ''}
        </div>
        ${m.items.map(i => `<span class="fd-food"><span>${esc(i.name)}</span><small>${esc(foodAmount(i))}</small></span>`).join('')}
        ${m.options > 1 ? `<button type="button" class="fm-link mp-swap" data-swap="${esc(m.name)}">${icon('swap', 15)} Cambiar</button>` : ''}
      </div>`;
  }
  const foodAmount = i => { const a = amountText(i); return i.qty && a ? `${a} · ${fmtNum(i.grams)} g` : a || `${big(i.kcal)} kcal`; };

  // ---------- Pegar un plan ----------
  function textHtml() {
    return `
      ${backTo('start')}
      <p class="muted mp-hint">Un alimento por renglón o separados por comas, con su cantidad.</p>
      <textarea id="mpText" class="input" rows="11" maxlength="12000" autocomplete="off" autocorrect="off" spellcheck="false" aria-label="Texto del plan de comida"
        placeholder="Lunes a viernes&#10;Desayuno: 3 huevos, 2 tortillas, 1 banano&#10;Almuerzo: 180 g de pollo, 200 g de arroz&#10;Cena: 150 g de atún, 2 rebanadas de pan&#10;&#10;Sábado y domingo&#10;…"></textarea>
      ${error ? `<p class="fm-error" role="alert">${esc(error)}</p>` : ''}
      <button type="button" class="primary mp-main" data-act="read">Pasar al plan</button>`;
  }
  const itemsOf = r => r.days.flatMap(d => d.meals).flatMap(m => m.items);
  const ready = i => i.hand || (i.food && i.grams > 0);
  function reviewHtml() {
    const all = itemsOf(review), left = all.filter(i => !ready(i)).length;
    const row = i => {
      if (pick?.item === i) return pickHtml(i);
      const at = all.indexOf(i), name = i.hand ? i.text : i.food?.n;
      const why = !name ? 'No lo encontré: elegí cuál es' : i.hand ? `${big(i.kcal)} kcal · ${fmtNum(i.protein_g)} g proteína` : !(i.grams > 0) ? 'Falta el peso' : !i.sure ? '¿Es este?' : i.about ? 'Peso aproximado' : '';
      return `
        <div class="mp-item${ready(i) ? '' : ' bad'}">
          <button type="button" class="mp-item-name" data-pick="${at}"><b>${esc(name || i.text)}</b><small>${name && !i.hand && esc(i.text).toLowerCase() !== esc(name).toLowerCase() ? `«${esc(i.text)}»` : ''}${why ? `${name && !i.hand ? ' · ' : ''}<em>${esc(why)}</em>` : ''}</small></button>
          ${i.food && !i.hand ? `<label class="fm-g"><input data-grams="${at}" type="text" inputmode="decimal" data-numeric="decimal" autocomplete="off" placeholder="0" value="${i.grams > 0 ? esc(fmtNum(i.grams)) : ''}" aria-label="Gramos de ${esc(name)}"><span>g</span></label>` : ''}
          <button type="button" class="fm-x" data-rm="${at}" aria-label="Quitar ${esc(i.text)}">${icon('close', 18)}</button>
        </div>`;
    };
    return `
      ${backTo('text')}
      <p class="mp-lead" id="mpLeft">${leftText(left, all.length)}</p>
      ${review.days.map(d => {
        const s = sums(d.meals.flatMap(m => m.items).filter(ready).map(asItem));
        return `<section class="mp-day"><h3>${esc(dayTitle(d))} <small>${big(s.kcal)} kcal · ${big(s.protein_g)} g proteína</small></h3>
          ${d.meals.map(m => `<h4>${esc(m.name)}</h4>${m.items.map(row).join('')}`).join('')}</section>`;
      }).join('')}
      <button type="button" class="primary mp-main" data-act="use" ${left || !all.length ? 'disabled' : ''}>Usar este plan</button>`;
  }
  const leftText = (left, n) => !left ? 'Todo listo. Dale una mirada y usalo.'
    : left === 1 ? `Falta revisar 1 de ${n} alimentos. Está marcado.` : `Faltan revisar ${left} de ${n} alimentos. Están marcados.`;
  const asItem = i => i.hand ? { name: i.text, food: null, grams: null, kcal: i.kcal, protein_g: i.protein_g, carbs_g: null, fat_g: null } : planItem(i);
  function pickHtml(i) {
    if (pick.hand) {
      return `
        <div class="mp-pick"><b>${esc(i.text)}</b>
          <div class="fm-two">
            <label>Proteína (g)<input id="mpHandP" class="input" type="text" inputmode="decimal" data-numeric="decimal" placeholder="0"></label>
            <label>Calorías (kcal)<input id="mpHandK" class="input" type="text" inputmode="numeric" data-numeric="integer" placeholder="0"></label>
          </div>
          <div class="fm-two"><button type="button" class="secondary" data-act="pickOff">Cancelar</button><button type="button" class="primary" data-act="hand">Listo</button></div>
        </div>`;
    }
    return `
      <div class="mp-pick"><small class="muted">«${esc(i.text)}»</small>
        <label class="fm-search mp-search">${icon('search', 18)}<input id="mpQuery" type="search" placeholder="Buscar el alimento" autocomplete="off" aria-label="Buscar el alimento" value="${esc(pick.q)}"></label>
        <div id="mpFound">${foundHtml()}</div>
        <div class="mp-pick-end"><button type="button" class="fm-link" data-act="byHand">Poner sus números</button><button type="button" class="fm-link" data-act="pickOff">Cancelar</button></div>
      </div>`;
  }
  const foundHtml = () => searchFoods(pick.q, 6, loadFood().foods).map(f => `<button type="button" class="fm-quick" data-food="${esc(f.id)}"><span><b>${esc(f.n)}</b><small>${fmtNum(f.p)} g proteína · ${fmtNum(f.kcal)} kcal por 100 g</small></span></button>`).join('')
    || (pick.q.trim() ? '<p class="fm-hint">No está en la lista.</p>' : '');

  // El mismo texto sin resolver se arregla de una vez en todos los días
  function resolve(item, change) {
    const key = item.text.toLowerCase();
    itemsOf(review).forEach(i => { if (i === item || (i.text.toLowerCase() === key && !ready(i))) Object.assign(i, change(i)); });
    pick = null;
    render();
  }

  function render() {
    body.innerHTML = { start: startHtml, ask: askHtml, day: dayHtml, text: textHtml, review: reviewHtml }[view]();
    if (view === 'ask') wordsNote();
    if (view === 'text') body.querySelector('#mpText').value = draft();
  }
  const draft = v => { try { if (v === undefined) return localStorage.getItem(DRAFT) || ''; if (v) localStorage.setItem(DRAFT, v); else localStorage.removeItem(DRAFT); } catch {} return ''; };
  function store(next) {
    try { savePlan(next); } catch { error = 'No se pudo guardar en el teléfono. Puede que no quede espacio.'; render(); return; }
    plan = loadPlan(); day = todayLocalISO();
    go('day');
    notifyFood();
  }

  body.oninput = e => {
    const t = e.target;
    if (t.id === 'mpWords') { ask.words = t.value; wordsNote(); }
    else if (t.id === 'mpText') draft(t.value);
    else if (t.id === 'mpQuery') { pick.q = t.value; body.querySelector('#mpFound').innerHTML = foundHtml(); }
    else if (t.dataset.grams) {
      const all = itemsOf(review), i = all[+t.dataset.grams], g = parseNum(t.value);
      i.grams = g > 0 ? Math.min(5000, g) : null; i.qty = null; i.about = false; i.sure = true;
      const left = all.filter(x => !ready(x)).length;
      t.closest('.mp-item').classList.toggle('bad', !ready(i));
      body.querySelector('#mpLeft').textContent = leftText(left, all.length);
      body.querySelector('[data-act="use"]').disabled = !!left;
    }
  };
  body.addEventListener('change', e => { if (e.target.dataset.grams) render(); });
  body.onclick = e => {
    const btn = e.target.closest('button');
    if (!btn) return;
    const d = btn.dataset;
    if (d.go) { go(d.go); return; }
    if (d.mp === 'undo') { undoAdd(); render(); return; }
    if (d.day) {
      const today = todayLocalISO();
      day = d.day === 'today' ? today : shiftDate(day, +d.day);
      if (day < today) day = today;
      render(); return;
    }
    if (d.add) { addFromPlan(d.add); render(); return; }
    if (d.swap) {
      const next = nextDish(day, plan, plan.swaps?.[day], d.swap);
      if (next) { plan = { ...plan, swaps: { ...plan.swaps, [day]: { ...plan.swaps?.[day], [d.swap]: next } } }; savePlan(plan); render(); notifyFood(); }
      return;
    }
    const redraw = () => { const y = box.scrollTop; render(); box.scrollTop = y; };
    if (d.meals) { ask.meals = +d.meals; redraw(); return; }
    if (d.avoid) { ask.avoid = ask.avoid.includes(d.avoid) ? ask.avoid.filter(x => x !== d.avoid) : [...ask.avoid, d.avoid]; redraw(); return; }
    if (d.easy) { ask.easy = d.easy === '1'; redraw(); return; }
    if (d.pick) { const item = itemsOf(review)[+d.pick]; pick = { item, q: item.food ? '' : item.text.replace(/[\d.,/]+\s*(g|gr|ml|kg)?\b/gi, '').trim(), hand: false }; redraw(); body.querySelector('#mpQuery')?.focus({ preventScroll: true }); return; }
    if (d.food) { const f = FOODS.find(x => x.id === d.food) || searchFoods(pick.q, 6, loadFood().foods).find(x => x.id === d.food); if (f) resolve(pick.item, i => { const c = chooseFood(i.text, f); return { food: f, sure: true, grams: c.grams ?? i.grams, qty: c.qty, about: c.about, hand: false }; }); return; }
    if (d.rm) {
      const item = itemsOf(review)[+d.rm];
      review.days.forEach(x => { x.meals.forEach(m => { m.items = m.items.filter(i => i !== item); }); x.meals = x.meals.filter(m => m.items.length); });
      review.days = review.days.filter(x => x.meals.length);
      redraw(); return;
    }
    switch (d.act) {
      case 'targets':
        openTargets({
          isAuto: () => effectiveGoals(loadFood().goals || {}).auto,
          onUse: () => { const f = loadFood(); f.goals = { ...f.goals, auto: true }; saveFood(f); },
          onClose: () => { if (document.body.contains(modal)) render(); }
        });
        return;
      case 'make': {
        const goal = planGoal(effectiveGoals(loadFood().goals || {}), computeTargets());
        if (!goal) { error = 'Primero completá tu meta, arriba.'; render(); return; }
        const next = { ...(plan || {}), kind: 'auto', meals: ask.meals, avoid: ask.avoid, words: ask.words.trim(), easy: ask.easy, swaps: {} };
        if (buildDay(todayLocalISO(), next, goal).empty) { error = 'Con todo lo que no comés no alcanza para armar un plan.'; render(); return; }
        store(next); return;
      }
      case 'read': {
        const text = body.querySelector('#mpText').value;
        draft(text);
        const r = readMealPlan(text, foodIndex(loadFood().foods));
        if (!r.count) { error = text.trim() ? 'No encontré comidas ahí. Poné el nombre de cada una: Desayuno: 3 huevos.' : 'Pegá o escribí el plan primero.'; render(); return; }
        review = r; go('review'); return;
      }
      case 'byHand': pick.hand = true; render(); body.querySelector('#mpHandP')?.focus(); return;
      case 'pickOff': pick = null; redraw(); return;
      case 'hand': {
        const p = parseNum(body.querySelector('#mpHandP').value) || 0, k = Math.round(parseNum(body.querySelector('#mpHandK').value) || 0);
        if (!(p > 0 || k > 0)) return;
        resolve(pick.item, () => ({ hand: true, food: null, protein_g: p, kcal: k })); return;
      }
      case 'use': {
        const all = itemsOf(review);
        if (!all.length || !all.every(ready)) return;
        const days = review.days.map(x => ({ on: x.on, label: x.label, meals: x.meals.map(m => ({ name: m.name, items: m.items.map(asItem).map(i => i.food ? { ...i, food: foodCopy(i.food) } : i) })) }));
        draft('');
        store({ ...(plan || {}), kind: 'text', text: { start: todayLocalISO(), days } });
      }
    }
  };
  render();
}
