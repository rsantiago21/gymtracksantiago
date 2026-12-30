// =========================================================
// js/features/calculator.js
// Sheet calculadora: conversión kg↔lb + discos.
//
// Discos: una sola pantalla. Escribes el peso total (o usas − / +)
// y aparece la barra dibujada con los discos de cada lado. También
// puedes tocar discos para cargarlos y ver el total; tocar un disco
// de la barra lo quita.
// =========================================================
import { $, $$, KG_TO_LB, parseNum } from '../core/utils.js';
import { state } from '../core/state.js';

// Discos y barras por unidad, de mayor a menor.
const SETS = {
  kg: { plates: [20, 15, 10, 5, 2.5, 1.25], bars: [20, 15, 10] },
  lb: { plates: [45, 35, 25, 10, 5, 2.5],   bars: [45, 35, 25] }
};
// Lo más que se puede poner, y cuántos discos entran: unos 15 finos en cada
// manga de una barra olímpica; en una máquina, el doble. Igual que en la app nativa.
const LIMIT = { kg: 500, lb: 1100 };
const room = () => (isBar() ? 15 : 30);
// Colores por posición (del más pesado al más liviano).
const COLORS = ['blue', 'yellow', 'green', 'white', 'red', 'silver'];
const HEIGHTS = [100, 90, 78, 62, 50, 42];   // % de alto del disco
const WIDTHS  = [17, 15, 13, 11, 9, 8];      // px de grosor

const pc = {
  unit: null,      // 'kg' | 'lb' (se toma de Ajustes la primera vez)
  bar: null,       // peso de la barra
  target: null,    // peso que escribió la persona
  plates: [],      // por lado (barra) o en total (máquina), de mayor a menor
  fromTarget: true, // true: los discos salen del peso escrito
  limit: ''         // por qué no subió lo último que tocó
};

const fmt = n => String(+(+n).toFixed(2)).replace('.', ',');
const isBar = () => state.calcPlateMode !== 'machine';
const set = () => SETS[pc.unit];
const sum = arr => arr.reduce((a, b) => a + b, 0);
const totalOf = plates => (isBar() ? pc.bar + sum(plates) * 2 : sum(plates));
const step = () => {
  const min = set().plates[set().plates.length - 1];
  return isBar() ? min * 2 : min;
};

export function initCalculator() {
  $('#calcFab').onclick = openCalcSheet;

  $$('#calcSheet [data-close-calc]').forEach(el => el.onclick = closeCalcSheet);

  // Tabs
  $$('#calcSheet .calc-tab').forEach(t => {
    t.onclick = () => {
      $$('#calcSheet .calc-tab').forEach(x => x.classList.toggle('active', x === t));
      const tab = t.dataset.calcTab;
      $('#calcPanelConv').classList.toggle('active', tab === 'conv');
      $('#calcPanelPlates').classList.toggle('active', tab === 'plates');
    };
  });

  // Conversión kg <-> lb (acepta coma o punto decimal)
  const convKg = $('#convKg');
  const convLb = $('#convLb');
  // Fix iOS: permitir cambiar de input sin cerrar el teclado
  [convKg, convLb].forEach(input => {
    input.addEventListener('pointerdown', () => {
      const active = document.activeElement;
      if (active && active !== input && (active.tagName === 'INPUT' || active.tagName === 'TEXTAREA')) {
        active.blur();
      }
    });
  });
  const fmtConv = n => String(+n.toFixed(2));
  convKg.oninput = () => {
    const v = parseNum(convKg.value);
    convLb.value = v == null ? '' : fmtConv(v * KG_TO_LB);
  };
  convLb.oninput = () => {
    const v = parseNum(convLb.value);
    convKg.value = v == null ? '' : fmtConv(v / KG_TO_LB);
  };

  buildPlates();
}

