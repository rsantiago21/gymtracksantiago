// =========================================================
// js/features/workout/history-hints.js
// En cada tarjeta del entreno:
//  - "Anterior" de cada serie emparejado por tipo (calentamiento con
//    calentamiento, serie de trabajo con serie de trabajo) y cuándo fue.
//  - Sugerencia de subir el peso si la vez anterior completaste todas
//    las reps. Es solo una ayuda: "Usar" pone el peso nuevo en las series
//    que faltan y "Volver" lo deja como estaba. Nunca cambia nada solo.
// La tabla sigue siendo la fuente de verdad (el borrador guarda los campos).
// =========================================================
import { state } from '../../core/state.js';
import { esc, kgToDisplay, unitLabel, parseNum } from '../../core/utils.js';
import { normKind } from '../../core/set-kind.js';
import { previousSession, matchPrevSets, bumpSuggestion, agoText } from '../../core/progression.js';

const comma = n => String(n).replace('.', ',');

export function prevSetText(prev, type) {
  if (!prev) return '';
  const unit = unitLabel();
  if (type === 'cardio') {
    const m = prev.duration_sec ? Math.round(prev.duration_sec / 60) : 0;
    return `${m}min${prev.distance_km ? ` / ${prev.distance_km}km` : ''}`;
  }
  if (type === 'time') return `${prev.duration_sec || 0}s`;
  return `${comma(kgToDisplay(prev.w || 0))} ${unit} × ${prev.reps || 0}`;
}

// Series que cuentan para subir peso: normales y al fallo.
function isWorkRow(r) {
  const k = normKind(r.dataset.kind);
  return k !== 'warmup' && k !== 'drop';
}

function workRows(card, { pending = false } = {}) {
  return [...card.querySelectorAll('.set-row')]
    .filter(isWorkRow)
    .filter(r => !pending || !r.classList.contains('done'));
}

export function bumpOf(card) {
  try { return card?.dataset.bump ? JSON.parse(card.dataset.bump) : null; } catch { return null; }
}

// ¿Ya está usando el peso sugerido (en alguna serie de trabajo)?
export function bumpApplied(card) {
  const b = bumpOf(card);
  if (!b) return false;
  return workRows(card).some(r => (parseNum(r.querySelector('.weight')?.value) || 0) >= b.to - 0.01);
}

// Pone el peso sugerido (on) o el de la vez anterior (off) en las series
// de trabajo que faltan. Las ya marcadas no se tocan.
export function applyBump(card, on = true) {
  const b = bumpOf(card);
  if (!b) return;
  const val = String(on ? b.to : b.from);
  workRows(card, { pending: true }).forEach(r => {
    const inp = r.querySelector('.weight');
    if (!inp) return;
    inp.value = val;
    inp.dispatchEvent(new Event('input', { bubbles: true }));
  });
  paintBump(card);
  if (navigator.vibrate) navigator.vibrate(8);
}

// Texto corto para el panel de abajo (o '' si no aplica a esta fila).
export function dockBumpText(card, row) {
  const b = bumpOf(card);
  if (!b || !row || row.classList.contains('done') || !isWorkRow(row) || row.dataset.target) return '';
  if (bumpApplied(card)) return '';
  return `↑ Probá ${comma(b.to)} ${unitLabel()} · tocá para usar`;
}

