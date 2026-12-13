// =========================================================
// js/features/calculator.js
// Sheet calculadora: conversión kg↔lb + cálculo de discos.
// =========================================================
import { $, $$, KG_TO_LB, parseNum } from '../core/utils.js';
import { state } from '../core/state.js';

const DEFAULT_PLATES = [20, 15, 10, 5, 2.5, 1.25];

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
  const fmt = n => String(+n.toFixed(2));
  convKg.oninput = () => {
    const v = parseNum(convKg.value);
    convLb.value = v == null ? '' : fmt(v * KG_TO_LB);
  };
  convLb.oninput = () => {
    const v = parseNum(convLb.value);
    convKg.value = v == null ? '' : fmt(v / KG_TO_LB);
  };

  // Modo / sub-modo de discos
  $$('#calcSheet [data-plate-mode]').forEach(b => {
    b.onclick = () => {
      state.calcPlateMode = b.dataset.plateMode;
      $$('#calcSheet [data-plate-mode]').forEach(x => x.classList.toggle('active', x === b));
      renderCalcPlates();
    };
  });
  $$('#calcSheet [data-plate-sub]').forEach(b => {
    b.onclick = () => {
      state.calcPlateSub = b.dataset.plateSub;
      $$('#calcSheet [data-plate-sub]').forEach(x => x.classList.toggle('active', x === b));
      renderCalcPlates();
    };
  });
}

function openCalcSheet() {
  $('#calcSheet').classList.remove('hidden');
  renderCalcPlates();
}
function closeCalcSheet() {
  $('#calcSheet').classList.add('hidden');
  $('#convKg').value = '';
  $('#convLb').value = '';
  $('#plateInputs').innerHTML = '';
  $('#plateResult').innerHTML = '<span class="big">—</span><span class="hint">Introduce valores para ver el resultado</span>';
  state.calcPlateMode = 'bar';
  state.calcPlateSub = 'how-much';
  $$('#calcSheet [data-plate-mode]').forEach(x => x.classList.toggle('active', x.dataset.plateMode === 'bar'));
  $$('#calcSheet [data-plate-sub]').forEach(x => x.classList.toggle('active', x.dataset.plateSub === 'how-much'));
}

function renderCalcPlates() {
  const inputs = $('#plateInputs');
  const unit = 'kg';

  if (state.calcPlateSub === 'how-much') {
    inputs.innerHTML = `
      ${state.calcPlateMode === 'bar' ? `
        <label class="muted" style="display:block;margin-bottom:6px">Barra (kg)</label>
        <input class="input" id="plateBar" type="text" inputmode="decimal" value="20" style="margin-bottom:12px">
      ` : ''}
      <label class="muted" style="display:block;margin-bottom:6px">
        ${state.calcPlateMode === 'machine' ? 'Discos o placas (en total)' : 'Discos en cada lado'}
      </label>
      <input class="input" id="plateList" type="text" inputmode="decimal" placeholder="ej. 20+10+2.5" style="margin-bottom:10px">
      <button class="primary" id="plateCalc" style="width:100%">Calcular</button>
    `;
    $('#plateCalc').onclick = () => {
      const bar = state.calcPlateMode === 'bar' ? (parseNum($('#plateBar').value) || 0) : 0;
      const parts = ($('#plateList').value || '').split(/[+;\s]+/).map(parseNum).filter(x => x != null);
      const sum = parts.reduce((a,b) => a + b, 0);
      const total = state.calcPlateMode === 'bar' ? bar + sum * 2 : bar + sum;
      showPlateResult(total, unit, `${parts.length} disco${parts.length === 1 ? '' : 's'} ${state.calcPlateMode === 'bar' ? 'por lado' : 'totales'}`);
    };
  } else {
    inputs.innerHTML = `
      ${state.calcPlateMode === 'bar' ? `
        <label class="muted" style="display:block;margin-bottom:6px">Barra (kg)</label>
        <input class="input" id="plateBar" type="text" inputmode="decimal" value="20" style="margin-bottom:12px">
      ` : ''}
      <label class="muted" style="display:block;margin-bottom:6px">Peso objetivo (kg)</label>
      <input class="input" id="plateTarget" type="text" inputmode="decimal" placeholder="ej. 100" style="margin-bottom:10px">
      <button class="primary" id="plateCalc" style="width:100%">Calcular</button>
    `;
    $('#plateCalc').onclick = () => {
      const bar = state.calcPlateMode === 'bar' ? (parseNum($('#plateBar').value) || 0) : 0;
      const target = parseNum($('#plateTarget').value) || 0;
      if (!target) return;

      let remaining = state.calcPlateMode === 'bar' ? (target - bar) / 2 : target;
      if (remaining < 0) remaining = 0;
      const plates = [];
      for (const p of DEFAULT_PLATES) {
        while (remaining >= p - 0.001) {
          plates.push(p);
          remaining -= p;
        }
      }
      const achieved = state.calcPlateMode === 'bar'
        ? bar + plates.reduce((a,b) => a + b, 0) * 2
        : plates.reduce((a,b) => a + b, 0);

      const hint = Math.abs(achieved - target) < 0.01
        ? 'Peso exacto'
        : `Más cercano: ${+achieved.toFixed(2)} kg (objetivo ${target} kg)`;
      showPlateResult(achieved, unit, hint, plates);
    };
  }
  bindEnter();
}

function bindEnter() {
  $$('#plateInputs input').forEach(i => i.addEventListener('keydown', e => {
    if (e.key === 'Enter') { e.preventDefault(); $('#plateCalc')?.click(); }
  }));
}

function showPlateResult(total, unit, hint, plates = null) {
  const result = $('#plateResult');
  let html = `<span class="big">${+total.toFixed(2)} ${unit}</span>`;
  html += `<span class="hint">${hint}</span>`;
  if (plates && plates.length) {
    html += `<div class="plate-list">${plates.map(p => `<span class="plate-pill">${p}</span>`).join('')}</div>`;
  }
  result.innerHTML = html;
}
