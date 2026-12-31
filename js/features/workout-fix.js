// =========================================================
// js/features/workout-fix.js
// Corregir un entreno guardado: cambiar un peso, unas reps, los segundos o el
// tipo de una serie, quitarla o agregar otra. Se abre desde el historial.
//  - Entreno ya subido: cambia en Supabase solo las series tocadas (hace
//    falta señal). Si se corta a la mitad, lo demás queda como estaba.
//  - Entreno por subir: cambia en la cola del teléfono.
// Los récords, los gráficos y la silueta salen del historial: se corrigen solos.
// =========================================================
import { $, $$, esc, fmtDateTime, kgToDisplay, displayToKg, unitLabel, parseNum } from '../core/utils.js';
import { icon } from '../core/icons.js';
import { modal, closeModal } from '../core/ui.js';
import { state } from '../core/state.js';
import { saveLocal } from '../core/persistence.js';
import { normKind } from '../core/set-kind.js';
import { updatePendingWorkout, isNetworkError } from '../core/offline.js';
import { openSetKindMenu, paintSetNumbers } from './workout/set-kind-menu.js';
import { USE_SUPABASE } from '../../config.js';
import * as SB from '../../supabase-client.js';

const fieldsOf = (type) => type === 'cardio'
  ? [{ k: 'min', label: 'min', mode: 'numeric' }, { k: 'km', label: 'km', mode: 'decimal' }]
  : type === 'time' ? [{ k: 'sec', label: 'seg', mode: 'numeric' }]
  : [{ k: 'w', label: unitLabel(), mode: 'decimal' }, { k: 'reps', label: 'reps', mode: 'numeric' }];

const show = (s, k) => {
  const v = k === 'w' ? (s.w ? kgToDisplay(s.w) : '') : k === 'reps' ? s.reps
    : k === 'sec' ? s.duration_sec : k === 'min' ? (s.duration_sec ? Math.round(s.duration_sec / 60) : '') : s.distance_km;
  return v ? String(v).replace('.', ',') : '';
};

// Una serie guardada con otro formato (p. ej. segundos en un ejercicio de reps)
// se corrige con los campos de lo que tiene anotado.
function blockType(b) {
  if (b.type === 'cardio' || b.type === 'time') return b.type;
  return b.sets.length && b.sets.every(s => s.duration_sec && !s.reps) ? 'time' : b.type || 'weight';
}

function rowHtml(s, type, bi, si) {
  const kind = normKind(s.kind);
  return `<div class="set-row fix-row${kind !== 'normal' ? ` kind-${kind}` : ''}" ${kind !== 'normal' ? `data-kind="${kind}"` : ''} data-b="${bi}" data-s="${si}">
    <button type="button" class="set-num"></button>
    ${fieldsOf(type).map(f => { const v = show(s, f.k); return `<label class="fix-f"><input class="input" data-k="${f.k}" data-was="${esc(v)}" value="${esc(v)}" type="text" inputmode="${f.mode}" data-numeric="${f.mode === 'decimal' ? 'decimal' : 'integer'}" enterkeyhint="done" autocomplete="off" aria-label="${f.label}"><small>${f.label}</small></label>`; }).join('')}
    <button type="button" class="fix-del" aria-label="Quitar serie">${icon('close', 16)}</button>
  </div>`;
}

// Lee una fila. Un campo que no se tocó queda idéntico a lo guardado
// (en libras, convertir ida y vuelta lo movería unos gramos).
function readRow(row, orig) {
  const s = { w: 0, reps: 0, duration_sec: null, distance_km: null, note: '', ...(orig || {}) };
  s.kind = normKind(row.dataset.kind);
  row.querySelectorAll('input[data-k]').forEach(inp => {
    if (orig && inp.value === inp.dataset.was) return;
    const v = parseNum(inp.value) || 0;
    if (inp.dataset.k === 'w') s.w = displayToKg(v) || 0;
    if (inp.dataset.k === 'reps') s.reps = Math.round(v);
    if (inp.dataset.k === 'sec') s.duration_sec = Math.round(v) || null;
    if (inp.dataset.k === 'min') s.duration_sec = Math.round(v * 60) || null;
    if (inp.dataset.k === 'km') s.distance_km = v || null;
  });
  return s;
}
const isEmpty = s => !s.w && !s.reps && !s.duration_sec && !s.distance_km;

