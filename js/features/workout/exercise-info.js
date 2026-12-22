// =========================================================
// js/features/workout/exercise-info.js
// Ficha rápida de un ejercicio (lo pidió Santiago: en la lista para agregar
// ejercicios, mantener presionado uno muestra qué trabaja y cómo se hace).
//
// Se abre encima de cualquier lista (buscador del entreno, lista por
// músculo, selector de rutinas) sin cerrarla: al cerrar la ficha seguís
// donde estabas. Muestra:
//   - la animación de la guía,
//   - la silueta con los músculos que trabaja y el reparto en %,
//   - los pasos de "¿Cómo se hace?",
//   - tu última vez y tu mejor marca, si ya lo hiciste.
// =========================================================
import { state } from '../../core/state.js';
import { esc, findExerciseByName, kgToDisplay, unitLabel, fmtDateLong } from '../../core/utils.js';
import { onLongPress } from '../../core/long-press.js';
import { guideFor, guideThumbHtml, displayName, technicalName } from './exercise-guide.js';
import { exerciseShares, indexAnatomy, normalizeHeat } from '../body/heatmap.js';
import { zoneLabel, zoneView } from '../body/muscle-map.js';
import { renderSilhouette } from '../body/silhouette.js';
import { workSetsOf } from '../../core/records.js';

const MAX_MUSCLES = 6;

// Reparto por músculo: [{ label, sub, pct }] de mayor a menor
function muscleRows(shares) {
  const byLabel = new Map();
  Object.entries(shares || {}).forEach(([zone, v]) => {
    const full = zoneLabel(zone) || zone;
    const m = /^(.*?)\s*\((.*)\)\s*$/.exec(full);
    const label = m ? m[1] : full;
    const cur = byLabel.get(label) || { label, sub: m ? m[2] : '', pct: 0 };
    cur.pct += v;
    byLabel.set(label, cur);
  });
  return [...byLabel.values()].sort((a, b) => b.pct - a.pct).slice(0, MAX_MUSCLES);
}

function viewFor(heat) {
  let front = 0, back = 0;
  Object.entries(heat).forEach(([z, v]) => {
    if (zoneView(z) === 'back') back += v; else front += v;
  });
  return back > front ? 'back' : 'front';
}

const fmtW = kg => `${String(kgToDisplay(kg)).replace('.', ',')} ${unitLabel()}`;

function historyHtml(ex) {
  const workouts = state.db.workouts || [];
  const key = ex.name.toLowerCase();
  let last = null;
  workouts.forEach(w => {
    const b = (w.ex || []).find(e => String(e.name).toLowerCase() === key);
    if (b && b.sets?.length && (!last || new Date(w.date) > new Date(last.date))) last = { date: w.date, sets: b.sets };
  });
  if (!last) return `<p class="muted xi-hist-none">Todavía no lo has hecho.</p>`;

  const sets = workSetsOf(workouts, ex.name);
  const heaviest = sets.filter(s => s.w > 0).sort((a, b) => b.w - a.w || b.reps - a.reps)[0];
  const lastSets = last.sets.filter(s => (+s.reps || 0) > 0 || (+s.w || 0) > 0);
  const lastTxt = lastSets.length
    ? lastSets.map(s => (+s.w > 0 ? `${String(kgToDisplay(+s.w)).replace('.', ',')}×${+s.reps || 0}` : `${+s.reps || 0} reps`)).join(' · ')
    : `${last.sets.length} series`;
  const unit = lastSets.some(s => +s.w > 0) ? ` ${unitLabel()}` : '';
  return `
    <div class="xi-hist">
      <div><span class="muted">Última vez · ${esc(fmtDateLong(last.date))}</span><b>${esc(lastTxt + unit)}</b></div>
      ${heaviest ? `<div><span class="muted">Mejor marca</span><b>${esc(fmtW(heaviest.w))} × ${heaviest.reps}</b></div>` : ''}
    </div>`;
}

