// =========================================================
// js/features/routines.js
// Rutinas + constructor visual + modal crear/editar multi-día.
// ========================================================= 

import { state, DAY_KEYS, DAY_LABELS } from '../core/state.js';
import { icon } from '../core/icons.js';
import { modal } from '../core/ui.js';
import { saveLocal } from '../core/persistence.js';
import { USE_SUPABASE } from '../../config.js';
import * as SB from '../../supabase-client.js';
import { initMusclePicker } from './body/muscle-sheet.js';
import { openExercisePicker } from './exercise-picker.js';
import { $, $$, esc } from '../core/utils.js';
import { getPlan, activePlan, newPlan, planEditorHtml, bindPlanEditor, savePlan, persistSettings, currentPhase } from './routine-plan.js';
import { bindSetsEditor, setRoutineSets } from './routine-sets.js';

let _onDataChanged = null;
let _onUseRoutine = null;

// La tecla de decimales del teclado del teléfono: coma o punto según su idioma
const decimalKey = (1.5).toLocaleString().includes('.') ? '.' : ',';

// Devuelve array de días desde el string guardado
function parseDays(scheduled_day) {
  if (!scheduled_day) return [];
  return String(scheduled_day).split(',').map(s => s.trim()).filter(Boolean);
}

// Formatea el string de días para mostrar
function formatDays(scheduled_day) {
  const days = parseDays(scheduled_day);
  if (!days.length) return '';
  return days.map(d => (DAY_LABELS[d] || d).slice(0, 3)).join(' · ');
}

export function initRoutines({ onDataChanged, onUseRoutine } = {}) {
  _onDataChanged = onDataChanged || null;
  _onUseRoutine = onUseRoutine || null;
  $('#newRoutine').onclick = () => openRoutineModal();
  initMusclePicker();
}

export function renderRoutines() {
  $('#routineList').innerHTML = state.db.routines.map((r,i) => {
    const dayLabelStr = r.scheduled_day
      ? `<span class="tag tag-alt">${esc(formatDays(r.scheduled_day))}</span>`
      : '';
    const plan = activePlan(r);
    const planTag = plan
      ? (() => { const c = currentPhase(plan); return `<span class="tag">Ciclo ${c.index + 1}/${c.total}</span>`; })()
      : '';
    return `<div class="row">
       <div>
         <b>${esc(r.name)}</b> ${dayLabelStr} ${planTag}
         <div class="routine-ex">${r.ex.map(e => esc(typeof e === 'string' ? e : e.name)).join(' · ')}</div>
       </div>
       <div class="routine-actions">
         <button class="secondary" data-use-routine="${i}">Usar</button>
         <button class="secondary" data-edit-routine="${i}">Editar</button>
         <button class="danger" data-del-routine="${i}">Eliminar</button>
       </div>
     </div>`;
  }).join('') || '<div class="empty">No hay rutinas.</div>';

  $$('#routineList [data-use-routine]').forEach(b => {
    b.onclick = () => {
      const routine = state.db.routines[+b.dataset.useRoutine];
      if (_onUseRoutine) _onUseRoutine(routine);
      if (!routine.ex.length) alert('Esa rutina no tiene ejercicios.');
    };
  });

  $$('#routineList [data-edit-routine]').forEach(b => {
    b.onclick = () => openRoutineModal(state.db.routines[+b.dataset.editRoutine], +b.dataset.editRoutine);
  });

  $$('#routineList [data-del-routine]').forEach(b => {
    b.onclick = async () => {
      const r = state.db.routines[+b.dataset.delRoutine];
      if (!confirm(`¿Eliminar la rutina "${r.name}"?`)) return;
      try {
        if (USE_SUPABASE) await SB.deleteRoutine(r.id);
        else { state.db.routines.splice(+b.dataset.delRoutine, 1); saveLocal(); }
        await forgetRoutineSettings(r.id);
        if (_onDataChanged) await _onDataChanged();
      } catch (e) { alert('Error: ' + e.message); }
    };
  });
}

// Al eliminar una rutina se van también su plan y sus series.
async function forgetRoutineSettings(id) {
  const had = !!getPlan(id);
  if (had) delete state.settings.routinePlans[String(id)];
  if (!setRoutineSets(id, null) && !had) return;
  try { await persistSettings(); } catch (e) { console.warn('No se pudieron borrar los ajustes de la rutina', e); }
}

