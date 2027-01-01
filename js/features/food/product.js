// =========================================================
// js/features/food/product.js
// Ventana "Producto nuevo": con una foto de la etiqueta o escribiendo sus
// números, se guarda un producto propio para usarlo siempre en Comida.
//
// La foto la lee la función leer-etiqueta de Supabase (Gemini) y solo llena
// los cuadros: nada se guarda hasta revisarlos y tocar Guardar. Sin la función
// o sin internet, todo se puede escribir a mano con la foto a la vista. La foto
// no se guarda. Los productos viven en este teléfono, con el resto de la comida.
// =========================================================
import { icon } from '../../core/icons.js';
import { esc } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { USE_SUPABASE } from '../../../config.js';
import * as SB from '../../../supabase-client.js';
import { fmtNum, loadFood, newId, notifyFood, saveFood } from './data.js';
import { OWN_UNITS, emptyLabel, formFromReading, labelForm, readLabel, readingHasNumbers } from './label.js';
import { fitToKeyboard } from './sheet.js';

const SIDE = 1600;             // alcanza para leer letra chica
const TIMEOUT = 40000;

async function photoToJpeg(file) {
  const url = URL.createObjectURL(file);
  try {
    const img = new Image();
    await new Promise((ok, no) => { img.onload = ok; img.onerror = () => no(new Error('foto')); img.src = url; });
    const k = Math.min(1, SIDE / Math.max(img.naturalWidth, img.naturalHeight));
    const canvas = document.createElement('canvas');
    canvas.width = Math.round(img.naturalWidth * k); canvas.height = Math.round(img.naturalHeight * k);
    canvas.getContext('2d').drawImage(img, 0, 0, canvas.width, canvas.height);
    return canvas.toDataURL('image/jpeg', 0.82);
  } finally { URL.revokeObjectURL(url); }
}

async function askReader(image) {
  let stop;
  const late = new Promise((_, no) => { stop = setTimeout(() => no(new Error('tarde')), TIMEOUT); });
  try {
    const { data, error } = await Promise.race([SB.supabase.functions.invoke('leer-etiqueta', { body: { image } }), late]);
    if (error) throw error;
    return data?.label || null;
  } finally { clearTimeout(stop); }
}

const BY_HAND = 'Escribí los números mirando la foto.';
function readerError(err) {
  const status = err?.context?.status;
  if (status === 404) return `La lectura de fotos todavía no está instalada. ${BY_HAND}`;
  if (status === 401 || status === 403) return `Tu sesión venció: volvé a entrar para leer fotos. ${BY_HAND}`;
  return `No se pudo leer la foto ahora. ${BY_HAND}`;
}