export function paintBump(card) {
  const box = card?.querySelector('.ex-bump');
  if (!box) return;
  const b = bumpOf(card);
  const applied = b && bumpApplied(card);
  const pending = b ? workRows(card, { pending: true }).length : 0;
  if (!b || (!applied && !pending)) {
    box.classList.add('hidden');
    box.innerHTML = '';
    box.dataset.state = '';
    return;
  }
  const unit = unitLabel();
  const st = applied ? 'on' : 'off';
  box.classList.remove('hidden');
  if (box.dataset.state === st && box.dataset.to === String(b.to)) return;
  box.dataset.state = st;
  box.dataset.to = String(b.to);
  box.innerHTML = applied
    ? `<span>Subiste a <b>${esc(comma(b.to))} ${unit}</b>.</span>
       <button type="button" class="ex-bump-btn" data-bump="off">Volver a ${esc(comma(b.from))}</button>`
    : `<span><b>↑ Probá ${esc(comma(b.to))} ${unit}</b> · la vez pasada hiciste todas las reps (${b.sets} × ${b.reps} con ${esc(comma(b.from))} ${unit}).</span>
       <button type="button" class="ex-bump-btn primary" data-bump="on">Usar</button>`;
  box.querySelector('.ex-bump-btn').onclick = (e) => {
    e.stopPropagation();
    applyBump(card, e.currentTarget.dataset.bump === 'on');
  };
}

function reachedGoal(card, sets) {
  let t = null;
  try { t = card.dataset.targets ? JSON.parse(card.dataset.targets).find(x => x?.reps) : null; } catch {}
  const top = t?.repsMax || t?.reps || 0;
  return !top || sets.filter(s => !['warmup', 'drop'].includes(normKind(s.kind))).every(s => (+s.reps || 0) >= top);
}

// Recalcula "Anterior" de cada fila (por tipo), la fecha y la sugerencia.
export function refreshHistoryHints(card, { workouts = state.db.workouts } = {}) {
  if (!card) return;
  const name = card.dataset.exercise;
  const type = card.dataset.type || 'weight';
  const prev = name ? previousSession(name, workouts) : null;
  const rows = [...card.querySelectorAll('.set-row')];
  const matched = matchPrevSets(prev?.sets, rows.map(r => r.dataset.kind));
  const unit = unitLabel();

  rows.forEach((r, i) => {
    const p = matched[i];
    r.dataset.prev = p ? JSON.stringify(p) : '';
    const text = prevSetText(p, type);
    const cell = r.querySelector('.set-prev');
    if (cell) {
      if (cell.classList.contains('set-prev-plan')) {
        let small = cell.querySelector('small');
        if (text) {
          if (!small) { small = document.createElement('small'); cell.appendChild(small); }
          small.textContent = 'ant. ' + text;
        } else if (small) small.remove();
      } else {
        cell.textContent = text || '—';
      }
    }
    if (type !== 'cardio' && type !== 'time') {
      // La meta de reps (o el peso del plan) se queda en gris; lo demás, de la vez anterior.
      let tg = null;
      try { tg = r.dataset.target ? JSON.parse(r.dataset.target) : null; } catch {}
      const w = r.querySelector('.weight');
      const reps = r.querySelector('.reps');
      if (w && !tg?.w) w.placeholder = p?.w ? comma(kgToDisplay(p.w)) : unit;
      if (reps && !tg?.reps) reps.placeholder = p?.reps ? String(p.reps) : 'reps';
    }
  });

  // Cuándo fue la vez anterior
  card.dataset.prevAgo = prev ? agoText(prev.date) : '';
  const meta = card.querySelector('.ex-meta');
  if (meta) {
    let tag = meta.querySelector('.tag-prev');
    if (prev) {
      if (!tag) { tag = document.createElement('span'); tag.className = 'tag tag-prev'; meta.appendChild(tag); }
      tag.textContent = 'Anterior: ' + card.dataset.prevAgo;
    } else if (tag) tag.remove();
  }

  // Sugerencia de subir (no con plan por ciclos: el plan ya dice el peso).
  // Con una meta de reps en la rutina, solo si la vez anterior llegaste arriba del rango.
  const b = !card.dataset.planInfo && prev && reachedGoal(card, prev.sets)
    ? bumpSuggestion(prev.sets, { exerciseName: name, workouts, unit, type })
    : null;
  if (b) card.dataset.bump = JSON.stringify(b);
  else delete card.dataset.bump;
  paintBump(card);
}
