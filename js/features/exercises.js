// =========================================================
// js/features/exercises.js
// Catálogo de ejercicios + modal crear/editar con anatomía.
// =========================================================

import { state } from '../core/state.js';
import { modal } from '../core/ui.js';
import { saveLocal } from '../core/persistence.js';
import { USE_SUPABASE } from '../../config.js';
import * as SB from '../../supabase-client.js';
import { ZONES, LEGACY_GROUP_TO_ZONES } from './body/muscle-map.js';
import { $, $$, esc, activeExercises, exerciseHistoryCount } from '../core/utils.js';
import { saveLocalSettings } from '../core/theme.js';
import { displayName, technicalName, searchText, guideFor, guideThumbHtml, openGuideSheet, norm } from './workout/exercise-guide.js';

let _onDataChanged = null;
let _searchQuery = '';
let _groupFilter = '';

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

const MUSCLES = ['Pecho','Espalda','Hombros','Bíceps','Tríceps','Piernas','Glúteos','Core','Cuello','Cardio','Otro'];

export function initExercises({ onDataChanged } = {}) {
  _onDataChanged = onDataChanged || null;
  $('#newExercise').onclick = () => openExerciseModal();

  const searchInput = $('#exerciseSearch');
  if (searchInput) {
    searchInput.oninput = (e) => {
      _searchQuery = e.target.value.trim();
      renderExercises();
    };
  }
}

export function renderExercises() {
  // Filtro
  const all = activeExercises();
  const words = norm(_searchQuery).trim().split(' ').filter(Boolean);
  const byText = words.length
  ? all.filter(e => { const t = searchText(e); return words.every(w => t.includes(w)); })
  : all;
  renderGroupChips(all);
  const filtered = _groupFilter ? byText.filter(e => (e.muscle_group || 'Otro') === _groupFilter) : byText;

  // Mantener el input con su valor si se ha re-renderizado
  const searchInput = $('#exerciseSearch');
  if (searchInput && searchInput.value !== _searchQuery) {
    searchInput.value = _searchQuery;
  }

  if (!filtered.length) {
    $('#exerciseList').innerHTML = (_searchQuery || _groupFilter)
      ? `<div class="empty">Sin resultados${_searchQuery ? ` para "${esc(_searchQuery)}"` : ''}${_groupFilter ? ` en ${esc(_groupFilter)}` : ''}</div>`
      : '<div class="empty">No hay ejercicios.</div>';
    return;
  }

  $('#exerciseList').innerHTML = filtered.map((e) => {
    const originalIndex = state.db.exercises.indexOf(e);
    const anatomyCount = (state.db.exerciseAnatomy || []).filter(a => a.exercise_id === e.id).length;
    const isGlobal = e.user_id === null || e.user_id === undefined;
    return `
    <div class="exercise-tile">
      <div class="tile-head">
        <button type="button" class="exercise-title" data-guide-ex="${originalIndex}" aria-label="Cómo se hace">
          ${guideThumbHtml(guideFor(e), 'sm')}
          <span class="exercise-title-text">
            <b>${esc(displayName(e))}</b>
            ${technicalName(e) ? `<small class="exercise-tech muted">${esc(e.name)}</small>` : ''}
          </span>
        </button>
        <div class="tile-tags">
          ${e.muscle_group ? `<span class="tag">${esc(e.muscle_group)}</span>` : ''}
          ${e.type ? `<span class="tag tag-alt">${typeLabel(e.type)}</span>` : ''}
          ${anatomyCount ? `<span class="tag">${anatomyCount} músculo${anatomyCount > 1 ? 's' : ''}</span>` : ''}
          ${isGlobal ? `<span class="tag tag-global">Global</span>` : ''}
        </div>
      </div>
      ${e.notes ? `<div class="tile-notes">${esc(e.notes)}</div>` : ''}
      <div class="tile-actions">
        <button class="secondary" data-edit-ex="${originalIndex}">${isGlobal ? 'Duplicar y editar' : 'Editar'}</button>
        ${isGlobal ? '' : `<button class="danger" data-del-ex="${originalIndex}">Eliminar</button>`}
      </div>
    </div>
  `}).join('');

  $$('#exerciseList [data-guide-ex]').forEach(b => {
    b.onclick = () => openGuideSheet(state.db.exercises[+b.dataset.guideEx], { onChange: renderExercises });
  });

  $$('#exerciseList [data-edit-ex]').forEach(b => {
    b.onclick = () => openExerciseModal(state.db.exercises[+b.dataset.editEx], +b.dataset.editEx);
  });

  $$('#exerciseList [data-del-ex]').forEach(b => {
    b.onclick = async () => {
      const ex = state.db.exercises[+b.dataset.delEx];
      const used = exerciseHistoryCount(ex);
      try {
        if (used > 0) {
          // Tiene series en el historial: se archiva para no perderlas.
          if (ex.id == null) {
            alert(`"${ex.name}" tiene ${used} serie${used > 1 ? 's' : ''} en tu historial, así que no se puede eliminar.`);
            return;
          }
          if (!confirm(`"${ex.name}" tiene ${used} serie${used > 1 ? 's' : ''} en tu historial.\n\n` +
            'Para no perderlas, lo voy a quitar del catálogo y de tus rutinas, pero tus series se quedan en el historial. ¿Seguir?')) return;
          await archiveExercise(ex);
        } else {
          if (!confirm(`¿Eliminar "${ex.name}"? Se quitará también de tus rutinas.`)) return;
          if (USE_SUPABASE) await SB.deleteExercise(ex.id);
          else {
            state.db.exercises.splice(+b.dataset.delEx, 1);
            state.db.exerciseAnatomy = (state.db.exerciseAnatomy || []).filter(a => a.exercise_id !== ex.id);
            state.db.exerciseMeta = (state.db.exerciseMeta || []).filter(m => m.exercise_id !== ex.id);
            removeFromLocalRoutines(ex);
            saveLocal();
          }
        }
        if (_onDataChanged) await _onDataChanged();
      } catch (e) { alert('Error: ' + e.message); }
    };
  });
}

