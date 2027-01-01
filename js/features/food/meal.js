// =========================================================
// js/features/food/meal.js
// Cada fila tiene un solo cuadro. En lo que se puede contar (huevo, tortilla,
// bistec…) un interruptor chico cambia entre peso y cantidad.
//
// Ventana "Añadir comida": arriba se elige el tiempo (Desayuno, Almuerzo…,
// Otra), se ponen todos los alimentos con sus gramos, cada uno en su fila, y
// se guardan juntos con un solo botón (Santiago, 30 dic).
//
//  - Nada queda anotado hasta tocar Guardar. Volver con cambios pregunta.
//  - Si el tiempo ya tenía alimentos, la misma ventana los trae para
//    cambiarles los gramos, quitarlos o pasarlos a otro tiempo.
//  - Mis comidas y Recientes agregan a la lista, no anotan.
//  - Mis productos: los que se agregaron con su etiqueta (product.js).
// =========================================================
import { icon } from '../../core/icons.js';
import { esc, parseNum, todayLocalISO } from '../../core/utils.js';
import { fitToKeyboard } from './sheet.js';
import { openProduct } from './product.js';
import { BUILTIN_SOURCE, foodById, macrosFor, searchFoods, unitOf } from './foods.js';
import { searchUsda } from './usda.js';
import {
  MEALS, amountText, cleanMeal, dateLabel, fmtNum, fmtQty, guessMeal, itemCopy, loadFood, mealOf, mealWord,
  newId, notifyFood, r1, recentFoods, sameMeal, saveFood
} from './data.js';

const OTHER = '__other';
const OTHER_NAME = 'Otra comida';   // si no se le pone nombre

