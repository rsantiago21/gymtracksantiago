// =========================================================
// js/features/workout/pr-flash.js
// Récord: al marcar una serie que supera tu mejor marca en ese ejercicio
// (1RM estimado, como en Progreso), los músculos que trabaja brillan un
// momento en la silueta y aparece un aviso corto.
// =========================================================
import { state } from '../../core/state.js';
import { displayToKg, parseNum, findExerciseByName } from '../../core/utils.js';
import { indexAnatomy, exerciseShares } from '../body/heatmap.js';
import { showStageTip } from '../../core/body-stage.js';

const isWarm = k => k === 'warmup';
const e1rm = (w, reps) => (+w || 0) * (1 + (+reps || 0) / 30);
const celebrated = new Map();   // ejercicio -> mejor marca ya celebrada en este entreno

function bestBefore(name) {
  let best = 0;
  const key = String(name).trim().toLowerCase();
  (state.db.workouts || []).forEach(w => (w.ex || []).forEach(b => {
    if (String(b.name || '').trim().toLowerCase() !== key) return;
    (b.sets || []).forEach(s => { if (!isWarm(s.kind)) best = Math.max(best, e1rm(s.w, s.reps)); });
  }));
  return best;
}

function flashZones(name) {
  const ex = findExerciseByName(name);
  let shares = null;
  try { shares = exerciseShares(ex?.id, ex, indexAnatomy(state.db.exerciseAnatomy)); } catch { shares = null; }
  const zones = Object.entries(shares || {}).filter(([, v]) => v >= 0.15).map(([z]) => z.startsWith('chest') ? 'chest' : z);
  const svgs = document.querySelectorAll('#stageSlot svg, .sil-hero-stage svg');
  const pieces = [];
  svgs.forEach(svg => new Set(zones).forEach(z =>
    svg.querySelectorAll(`.sil-piece[data-zone="${z}"]`).forEach(el => pieces.push(el))
  ));
  pieces.forEach(el => { el.classList.remove('pr-flash'); void el.getBoundingClientRect?.(); el.classList.add('pr-flash'); });
  setTimeout(() => pieces.forEach(el => el.classList.remove('pr-flash')), 2400);
}

function checkRow(row) {
  if (!row?.classList.contains('done')) return;
  if (isWarm(row.dataset.kind)) return;
  const card = row.closest('.exercise-card');
  const name = card?.dataset.exercise;
  if (!name || card.dataset.type === 'cardio' || card.dataset.type === 'time') return;
  const w = displayToKg(parseNum(row.querySelector('.weight')?.value) || 0) || 0;
  const reps = parseNum(row.querySelector('.reps')?.value) || 0;
  const now = e1rm(w, reps);
  if (!(w > 0 && reps > 0)) return;
  const before = Math.max(bestBefore(name), celebrated.get(name) || 0);
  if (!(before > 0) || now <= before + 0.01) return;
  celebrated.set(name, now);
  flashZones(name);
  showStageTip(`¡Récord en ${name}!`);
  try { navigator.vibrate?.(40); } catch { /* sin vibración */ }
}

// Después de que la fila quede marcada (el ✓ de la tabla o el del cuadro)
document.addEventListener('click', e => {
  const btn = e.target?.closest?.('#exerciseLog .check-btn');
  if (!btn) return;
  const row = btn.closest('.set-row');
  setTimeout(() => checkRow(row), 60);
});

// Al empezar un entreno nuevo, se olvidan los récords celebrados
document.addEventListener('gymtrack:workout-start', () => celebrated.clear());