function openCalcSheet() {
  $('#calcSheet').classList.remove('hidden');
  if (!pc.unit) setUnit(state.settings?.units === 'lb' ? 'lb' : 'kg', false);

  // Si hay una serie pendiente con peso, la usamos como punto de partida.
  if (pc.target == null && !pc.plates.length) {
    const w = parseNum($('#exerciseLog .set-row:not(.done) .weight')?.value);
    const appUnit = state.settings?.units === 'lb' ? 'lb' : 'kg';
    if (w && w > 0 && appUnit === pc.unit) {
      setTarget(w);
      $('#pcTarget').value = fmt(pc.target);
    }
  }
  solve();
}

function closeCalcSheet() {
  $('#calcSheet').classList.add('hidden');
  $('#convKg').value = '';
  $('#convLb').value = '';
  pc.target = null;
  pc.plates = [];
  pc.fromTarget = true;
  pc.limit = '';
  const t = $('#pcTarget');
  if (t) t.value = '';
  renderPlates();
}

// ---------------------------------------------------------
// Discos
// ---------------------------------------------------------
function buildPlates() {
  const root = $('#platesApp');
  if (!root) return;
  root.innerHTML = `
    <div class="pc-top">
      <div class="pc-seg" role="group" aria-label="Tipo">
        <button type="button" data-pc-mode="bar">Barra</button>
        <button type="button" data-pc-mode="machine">Máquina</button>
      </div>
      <div class="pc-seg pc-seg-sm" role="group" aria-label="Unidad">
        <button type="button" data-pc-unit="kg">kg</button>
        <button type="button" data-pc-unit="lb">lb</button>
      </div>
    </div>

    <div class="pc-target">
      <button type="button" class="pc-step" data-pc-step="-1" aria-label="Menos">−</button>
      <div class="pc-target-box">
        <input id="pcTarget" type="text" inputmode="decimal" placeholder="Peso total" aria-label="Peso total" autocomplete="off">
        <span class="pc-unit" id="pcUnit">kg</span>
      </div>
      <button type="button" class="pc-step" data-pc-step="1" aria-label="Más">+</button>
    </div>

    <div class="pc-bars" id="pcBars"></div>

    <div class="pc-visual" id="pcVisual" aria-live="polite"></div>
    <div class="pc-status" id="pcStatus"></div>

    <div class="pc-pick-head">
      <span class="pc-lbl" id="pcPickLbl">Toca un disco para sumarlo</span>
      <button type="button" class="pc-clear" id="pcClear">Borrar</button>
    </div>
    <div class="pc-pick" id="pcPick"></div>
  `;

  // Fix iOS: mismo truco que en conversión
  const input = $('#pcTarget');
  input.addEventListener('pointerdown', () => {
    const active = document.activeElement;
    if (active && active !== input && active.tagName === 'INPUT') active.blur();
  });
  input.oninput = () => {
    setTarget(parseNum(input.value));
    if (pc.limit) input.value = fmt(pc.target);
    solve();
  };
  input.addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); input.blur(); } });

  $$('#platesApp [data-pc-mode]').forEach(b => b.onclick = () => {
    state.calcPlateMode = b.dataset.pcMode;
    keepTotalOrSolve();
  });
  $$('#platesApp [data-pc-unit]').forEach(b => b.onclick = () => setUnit(b.dataset.pcUnit, true));
  $$('#platesApp [data-pc-step]').forEach(b => b.onclick = () => {
    const dir = +b.dataset.pcStep;
    const s = step();
    const base = pc.target ?? (pc.plates.length ? totalOf(pc.plates) : (isBar() ? pc.bar : 0));
    // Redondea al múltiplo del paso y avanza
    let next = dir > 0 ? Math.floor(base / s + 1e-9) * s + s : Math.ceil(base / s - 1e-9) * s - s;
    if (isBar() && next < pc.bar) next = pc.bar;
    if (next < 0) next = 0;
    setTarget(+next.toFixed(2));
    $('#pcTarget').value = fmt(pc.target);
    solve();
  });
  $('#pcClear').onclick = () => {
    pc.target = null;
    pc.plates = [];
    pc.fromTarget = true;
    pc.limit = '';
    $('#pcTarget').value = '';
    renderPlates();
  };
}

