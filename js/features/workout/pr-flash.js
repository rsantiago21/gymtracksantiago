// =========================================================
// js/features/workout/pr-flash.js
// Récord: al marcar una serie que supera tu mejor marca en ese ejercicio,
// aparece una celebración corta (récord de peso o de reps), el teléfono
// vibra y los músculos que trabaja brillan un momento en la silueta.
// Las reglas de qué es récord están en js/core/records.js.
// =========================================================
import { state } from '../../core/state.js';
import { displayToKg, parseNum, findExerciseByName, kgToDisplay, unitLabel, esc } from '../../core/utils.js';
import { indexAnatomy, exerciseShares } from '../body/heatmap.js';
import { classifyRecord, workSetsOf } from '../../core/records.js';
import { normKind } from '../../core/set-kind.js';
import { icon } from '../../core/icons.js';

const isWarm = k => normKind(k) === 'warmup';
const fmtW = kg => `${String(kgToDisplay(kg)).replace('.', ',')} ${unitLabel()}`;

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

// Tarjeta de celebración en el centro de la pantalla. Se va sola o al tocarla.
export function showRecordCelebration({ title, name, detail, before }) {
  document.querySelector('.pr-celebrate')?.remove();
  const el = document.createElement('div');
  el.className = 'pr-celebrate';
  el.setAttribute('role', 'status');
  el.setAttribute('aria-live', 'polite');
  const bits = Array.from({ length: 14 }, (_, i) =>
    `<i style="--a:${Math.round(i * 360 / 14)}deg;--d:${(i % 3) * 60}ms"></i>`).join('');
  el.innerHTML = `
    <div class="pr-card">
      <div class="pr-burst" aria-hidden="true">${bits}</div>
      <div class="pr-trophy">${icon('trophy', 34)}</div>
      <div class="pr-title">${esc(title)}</div>
      <div class="pr-name">${esc(name)}</div>
      <div class="pr-detail">${esc(detail)}</div>
      ${before ? `<div class="pr-before">${esc(before)}</div>` : ''}
    </div>`;
  const close = () => { el.classList.add('out'); setTimeout(() => el.remove(), 250); };
  el.onclick = close;
  document.body.appendChild(el);
  setTimeout(close, 3200);
}

function doneSetsInCard(card, except) {
  const out = [];
  card.querySelectorAll('.set-row.done').forEach(r => {
    if (r === except || isWarm(r.dataset.kind)) return;
    const w = displayToKg(parseNum(r.querySelector('.weight')?.value) || 0) || 0;
    const reps = parseNum(r.querySelector('.reps')?.value) || 0;
    if (reps > 0) out.push({ w, reps });
  });
  return out;
}

function checkRow(row) {
  if (!row?.classList.contains('done')) return;
  if (isWarm(row.dataset.kind)) return;
  const card = row.closest('.exercise-card');
  const name = card?.dataset.exercise;
  if (!name || card.dataset.type === 'cardio' || card.dataset.type === 'time') return;
  const w = displayToKg(parseNum(row.querySelector('.weight')?.value) || 0) || 0;
  const reps = parseNum(row.querySelector('.reps')?.value) || 0;
  if (!(reps > 0)) return;
  // Si desmarcas y vuelves a marcar la misma serie, no se celebra dos veces
  const sig = `${w}x${reps}`;
  if (row.dataset.prDone === sig) return;

  const saved = workSetsOf(state.db.workouts, name);
  const rec = classifyRecord(w, reps, [...saved, ...doneSetsInCard(card, row)]);
  if (!rec || !saved.length) return;
  row.dataset.prDone = sig;

  const detail = w > 0 ? `${fmtW(w)} × ${reps}` : `${reps} reps`;
  let title, before;
  if (rec.type === 'weight') {
    title = '¡Récord de peso!';
    before = `Antes: ${fmtW(rec.prevW)} × ${rec.prevReps}`;
  } else {
    title = '¡Récord de reps!';
    before = rec.prevReps > 0
      ? (rec.prevW > 0 ? `Antes: ${fmtW(rec.prevW)} × ${rec.prevReps}` : `Antes: ${rec.prevReps} reps`)
      : '';
  }
  flashZones(name);
  showRecordCelebration({ title, name, detail, before });
  try { navigator.vibrate?.([40, 60, 40]); } catch { /* sin vibración */ }
}

// Después de que la fila quede marcada (el ✓ de la tabla o el del cuadro)
document.addEventListener('click', e => {
  const btn = e.target?.closest?.('#exerciseLog .check-btn');
  if (!btn) return;
  const row = btn.closest('.set-row');
  setTimeout(() => checkRow(row), 60);
});