// opts: id (editar uno guardado), name (nombre propuesto), onSave(food), onDelete(id)
export function openProduct(opts = {}) {
  document.getElementById('productModal')?.remove();
  const old = opts.id ? loadFood().foods.find(f => f.id === opts.id) : null;
  let form = old ? labelForm(old) : { ...emptyLabel(), name: (opts.name || '').slice(0, 60) };
  const start = JSON.stringify(form);
  let photo = '', big = false, reading = false, status = '', turn = 0, tried = false;

  const modal = document.createElement('div');
  modal.className = 'fm-modal';
  modal.id = 'productModal';
  modal.innerHTML = `
    <div class="fm-box fp-box" role="dialog" aria-modal="true" aria-label="${old ? 'Editar producto' : 'Producto nuevo'}">
      <div class="fm-head">
        <button type="button" class="fm-back" data-act="back">${icon('back', 20)}<span>Volver</span></button>
        <div class="fm-title"><b>${old ? 'Editar producto' : 'Producto nuevo'}</b></div><span></span>
      </div>
      <div class="fm-body fp-body">
        <div id="fpPhoto"></div>
        <input type="file" id="fpFile" accept="image/*" hidden>
        <div id="fpForm"></div>
      </div>
      <div class="fp-foot">
        <p class="fp-msg" id="fpMsg" role="status" aria-live="polite"></p>
        <button type="button" class="primary fm-save" data-act="save">Guardar producto</button>
      </div>
      <div class="fm-ask" id="fpAsk" hidden></div>
    </div>`;
  const $m = s => modal.querySelector(s);
  const unfit = fitToKeyboard(modal);

  function close() {
    turn++;
    document.activeElement?.blur?.();
    window.scrollTo(0, 0);
    unfit();
    modal.remove();
  }

  function renderPhoto() {
    $m('#fpPhoto').innerHTML = photo ? `
      <button type="button" class="fp-photo${big ? ' big' : ''}" data-act="zoom" aria-label="${big ? 'Achicar' : 'Agrandar'} la foto"><img src="${photo}" alt="Foto de la etiqueta"></button>
      <p class="fp-status" role="status">${reading ? '<span class="spinner"></span>' : ''}${esc(status)}</p>
      <button type="button" class="fm-link fm-center" data-act="photo">Otra foto</button>` : `
      <button type="button" class="secondary fp-take" data-act="photo">${icon('camera', 20)} Foto de la etiqueta</button>
      <p class="fp-status">${esc(status || 'Se manda a Gemini, de Google, para leerla; acá no se guarda. O escribí los números.')}</p>`;
  }

  const field = (k, label, unit = 'g', extra = '') => `
    <label class="fp-field fp-keep"><span>${label}</span>
      <span class="fm-g"><input data-k="${k}" type="text" inputmode="decimal" data-numeric="decimal" autocomplete="off" placeholder="0" maxlength="7" value="${esc(form[k])}">${extra || `<span>${unit}</span>`}</span></label>`;
  const seg = (k, list, label) => `
    <div class="seg fm-seg fp-seg" role="group" aria-label="${label}">${list.map(([v, t]) =>
      `<button type="button" class="${form[k] === v ? 'on' : ''}" data-set="${k}" data-v="${v}" aria-pressed="${form[k] === v}">${t}</button>`).join('')}</div>`;

  function renderForm() {
    $m('#fpForm').innerHTML = `
      <label class="fp-name">Nombre
        <input class="input" data-k="name" type="text" maxlength="60" autocomplete="off" placeholder="Ej. Galletas de avena" value="${esc(form.name)}"></label>
      <p class="fp-label">Los números de la etiqueta son por</p>
      ${seg('per', [['portion', 'Porción'], ['100', '100 g o ml']], 'Los números son por')}
      ${form.per === 'portion' ? field('serving', 'La porción pesa') : ''}
      <div class="fp-field fp-keep"><span>Calorías</span>
        <span class="fp-energy"><span class="fm-g"><input data-k="energy" type="text" inputmode="decimal" data-numeric="decimal" autocomplete="off" placeholder="0" maxlength="7" value="${esc(form.energy)}" aria-label="Calorías"></span>
        <span class="fm-mode" role="group" aria-label="kcal o kJ">${[[false, 'kcal'], [true, 'kJ']].map(([v, t]) =>
          `<button type="button" class="${form.kj === v ? 'on' : ''}" data-set="kj" data-v="${v ? 1 : ''}" aria-pressed="${form.kj === v}">${t}</button>`).join('')}</span></span></div>
      ${field('p', 'Proteína')}${field('c', 'Carbohidratos totales')}${field('f', 'Grasa total')}
      <div class="fp-field fp-keep"><span class="fp-unit">1 <select data-k="unit" aria-label="Unidad para anotar por cantidad">${OWN_UNITS.map(u =>
        `<option${u === form.unit ? ' selected' : ''}>${u}</option>`).join('')}</select> pesa<small>opcional, para anotar 1 o 2</small></span>
        <span class="fm-g"><input data-k="unitG" type="text" inputmode="decimal" data-numeric="decimal" autocomplete="off" placeholder="${form.per === 'portion' && form.unit === 'porción' && form.serving ? esc(form.serving) : '0'}" maxlength="7" value="${esc(form.unitG)}" aria-label="Peso de la unidad, en gramos"><span>g</span></span></div>
      ${old ? '<p class="fp-status">Lo que ya anotaste queda como estaba.</p><button type="button" class="fm-link fm-danger fm-center" data-act="del">Borrar este producto</button>' : ''}`;
  }

  // Abajo: cómo queda por 100 g, o lo que no cuadra
  function renderMsg() {
    const r = readLabel(form), el = $m('#fpMsg');
    const n = readLabel({ ...form, name: 'x' });       // los números se revisan aunque falte el nombre
    const odd = n.warn || (n.missing ? '' : n.error);
    const started = form.energy || form.p || form.c || form.f;
    el.className = 'fp-msg' + ((r.error && tried) || odd ? ' bad' : '');
    el.textContent = (tried && r.error) || odd
      || (started && n.food ? `Por 100 g: ${fmtNum(n.food.kcal)} kcal · ${fmtNum(n.food.p)} g proteína · ${fmtNum(n.food.c)} g carbos · ${fmtNum(n.food.f)} g grasa` : '');
    modal.querySelectorAll('.bad-field').forEach(x => x.classList.remove('bad-field'));
    if (r.error && tried) modal.querySelector(`[data-k="${r.field}"]`)?.closest('.fm-g, .fp-name')?.classList.add('bad-field');
    return r;
  }

  async function takePhoto(file) {
    const mine = ++turn;
    status = 'Abriendo la foto…'; reading = true; big = false;
    try { photo = await photoToJpeg(file); } catch {
      if (mine !== turn) return;
      reading = false; status = 'No se pudo abrir esa foto. Probá con otra.'; renderPhoto(); return;
    }
    if (mine !== turn) return;
    if (!USE_SUPABASE || !state.session || navigator.onLine === false) {
      reading = false;
      status = `${navigator.onLine === false ? 'Sin internet no se puede leer la foto.' : 'Para leer fotos hay que entrar con tu cuenta.'} ${BY_HAND}`;
      renderPhoto(); return;
    }
    status = 'Leyendo la etiqueta…'; renderPhoto();
    try {
      const r = await askReader(photo.slice(photo.indexOf(',') + 1));
      if (mine !== turn) return;
      if (readingHasNumbers(r)) {
        form = formFromReading(r, form);
        status = 'Leída. Compará cada número con la foto antes de guardar.';
        renderForm(); renderMsg();
      } else status = `No se ve una tabla nutricional. Probá más de cerca y con buena luz, o escribí los números.`;
    } catch (err) {
      if (mine !== turn) return;
      console.error('[etiqueta]', err);
      status = readerError(err);
    }
    reading = false; renderPhoto();
  }

  function save() {
    document.activeElement?.blur?.();
    tried = true;
    const r = renderMsg();
    if (r.error) { modal.querySelector(`[data-k="${r.field}"]`)?.focus(); return; }
    const data = loadFood();
    const food = { id: old?.id || 'propio-' + newId(), ...r.food, created_at: old?.created_at || Date.now() };
    data.foods = old ? data.foods.map(f => f.id === old.id ? food : f) : [food, ...data.foods];
    try { saveFood(data); } catch {
      $m('#fpMsg').className = 'fp-msg bad';
      $m('#fpMsg').textContent = 'No se pudo guardar en el teléfono. Puede que no quede espacio.';
      return;
    }
    close();
    notifyFood();
    opts.onSave?.(food, !old);
  }

  function ask(title, text, yes, onYes) {
    document.activeElement?.blur?.();
    const box = $m('#fpAsk');
    box.innerHTML = `
      <div class="fm-ask-card" role="alertdialog" aria-label="${esc(title)}">
        <b>${esc(title)}</b><p>${esc(text)}</p>
        <div class="fm-two"><button type="button" class="secondary" data-ask="no">Seguir aquí</button>
          <button type="button" class="secondary fm-danger" data-ask="yes">${esc(yes)}</button></div>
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
    if (JSON.stringify(form) === start && !photo) { close(); return; }
    ask('¿Salir sin guardar?', old ? 'El producto queda como estaba.' : 'El producto no queda guardado.', 'Salir', close);
  }

  modal.addEventListener('input', e => {
    const k = e.target.dataset.k;
    if (!k) return;
    form[k] = e.target.value;
    renderMsg();
  });
  // Al tocar un número queda marcado: lo que se escribe lo cambia
  modal.addEventListener('focusin', e => {
    const t = e.target;
    if (t.dataset.numeric) setTimeout(() => { if (document.activeElement === t) t.setSelectionRange(0, t.value.length); }, 0);
  });
  modal.addEventListener('change', e => {
    if (e.target.id === 'fpFile') {
      const f = e.target.files[0]; e.target.value = '';
      if (f) takePhoto(f);
    } else if (e.target.dataset.k === 'unit') { renderForm(); renderMsg(); }
  });
  modal.addEventListener('keydown', e => {
    if (e.key === 'Escape') { e.stopPropagation(); if ($m('#fpAsk').hidden) back(); else $m('#fpAsk').hidden = true; return; }
    if (e.key === 'Enter' && e.target.tagName === 'INPUT') { e.preventDefault(); e.target.blur(); }
  });
  modal.addEventListener('click', e => {
    if (e.target === modal) { back(); return; }
    const b = e.target.closest('button');
    if (!b || b.closest('#fpAsk')) return;
    const d = b.dataset;
    if (d.set) {
      form[d.set] = d.set === 'kj' ? !!d.v : d.v;
      renderForm(); renderMsg();
      return;
    }
    if (d.act === 'back') back();
    else if (d.act === 'photo') $m('#fpFile').click();
    else if (d.act === 'zoom') { big = !big; renderPhoto(); }
    else if (d.act === 'save') save();
    else if (d.act === 'del') ask(`¿Borrar ${old.n}?`, 'Sale de tus productos. Lo que ya anotaste queda.', 'Borrar', () => {
      const data = loadFood();
      data.foods = data.foods.filter(f => f.id !== old.id);
      saveFood(data);
      close();
      notifyFood();
      opts.onDelete?.(old.id);
    });
  });

  document.body.appendChild(modal);
  renderPhoto(); renderForm(); renderMsg();
}