export function openRoutineModal(existing = null, index = -1) {
  const isEdit = !!existing;
  const initialEx = isEdit
    ? existing.ex.map(e => typeof e === 'string' ? e : e.name)
    : [];
  const initialDays = isEdit ? parseDays(existing.scheduled_day) : [];
  const existingPlan = isEdit ? getPlan(existing.id) : null;
  const planDraft = existingPlan ? structuredClone(existingPlan) : newPlan();

  const DAY_SHORT = { monday:'L', tuesday:'M', wednesday:'X', thursday:'J', friday:'V', saturday:'S', sunday:'D' };
  // Días ordenados: lunes a domingo
  const orderedDays = ['monday','tuesday','wednesday','thursday','friday','saturday','sunday'];

  const dayCheckboxes = orderedDays.map(k => `
    <label class="day-check">
      <input type="checkbox" data-day="${k}" ${initialDays.includes(k) ? 'checked' : ''}>
      <span title="${DAY_LABELS[k]}" aria-label="${DAY_LABELS[k]}">${DAY_SHORT[k]}</span>
    </label>
  `).join('');

  modal(
    isEdit ? 'Editar rutina' : 'Nueva rutina',
    `<div class="form">
       <label class="muted" for="rtTitle">Título de la rutina</label>
       <input id="rtTitle" name="gt-search-routine" class="input" placeholder="Ej. Upper A" value="${esc(existing?.name || '')}" autocomplete="off" autocorrect="off" spellcheck="false" enterkeyhint="done">

       <label class="muted">Qué días la hacés</label>
       <div id="rtDays" class="days-grid">${dayCheckboxes}</div>

       <div class="rt-sec-head"><span>Ejercicios <span id="rtCount"></span></span><small class="rt-hint" id="rtHint" hidden>Arrastrá ⠿ para cambiar el orden</small></div>
       <div id="rtAll" class="rt-all" hidden>
         <span class="rt-all-text"><b>Todos</b><small>Rango: 8${decimalKey}10 queda 8-10</small></span>
         <span class="rt-all-text rt-all-plan">El plan por ciclos pone las series y reps</span>
         <span class="rt-goal">
           <label><small>Series</small><input class="input rt-in" data-f="sets" type="text" inputmode="numeric" maxlength="2" placeholder="–" aria-label="Series de todos los ejercicios"></label>
           <span class="rt-x" aria-hidden="true">×</span>
           <label><small>Reps</small><input class="input rt-in" data-f="reps" type="text" inputmode="decimal" maxlength="7" placeholder="–" aria-label="Reps de todos los ejercicios"></label>
         </span>
         <span class="rt-all-end" aria-hidden="true"></span>
       </div>
       <div id="rtList" class="routine-builder"></div>

       <button type="button" class="rt-add-btn" id="rtAddEx">
         <span class="rt-add-plus" aria-hidden="true">${icon('plus', 20)}</span> Agregar ejercicios
       </button>

       <div id="rtPlan" class="rt-plan">${planEditorHtml(planDraft)}</div>

       <div class="actions modal-actions">
         <button class="secondary" id="cancelRt" type="button">Cancelar</button>
         <button class="primary" id="ok" type="button">${isEdit ? 'Guardar cambios' : 'Crear rutina'}</button>

       </div>
     </div>`,
    () => {
      const localState = [...initialEx];
      let planEditor = null;
      const setsEditor = bindSetsEditor({
        routineId: isEdit ? existing.id : null,
        allRow: $('#rtAll'), list: $('#rtList'),
        names: () => localState,
        planOn: () => $('#planEnabled').checked
      });

      const renderBuilder = () => {
        const list = $('#rtList');
        if (!localState.length) {
          list.innerHTML = '<div class="rt-empty">Todavía no hay ejercicios. Tocá «Agregar ejercicios» para elegirlos.</div>';
        } else {
          list.innerHTML = localState.map((name, i) => {
            return `
              <div class="rt-item" data-idx="${i}">
                <span class="rt-grip" data-idx="${i}" title="Arrastrar para ordenar" aria-label="Arrastrar para ordenar">${icon('grip', 20)}</span>
                <span class="rt-num">${i + 1}</span>
                <span class="rt-name">${esc(name)}</span>
                ${setsEditor.cellsHtml(name)}
                <div class="rt-item-actions">
                  <button class="rt-move" data-dir="up" data-idx="${i}" ${i === 0 ? 'disabled' : ''} title="Subir" aria-label="Subir">${icon('up', 18)}</button>
                  <button class="rt-move" data-dir="down" data-idx="${i}" ${i === localState.length - 1 ? 'disabled' : ''} title="Bajar" aria-label="Bajar">${icon('down', 18)}</button>
                  <button class="danger rt-remove" data-idx="${i}" title="Quitar" aria-label="Quitar">${icon('close', 18)}</button>
                </div>
              </div>`;
          }).join('');
        }
        $('#rtCount').textContent = localState.length ? `(${localState.length})` : '';
        $('#rtHint').hidden = localState.length < 2;
        planEditor?.renderRefs();
        setsEditor.bindRows();

        $$('#rtList .rt-move').forEach(btn => {
          btn.onclick = () => {
            const i = +btn.dataset.idx;
            const dir = btn.dataset.dir;
            const j = dir === 'up' ? i - 1 : i + 1;
            if (j < 0 || j >= localState.length) return;
            [localState[i], localState[j]] = [localState[j], localState[i]];
            renderBuilder();
          };
        });
        // Arrastrar desde los puntitos para cambiar el orden
        $$('#rtList .rt-grip').forEach(grip => {
          grip.onpointerdown = ev => {
            const row = grip.closest('.rt-item');
            const listEl = $('#rtList');
            if (!row || !listEl) return;
            ev.preventDefault();
            grip.setPointerCapture?.(ev.pointerId);
            row.classList.add('is-dragging');
            const move = e => {
              const rows = [...listEl.querySelectorAll('.rt-item:not(.is-dragging)')];
              const after = rows.find(el => {
                const b = el.getBoundingClientRect();
                return e.clientY < b.top + b.height / 2;
              });
              if (after) listEl.insertBefore(row, after); else listEl.appendChild(row);
              // Cerca del borde de la ventana, la lista se mueve sola
              const box = listEl.closest('.modal-box');
              const b = box?.getBoundingClientRect();
              if (b && e.clientY > b.bottom - 70) box.scrollTop += 10;
              else if (b && e.clientY < b.top + 70) box.scrollTop -= 10;
            };
            const up = () => {
              grip.onpointermove = null; grip.onpointerup = null; grip.onpointercancel = null;
              row.classList.remove('is-dragging');
              const order = [...listEl.querySelectorAll('.rt-item')].map(el => localState[+el.dataset.idx]);
              localState.splice(0, localState.length, ...order);
              renderBuilder();
            };
            grip.onpointermove = move;
            grip.onpointerup = up;
            grip.onpointercancel = up;
          };
        });
        $$('#rtList .rt-remove').forEach(btn => {
          btn.onclick = () => {
            localState.splice(+btn.dataset.idx, 1);
            renderBuilder();
          };
        });
      };

      planEditor = bindPlanEditor($('#rtPlan'), planDraft, () => localState);
      $('#planEnabled').addEventListener('change', renderBuilder);
      renderBuilder();   // al editar, mostrar ya los ejercicios de la rutina (con su orden)

      const addNames = (names) => {
        names.forEach(n => { if (!localState.includes(n)) localState.push(n); });
        renderBuilder();
      };
      $('#rtAddEx').onclick = () => openExercisePicker({
        already: localState,
        onDone: addNames
      });
      $('#cancelRt').onclick = () => $('#modal').classList.add('hidden');

          $('#ok').onclick = async () => {
  const name = $('#rtTitle').value.trim();
  const checkedDays = $$('#rtDays input[data-day]:checked').map(cb => cb.dataset.day);
  const day = checkedDays.length ? checkedDays.join(',') : null;
  if (!name) return alert('Ponle un nombre a la rutina.');
  if (!localState.length) return alert('Añade al menos un ejercicio.');
  const plan = planEditor.read();
  if (plan.enabled && !plan.phases.length) return alert('Pon las repeticiones de al menos un ciclo, o apaga "Planificar por ciclos".');

  const okBtn = $('#ok');
  const originalHTML = okBtn.innerHTML;

  okBtn.disabled = true;
  okBtn.innerHTML = `<span class="spinner"></span>Guardando...`;

  const start = Date.now();

  try {
    let routineId = isEdit ? existing.id : null;
    if (USE_SUPABASE) {
      if (isEdit) await SB.updateRoutine(existing.id, name, localState, state.db.exercises, day);
      else routineId = (await SB.addRoutine(name, localState, state.db.exercises, day))?.id ?? null;
    } else {
      if (isEdit) {
        state.db.routines[index].name = name;
        state.db.routines[index].ex = localState;
        state.db.routines[index].scheduled_day = day;
      } else {
        routineId = Date.now();
        state.db.routines.push({ id: routineId, name, ex: localState, scheduled_day: day });
      }
      saveLocal();
    }

    // El plan es opcional: solo se guarda si se activó o si la rutina ya tenía uno
    // (apagado se conserva, por si lo vuelves a encender).
    // Las series y reps van en los mismos ajustes: se guarda todo junto.
    if (routineId != null) {
      const setsChanged = setRoutineSets(routineId, setsEditor.read());
      try {
        if (plan.enabled || existingPlan) await savePlan(routineId, plan);
        else if (setsChanged) await persistSettings();
      } catch (e) { alert('La rutina se guardó, pero sus series, reps o ciclos no: ' + e.message); }
    }

    const elapsed = Date.now() - start;
    if (elapsed < 350) await new Promise(r => setTimeout(r, 350 - elapsed));

    // Restaurar el botón antes de cerrar
    okBtn.disabled = false;
    okBtn.innerHTML = originalHTML;

    // Cerrar y limpiar
    $('#modal').classList.add('hidden');
    $('#modalBody').innerHTML = '';

    if (_onDataChanged) await _onDataChanged();
  } catch (e) {
    alert('Error: ' + e.message);
    okBtn.disabled = false;
    okBtn.innerHTML = originalHTML;
  }
};
    }
  );
}
