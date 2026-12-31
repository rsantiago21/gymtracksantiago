// =========================================================
// js/features/workout/warmup-card.js
// Calentamiento de un ejercicio del entreno: propone las series livianas
// según el peso de hoy y, al aceptar, las pone antes de las de trabajo.
// Las cuentas están en core/warmup.js.
// =========================================================
import { state } from '../../core/state.js';
import { $$, esc, displayToKg, kgToDisplay, unitLabel, parseNum, findExerciseByName } from '../../core/utils.js';
import { warmupSets, usesBar, alreadyWarm } from '../../core/warmup.js';
import { normKind } from '../../core/set-kind.js';
import { exerciseShares, indexAnatomy } from '../body/heatmap.js';

let make = null;       // { rowHtml, bind, renumber, changed } de index.js
export function initWarmup(deps) { make = deps; }

const comma = n => String(n).replace('.', ',');
const rowsOf = card => [...card.querySelectorAll('.set-row')];
const isWarm = r => normKind(r.dataset.kind) === 'warmup';

// Peso de hoy: lo escrito en la primera serie de trabajo o lo que toca en ella.
function workWeight(card) {
  const r = rowsOf(card).find(x => !isWarm(x));
  const inp = r?.querySelector('.weight');
  return parseNum(inp?.value) || parseNum(inp?.getAttribute('placeholder')) || 0;
}

let anatomyFrom = null, anatomyBy = null;
export function sharesFor(ex) {
  if (!ex) return null;
  if (anatomyFrom !== state.db.exerciseAnatomy) { anatomyFrom = state.db.exerciseAnatomy; anatomyBy = indexAnatomy(anatomyFrom); }
  return exerciseShares(ex.id, ex, anatomyBy);
}

// Series que se le pueden agregar a este ejercicio, o null. Con `cold`, solo si
// sus músculos todavía no trabajaron en este entreno.
export function warmupOffer(card, { cold = false } = {}) {
  if (!card || (card.dataset.type || 'weight') !== 'weight') return null;
  const rows = rowsOf(card);
  if (!rows.length || rows.some(r => isWarm(r) || r.classList.contains('done'))) return null;
  const work = workWeight(card);
  if (!work) return null;
  const ex = findExerciseByName(card.dataset.exercise);
  const meta = (state.db.exerciseMeta || []).find(m => m.exercise_id === ex?.id);
  const sets = warmupSets(work, { unit: unitLabel(), bar: usesBar(ex?.name || card.dataset.exercise, meta?.equipment) });
  if (!sets.length) return null;
  if (cold) {
    const done = $$('#exerciseLog .exercise-card')
      .filter(c => c !== card && c.querySelector('.set-row.done'))
      .map(c => sharesFor(findExerciseByName(c.dataset.exercise)));
    if (alreadyWarm(sharesFor(ex), done)) return null;
  }
  return { sets, text: sets.map(s => comma(s.w)).join(' · ') + ' ' + unitLabel() };
}

export function addWarmup(card) {
  const o = warmupOffer(card);
  if (!o || !make) return;
  const box = card.querySelector('.sets');
  card.dataset.warmed = '1';
  // Las metas de la rutina van por posición: el calentamiento no tiene.
  if (card.dataset.targets) {
    try { card.dataset.targets = JSON.stringify([...o.sets.map(() => ({})), ...JSON.parse(card.dataset.targets)]); } catch {}
  }
  box.insertAdjacentHTML('afterbegin', o.sets.map(s =>
    make.rowHtml({ w: displayToKg(s.w), reps: s.reps, kind: 'warmup' }, 'weight', null, null)).join(''));
  // kg ↔ lb redondea: en pantalla queda el peso exacto que se propuso.
  o.sets.forEach((s, i) => { box.children[i].querySelector('.weight').value = String(s.w); });
  make.bind(card); make.renumber(card); make.changed();
  // La primera pasa a ser la serie actual (el cuadro la sigue por el foco).
  box.children[0].dispatchEvent(new Event('focusin', { bubbles: true }));
  if (navigator.vibrate) navigator.vibrate(8);
}

// Quita el calentamiento que todavía no se hizo.
export function removeWarmup(card) {
  let targets = null;
  try { targets = card.dataset.targets ? JSON.parse(card.dataset.targets) : null; } catch {}
  const drop = rowsOf(card).map((r, i) => (isWarm(r) && !r.classList.contains('done') ? i : -1)).filter(i => i >= 0);
  if (!drop.length || drop.length === rowsOf(card).length) return;
  delete card.dataset.warmed;
  const rows = rowsOf(card);
  drop.forEach(i => rows[i].remove());
  if (targets) card.dataset.targets = JSON.stringify(targets.filter((_, i) => !drop.includes(i)));
  make.renumber(card); make.changed();
}

// Renglón en la tarjeta del ejercicio (en "Ver rutina" y en la computadora).
export function paintWarmup(card) {
  const box = card?.querySelector('.ex-warm');
  if (!box) return;
  const o = warmupOffer(card);
  const pending = !o && card.dataset.warmed && rowsOf(card).some(r => isWarm(r) && !r.classList.contains('done'));
  box.classList.toggle('hidden', !o && !pending);
  const sig = o ? o.text : pending ? 'quitar' : '';
  if (box.dataset.sig === sig) return;
  box.dataset.sig = sig;
  box.innerHTML = o
    ? `<span><b>Calentamiento</b> ${esc(o.text)}</span><button type="button" class="ex-bump-btn primary">Agregar</button>`
    : pending ? '<span>Calentamiento agregado.</span><button type="button" class="ex-bump-btn">Quitar</button>' : '';
  const b = box.querySelector('button');
  if (b) b.onclick = (e) => {
    e.stopPropagation();
    if (o) addWarmup(card); else removeWarmup(card);
    paintWarmup(card);
  };
}
