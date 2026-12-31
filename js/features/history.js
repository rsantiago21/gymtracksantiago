// =========================================================
// js/features/history.js
// Drawer contextual de historial.
// =========================================================
import { icon } from '../core/icons.js';
import { $, esc, fmtDateTime, kgToDisplay, unitLabel } from '../core/utils.js';
import { normKind, kindInfo, setLabels, workSets } from '../core/set-kind.js';
import { state } from '../core/state.js';
import { currentPage } from '../core/nav.js';
import { saveLocal } from '../core/persistence.js';
import { USE_SUPABASE } from '../../config.js';
import * as SB from '../../supabase-client.js';
import { openWorkoutFix } from './workout-fix.js';

let _onRepeatWorkout = null;
let _onDataChanged = null;

function findExercise(name) {
  return state.db.exercises.find(e => e.name.toLowerCase() === name.toLowerCase());
}

export function initHistory({ onRepeatWorkout, onDataChanged } = {}) {
  _onRepeatWorkout = onRepeatWorkout || null;
  _onDataChanged = onDataChanged || null;

  const openBtn = $('#openHistory');
  if (openBtn) openBtn.onclick = () => openHistoryDrawer(currentPage());

  $('#drawerClose').onclick = closeHistoryDrawer;
  $('#drawerOverlay').onclick = closeHistoryDrawer;

  document.addEventListener('keydown', e => {
    if (e.key === 'Escape' && !$('#historyDrawer').classList.contains('hidden')) closeHistoryDrawer();
  });
}

export function syncHistoryButton(page) {
  const btn = $('#openHistory');
  if (!btn) return;
  btn.style.display = (page === 'dashboard') ? 'none' : '';
}

export function openHistoryDrawer(context) {
  state.historyContext = context || currentPage();
  $('#historyDrawer').classList.remove('hidden');
  // Bloqueo de scroll del contenedor principal
  const main = document.querySelector('main');
  if (main) main.style.overflow = 'hidden';

  if (state.historyContext === 'progress') {
    $('#drawerTitle').textContent = 'Historial';
    $('#drawerSubtitle').textContent = state.progressExercise
      ? `Sesiones de ${state.progressExercise}`
      : 'Sesiones por ejercicio';
  } else if (state.historyContext === 'exercises') {
    $('#drawerTitle').textContent = 'Historial';
    $('#drawerSubtitle').textContent = 'Por ejercicio';
  } else {
    $('#drawerTitle').textContent = 'Historial';
    $('#drawerSubtitle').textContent = 'Últimos 20 entrenamientos';
  }

  renderDrawerContent();
}

export function closeHistoryDrawer() {
  $('#historyDrawer').classList.add('hidden');
  const main = document.querySelector('main');
  if (main) main.style.overflow = '';
}

export function renderDrawerContent() {
  const body = $('#drawerBody');
  const foot = $('#drawerFoot');
  foot.classList.add('hidden');

  if (state.historyContext === 'exercises') {
    body.innerHTML = renderHistoryByExercise();
    bindHistoryByExercise(body);
    return;
  }

  let workouts = state.db.workouts;

  if (state.historyContext === 'progress' && state.progressExercise) {
    workouts = workouts.filter(w => (w.ex || []).some(e => e.name === state.progressExercise));
  } else {
    if (state.db.workouts.length > 20) {
      workouts = state.db.workouts.slice(0, 20);
      foot.classList.remove('hidden');
      $('#drawerShowAll').onclick = () => {
        foot.classList.add('hidden');
        body.innerHTML = renderHistoryList(state.db.workouts);
        bindHistoryList(body);
      };
    }
  }

  if (!workouts.length) {
    body.innerHTML = '<div class="empty">No hay sesiones registradas.</div>';
    return;
  }

  body.innerHTML = renderHistoryList(workouts);
  bindHistoryList(body);
}

