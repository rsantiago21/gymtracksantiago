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
import { getPlan, activePlan, newPlan, planEditorHtml, bindPlanEditor, savePlan, persistSettings, currentPhase, phaseWord, raiseHtml, bindRaise, nextText } from './routine-plan.js';
import { bindSetsEditor, routineNote, setRoutineSets } from './routine-sets.js';
import { workoutTextHtml, bindWorkoutText, createMissing, forgetWorkoutText } from './routine-text-ui.js';
import { openPlanImport } from './plan-import.js';

let _onDataChanged = null;
let _onUseRoutine = null;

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
  $('#importPlan').onclick = () => openPlanImport({ onDone: () => _onDataChanged?.() });
  initMusclePicker();
}

export function renderRoutines() {
  $('#routineList').innerHTML = state.db.routines.map((r,i) => {
    const dayLabelStr = r.scheduled_day
      ? `<span class="tag tag-alt">${esc(formatDays(r.scheduled_day))}</span>`
      : '';
    const plan = activePlan(r);
    const planTag = plan
      ? (() => { const c = currentPhase(plan); return `<span class="tag">${c.done ? 'Terminado' : `${phaseWord(plan)} ${c.index + 1}/${c.total}`}</span>`; })()
      : '';
    return `<div class="row">
       <div>
         <b>${esc(r.name)}</b> ${dayLabelStr} ${planTag}
         <div class="routine-ex">${r.ex.map(e => esc(typeof e === 'string' ? e : e.name)).join(' · ')}</div>
         ${routineNote(r) ? `<div class="routine-ex">${esc(routineNote(r))}</div>` : ''}
         ${nextText(plan) ? `<div class="routine-ex">${esc(nextText(plan))}</div>` : ''}
         ${raiseHtml(r)}
       </div>
       <div class="routine-actions">
         <button class="secondary" data-use-routine="${i}">Usar</button>
         <button class="secondary" data-edit-routine="${i}">Editar</button>
         <button class="danger" data-del-routine="${i}">Eliminar</button>
       </div>
     </div>`;
  }).join('') || '<div class="empty">No hay rutinas.</div>';

  bindRaise($('#routineList'), renderRoutines);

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
  const oldNote = isEdit ? routineNote(existing) : '';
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
       <p class="rt-write-msg" id="rtReadMsg" role="status" aria-live="polite" hidden></p>
       <div id="rtList" class="routine-builder"></div>
       <div id="rtLoose"></div>

       <button type="button" class="rt-add-btn" id="rtAddEx">
         <span class="rt-add-plus" aria-hidden="true">${icon('plus', 20)}</span> Agregar ejercicios
       </button>
       ${workoutTextHtml()}

       <div id="rtNoteBox" class="rt-note" ${oldNote ? '' : 'hidden'}>
         <label class="muted" for="rtNote">Cómo se hace</label>
         <input id="rtNote" class="input" maxlength="120" value="${esc(oldNote)}" placeholder="Ej. AMRAP 12 min" autocomplete="off" enterkeyhint="done">
       </div>

       <div id="rtPlan" class="rt-plan">${planEditorHtml(planDraft)}</div>

       <div class="actions modal-actions">
         <button class="secondary" id="cancelRt" type="button">Cancelar</button>
         <button class="primary" id="ok" type="button">${isEdit ? 'Guardar cambios' : 'Crear rutina'}</button>

       </div>
     </div>`,
    () => {
      const localState = [...initialEx];
      let planEditor = null;
      const asked = new Map();   // ejercicio → lo que decía el texto, si conviene mirarlo
      const loose = [];          // lo escrito que no se reconoció
      const setsEditor = bindSetsEditor({
        routineId: isEdit ? existing.id : null,
        list: $('#rtList'),
        names: () => localState,
        planOn: () => $('#planEnabled').checked,
        follows: name => !planEditor || planEditor.follows(name)
      });

      // El peso, el detalle y, si hay duda, lo que escribiste con un botón para cambiarlo
      const moreRow = (name, i) => {
        const more = setsEditor.moreHtml(name), text = asked.get(name);
        return more || text ? `<div class="rt-more">${more}${text ? `<span class="rt-asked">«${esc(text)}»</span><button type="button" class="rt-swap" data-idx="${i}">Cambiar</button>` : ''}</div>` : '';
      };
      const renderLoose = () => {
        $('#rtLoose').innerHTML = loose.map((x, i) => `
          <div class="rt-loose"><span>¿Qué ejercicio es «${esc(x.text)}»?</span>
            <button type="button" class="rt-swap" data-loose="${i}">Elegir</button>
            <button type="button" class="danger rt-remove" data-drop="${i}" title="Quitar" aria-label="Quitar">${icon('close', 18)}</button></div>`).join('');
        $$('#rtLoose [data-loose]').forEach(b => {
          b.onclick = () => openExercisePicker({ already: localState, onDone: names => {
            const [x] = loose.splice(+b.dataset.loose, 1);
            setsEditor.put(names[0], x);
            addNames(names); renderLoose(); $('#rtReadMsg').hidden = true;
          } });
        });
        $$('#rtLoose [data-drop]').forEach(b => { b.onclick = () => { loose.splice(+b.dataset.drop, 1); renderLoose(); $('#rtReadMsg').hidden = true; }; });
      };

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
                ${moreRow(name, i)}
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
        $$('#rtList .rt-swap').forEach(btn => {
          btn.onclick = () => openExercisePicker({ already: localState, onDone: names => {
            const i = +btn.dataset.idx, old = localState[i];
            setsEditor.rename(old, names[0]);
            asked.delete(old);
            localState.splice(i, 1, ...names);
            renderBuilder();
          } });
        });
        $$('#rtList .rt-remove').forEach(btn => {
          btn.onclick = () => {
            asked.delete(localState[+btn.dataset.idx]);
            localState.splice(+btn.dataset.idx, 1);
            renderBuilder();
          };
        });
      };

      planEditor = bindPlanEditor($('#rtPlan'), planDraft, () => localState, {
        getDays: () => $$('#rtDays input[data-day]:checked').map(cb => cb.dataset.day).join(','),
        setDays: days => $$('#rtDays input[data-day]').forEach(cb => { cb.checked = days.split(',').includes(cb.dataset.day); }),
        onFollow: renderBuilder
      });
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
      // Lo escrito llega a la misma lista de siempre, para revisarlo antes de crear la rutina
      bindWorkoutText({ onResult: ({ title, note, items }) => {
        items.forEach(x => {
          if (!x.name) { loose.push(x); return; }
          setsEditor.put(x.name, x);
          if (!x.sure || x.look) asked.set(x.name, x.text); else asked.delete(x.name);
          if (!localState.includes(x.name)) localState.push(x.name);
        });
        if (title && !$('#rtTitle').value.trim()) $('#rtTitle').value = title;
        if (note) {
          const box = $('#rtNote'), old = box.value.trim();
          if (!old.includes(note)) box.value = [old, note].filter(Boolean).join(' · ').slice(0, 120);
          $('#rtNoteBox').hidden = false;
        }
        renderBuilder(); renderLoose();
      } });
      $('#cancelRt').onclick = () => $('#modal').classList.add('hidden');

          $('#ok').onclick = async () => {
  const name = $('#rtTitle').value.trim();
  const checkedDays = $$('#rtDays input[data-day]:checked').map(cb => cb.dataset.day);
  const day = checkedDays.length ? checkedDays.join(',') : null;
  if (!name) return alert('Ponle un nombre a la rutina.');
  if (loose.length) return alert(`Elegí qué ejercicio es «${loose[0].text}», o quitalo.`);
  if (!localState.length) return alert('Añade al menos un ejercicio.');
  const plan = planEditor.read();
  if (plan.enabled && !plan.phases.length) return alert('Pon las repeticiones de al menos un ciclo, o apaga "Planificar por ciclos".');

  const okBtn = $('#ok');
  const originalHTML = okBtn.innerHTML;

  okBtn.disabled = true;
  okBtn.innerHTML = `<span class="spinner"></span>Guardando...`;

  const start = Date.now();

  try {
    await createMissing(localState);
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
      const sets = setsEditor.read(), note = $('#rtNote').value.trim();
      const setsChanged = setRoutineSets(routineId, note ? { ex: {}, ...sets, note } : sets);
      try {
        if (plan.enabled || existingPlan) await savePlan(routineId, plan);
        else if (setsChanged) await persistSettings();
      } catch (e) { alert('La rutina se guardó, pero sus series, reps o ciclos no: ' + e.message); }
    }

    const elapsed = Date.now() - start;
    if (elapsed < 350) await new Promise(r => setTimeout(r, 350 - elapsed));

    forgetWorkoutText();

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