let _open = null;

export function closeExerciseInfo() {
  if (!_open) return;
  _open.remove();
  document.removeEventListener('keydown', onKey);
  _open = null;
}
function onKey(ev) { if (ev.key === 'Escape') closeExerciseInfo(); }

export function openExerciseInfo(nameOrEx) {
  const ex = typeof nameOrEx === 'string' ? findExerciseByName(nameOrEx) : nameOrEx;
  if (!ex) return;
  closeExerciseInfo();

  const g = guideFor(ex);
  const shares = exerciseShares(ex.id, ex, indexAnatomy(state.db.exerciseAnatomy || [])) || null;
  const heat = shares ? normalizeHeat(shares) : {};
  const rows = muscleRows(shares);
  const hasZones = Object.keys(heat).length > 0;
  const musclesText = g?.muscles || ex.muscle_group || '';

  const el = document.createElement('div');
  el.className = 'xi';
  el.setAttribute('role', 'dialog');
  el.setAttribute('aria-modal', 'true');
  el.setAttribute('aria-label', displayName(ex));
  el.innerHTML = `
    <div class="xi-back"></div>
    <div class="xi-sheet">
      <div class="xi-grab" aria-hidden="true"></div>
      <div class="xi-top">
        <div class="xi-titles">
          <b class="xi-title">${esc(displayName(ex))}</b>
          ${technicalName(ex) ? `<small class="muted">${esc(ex.name)}</small>` : ''}
        </div>
        <button type="button" class="xi-x" aria-label="Cerrar">×</button>
      </div>
      <div class="xi-body">
        ${g?.img ? `<div class="xi-anim">${guideThumbHtml(g, 'big')}</div>` : ''}

        <h3 class="xi-h">Músculos que trabaja</h3>
        ${hasZones ? `
          <div class="xi-muscles">
            <div class="xi-sil sil-container"></div>
            <ul class="xi-mlist">
              ${rows.map(r => `
                <li>
                  <span class="xi-mname">${esc(r.label)}${r.sub ? `<small class="muted">${esc(r.sub)}</small>` : ''}</span>
                  <span class="xi-bar"><i style="width:${Math.max(6, Math.round(r.pct * 100))}%"></i></span>
                  <span class="xi-pct">${Math.round(r.pct * 100)}%</span>
                </li>`).join('')}
            </ul>
          </div>` : `<p class="muted">${musclesText ? esc(musclesText) : 'No tengo los músculos de este ejercicio todavía.'}</p>`}

        <h3 class="xi-h">Cómo se hace</h3>
        ${g ? `<ol class="xi-steps">${g.how.map(s => `<li>${esc(s)}</li>`).join('')}</ol>`
            : `<p class="muted">No reconocí este ejercicio. En el entreno, tocá su nombre para elegir la ilustración que más se parezca.</p>`}

        <h3 class="xi-h">Tu historial</h3>
        ${historyHtml(ex)}
      </div>
    </div>`;
  document.body.appendChild(el);
  _open = el;

  el.querySelector('.xi-back').addEventListener('click', closeExerciseInfo);
  el.querySelector('.xi-x').addEventListener('click', closeExerciseInfo);
  document.addEventListener('keydown', onKey);

  if (hasZones) {
    const view = viewFor(heat);
    try {
      renderSilhouette(el.querySelector('.xi-sil'), { view, mode: 'heat', heat, showToggle: true });
    } catch (e) {
      console.warn('[exercise-info] silueta', e);
      el.querySelector('.xi-sil')?.remove();
    }
  }
}

// Activa "mantener presionado = ficha" en una lista. `nameOf(row)` devuelve
// el nombre del ejercicio de la fila (por defecto, data-name).
export function enableExerciseInfo(container, selector, nameOf = row => row.dataset.name) {
  container?.classList.add('lp-list');
  return onLongPress(container, selector, row => openExerciseInfo(nameOf(row)));
}

