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
import { openMusclePicker, initMusclePicker } from './body/muscle-sheet.js';
import { $, $$, esc, normalizeForSearch, activeExercises } from '../core/utils.js';
import { getPlan, activePlan, newPlan, planEditorHtml, bindPlanEditor, savePlan, deletePlan, currentPhase } from './routine-plan.js';

let _onDataChanged = null;
let _onUseRoutine = null;

function findExercise(name) {
  return state.db.exercises.find(e => e.name.toLowerCase() === name.toLowerCase());
}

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
        await deletePlan(r.id);
        if (_onDataChanged) await _onDataChanged();
      } catch (e) { alert('Error: ' + e.message); }
    };
  });
}

export function openRoutineModal(existing = null, index = -1) {
  const isEdit = !!existing;
  const initialEx = isEdit
    ? existing.ex.map(e => typeof e === 'string' ? e : e.name)
    : [];
  const initialDays = isEdit ? parseDays(existing.scheduled_day) : [];
  const existingPlan = isEdit ? getPlan(existing.id) : null;
  const planDraft = existingPlan ? structuredClone(existingPlan) : newPlan();

  // Días ordenados: lunes a domingo
  const orderedDays = ['monday','tuesday','wednesday','thursday','friday','saturday','sunday'];

  const dayCheckboxes = orderedDays.map(k => `
    <label class="day-check">
      <input type="checkbox" data-day="${k}" ${initialDays.includes(k) ? 'checked' : ''}>
      <span>${DAY_LABELS[k]}</span>
    </label>
  `).join('');

  modal(
    isEdit ? 'Editar rutina' : 'Nueva rutina',
    `<div class="form">
       <label class="muted" for="rtTitle">Título de la rutina</label>
       <input id="rtTitle" name="gt-search-routine" class="input" placeholder="Ej. Upper A" value="${esc(existing?.name || '')}" autocomplete="off" autocorrect="off" spellcheck="false" enterkeyhint="done">

       <label class="muted">Días programados</label>
       <div id="rtDays" class="days-grid">${dayCheckboxes}</div>

       <label class="muted">Ejercicios <span id="rtCount" class="muted" style="font-weight:400"></span><small class="rt-hint">Arrastrá los puntitos o usá las flechas para cambiar el orden</small></label>
       <div id="rtList" class="routine-builder"></div>

       <div class="rt-add">
  <input id="rtSearch" name="gt-exercise-search" type="search" inputmode="search" enterkeyhint="search" class="input" placeholder="Buscar ejercicio para añadir..." autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false" aria-label="Buscar ejercicio para añadir">
  <div id="rtResults" class="rt-results hidden"></div>
</div>
<button class="secondary" id="rtMusclePicker" type="button" style="margin-top:8px">
  Por músculo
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

      const renderBuilder = () => {
        const list = $('#rtList');
        if (!localState.length) {
          list.innerHTML = '<div class="empty" style="padding:14px 0;font-size:13px">Aún no has añadido ejercicios.</div>';
        } else {
          list.innerHTML = localState.map((name, i) => {
            const ex = findExercise(name);
            return `
              <div class="rt-item" data-idx="${i}">
                <span class="rt-grip" data-idx="${i}" title="Arrastrar para ordenar" aria-label="Arrastrar para ordenar">${icon('grip', 20)}</span>
                <span class="rt-num">${i + 1}</span>
                <span class="rt-name">${esc(name)}</span>
                ${ex?.muscle_group ? `<span class="tag">${esc(ex.muscle_group)}</span>` : ''}
                <div class="rt-item-actions">
                  <button class="rt-move" data-dir="up" data-idx="${i}" ${i === 0 ? 'disabled' : ''} title="Subir" aria-label="Subir">${icon('up', 18)}</button>
                  <button class="rt-move" data-dir="down" data-idx="${i}" ${i === localState.length - 1 ? 'disabled' : ''} title="Bajar" aria-label="Bajar">${icon('down', 18)}</button>
                  <button class="danger rt-remove" data-idx="${i}" title="Quitar" aria-label="Quitar">${icon('close', 18)}</button>
                </div>
              </div>`;
          }).join('');
        }
        $('#rtCount').textContent = localState.length ? `(${localState.length})` : '';
        planEditor?.renderRefs();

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

      const renderResults = (query) => {
        const q = query.trim().toLowerCase();
        const results = $('#rtResults');

        if (!q) {
          results.classList.add('hidden');
          results.innerHTML = '';
          return;
        }

        const matches = activeExercises()
  .filter(e => normalizeForSearch(e.name).includes(q))
  .slice(0, 8);

        if (!matches.length) {
          results.innerHTML = '<div class="rt-noresults">Sin resultados</div>';
          results.classList.remove('hidden');
          return;
        }

        results.innerHTML = matches.map(e => `
          <button class="rt-result" data-name="${esc(e.name)}" type="button">
            <span>${esc(e.name)}</span>
            ${e.muscle_group ? `<span class="tag">${esc(e.muscle_group)}</span>` : ''}
          </button>
        `).join('');
        results.classList.remove('hidden');

        $$('#rtResults .rt-result').forEach(btn => {
          btn.onclick = () => {
            const name = btn.dataset.name;
            if (!localState.includes(name)) localState.push(name);
            $('#rtSearch').value = '';
            renderResults('');
            renderBuilder();
            $('#rtSearch').focus();
          };
        });
      };

      planEditor = bindPlanEditor($('#rtPlan'), planDraft, () => localState);
      renderBuilder();   // al editar, mostrar ya los ejercicios de la rutina (con su orden)

      $('#rtSearch').oninput = (e) => renderResults(e.target.value);
      $('#rtSearch').onfocus = (e) => renderResults(e.target.value);
      // Botón "Por músculo"
      $('#rtMusclePicker').onclick = () => {
        openMusclePicker({
          onPick: (name) => {
            if (!localState.includes(name)) localState.push(name);
            renderBuilder();
          }
        });
      };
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
    if (routineId != null && (plan.enabled || existingPlan)) {
      try { await savePlan(routineId, plan); }
      catch (e) { alert('La rutina se guardó, pero el plan de ciclos no: ' + e.message); }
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
