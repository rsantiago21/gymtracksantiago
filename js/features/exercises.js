// =========================================================
// js/features/exercises.js
// Catálogo de ejercicios + modal crear/editar.
// =========================================================
import { $, $$, esc } from '../core/utils.js';
import { state } from '../core/state.js';
import { modal } from '../core/ui.js';
import { saveLocal } from '../core/persistence.js';
import { USE_SUPABASE } from '../../config.js';
import * as SB from '../../supabase-client.js';

let _onDataChanged = null;

const RADAR_GROUPS = [
  { key:'',          label:'Auto (desde grupo muscular)' },
  { key:'chest',     label:'Pecho' },
  { key:'back',      label:'Espalda' },
  { key:'legs',      label:'Piernas' },
  { key:'core',      label:'Core' },
  { key:'arms',      label:'Brazos' },
  { key:'shoulders', label:'Hombros' },
  { key:'none',      label:'Ninguno (fuera del radar)' }
];

export function initExercises({ onDataChanged } = {}) {
  _onDataChanged = onDataChanged || null;
  $('#newExercise').onclick = () => openExerciseModal();
}

export function renderExercises() {
  $('#exerciseList').innerHTML = state.db.exercises.map((e,i) => `
    <div class="exercise-tile">
      <div class="tile-head">
        <b>${esc(e.name)}</b>
        <div class="tile-tags">
          ${e.muscle_group ? `<span class="tag">${esc(e.muscle_group)}</span>` : ''}
          ${e.type ? `<span class="tag tag-alt">${typeLabel(e.type)}</span>` : ''}
        </div>
      </div>
      ${e.notes ? `<div class="tile-notes">${esc(e.notes)}</div>` : ''}
      <div class="tile-actions">
        <button class="secondary" data-edit-ex="${i}">Editar</button>
        <button class="danger" data-del-ex="${i}">Eliminar</button>
      </div>
    </div>
  `).join('') || '<div class="empty">No hay ejercicios.</div>';

  $$('#exerciseList [data-edit-ex]').forEach(b => {
    b.onclick = () => openExerciseModal(state.db.exercises[+b.dataset.editEx], +b.dataset.editEx);
  });

  $$('#exerciseList [data-del-ex]').forEach(b => {
    b.onclick = async () => {
      const ex = state.db.exercises[+b.dataset.delEx];
      if (!confirm(`¿Eliminar "${ex.name}"? Se quitará también de rutinas y entrenamientos.`)) return;
      try {
        if (USE_SUPABASE) await SB.deleteExercise(ex.id);
        else {
          state.db.exercises.splice(+b.dataset.delEx, 1);
          state.db.routines.forEach(r => r.ex = r.ex.filter(x =>
            (typeof x === 'string' ? x : x.name).toLowerCase() !== ex.name.toLowerCase()));
          state.db.workouts.forEach(w => w.ex = (w.ex || []).filter(x =>
            x.name.toLowerCase() !== ex.name.toLowerCase()));
          saveLocal();
        }
        if (_onDataChanged) await _onDataChanged();
      } catch (e) { alert('Error: ' + e.message); }
    };
  });
}

function typeLabel(t) {
  return {
    weight:'Peso × reps',
    reps:'Reps',
    time:'Tiempo',
    cardio:'Cardio'
  }[t] || t;
}

export function openExerciseModal(existing = null, index = -1) {
  const isEdit = !!existing;
  const muscles = ['Pecho','Espalda','Hombros','Bíceps','Tríceps','Piernas','Glúteos','Core','Cardio','Otro'];

  const currentRadar = existing?.radar_group == null
    ? (existing && existing.radar_group === null ? 'none' : '')
    : (existing.radar_group || '');

  modal(
    isEdit ? 'Editar ejercicio' : 'Nuevo ejercicio',
    `<div class="form">
       <label class="muted">Nombre</label>
       <input id="exName" class="input" placeholder="Ej. Press banca" value="${esc(existing?.name || '')}">

       <label class="muted">Grupo muscular</label>
       <input id="exMuscle" class="input" list="muscleList" placeholder="Ej. Pecho" value="${esc(existing?.muscle_group || '')}">
       <datalist id="muscleList">${muscles.map(m => `<option value="${m}">`).join('')}</datalist>

       <label class="muted">Grupo para el radar</label>
       <select id="exRadar" class="input">
         ${RADAR_GROUPS.map(g => `<option value="${g.key}" ${g.key === currentRadar ? 'selected' : ''}>${g.label}</option>`).join('')}
       </select>

       <label class="muted">Tipo de registro</label>
       <select id="exType" class="input">
         <option value="weight" ${existing?.type === 'weight' ? 'selected' : ''}>Peso × reps</option>
         <option value="reps"   ${existing?.type === 'reps'   ? 'selected' : ''}>Solo reps</option>
         <option value="time"   ${existing?.type === 'time'   ? 'selected' : ''}>Por tiempo (seg)</option>
         <option value="cardio" ${existing?.type === 'cardio' ? 'selected' : ''}>Cardio (min + km)</option>
       </select>

       <label class="muted">Notas (opcional)</label>
       <input id="exNotes" class="input" placeholder="Técnica, tempo, etc." value="${esc(existing?.notes || '')}">

       <button class="primary" id="ok">${isEdit ? 'Guardar cambios' : 'Crear ejercicio'}</button>
     </div>`,
    () => {
      $('#ok').onclick = async () => {
        const radarVal = $('#exRadar').value;
        const payload = {
          name: $('#exName').value.trim(),
          muscle_group: $('#exMuscle').value.trim(),
          radar_group: radarVal === '' ? null : (radarVal === 'none' ? null : radarVal),
          type: $('#exType').value,
          notes: $('#exNotes').value.trim()
        };
        if (!payload.name) return;
        try {
          if (USE_SUPABASE) {
            if (isEdit) await SB.updateExercise(existing.id, payload);
            else await SB.addExercise(payload);
          } else {
            if (isEdit) Object.assign(state.db.exercises[index], payload);
            else if (!state.db.exercises.some(e => e.name.toLowerCase() === payload.name.toLowerCase()))
              state.db.exercises.push({ id: Date.now(), ...payload });
            saveLocal();
          }
          $('#modal').classList.add('hidden');
          if (_onDataChanged) await _onDataChanged();
        } catch (e) { alert('Error: ' + e.message); }
      };
    }
  );
}
