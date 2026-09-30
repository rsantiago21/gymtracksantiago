// =========================================================
// js/features/exercises.js
// Catálogo de ejercicios + modal crear/editar con zonas.
// =========================================================
import { $, $$, esc } from '../core/utils.js';
import { state } from '../core/state.js';
import { modal } from '../core/ui.js';
import { saveLocal } from '../core/persistence.js';
import { USE_SUPABASE } from '../../config.js';
import * as SB from '../../supabase-client.js';
import { ZONES } from './body/muscle-map.js';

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

const MUSCLES = ['Pecho','Espalda','Hombros','Bíceps','Tríceps','Piernas','Glúteos','Core','Cardio','Otro'];

// Sugerencias por muscle_group legacy
const SUGGESTIONS = {
  'Pecho':    [['chest',100],['front_delts',40],['triceps_long',50],['triceps_lateral',40]],
  'Espalda':  [['lats',100],['traps',50],['lower_back',40],['biceps_long',40]],
  'Hombros':  [['front_delts',100],['rear_delts',60],['traps',40]],
  'Bíceps':   [['biceps_long',100],['biceps_short',80],['forearm_flexors',30]],
  'Tríceps':  [['triceps_long',100],['triceps_lateral',80]],
  'Piernas':  [['quads',100],['glutes',60],['hamstrings',50],['calves',30]],
  'Glúteos':  [['glutes',100],['hamstrings',40]],
  'Core':     [['abs',100],['obliques',50]]
};

// Agrupar zonas por músculo padre
const MUSCLE_GROUPS = {};
Object.entries(ZONES).forEach(([zoneId, def]) => {
  if (!MUSCLE_GROUPS[def.muscle]) MUSCLE_GROUPS[def.muscle] = [];
  MUSCLE_GROUPS[def.muscle].push({ zoneId, ...def });
});

const MUSCLE_LABELS = {
  neck:'Cuello', traps:'Trapecio', delts:'Hombros', chest:'Pecho',
  biceps:'Bíceps', triceps:'Tríceps', forearms:'Antebrazos', core:'Core',
  hip:'Cadera', quads:'Cuádriceps', hamstrings:'Isquios', glutes:'Glúteos',
  lower_back:'Lumbar', lats:'Dorsal', tibialis:'Tibial', calves:'Gemelos'
};

export function initExercises({ onDataChanged } = {}) {
  _onDataChanged = onDataChanged || null;
  $('#newExercise').onclick = () => openExerciseModal();
}

