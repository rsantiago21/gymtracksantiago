// =========================================================
// js/features/progress/records.js
// "Mis récords" en Progreso → Ejercicios: tu mejor marca de cada ejercicio
// (más peso, más reps y 1RM estimado), con buscador.
// =========================================================
import { state } from '../../core/state.js';
import { esc, fmtDateLong, kgToDisplay, unitLabel } from '../../core/utils.js';
import { exerciseRecords } from '../../core/records.js';
import { icon } from '../../core/icons.js';

const SHOW = 8;
let query = '';
let showAll = false;

const fmtW = kg => `${String(kgToDisplay(kg)).replace('.', ',')} ${unitLabel()}`;
const setTxt = s => (s.w > 0 ? `${fmtW(s.w)} × ${s.reps}` : `${s.reps} reps`);
const norm = s => String(s || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');

function rowHtml(r) {
  const cells = [];
  if (r.heaviest && r.heaviest.w > 0) cells.push(['Más peso', setTxt(r.heaviest)]);
  if (r.mostReps) cells.push(['Más reps', setTxt(r.mostReps)]);
  if (r.best1rm) cells.push(['1RM est.', fmtW(Math.round(r.best1rm.e * 10) / 10)]);
  return `
    <li class="rec-row">
      <div class="rec-top">
        <b class="rec-name">${esc(r.name)}</b>
        <small class="muted">${r.lastRecordDate ? esc(fmtDateLong(r.lastRecordDate)) : ''}</small>
      </div>
      <div class="rec-cells">
        ${cells.map(([k, v]) => `<span class="rec-cell"><small>${k}</small><b>${esc(v)}</b></span>`).join('')}
      </div>
    </li>`;
}

export function renderRecordsPanel(host) {
  if (!host) return;
  const all = exerciseRecords(state.db.workouts);
  host.innerHTML = `
    <div class="panel rec-panel">
      <div class="panel-head">
        <h2 class="rec-head">${icon('trophy', 20)} Mis récords</h2>
      </div>
      ${all.length > SHOW ? `<input id="recSearch" class="input rec-search" type="search" placeholder="Buscar ejercicio" value="${esc(query)}">` : ''}
      <ul class="rec-list" id="recList"></ul>
    </div>`;
  const list = host.querySelector('#recList');
  const draw = () => {
    if (!all.length) {
      list.innerHTML = `<li class="muted rec-empty">Cuando guardes entrenos con peso y reps, aquí verás tu mejor marca de cada ejercicio.</li>`;
      return;
    }
    const q = norm(query.trim());
    const found = q ? all.filter(r => norm(r.name).includes(q)) : all;
    const shown = q || showAll ? found : found.slice(0, SHOW);
    list.innerHTML = shown.map(rowHtml).join('')
      || `<li class="muted rec-empty">Ningún ejercicio con ese nombre.</li>`;
    if (!q && !showAll && found.length > SHOW) {
      list.insertAdjacentHTML('beforeend',
        `<li><button type="button" class="textbtn rec-more" id="recMore">Ver los ${found.length}</button></li>`);
      list.querySelector('#recMore').onclick = () => { showAll = true; draw(); };
    }
  };
  const search = host.querySelector('#recSearch');
  if (search) search.oninput = () => { query = search.value; draw(); };
  draw();
}