function renderHistoryList(workouts) {
  const unit = unitLabel();
  return workouts.map(w => {
    // El calentamiento no cuenta en series ni volumen.
    const totalVol = (w.ex || []).reduce((a,e) =>
      a + workSets(e).reduce((z,s) => z + (s.w || 0) * (s.reps || 0), 0), 0);
    const totalSets = (w.ex || []).reduce((a,e) => a + workSets(e).length, 0);
    const cardioMin = (w.ex || []).reduce((a,e) =>
      a + e.sets.reduce((z,s) => z + (s.duration_sec ? Math.round(s.duration_sec / 60) : 0), 0), 0);

    return `
      <div class="history-item" data-id="${w.id}">
        <button class="history-head" type="button">
          <div class="hh-left">
            <div class="hh-title">${esc(w.name)}${w.pending ? ' <span class="pending-tag">por subir</span>' : ''}</div>
            <div class="statline">
              ${fmtDateTime(w.date)} · ${w.ex.length} ej · ${totalSets} series
              ${totalVol ? ` · ${Math.round(kgToDisplay(totalVol)).toLocaleString()} ${unit}` : ''}
              ${cardioMin ? ` · ${cardioMin} min cardio` : ''}
            </div>
          </div>
          <span class="chev">${icon('right', 18)}</span>
        </button>
        <div class="history-body hidden">
          ${w.ex.map(block => {
            const isCardio = block.type === 'cardio' || findExercise(block.name)?.type === 'cardio';
            return `
            <div class="hist-block">
              <div class="hist-block-head">
                <b>${esc(block.name)}</b>
                ${block.muscle_group ? `<span class="tag">${esc(block.muscle_group)}</span>` : ''}
                ${isCardio ? '<span class="tag tag-alt">Cardio</span>' : ''}
              </div>
              <div class="hist-sets">
                ${((labels) => block.sets.map((s, i) => `
                  <div class="hist-set kind-${normKind(s.kind)}">
                    <span class="hs-num kind-${normKind(s.kind)}" title="${esc(kindInfo(s.kind).label)}">${labels[i]}</span>
                    ${isCardio
                      ? `<span class="hs-val">${Math.round((s.duration_sec || 0) / 60)} min${s.distance_km ? ` · ${s.distance_km} km` : ''}</span>`
                      : s.duration_sec
                        ? `<span class="hs-val">${s.duration_sec}s</span>`
                        : `<span class="hs-val">${kgToDisplay(s.w || 0)} ${unit} × ${s.reps || 0}</span>`}
                    ${normKind(s.kind) !== 'normal' ? `<span class="hs-kind kind-${normKind(s.kind)}">${esc(kindInfo(s.kind).label)}</span>` : ''}
                    ${s.note ? `<span class="hs-note">${esc(s.note)}</span>` : ''}
                  </div>
                `).join(''))(setLabels(block.sets))}
              </div>
            </div>`;
          }).join('')}
          <div class="hist-actions">
            <button class="secondary" data-repeat-workout="${w.id}">Repetir</button>
            <button class="secondary" data-fix-workout="${w.id}">Corregir</button>
            <button class="danger" data-del-workout="${w.id}">Eliminar</button>
          </div>
        </div>
      </div>`;
  }).join('');
}