export function openWorkoutFix(w, { onSaved } = {}) {
  modal('Corregir entreno', `
    <div class="form fix-form">
      <p class="muted">${esc(w.name)} · ${esc(fmtDateTime(w.date))}</p>
      ${w.ex.map((b, bi) => `
        <div class="exercise-card fix-block" data-b="${bi}">
          <b>${esc(b.name)}</b>
          <div class="sets">${b.sets.map((s, si) => rowHtml(s, blockType(b), bi, si)).join('')}</div>
          ${b.exercise_id != null ? `<button type="button" class="fix-add" data-b="${bi}">+ Serie</button>` : ''}
        </div>`).join('')}
      <button type="button" class="primary" id="fixSave">Guardar cambios</button>
    </div>`, () => {
    const root = $('#modalBody .fix-form');
    const paint = () => root.querySelectorAll('.fix-block').forEach(paintSetNumbers);
    paint();
    root.onclick = (e) => {
      const row = e.target.closest('.fix-row');
      if (row && e.target.closest('.set-num')) { openSetKindMenu(row, e.target.closest('.set-num'), { onPick: paint }); return; }
      if (row && e.target.closest('.fix-del')) { row.remove(); paint(); return; }
      const add = e.target.closest('.fix-add');
      if (add) {
        const bi = +add.dataset.b, box = add.parentElement.querySelector('.sets'), last = [...box.querySelectorAll('.fix-row')].pop();
        // Arranca igual a la última, que es lo que casi siempre faltó anotar.
        const base = last ? readRow(last, w.ex[bi].sets[+last.dataset.s]) : {};
        box.insertAdjacentHTML('beforeend', rowHtml({ ...base, kind: 'normal' }, blockType(w.ex[bi]), bi, -1));
        paint();
      }
    };
    root.addEventListener('keydown', e => { if (e.key === 'Enter' && e.target.matches('input')) e.target.blur(); });
    const save = $('#fixSave');
    save.onclick = async () => {
      if (save.disabled) return;
      const blocks = w.ex.map((b, bi) => {
        const rows = $$(`#modalBody .fix-row[data-b="${bi}"]`);
        const sets = rows.map(r => {
          const si = +r.dataset.s;
          const { id, note, ...rest } = readRow(r, si >= 0 ? b.sets[si] : null);
          return { ...rest, note: si >= 0 ? note : '', ...(si >= 0 && id != null ? { id } : {}) };
        }).filter(s => !isEmpty(s));
        // La nota del ejercicio viaja en su primera serie: si se quita esa, pasa a la que sigue.
        const note = b.sets[0]?.note;
        if (note && sets.length && !sets.some(s => s.note === note)) sets[0].note = note;
        return { ...b, sets };
      });
      if (!blocks.some(b => b.sets.length)) { alert('El entreno quedaría vacío. Para borrarlo usá Eliminar.'); return; }
      save.disabled = true;
      save.textContent = 'Guardando…';
      try {
        if (w.pending) updatePendingWorkout(String(w.id).replace(/^pending-/, ''), blocks);
        else if (USE_SUPABASE) await SB.updateWorkoutSets(w.id, w.ex, blocks);
        else {
          const it = state.db.workouts.find(x => x.id === w.id);
          if (it) it.ex = blocks.filter(b => b.sets.length);
          saveLocal();
        }
        closeModal();
        await onSaved?.();
      } catch (err) {
        save.disabled = false;
        save.textContent = 'Guardar cambios';
        alert(isNetworkError(err)
          ? 'Para corregir un entreno ya subido hace falta señal. Tus cambios siguen acá: probá de nuevo cuando vuelva.'
          : 'No se pudo guardar: ' + (err.message || err));
      }
    };
  });
}