export function renderExercises() {
  $('#exerciseList').innerHTML = state.db.exercises.map((e,i) => {
    const zoneCount = (state.db.exerciseZones || []).filter(z => z.exercise_id === e.id).length;
    return `
    <div class="exercise-tile">
      <div class="tile-head">
        <b>${esc(e.name)}</b>
        <div class="tile-tags">
          ${e.muscle_group ? `<span class="tag">${esc(e.muscle_group)}</span>` : ''}
          ${e.type ? `<span class="tag tag-alt">${typeLabel(e.type)}</span>` : ''}
          ${zoneCount ? `<span class="tag">${zoneCount} zona${zoneCount > 1 ? 's' : ''}</span>` : ''}
        </div>
      </div>
      ${e.notes ? `<div class="tile-notes">${esc(e.notes)}</div>` : ''}
      <div class="tile-actions">
        <button class="secondary" data-edit-ex="${i}">Editar</button>
        <button class="danger" data-del-ex="${i}">Eliminar</button>
      </div>
    </div>
  `}).join('') || '<div class="empty">No hay ejercicios.</div>';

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
          state.db.exerciseZones = (state.db.exerciseZones || []).filter(z => z.exercise_id !== ex.id);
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

// =========================================================
// Modal de ejercicio (crear/editar) con zonas
// =========================================================
export function openExerciseModal(existing = null, index = -1) {
  const isEdit = !!existing;
  const exId = existing?.id;

  const currentRadar = existing?.radar_group == null
    ? (existing && existing.radar_group === null ? 'none' : '')
    : (existing.radar_group || '');

  // Zonas actuales del ejercicio
  const currentZones = {};
  if (exId) {
    (state.db.exerciseZones || [])
      .filter(z => z.exercise_id === exId)
      .forEach(z => { currentZones[z.zone_id] = z.intensity; });
  }

  // HTML de la lista de zonas agrupadas
  const zonesHtml = Object.entries(MUSCLE_GROUPS)
    .sort(([a],[b]) => (MUSCLE_LABELS[a]||a).localeCompare(MUSCLE_LABELS[b]||b))
    .map(([muscle, zones]) => `
      <div class="zone-group">
        <div class="zone-group-title">${esc(MUSCLE_LABELS[muscle] || muscle)}</div>
        ${zones.map(z => {
          const active = currentZones[z.zoneId] != null;
          const intensity = currentZones[z.zoneId] ?? 100;
          return `
            <div class="zone-row" data-zone="${z.zoneId}">
              <label class="zone-check">
                <input type="checkbox" class="zone-cb" ${active ? 'checked' : ''}>
                <span>${esc(z.label)}</span>
              </label>
              <select class="zone-intensity input" ${active ? '' : 'disabled'}>
                <option value="100" ${intensity === 100 ? 'selected' : ''}>Principal</option>
                <option value="60" ${intensity === 60 ? 'selected' : ''}>Secundario</option>
                <option value="30" ${intensity === 30 ? 'selected' : ''}>Asistente</option>
                <option value="10" ${intensity === 10 ? 'selected' : ''}>Estabilizador</option>
              </select>
            </div>`;
        }).join('')}
      </div>
    `).join('');

  modal(
    isEdit ? 'Editar ejercicio' : 'Nuevo ejercicio',
    `<div class="form">
       <label class="muted">Nombre</label>
       <input id="exName" class="input" placeholder="Ej. Press banca" value="${esc(existing?.name || '')}">

       <label class="muted">Grupo muscular</label>
       <input id="exMuscle" class="input" list="muscleList" placeholder="Ej. Pecho" value="${esc(existing?.muscle_group || '')}">
       <datalist id="muscleList">${MUSCLES.map(m => `<option value="${m}">`).join('')}</datalist>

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

       <div class="zone-section">
         <div class="zone-section-head">
           <label class="muted">Músculos trabajados</label>
           <button type="button" class="ghost-btn-sm" id="suggestZones">Sugerir</button>
         </div>
         <div class="zone-list">${zonesHtml}</div>
       </div>

       <button class="primary" id="ok">${isEdit ? 'Guardar cambios' : 'Crear ejercicio'}</button>
     </div>`,
    () => {
      // Bind checkboxes → habilitar/deshabilitar select
      $$('.zone-row').forEach(row => {
        const cb = row.querySelector('.zone-cb');
        const sel = row.querySelector('.zone-intensity');
        cb.onchange = () => {
          sel.disabled = !cb.checked;
        };
      });

      // Botón sugerir
      $('#suggestZones').onclick = () => {
        const mg = $('#exMuscle').value.trim();
        const suggestions = SUGGESTIONS[mg];
        if (!suggestions) {
          alert('No hay sugerencias para "' + mg + '". Marca a mano.');
          return;
        }
        // Desmarcar todo
        $$('.zone-row').forEach(row => {
          row.querySelector('.zone-cb').checked = false;
          row.querySelector('.zone-intensity').disabled = true;
          row.querySelector('.zone-intensity').value = '100';
        });
        // Marcar sugeridas
        suggestions.forEach(([zoneId, intensity]) => {
          const row = document.querySelector(`.zone-row[data-zone="${zoneId}"]`);
          if (!row) return;
          row.querySelector('.zone-cb').checked = true;
          const sel = row.querySelector('.zone-intensity');
          sel.disabled = false;
          sel.value = String(intensity);
        });
      };

      // Guardar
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

        // Recolectar zonas marcadas
        const zones = [];
        $$('.zone-row').forEach(row => {
          const cb = row.querySelector('.zone-cb');
          if (!cb.checked) return;
          zones.push({
            zone_id: row.dataset.zone,
            intensity: +row.querySelector('.zone-intensity').value
          });
        });

        try {
          if (USE_SUPABASE) {
            if (isEdit) {
              await SB.updateExercise(existing.id, payload);
              await SB.setExerciseZones(existing.id, zones);
            } else {
              const created = await SB.addExercise(payload);
              await SB.setExerciseZones(created.id, zones);
            }
          } else {
            let id;
            if (isEdit) {
              Object.assign(state.db.exercises[index], payload);
              id = existing.id;
            } else {
              if (state.db.exercises.some(e => e.name.toLowerCase() === payload.name.toLowerCase())) return;
              id = Date.now();
              state.db.exercises.push({ id, ...payload });
            }
            state.db.exerciseZones = (state.db.exerciseZones || []).filter(z => z.exercise_id !== id);
            zones.forEach(z => state.db.exerciseZones.push({ exercise_id: id, ...z }));
            saveLocal();
          }
          $('#modal').classList.add('hidden');
          if (_onDataChanged) await _onDataChanged();
        } catch (e) { alert('Error: ' + e.message); }
      };
    }
  );
}