function renderHistoryByExercise() {
  const usedNames = new Set(state.db.workouts.flatMap(w => (w.ex || []).map(e => e.name)));
  const sorted = [...usedNames].sort();

  if (!sorted.length) return '<div class="empty">Sin datos.</div>';

  const unit = unitLabel();

  return sorted.map(name => {
    const sessions = state.db.workouts.filter(w => (w.ex || []).some(e => e.name === name));
    const ex = findExercise(name);
    const isCardio = ex?.type === 'cardio';

    return `
      <div class="history-item" data-exercise="${esc(name)}">
        <button class="history-head" type="button">
          <div class="hh-left">
            <div class="hh-title">${esc(name)}</div>
            <div class="statline">${sessions.length} sesione${sessions.length === 1 ? '' : 's'}${isCardio ? ' · Cardio' : ''}</div>
          </div>
          <span class="chev">${icon('right', 18)}</span>
        </button>
        <div class="history-body hidden">
          ${sessions.map(w => {
            const block = w.ex.find(e => e.name === name);
            if (!block) return '';
            return `
              <div class="hist-block">
                <div class="hist-block-head">
                  <b>${esc(w.name)}</b>
                  <span class="statline">${fmtDateTime(w.date)}</span>
                </div>
                <div class="hist-sets">
                  ${((labels) => block.sets.map((s, i) => `
                    <div class="hist-set kind-${normKind(s.kind)}">
                      <span class="hs-num kind-${normKind(s.kind)}" title="${esc(kindInfo(s.kind).label)}">${labels[i]}</span>
                      ${isCardio
                        ? `<span class="hs-val">${Math.round((s.duration_sec || 0) / 60)} min${s.distance_km ? ` · ${s.distance_km} km` : ''}</span>`
                        : s.duration_sec
                          ? `<span class="hs-val">${s.duration_sec}s</span>`
                          : `<span class="hs-val">${kgToDisplay(s.w || 0)} ${unit} × ${s.reps || 0}</span>`}
                      ${normKind(s.kind) !== 'normal' ? `<span class="hs-kind kind-${normKind(s.kind)}">${esc(kindInfo(s.kind).label)}</span>` : ''}
                    ${s.note ? `<span class="hs-note">${esc(s.note)}</span>` : ''}
                    </div>
                  `).join(''))(setLabels(block.sets))}
                </div>
              </div>`;
          }).join('')}
        </div>
      </div>`;
  }).join('');
}

function bindHistoryList(container) {
  container.querySelectorAll('.history-head').forEach(btn => {
    btn.onclick = () => {
      const item = btn.closest('.history-item');
      const body = item.querySelector('.history-body');
      const chev = item.querySelector('.chev');
      const open = !body.classList.toggle('hidden');
      chev.innerHTML = icon(open ? 'down' : 'right', 18);
    };
  });
  container.querySelectorAll('[data-repeat-workout]').forEach(b => {
    b.onclick = () => {
      const id = b.dataset.repeatWorkout;
      const w = state.db.workouts.find(x => String(x.id) === String(id));
      if (!w) return;
      if (_onRepeatWorkout) _onRepeatWorkout(w);
      closeHistoryDrawer();
    };
  });
  container.querySelectorAll('[data-fix-workout]').forEach(b => {
    b.onclick = () => {
      const w = state.db.workouts.find(x => String(x.id) === b.dataset.fixWorkout);
      if (!w) return;
      openWorkoutFix(w, { onSaved: async () => {
        if (_onDataChanged) await _onDataChanged();
        renderDrawerContent();
        // El mismo entreno queda abierto, para ver cómo quedó.
        document.querySelector(`.history-item[data-id="${CSS.escape(String(w.id))}"] .history-head`)?.click();
      } });
    };
  });
  container.querySelectorAll('[data-del-workout]').forEach(b => {
    b.onclick = async () => {
      const id = b.dataset.delWorkout;
      if (String(id).startsWith('pending-')) {
        alert('Este entreno todavía no se ha subido. Se sube solo cuando haya señal; después lo puedes borrar.');
        return;
      }
      if (!confirm('¿Eliminar este entrenamiento?')) return;
      try {
        if (USE_SUPABASE) await SB.deleteWorkout(id);
        else {
          state.db.workouts = state.db.workouts.filter(w => String(w.id) !== String(id));
          saveLocal();
        }
        if (_onDataChanged) await _onDataChanged();
        renderDrawerContent();
      } catch (e) { alert('Error: ' + e.message); }
    };
  });
}

function bindHistoryByExercise(container) {
  container.querySelectorAll('.history-head').forEach(btn => {
    btn.onclick = () => {
      const item = btn.closest('.history-item');
      const body = item.querySelector('.history-body');
      const chev = item.querySelector('.chev');
      const open = !body.classList.toggle('hidden');
      chev.innerHTML = icon(open ? 'down' : 'right', 18);
    };
  });
}