// opts: meal (nombre; sin él se propone el de la hora), day, onSave,
//       add ({ entryId } o { savedId }: empieza con eso en la lista)
export function openMeal(opts = {}) {
  document.getElementById('mealModal')?.remove();

  const day = opts.day || todayLocalISO();
  let meal = opts.meal ? mealOf({ meal: opts.meal }) : guessMeal(Date.now());
  let other = false;             // un tiempo con nombre propio
  let otherName = '';
  let query = '';
  let usda = { state: 'idle', query: '', foods: [], error: '' };
  let usdaAbort = null;
  let openKey = null;            // fila con las opciones a la vista
  let undo = null;               // última fila quitada o pasada: { key, text, back() }
  let quickTab = 'recent';       // 'recent' | 'saved' | 'own'
  let savedEdit = false;         // borrar en "Mis comidas", o cambiar productos
  let pendingDel = null;         // primer toque para borrar una comida guardada
  let naming = false;            // poniéndole nombre para "Mis comidas"
  let note = '';                 // aviso corto bajo la lista
  let lastAdd = 0;

  // Todo lo del día entra acá; se muestra solo lo del tiempo elegido.
  // meal null = alimento nuevo: va al tiempo elegido al guardar.
  const items = loadFood().entries
    .filter(e => e.date === day)
    .sort((a, b) => (a.created_at || 0) - (b.created_at || 0))
    .map(e => makeItem(e, { id: e.id, meal: mealOf(e) }));

  // Editando un tiempo que ya tiene alimentos, el nombre queda fijo (cada
  // alimento se puede pasar a otro tiempo desde su fila).
  const canSwitch = !(opts.meal && items.some(i => sameMeal(i.meal, meal)));

  function makeItem(src, extra = {}) {
    const c = itemCopy(src);
    return {
      key: extra.id || newId(), id: null, meal: null, touched: false, gone: false, ...c,
      name: String(c.name || ''),
      unit: unitOf(c.food), byQty: !!c.qty && !!unitOf(c.food),
      // Lo escrito en el cuadro: gramos, o cantidad si byQty
      amount: c.qty && unitOf(c.food) ? fmtQty(c.qty) : c.grams != null ? fmtNum(c.grams) : '',
      pText: src.protein_g != null ? fmtNum(c.protein_g) : '',
      kText: src.kcal != null ? fmtNum(c.kcal) : '',
      // Sin valores por 100 g pero con gramos: se calcula en proporción
      base: !c.food && c.grams > 0 ? { ...c } : null,
      ...extra
    };
  }

  const current = () => other ? cleanMeal(otherName) || OTHER_NAME : meal;
  const mine = i => i.meal == null || sameMeal(i.meal, current());
  const shown = () => items.filter(i => !i.gone && mine(i));
  const byGrams = i => !!(i.food || i.base);
  const blank = i => !byGrams(i) && !i.name.trim() && !i.pText && !i.kText;
  const dirty = () => items.some(i => i.id ? i.gone || i.touched : !i.gone && !blank(i));
  const word = () => mealWord(current());

  function recalc(i) {
    i.touched = true;
    if (!byGrams(i)) {
      i.protein_g = parseNum(i.pText) || 0;
      i.kcal = Math.round(parseNum(i.kText) || 0);
      return;
    }
    const n = Math.max(0, parseNum(i.amount) || 0);
    const g = i.byQty ? n * i.unit.g : n;
    i.grams = r1(g);
    if (i.unit) i.qty = i.byQty ? n : null;
    if (i.food) { Object.assign(i, macrosFor(i.food, g)); return; }
    const k = g / i.base.grams;
    i.protein_g = r1(i.base.protein_g * k);
    i.kcal = Math.round(i.base.kcal * k);
    i.carbs_g = i.base.carbs_g == null ? null : r1(i.base.carbs_g * k);
    i.fat_g = i.base.fat_g == null ? null : r1(i.base.fat_g * k);
  }

  // ---------- Ventana ----------
  const modal = document.createElement('div');
  modal.className = 'fm-modal';
  modal.id = 'mealModal';
  modal.innerHTML = `
    <div class="fm-box" role="dialog" aria-modal="true" aria-label="Alimentos de esta comida">
      <div class="fm-head">
        <button type="button" class="fm-back" data-act="back">${icon('back', 20)}<span>Volver</span></button>
        <div class="fm-title" id="fmTitle"></div>
        <span class="fm-day">${day !== todayLocalISO() ? esc(dateLabel(day)) : ''}</span>
      </div>
      <div class="fm-meals" id="fmMeals" role="group" aria-label="¿Qué comida es?"></div>
      <div id="fmOtherBox"></div>
      <label class="fm-search">
        ${icon('search', 18)}
        <input id="fmQuery" type="search" placeholder="Buscar: bistec, arroz, huevo…" autocomplete="off" enterkeyhint="search" aria-label="Buscar alimento">
        <button type="button" class="fm-cam" data-act="product" aria-label="Producto nuevo, foto de la etiqueta">${icon('camera', 21)}</button>
      </label>
      <div class="fm-body" id="fmBody"></div>
      <div class="fm-foot" id="fmFoot"></div>
      <div class="fm-ask" id="fmAsk" hidden></div>
    </div>`;
  const $m = sel => modal.querySelector(sel);

  const unfit = fitToKeyboard(modal);

  function close() {
    usdaAbort?.abort();
    // Cerrar el teclado antes de quitar la ventana: si no, el iPhone deja la
    // página corrida y los toques caen un poco más arriba de lo que se ve.
    document.activeElement?.blur?.();
    window.scrollTo(0, 0);
    unfit();
    modal.remove();
  }

  // ---------- Partes ----------
  function renderTitle() {
    $m('#fmTitle').innerHTML = `<b>${esc(canSwitch ? 'Añadir comida' : meal)}</b>`;
    if (!canSwitch) return;
    const names = MEALS.map(m => m.name);
    items.forEach(i => { if (i.id && !names.some(n => sameMeal(n, i.meal))) names.push(i.meal); });
    if (!names.some(n => sameMeal(n, meal))) names.push(meal);
    const chip = (v, label, on) => `<button type="button" class="${on ? 'on' : ''}" data-meal="${esc(v)}" aria-pressed="${on}">${esc(label)}</button>`;
    $m('#fmMeals').innerHTML = names.map(n => chip(n, n, !other && sameMeal(n, meal))).join('') + chip(OTHER, 'Otra', other);
    const box = $m('#fmOtherBox');
    if (other && !box.firstChild) {
      box.innerHTML = '<input id="fmOther" class="input fm-other" type="text" maxlength="30" placeholder="Nombre (opcional), ej. Pre-entreno" autocomplete="off" aria-label="Nombre de la comida">';
      box.firstChild.value = otherName;
    } else if (!other) box.innerHTML = '';
  }

  // Espacios fijos dentro de cada dato: si no cabe, corta entre datos
  const macrosText = i => [i.byQty ? `${fmtNum(i.grams)} g` : '', `${fmtNum(i.protein_g)} g proteína`, `${fmtNum(i.kcal)} kcal`]
    .filter(Boolean).map(t => t.replace(/ /g, '\u00a0')).join(' · ');

  function moreHtml(i) {
    const others = MEALS.map(m => m.name);
    items.forEach(x => { if (x.id && !others.some(n => sameMeal(n, x.meal))) others.push(x.meal); });
    const move = i.id ? `
      <label class="fm-move">Pasar a otro tiempo
        <select data-move="${esc(i.key)}" aria-label="Pasar ${esc(i.name)} a otro tiempo">
          <option value="">Elegir</option>
          ${others.filter(n => !sameMeal(n, current())).map(n => `<option value="${esc(n)}">${esc(n)}</option>`).join('')}
        </select></label>` : '';
    if (!byGrams(i)) {
      return `
        <input class="input" data-f="name" type="text" maxlength="80" placeholder="Nombre, ej. Batido de proteína" autocomplete="off" value="${esc(i.name)}" aria-label="Nombre">
        <div class="fm-two">
          <label>Proteína (g)<input class="input" data-f="pText" type="text" inputmode="decimal" data-numeric="decimal" placeholder="0" value="${esc(i.pText)}"></label>
          <label>Calorías (kcal)<input class="input" data-f="kText" type="text" inputmode="numeric" data-numeric="integer" placeholder="0" value="${esc(i.kText)}"></label>
        </div>${move}`;
    }
    const f = i.food;
    return `
      ${f ? `<small class="fm-src">Por 100 g: ${fmtNum(f.p)} g proteína · ${fmtNum(f.kcal)} kcal · ${fmtNum(f.c)} g carbos · ${fmtNum(f.f)} g grasa.
        ${f.u ? `${esc(f.u[0])} pesa cerca de ${fmtNum(f.u[1])} g. ` : ''}${f.note ? esc(f.note) + '. ' : ''}${esc(f.src || BUILTIN_SOURCE)}</small>` : ''}
      ${f && own().some(x => x.id === f.id) ? `<button type="button" class="fm-link fm-accent" data-edit-own="${esc(f.id)}">${icon('edit', 15)} Cambiar los datos del producto</button>` : ''}
      ${move}`;
  }

  function rowHtml(i) {
    const name = i.name.trim() || (byGrams(i) ? 'Alimento' : 'Alimento a mano');
    return `
      <div class="fm-row${i.key === openKey ? ' open' : ''}" data-key="${esc(i.key)}">
        <div class="fm-row-main">
          <button type="button" class="fm-name" data-toggle aria-expanded="${i.key === openKey}">
            <b data-name>${esc(name)}</b>
            <small data-macros>${macrosText(i)}</small>
          </button>
          ${byGrams(i)
            ? `<label class="fm-g${i.unit ? ' has-mode' : ''}"><input data-f="amount" type="text" inputmode="decimal" data-numeric="decimal" autocomplete="off" placeholder="0" value="${esc(i.amount)}" aria-label="${i.byQty ? 'Cantidad' : 'Gramos'} de ${esc(name)}">${i.unit ? '' : '<span>g</span>'}</label>${i.unit ? `
              <span class="fm-mode" role="group" aria-label="Peso o cantidad">
                <button type="button" class="${i.byQty ? '' : 'on'}" data-mode="g" aria-pressed="${!i.byQty}" aria-label="Por peso, en gramos">g</button>
                <button type="button" class="${i.byQty ? 'on' : ''}" data-mode="u" aria-pressed="${i.byQty}" aria-label="Por cantidad, ${esc(i.unit.many)}">${esc(i.unit.short)}</button>
              </span>` : ''}`
            : '<button type="button" class="fm-g fm-g-edit" data-toggle>Editar</button>'}
          <button type="button" class="fm-x" data-rm aria-label="Quitar ${esc(name)}">${icon('close', 18)}</button>
        </div>
        <div class="fm-more">${moreHtml(i)}</div>
      </div>`;
  }

  function listHtml() {
    const rows = items
      .filter(i => (undo?.key === i.key) || (!i.gone && mine(i)))
      .map(i => undo?.key === i.key
        ? `<div class="fm-undo"><span>${esc(undo.text)}</span><button type="button" class="fm-link" data-act="undo">Deshacer</button></div>`
        : rowHtml(i)).join('');
    const list = shown().filter(i => !blank(i));
    if (!rows) return '';
    let tools = '';
    if (naming && list.length) {
      tools = `
        <div class="fm-naming">
          <small>Nombre para repetirla otro día</small>
          <input id="fmTplName" class="input" type="text" maxlength="40" value="${esc(current() || '')}" placeholder="Nombre" autocomplete="off" aria-label="Nombre en Mis comidas">
          <div class="fm-two">
            <button type="button" class="secondary" data-act="tplCancel">Cancelar</button>
            <button type="button" class="primary" data-act="tplSave">Guardar</button>
          </div>
        </div>`;
    } else if (list.length) {
      tools = `
        <div class="fm-tools">
          <button type="button" class="fm-link" data-act="tplName">${icon('star', 15)} Guardar en Mis comidas</button>
          ${list.some(i => i.id) ? `<button type="button" class="fm-link fm-danger" data-act="wipe">Borrar ${esc(word())}</button>` : ''}
        </div>`;
    }
    return `<div class="fm-list">${rows}</div>${note ? `<p class="fm-note">${esc(note)}</p>` : ''}${tools}`;
  }

  function quickHtml() {
    const data = loadFood();
    const have = shown().map(i => i.name.trim().toLowerCase());
    const recent = recentFoods(data.entries, 12)
      .filter(e => !have.includes((e.name || '').trim().toLowerCase())).slice(0, 6);
    const saved = data.saved, mineOwn = data.foods;
    const tabs = [['recent', 'Repetir', recent], ['saved', 'Mis comidas', saved], ['own', 'Mis productos', mineOwn]].filter(t => t[2].length);
    const tab = tabs.some(t => t[0] === quickTab) ? quickTab : tabs[0]?.[0] || 'recent';
    const row = (attr, name, sub, right) => `
      <button type="button" class="fm-quick" ${attr}>
        <span><b>${esc(name)}</b><small>${esc(sub)}</small></span>${right}
      </button>`;
    const plus = `<span class="fm-plus" aria-hidden="true">${icon('plus', 20)}</span>`;
    let rows = '';
    if (tab === 'saved') {
      rows = saved.map(t => {
        const kcal = Math.round(t.items.reduce((s, x) => s + (+x.kcal || 0), 0));
        const sub = `${t.items.length} ${t.items.length === 1 ? 'alimento' : 'alimentos'} · ${kcal} kcal`;
        if (!savedEdit) return row(`data-saved="${esc(t.id)}"`, t.name, sub, plus);
        return row(`data-del-saved="${esc(t.id)}"`, t.name, sub,
          pendingDel === t.id ? '<span class="fm-danger">¿Borrar?</span>' : `<span class="fm-danger">${icon('close', 18)}</span>`);
      }).join('') + `<button type="button" class="fm-link fm-center" data-act="savedEdit">${savedEdit ? 'Listo' : 'Editar Mis comidas'}</button>`;
    } else if (tab === 'own') {
      rows = mineOwn.map(f => row(savedEdit ? `data-edit-own="${esc(f.id)}"` : `data-pick="${esc(f.id)}"`, f.n, per100(f),
        savedEdit ? `<span class="fm-plus">${icon('edit', 18)}</span>` : plus)).join('')
        + `<button type="button" class="fm-link fm-center" data-act="savedEdit">${savedEdit ? 'Listo' : 'Editar Mis productos'}</button>`;
    } else {
      rows = recent.map(e => row(`data-recent="${esc(e.id)}"`, e.name || 'Comida',
        [amountText(e), `${fmtNum(e.protein_g)} g proteína`, `${fmtNum(e.kcal)} kcal`].filter(Boolean).join(' · '), plus)).join('');
    }
    const head = tabs.length > 1 ? `
      <div class="seg fm-seg" role="group" aria-label="Repetir">${tabs.map(([id, label]) => `
        <button type="button" class="${tab === id ? 'on' : ''}" data-tab="${id}" aria-pressed="${tab === id}">${label}</button>`).join('')}
      </div>` : tabs.length ? `<h4>${tabs[0][1]}</h4>`
      : shown().length ? '' : '<p class="fm-hint">Buscá cada alimento, poné sus gramos y guardá todo junto.</p>';
    return `
      <div class="fm-quicks">${head}${rows}</div>
      ${newProductHtml()}
      <button type="button" class="fm-link fm-center" data-act="manual">Escribir un alimento a mano</button>`;
  }

  const own = () => loadFood().foods;
  const per100 = f => `${fmtNum(f.p)} g proteína · ${fmtNum(f.kcal)} kcal por 100 g`;
  const newProductHtml = () => `
      <button type="button" class="fm-link fm-accent fm-center" data-act="product">${icon('camera', 17)} Producto nuevo con su etiqueta</button>`;

  function resultsHtml() {
    const q = query.trim();
    const local = searchFoods(q, 20, own());
    const row = f => `
      <button type="button" class="fm-quick" data-pick="${esc(f.id)}">
        <span><b>${esc(f.n)}</b><small>${f.id.startsWith('propio-') ? 'Tuyo · ' : ''}${per100(f)}</small></span>
        <span class="fm-plus" aria-hidden="true">${icon('plus', 20)}</span>
      </button>`;
    let html = local.length ? local.map(row).join('') : '<p class="fm-hint">No está en la lista rápida.</p>';
    if (usda.state === 'idle' || usda.query !== q) {
      html += `<button type="button" class="fm-link fm-accent fm-center" data-act="usda">Buscar «${esc(q)}» en USDA (internet)</button>`;
    } else if (usda.state === 'loading') {
      html += '<p class="fm-hint">Buscando en USDA…</p>';
    } else if (usda.state === 'error') {
      html += `<p class="fm-hint fm-danger">${esc(usda.error)}</p>
        <button type="button" class="fm-link fm-accent fm-center" data-act="usda">Intentar de nuevo</button>`;
    } else {
      html += `<h4>USDA, buscado como “${esc(usda.en)}”</h4>`;
      html += usda.foods.length ? usda.foods.map(row).join('')
        : '<p class="fm-hint">USDA no encontró nada. Probá con otra palabra o en inglés.</p>';
    }
    return html + newProductHtml() + '<button type="button" class="fm-link fm-center" data-act="manual">¿No aparece? Escribilo a mano</button>';
  }

  // Escribiendo en una fila, la ventana muestra solo la lista y Guardar
  function markTyping() {
    const a = document.activeElement;
    $m('.fm-box').classList.toggle('typing', a?.tagName === 'INPUT' && !!a.closest('.fm-row'));
  }

  function renderBody() {
    const searching = !!query.trim();
    $m('.fm-box').classList.toggle('searching', searching);
    $m('#fmBody').innerHTML = searching ? resultsHtml() : listHtml() + quickHtml();
    markTyping();
  }

  function renderFoot(error = '') {
    const list = shown();
    const sum = k => list.reduce((s, i) => s + (+i[k] || 0), 0);
    const gone = items.some(i => i.gone && i.id && sameMeal(i.meal, current()));
    const wiped = !list.length && gone;
    $m('#fmFoot').innerHTML = `
      ${error ? `<p class="fm-error" role="alert">${esc(error)}</p>` : ''}
      <div class="fm-sum"><b>${fmtNum(sum('protein_g'))} g</b><small>proteína</small></div>
      <div class="fm-sum"><b>${fmtNum(sum('kcal'))}</b><small>kcal</small></div>
      <button type="button" class="${wiped ? 'secondary fm-danger' : 'primary'} fm-save" data-act="save"${dirty() ? '' : ' disabled'}>${wiped ? 'Borrar' : 'Guardar'} ${esc(other ? 'comida' : word())}</button>`;
  }

  function render() { renderBody(); renderFoot(); }

  // Solo los números de una fila (sin repintar, para no cerrar el teclado)
  function updateRow(i) {
    const row = rowOf(i.key);
    if (row) {
      row.querySelector('[data-macros]').textContent = macrosText(i);
      row.querySelector('[data-name]').textContent = i.name.trim() || 'Alimento a mano';
      row.classList.remove('bad');
    }
    renderFoot();
  }

  const rowOf = key => [...modal.querySelectorAll('.fm-row')].find(r => r.dataset.key === key);
  const itemOf = el => items.find(i => i.key === el.closest('.fm-row')?.dataset.key);

  function setOpen(key) {
    openKey = key;
    modal.querySelectorAll('.fm-row').forEach(r => {
      const on = r.dataset.key === key;
      r.classList.toggle('open', on);
      r.querySelector('.fm-name').setAttribute('aria-expanded', String(on));
    });
  }

  function flash(keys) {
    keys.forEach(k => rowOf(k)?.classList.add('new'));
    rowOf(keys[0])?.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
  }

  // ---------- Acciones ----------
  function clearSearch() {
    query = '';
    $m('#fmQuery').value = '';
    usdaAbort?.abort();
    usda = { state: 'idle', query: '', foods: [], error: '' };
  }

  function addItems(list, { focus = false } = {}) {
    undo = null; note = ''; naming = false;
    items.push(...list);
    lastAdd = Date.now();
    clearSearch();
    openKey = focus && !byGrams(list[0]) ? list[0].key : null;
    render();
    if (focus) {
      // En el mismo toque: si no, el iPhone no deja abrir el teclado
      const row = rowOf(list[0].key);
      row?.scrollIntoView({ block: 'nearest' });
      row?.querySelector('input')?.focus({ preventScroll: true });
    } else flash(list.map(i => i.key));
  }

  // Como se anotó la última vez. La primera: por cantidad, menos la carne,
  // que cambia mucho de tamaño y se pesa.
  function startsByQty(food, unit) {
    if (!unit) return false;
    const last = loadFood().entries
      .filter(e => e.food?.id === food.id && 'qty' in e)
      .sort((a, b) => (b.created_at || 0) - (a.created_at || 0))[0];
    return last ? !!last.qty : !['bistec', 'pechuga'].includes(unit.one);
  }

  // Peso ↔ cantidad: el alimento queda igual, cambia cómo se escribe
  function setMode(i, byQty) {
    const box = () => rowOf(i.key).querySelector('[data-f="amount"]');
    box().blur();
    if (i.byQty !== byQty) {
      i.byQty = byQty;
      if (i.amount) {
        i.amount = byQty ? fmtQty(Math.max(0.1, r1(i.grams / i.unit.g))) : fmtNum(i.grams);
        i.qty = byQty ? parseNum(i.amount) : null;
      }
      i.touched = true;
      const row = rowOf(i.key);
      row.querySelectorAll('[data-mode]').forEach(b => {
        const on = (b.dataset.mode === 'u') === byQty;
        b.classList.toggle('on', on);
        b.setAttribute('aria-pressed', String(on));
      });
      box().value = i.amount;
      box().setAttribute('aria-label', `${byQty ? 'Cantidad' : 'Gramos'} de ${i.name}`);
      updateRow(i);
    }
    box().focus({ preventScroll: true });
  }

  function pickFood(id) {
    const f = id.startsWith('usda-') ? usda.foods.find(x => x.id === id) : foodById(id) || own().find(x => x.id === id);
    if (!f) return;
    const food = { id: f.id, n: f.n, p: f.p, c: f.c, f: f.f, kcal: f.kcal, src: f.src || BUILTIN_SOURCE,
      ...(f.u ? { u: f.u } : {}), ...(f.note ? { note: f.note } : {}) };
    // El cuadro queda vacío: solo se escribe el peso o la cantidad (Santiago, 30 dic)
    const item = makeItem({ name: f.n, ...macrosFor(food, 0), food });
    item.byQty = startsByQty(food, item.unit);
    addItems([item], { focus: true });
  }

  // Producto propio: al guardarlo nuevo queda en la lista, listo para su cantidad.
  // Al cambiarlo, las filas que todavía no se guardaron toman los datos nuevos.
  function editProduct(id) {
    openProduct({
      id, name: id ? '' : query.trim().replace(/^./, c => c.toUpperCase()),
      onSave(food, isNew) {
        if (isNew) { pickFood(food.id); return; }
        items.filter(i => !i.id && !i.gone && i.food?.id === food.id).forEach(i => {
          const { created_at, label, ...data } = food;
          const g = i.grams || 0, was = i.unit;
          Object.assign(i, { food: data, name: food.n, unit: unitOf(data) });
          if (i.byQty && (!i.unit || i.unit.one !== was?.one || i.unit.g !== was?.g)) { i.byQty = false; i.amount = g ? fmtNum(g) : ''; }
          recalc(i);
        });
        render();
      },
      onDelete: () => { if (!own().length) savedEdit = false; render(); }
    });
  }

  async function runUsda() {
    const q = query.trim();
    if (!q) return;
    usdaAbort?.abort();
    usdaAbort = new AbortController();
    usda = { state: 'loading', query: q, foods: [], error: '' };
    renderBody();
    try {
      const r = await searchUsda(q, { signal: usdaAbort.signal });
      if (usda.query !== q) return;
      usda = { state: 'done', query: q, en: r.query, foods: r.foods, error: '' };
    } catch (err) {
      if (err.name === 'AbortError') return;
      usda = {
        state: 'error', query: q, foods: [],
        error: err.code === 'limit'
          ? 'USDA pausó las búsquedas con la clave de prueba. Probá en un rato o poné tu clave propia en Comida › ⋯ › metas a mano.'
          : (navigator.onLine === false ? 'Sin internet. La lista rápida sí funciona sin señal.' : 'No se pudo conectar con USDA.')
      };
    }
    if (query.trim()) renderBody();
  }

  function ask(title, text, yes, onYes) {
    document.activeElement?.blur?.();
    const box = $m('#fmAsk');
    box.innerHTML = `
      <div class="fm-ask-card" role="alertdialog" aria-label="${esc(title)}">
        <b>${esc(title)}</b><p>${esc(text)}</p>
        <div class="fm-two">
          <button type="button" class="secondary" data-ask="no">Seguir aquí</button>
          <button type="button" class="secondary fm-danger" data-ask="yes">${esc(yes)}</button>
        </div>
      </div>`;
    box.hidden = false;
    box.onclick = e => {
      const b = e.target.closest('[data-ask]');
      if (!b && e.target !== box) return;
      box.hidden = true;
      if (b?.dataset.ask === 'yes') onYes();
    };
  }

  function back() {
    if (query.trim()) { clearSearch(); render(); return; }
    if (!dirty()) { close(); return; }
    ask('¿Salir sin guardar?', 'Lo que cambiaste no queda anotado.', 'Salir', close);
  }

  function fail(msg, i) {
    if (i) {
      if (!mine(i)) { meal = i.meal; other = false; renderTitle(); renderBody(); }
      if (!byGrams(i)) setOpen(i.key);
      const row = rowOf(i.key);
      row?.classList.add('bad');
      row?.scrollIntoView({ block: 'nearest' });
      row?.querySelector('input')?.focus({ preventScroll: true });
    }
    renderFoot(msg);
    return false;
  }

  // Revisa gramos y números antes de guardar
  function check(list) {
    for (const i of list) {
      if (i.id && !i.touched) continue;
      if (byGrams(i) && !(parseNum(i.amount) > 0)) return fail(`Poné ${i.byQty ? 'la cantidad' : 'los gramos'} de ${i.name}.`, i);
      // Lo más fácil de confundir: escribir los gramos estando en cantidad
      if (i.byQty && i.qty > 30) return fail(`¿${i.amount} ${i.unit.many}? Si es el peso, tocá “g”.`, i);
      if (!byGrams(i) && blank(i)) return fail('Escribí qué comiste o sus números.', i);
    }
    return true;
  }

  const rowData = i => ({
    name: i.name.trim() || 'Comida', grams: i.grams ?? null, protein_g: +i.protein_g || 0, kcal: +i.kcal || 0,
    carbs_g: i.carbs_g ?? null, fat_g: i.fat_g ?? null, food: i.food || null,
    ...(i.unit ? { qty: i.byQty ? i.qty : null } : {})
  });

  function save() {
    document.activeElement?.blur?.();
    if (!dirty()) return;
    const live = items.filter(i => !i.gone && (i.id || !blank(i)));
    if (!check(live)) return;
    const target = mealOf({ meal: current() });
    const data = loadFood();
    const byId = new Map(items.filter(i => i.id).map(i => [i.id, i]));
    data.entries = data.entries
      .filter(e => !byId.get(e.id)?.gone)
      .map(e => {
        const i = byId.get(e.id);
        return i?.touched ? { ...e, ...rowData(i), meal: i.meal } : e;
      });
    const now = Date.now();
    live.filter(i => !i.id).forEach((i, n) => {
      data.entries.push({ id: newId(), date: day, ...rowData(i), meal: i.meal || target, created_at: now + n });
    });
    try { saveFood(data); } catch (e) {
      console.error('No se pudo guardar la comida', e);
      fail('No se pudo guardar en el teléfono. Puede que no quede espacio.');
      return;
    }
    close();
    opts.onSave?.();
    notifyFood();
  }

  // Guarda la lista en "Mis comidas" (una con el mismo nombre se reemplaza)
  function saveTemplate() {
    const list = shown().filter(i => !blank(i));
    if (!list.length || !check(list)) return;
    const name = ($m('#fmTplName')?.value || '').trim().replace(/\s+/g, ' ').slice(0, 40) || current() || 'Mi comida';
    const data = loadFood();
    const tpl = { id: newId(), name, items: list.map(rowData), created_at: Date.now() };
    data.saved = [tpl, ...data.saved.filter(t => !sameMeal(t.name, name))].slice(0, 20);
    try { saveFood(data); } catch { fail('No se pudo guardar en el teléfono.'); return; }
    naming = false;
    note = `“${name}” quedó en Mis comidas.`;
    render();
    notifyFood();
  }

  // ---------- Eventos ----------
  modal.addEventListener('input', e => {
    const t = e.target;
    if (t.id === 'fmQuery') { query = t.value; renderBody(); if (!query.trim()) renderFoot(); $m('#fmBody').scrollTop = 0; return; }
    if (t.id === 'fmOther') { otherName = t.value; render(); return; }
    const i = t.dataset.f && itemOf(t);
    if (!i) return;
    i[t.dataset.f] = t.value;
    recalc(i);
    updateRow(i);
  });

  // Un botón no le quita el teclado al cuadro que se está escribiendo
  modal.addEventListener('mousedown', e => { if (e.target.closest('button')) e.preventDefault(); });

  // Al tocar el cuadro queda vacío, con lo que tenía en gris, para escribir el
  // número de una vez. Si no se escribe nada, vuelve lo que tenía.
  modal.addEventListener('focusin', e => {
    const t = e.target;
    markTyping();
    const i = t.dataset?.f === 'amount' && itemOf(t);
    if (!i) return;
    i.before = { text: t.value, touched: i.touched };
    t.placeholder = t.value || '0';
    t.value = '';
  });
  modal.addEventListener('focusout', e => {
    const t = e.target;
    $m('.fm-box').classList.remove('typing');
    const i = t.dataset?.f === 'amount' && itemOf(t);
    if (!i?.before) return;
    if (!t.value.trim() && i.before.text) {
      t.value = i.before.text;
      if (i.amount !== i.before.text) {
        i.amount = i.before.text;
        recalc(i);
        i.touched = i.before.touched;
        updateRow(i);
      }
    }
    i.before = null;
  });

  modal.addEventListener('change', e => {
    const t = e.target;
    if (t.dataset.move && t.value) {
      const i = items.find(x => x.key === t.dataset.move);
      if (!i) return;
      const was = { meal: i.meal, touched: i.touched };
      i.meal = t.value; i.touched = true;
      undo = { key: i.key, text: `${i.name} pasa a ${mealWord(t.value)}`, back: () => Object.assign(i, was) };
      openKey = null;
      render();
    }
  });

  modal.addEventListener('keydown', e => {
    if (e.key === 'Escape') { e.stopPropagation(); if ($m('#fmAsk').hidden) back(); else $m('#fmAsk').hidden = true; return; }
    if (e.key !== 'Enter' || e.target.tagName !== 'INPUT') return;
    e.preventDefault();
    if (e.target.id === 'fmQuery') { if (query.trim()) runUsda(); return; }
    if (e.target.id === 'fmTplName') { saveTemplate(); return; }
    e.target.blur();
  });

  modal.addEventListener('click', e => {
    if (e.target === modal) { back(); return; }
    const btn = e.target.closest('button');
    if (!btn || btn.closest('#fmAsk')) return;
    const d = btn.dataset;

    if (pendingDel && d.delSaved !== pendingDel) { pendingDel = null; if (d.act !== 'save' && !query.trim()) renderBody(); }

    if (d.editOwn) { editProduct(d.editOwn); return; }

    // Fila: ver los datos del alimento, quitar
    const row = btn.closest('.fm-row');
    if (row) {
      const i = items.find(x => x.key === row.dataset.key);
      if (!i) return;
      if ('toggle' in d) {
        setOpen(openKey === i.key ? null : i.key);
        if (openKey === i.key) row.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
        return;
      }
      if (d.mode) { setMode(i, d.mode === 'u'); return; }
      if ('rm' in d) {
        i.gone = true; note = '';
        if (openKey === i.key) openKey = null;
        undo = blank(i) ? null : { key: i.key, text: `Quitaste ${i.name.trim() || 'un alimento'}`, back: () => { i.gone = false; } };
        render();
      }
      return;
    }

    if (d.meal) {
      undo = null; note = ''; naming = false; openKey = null;
      other = d.meal === OTHER;
      if (!other) meal = d.meal;
      renderTitle();
      render();
      if (other) $m('#fmOther')?.focus();
      return;
    }

    // Un segundo toque muy seguido caería sobre otra fila: se ignora
    if ((d.recent || d.saved) && Date.now() - lastAdd < 350) return;
    if (d.pick) { pickFood(d.pick); return; }
    if (d.recent) {
      const src = loadFood().entries.find(x => x.id === d.recent);
      if (src) addItems([makeItem(src)]);
      return;
    }
    if (d.saved) {
      const t = loadFood().saved.find(x => x.id === d.saved);
      if (t?.items.length) addItems(t.items.map(x => makeItem(x)));
      return;
    }
    if (d.delSaved) {
      if (pendingDel !== d.delSaved) { pendingDel = d.delSaved; renderBody(); return; }
      pendingDel = null;
      const data = loadFood();
      data.saved = data.saved.filter(x => x.id !== d.delSaved);
      if (!data.saved.length) savedEdit = false;
      saveFood(data);
      renderBody();
      notifyFood();
      return;
    }
    if (d.tab) { quickTab = d.tab; savedEdit = false; renderBody(); return; }

    const act = d.act;
    if (act === 'back') back();
    else if (act === 'save') save();
    else if (act === 'usda') runUsda();
    else if (act === 'product') editProduct(null);
    else if (act === 'undo') { undo?.back(); undo = null; render(); }
    else if (act === 'manual') addItems([makeItem({ name: query.trim() })], { focus: true });
    else if (act === 'savedEdit') { savedEdit = !savedEdit; renderBody(); }
    else if (act === 'tplName') { naming = true; note = ''; renderBody(); $m('#fmTplName')?.focus(); }
    else if (act === 'tplCancel') { naming = false; renderBody(); }
    else if (act === 'tplSave') saveTemplate();
    else if (act === 'wipe') {
      const n = shown().length;
      ask(`¿Borrar ${word()}?`, n === 1 ? 'Se borra su alimento.' : `Se borran sus ${n} alimentos.`, 'Borrar', () => {
        shown().forEach(i => { i.gone = true; });
        save();
      });
    }
  });

  document.body.appendChild(modal);
  renderTitle();
  if (opts.add) {
    const data = loadFood();
    const src = opts.add.entryId ? [data.entries.find(x => x.id === opts.add.entryId)]
      : data.saved.find(x => x.id === opts.add.savedId)?.items || [];
    const list = src.filter(Boolean).map(x => makeItem(x));
    if (list.length) addItems(list); else render();
  } else render();
}