const overText = () => `El máximo es ${fmt(LIMIT[pc.unit])} ${pc.unit}`;
function setTarget(v) {
  const over = (v ?? 0) > LIMIT[pc.unit] + 0.001;
  pc.limit = over ? overText() : '';
  pc.target = over ? LIMIT[pc.unit] : v;
  pc.fromTarget = true;
}

function setUnit(unit, convert) {
  const prev = pc.unit;
  pc.unit = unit;
  if (!prev || !convert || prev === unit) {
    if (pc.bar == null || !SETS[unit].bars.includes(pc.bar)) pc.bar = SETS[unit].bars[0];
  } else {
    // Misma barra en la otra unidad (20 kg ↔ 45 lb, etc.)
    const i = Math.max(0, SETS[prev].bars.indexOf(pc.bar));
    pc.bar = SETS[unit].bars[i] ?? SETS[unit].bars[0];
    const total = pc.target ?? (pc.plates.length ? totalOf(pc.plates) : null);
    if (total != null) {
      const conv = unit === 'lb' ? total * KG_TO_LB : total / KG_TO_LB;
      pc.target = Math.min(LIMIT[unit], +(Math.round(conv / step()) * step()).toFixed(2));
      $('#pcTarget').value = fmt(pc.target);
    }
    pc.fromTarget = true;
  }
  pc.limit = '';
  buildPicker();
  solve();
}

// Cambió barra o modo: si los discos venían del peso escrito, se recalculan;
// si la persona los cargó a mano, se dejan y cambia el total. Si así se pasan
// del máximo o no entran, se vuelven a armar.
function keepTotalOrSolve() {
  pc.limit = '';
  if (pc.fromTarget) return solve();
  if (totalOf(pc.plates) > LIMIT[pc.unit] + 0.001 || pc.plates.length > room()) {
    setTarget(totalOf(pc.plates));
    $('#pcTarget').value = fmt(pc.target);
    return solve();
  }
  pc.target = totalOf(pc.plates);
  $('#pcTarget').value = pc.plates.length ? fmt(pc.target) : '';
  renderPlates();
}

function solve() {
  if (pc.fromTarget) {
    pc.plates = [];
    if (pc.target != null && pc.target > 0) {
      let left = isBar() ? (pc.target - pc.bar) / 2 : pc.target;
      for (const p of set().plates) {
        while (left >= p - 0.001) { pc.plates.push(p); left -= p; }
      }
    }
  }
  renderPlates();
}

function buildPicker() {
  const pick = $('#pcPick');
  if (!pick) return;
  pick.innerHTML = set().plates.map((p, i) => `
    <button type="button" class="pc-chip pc-${COLORS[i]}" data-pc-add="${p}" aria-label="Sumar disco de ${fmt(p)}">${fmt(p)}</button>`
  ).join('');
  $$('#pcPick [data-pc-add]').forEach(b => b.onclick = () => {
    const p = +b.dataset.pcAdd;
    pc.limit = totalOf([...pc.plates, p]) > LIMIT[pc.unit] + 0.001 ? overText()
      : pc.plates.length >= room() ? `Ya no caben más discos${isBar() ? ' en la barra' : ''}` : '';
    if (pc.limit) return renderPlates();
    pc.plates.push(p);
    pc.plates.sort((a, b) => b - a);
    pc.fromTarget = false;
    pc.target = totalOf(pc.plates);
    $('#pcTarget').value = fmt(pc.target);
    renderPlates();
  });
}

function plateHtml(p, idx) {
  const i = set().plates.indexOf(p);
  return `<button type="button" class="pc-plate pc-${COLORS[i]}" data-pc-del="${idx}"
    style="height:${HEIGHTS[i]}%;width:${WIDTHS[i]}px" aria-label="Quitar disco de ${fmt(p)}"></button>`;
}