// Chips para filtrar por grupo muscular (Todos, Pecho, Espalda...).
function renderGroupChips(all) {
  const box = $('#exerciseGroups');
  if (!box) return;
  const counts = {};
  all.forEach(e => { const g = e.muscle_group || 'Otro'; counts[g] = (counts[g] || 0) + 1; });
  const groups = [...MUSCLES.filter(g => counts[g]), ...Object.keys(counts).filter(g => !MUSCLES.includes(g)).sort()];
  if (_groupFilter && !counts[_groupFilter]) _groupFilter = '';
  box.innerHTML = [`<button type="button" class="group-chip ${_groupFilter ? '' : 'active'}" data-group="">Todos (${all.length})</button>`,
    ...groups.map(g => `<button type="button" class="group-chip ${g === _groupFilter ? 'active' : ''}" data-group="${esc(g)}">${esc(g)} (${counts[g]})</button>`)
  ].join('');
  box.querySelectorAll('[data-group]').forEach(b => {
    b.onclick = () => { _groupFilter = b.dataset.group; renderExercises(); };
  });
}

function removeFromLocalRoutines(ex) {
  const name = ex.name.toLowerCase();
  state.db.routines.forEach(r => r.ex = r.ex.filter(x =>
    (typeof x === 'string' ? x : x.name).toLowerCase() !== name));
}