function renderPlates() {
  const root = $('#platesApp');
  if (!root || !pc.unit) return;
  const bar = isBar();

  $$('#platesApp [data-pc-mode]').forEach(b => b.classList.toggle('active', b.dataset.pcMode === state.calcPlateMode));
  $$('#platesApp [data-pc-unit]').forEach(b => b.classList.toggle('active', b.dataset.pcUnit === pc.unit));
  $('#pcUnit').textContent = pc.unit;

  // Barras
  const bars = $('#pcBars');
  bars.hidden = !bar;
  bars.innerHTML = bar ? `<span class="pc-lbl">Barra</span>` + set().bars.map(b =>
    `<button type="button" class="pc-bar-chip ${b === pc.bar ? 'active' : ''}" data-pc-bar="${b}">${fmt(b)} ${pc.unit}</button>`
  ).join('') : '';
  $$('#pcBars [data-pc-bar]').forEach(b => b.onclick = () => {
    pc.bar = +b.dataset.pcBar;
    keepTotalOrSolve();
  });

  // Dibujo
  const plates = pc.plates;
  const side = plates.map((p, i) => plateHtml(p, i)).join('');
  const sideRev = plates.map((p, i) => plateHtml(p, i)).reverse().join('');
  $('#pcVisual').innerHTML = bar ? `
    <div class="pc-rig">
      <div class="pc-side pc-left">${sideRev}<span class="pc-sleeve"></span></div>
      <div class="pc-shaft"><span>${fmt(pc.bar)} ${pc.unit}</span></div>
      <div class="pc-side pc-right"><span class="pc-sleeve"></span>${side}</div>
    </div>` : `
    <div class="pc-rig pc-rig-machine">
      <div class="pc-side pc-right"><span class="pc-pin"></span>${side}</div>
    </div>`;
  $$('#pcVisual [data-pc-del]').forEach(b => b.onclick = () => {
    pc.limit = '';
    pc.plates.splice(+b.dataset.pcDel, 1);
    pc.fromTarget = false;
    pc.target = totalOf(pc.plates);
    $('#pcTarget').value = (pc.plates.length || bar) ? fmt(pc.target) : '';
    renderPlates();
  });

  // Resumen en palabras
  const u = pc.unit;
  const total = totalOf(plates);
  const groups = [];
  plates.forEach(p => {
    const g = groups.find(x => x.p === p);
    g ? g.n++ : groups.push({ p, n: 1 });
  });
  const list = groups.map(g => {
    const i = set().plates.indexOf(g.p);
    return `<span class="pc-count"><i class="pc-dot pc-${COLORS[i]}"></i>${g.n > 1 ? `${g.n} × ` : ''}${fmt(g.p)}</span>`;
  }).join('');

  let head = '', note = '';
  if (pc.target == null && !plates.length) {
    head = `<span class="pc-empty">Escribe el peso o toca los discos</span>`;
  } else if (bar && pc.fromTarget && pc.target != null && pc.target < pc.bar) {
    head = `<span class="pc-empty">Es menos que la barra sola (${fmt(pc.bar)} ${u})</span>`;
  } else {
    if (!plates.length) {
      head = bar ? `<span class="pc-empty">Solo la barra</span>` : '';
    } else {
      head = `<div class="pc-counts"><span class="pc-where">${bar ? 'Por lado' : 'Discos'}</span>${list}</div>`;
    }
    if (pc.fromTarget && pc.target != null && Math.abs(total - pc.target) > 0.01) {
      note = `<div class="pc-note">Exacto no se puede: queda en <b>${fmt(total)} ${u}</b></div>`;
    } else if (!pc.fromTarget) {
      note = `<div class="pc-note">Total: <b>${fmt(total)} ${u}</b></div>`;
    }
  }
  // El renglón del máximo va en lugar del total: el alto es fijo, de dos líneas.
  if (pc.limit) note = `<div class="pc-note pc-limit">${pc.limit}</div>`;
  $('#pcStatus').innerHTML = head + note;

  $('#pcPickLbl').textContent = bar ? 'Toca un disco para sumarlo a cada lado' : 'Toca un disco para sumarlo';
  // El placeholder solo cuando está vacío; con número se ve la unidad.
  $('#pcUnit').hidden = !$('#pcTarget').value;
}