// Archiva un ejercicio: deja de salir en el catálogo y en las rutinas,
// pero sus series se quedan en el historial.
async function archiveExercise(ex) {
  const list = Array.isArray(state.settings.archivedExercises) ? state.settings.archivedExercises : [];
  if (!list.map(String).includes(String(ex.id))) {
    state.settings.archivedExercises = [...list, ex.id];
  }
  try {
    if (USE_SUPABASE) await SB.upsertUserSettings(state.settings);
    else saveLocalSettings();
  } catch (e) {
    state.settings.archivedExercises = list;
    throw e;
  }
  if (USE_SUPABASE) await SB.removeExerciseFromRoutines(ex.id);
  else { removeFromLocalRoutines(ex); saveLocal(); }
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
// Modal de ejercicio (crear/editar) con anatomía
// =========================================================
export function openExerciseModal(existing = null, index = -1) {
  const isEdit = !!existing;
  const isGlobal = isEdit && (existing.user_id === null || existing.user_id === undefined);
  const exId = existing?.id;

  const currentRadar = existing?.radar_group == null
    ? (existing && existing.radar_group === null ? 'none' : '')
    : (existing.radar_group || '');

  const meta = exId ? (state.db.exerciseMeta || []).find(m => m.exercise_id === exId) : null;

  const currentAnatomy = {};
  if (exId) {
    (state.db.exerciseAnatomy || [])
      .filter(a => a.exercise_id === exId)
      .forEach(a => { currentAnatomy[a.zone_id] = { pct: a.estimate_percent, role: a.role }; });
  }

  const btnLabel = isGlobal
    ? 'Duplicar y editar'
    : (isEdit ? 'Guardar cambios' : 'Crear ejercicio');

  modal(
    isEdit ? (isGlobal ? 'Duplicar ejercicio global' : 'Editar ejercicio') : 'Nuevo ejercicio',
    `<div class="form">
       <label class="muted">Ejercicio</label>
       <input id="exTitle" name="gt-search-exercise-title" class="input" autocomplete="off" placeholder="Ej. Press banca" value="${esc(existing?.name || '')}">

       <label class="muted">Grupo muscular</label>
       <input id="exMuscle" class="input" list="muscleList" placeholder="Ej. Pecho" value="${esc(existing?.muscle_group || '')}">
       <datalist id="muscleList">${MUSCLES.map(m => `<option value="${m}">`).join('')}</datalist>

       <div id="anatomySection" class="anatomy-section hidden">
         <div class="anatomy-head">
           <label class="muted">Músculos que trabaja (% de cada serie)</label>
           <button type="button" class="ghost-btn-sm" id="addAnatomyRow">+ Músculo</button>
         </div>
         <div id="anatomyRows" class="anatomy-rows"></div>
         <p id="anatomySum" class="muted anatomy-sum"></p>
       </div>

       <label class="muted">Tipo de movimiento (opcional)</label>
       <input id="exMovement" class="input" placeholder="Ej. Empuje Horizontal" value="${esc(meta?.movement_pattern || '')}">

       <label class="muted">Equipamiento (opcional)</label>
       <input id="exEquipment" class="input" placeholder="Ej. Barra" value="${esc(meta?.equipment || '')}">

       <label class="muted">Enfoque general (opcional)</label>
       <input id="exFocus" class="input" placeholder="Ej. Dominante Pecho" value="${esc(meta?.focus || '')}">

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

       <button class="primary" id="ok">${btnLabel}</button>
     </div>`,
    () => {
      const muscleInput = $('#exMuscle');
      const anatomySection = $('#anatomySection');
      const anatomyRows = $('#anatomyRows');

      function renderAnatomyRow(zoneId = '', pct = 100, role = 'primary') {
        const row = document.createElement('div');
        row.className = 'anatomy-row';
        row.innerHTML = `
          <select class="anatomy-zone input"></select>
          <input class="anatomy-pct input" type="number" min="0" max="100" step="1" value="${pct}">
          <select class="anatomy-role input">
            <option value="primary" ${role === 'primary' ? 'selected' : ''}>Principal</option>
            <option value="secondary" ${role === 'secondary' ? 'selected' : ''}>Secundario</option>
            ${role === 'assistant' ? '<option value="assistant" selected>Asistente</option>' : ''}
            ${role === 'stabilizer' ? '<option value="stabilizer" selected>Estabilizador</option>' : ''}
          </select>
          <button type="button" class="danger anatomy-remove">×</button>`;
        anatomyRows.appendChild(row);

        const zoneSel = row.querySelector('.anatomy-zone');
        zoneSel.innerHTML = zoneOptionsHtml(zoneId);
        row.querySelector('.anatomy-pct').oninput = updateSum;
        row.querySelector('.anatomy-remove').onclick = () => { row.remove(); updateSum(); };
        updateSum();
        return row;
      }

      function zonesForCurrentMuscle() {
        const mg = muscleInput.value.trim();
        return LEGACY_GROUP_TO_ZONES[mg] || [];
      }

      // Todos los músculos, primero los del grupo. Antes solo salían los del
      // grupo y, al editar (p. ej. press banca: grupo Pecho), las filas de
      // tríceps u hombro se mostraban como "Pecho" y se guardaban así.
      function zoneOptionsHtml(selected) {
        const mine = zonesForCurrentMuscle();
        const others = Object.keys(ZONES).filter(z => !mine.includes(z));
        const opt = z => `<option value="${z}" ${z === selected ? 'selected' : ''}>${ZONES[z]?.label || z}</option>`;
        if (!mine.length) return Object.keys(ZONES).map(opt).join('');
        return `<optgroup label="Del grupo">${mine.map(opt).join('')}</optgroup>` +
               `<optgroup label="Otros músculos">${others.map(opt).join('')}</optgroup>`;
      }

      function refreshAllZoneOptions() {
        anatomyRows.querySelectorAll('.anatomy-row').forEach(row => {
          const sel = row.querySelector('.anatomy-zone');
          sel.innerHTML = zoneOptionsHtml(sel.value);
        });
      }

      function updateSum() {
        const el = $('#anatomySum');
        if (!el) return;
        let total = 0;
        anatomyRows.querySelectorAll('.anatomy-pct').forEach(i => { total += +i.value || 0; });
        const rows = anatomyRows.querySelectorAll('.anatomy-row').length;
        el.textContent = rows ? `Suma: ${Math.round(total)}%${Math.round(total) === 100 ? '' : ' (lo ideal es 100%)'}` : '';
        el.classList.toggle('warn', rows > 0 && Math.round(total) !== 100);
      }

      muscleInput.oninput = () => {
        const mg = muscleInput.value.trim();
        const zones = LEGACY_GROUP_TO_ZONES[mg];
        refreshAllZoneOptions();
        if ((zones && zones.length) || anatomyRows.children.length) {
          anatomySection.classList.remove('hidden');
        } else {
          anatomySection.classList.add('hidden');
        }
      };

      $('#addAnatomyRow').onclick = () => {
        const available = zonesForCurrentMuscle();
        const used = [...anatomyRows.querySelectorAll('.anatomy-zone')].map(x => x.value);
        const defaultZone = available.find(z => !used.includes(z)) || available[0] || '';
        let total = 0;
        anatomyRows.querySelectorAll('.anatomy-pct').forEach(i => { total += +i.value || 0; });
        const first = !anatomyRows.children.length;
        renderAnatomyRow(defaultZone, first ? 100 : Math.max(0, 100 - total), first ? 'primary' : 'secondary');
      };

      if (exId && Object.keys(currentAnatomy).length) {
        anatomySection.classList.remove('hidden');
        Object.entries(currentAnatomy).forEach(([zone, data]) => {
          renderAnatomyRow(zone, data.pct, data.role);
        });
      } else {
        const mg = muscleInput.value.trim();
        if (LEGACY_GROUP_TO_ZONES[mg]?.length) {
          anatomySection.classList.remove('hidden');
        }
      }

      $('#ok').onclick = async () => {
        const radarVal = $('#exRadar').value;
        const payload = {
          name: $('#exTitle').value.trim(),
          muscle_group: $('#exMuscle').value.trim(),
          radar_group: radarVal === '' ? null : (radarVal === 'none' ? null : radarVal),
          type: $('#exType').value,
          notes: $('#exNotes').value.trim()
        };
        if (!payload.name) return;

        const anatomyRowsData = [];
        anatomyRows.querySelectorAll('.anatomy-row').forEach(row => {
          const zone = row.querySelector('.anatomy-zone').value;
          const pct = +row.querySelector('.anatomy-pct').value || 0;
          const role = row.querySelector('.anatomy-role').value;
          if (zone && pct > 0) {
            anatomyRowsData.push({
              muscle_text: ZONES[zone]?.label || zone,
              zone_id: zone,
              role,
              estimate_percent: pct
            });
          }
        });

        const metaData = {
          movement_pattern: $('#exMovement').value.trim(),
          equipment: $('#exEquipment').value.trim(),
          focus: $('#exFocus').value.trim()
        };

        try {
          if (USE_SUPABASE) {
            if (isGlobal) {
              const created = await SB.cloneExerciseFromGlobal(existing.id, payload);
              await SB.setExerciseAnatomy(created.id, anatomyRowsData);
              await SB.setExerciseMeta(created.id, metaData);
            } else if (isEdit) {
              await SB.updateExercise(existing.id, payload);
              await SB.setExerciseAnatomy(existing.id, anatomyRowsData);
              await SB.setExerciseMeta(existing.id, metaData);
            } else {
              const created = await SB.addExercise(payload);
              await SB.setExerciseAnatomy(created.id, anatomyRowsData);
              await SB.setExerciseMeta(created.id, metaData);
            }
          } else {
            let id;
            if (isGlobal) {
              id = Date.now();
              state.db.exercises.push({ id, user_id: 'local', ...payload });
            } else if (isEdit) {
              Object.assign(state.db.exercises[index], payload);
              id = existing.id;
            } else {
              if (state.db.exercises.some(e => e.name.toLowerCase() === payload.name.toLowerCase())) return;
              id = Date.now();
              state.db.exercises.push({ id, user_id: 'local', ...payload });
            }
            state.db.exerciseAnatomy = (state.db.exerciseAnatomy || []).filter(a => a.exercise_id !== id);
            anatomyRowsData.forEach(a => state.db.exerciseAnatomy.push({ exercise_id: id, ...a }));
            state.db.exerciseMeta = (state.db.exerciseMeta || []).filter(m => m.exercise_id !== id);
            state.db.exerciseMeta.push({ exercise_id: id, ...metaData });
            saveLocal();
          }
          $('#modal').classList.add('hidden');
          if (_onDataChanged) await _onDataChanged();
        } catch (e) { alert('Error: ' + e.message); }
      };
    }
  );
}
