// =========================================================
// js/features/progress/index.js
// Progreso: peso corporal + medidas + progreso por ejercicio.
// =========================================================
import { $, $$, esc, fmtDate, kgToDisplay, unitLabel } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { drawLineChart } from '../../charts/line.js';
import { renderBodyweightCard } from './bodyweight.js';
import { initMeasurements, renderMeasurementsCard } from './measurements.js';
import { initProfile, openProfileModal } from './profile.js';

let _onDataChanged = null;
let _onRepeatWorkout = null;

function findExercise(name) {
  return state.db.exercises.find(e => e.name.toLowerCase() === name.toLowerCase());
}

export function initProgress({ onDataChanged, onRepeatWorkout } = {}) {
  _onDataChanged = onDataChanged || null;
  _onRepeatWorkout = onRepeatWorkout || null;

  initMeasurements({ onDataChanged });
  initProfile({ onDataChanged });

  $('#openProfile').onclick = () => openProfileModal();
}

export function renderProgress() {
  renderBodyweightCard(_onDataChanged);
  renderMeasurementsCard();
  renderProgressExercise();
}

function renderProgressExercise() {
  const selectEl = $('#progressExercise');
  const usedNames = new Set(state.db.workouts.flatMap(w => (w.ex || []).map(e => e.name)));
  const available = state.db.exercises.filter(e => usedNames.has(e.name));

  if (!available.length) {
    $('#progressChart').innerHTML = '<div class="empty">Registra entrenamientos para ver tu progreso.</div>';
    $('#progressStats').innerHTML = '';
    $('#progressList').innerHTML = '';
    selectEl.innerHTML = '<option value="">Sin datos aún</option>';
    return;
  }

  if (!state.progressExercise || !available.find(e => e.name === state.progressExercise)) {
    state.progressExercise = available[0].name;
  }

  selectEl.innerHTML = available.map(e =>
    `<option value="${esc(e.name)}" ${e.name === state.progressExercise ? 'selected' : ''}>${esc(e.name)}</option>`
  ).join('');
  selectEl.onchange = () => { state.progressExercise = selectEl.value; renderProgressExercise(); };

  const sessions = [];
  state.db.workouts.forEach(w => {
    const block = (w.ex || []).find(e => e.name === state.progressExercise);
    if (!block) return;
    const best1RM = Math.max(...block.sets.map(s =>
      (s.w || 0) * (1 + (s.reps || 0) / 30)), 0);
    const volume = block.sets.reduce((a,s) => a + (s.w || 0) * (s.reps || 0), 0);
    const totalDuration = block.sets.reduce((a,s) => a + (s.duration_sec || 0), 0);
    const totalDistance = block.sets.reduce((a,s) => a + (s.distance_km || 0), 0);
    sessions.push({ date: w.date, name: w.name, block, best1RM, volume, totalDuration, totalDistance });
  });
  sessions.sort((a,b) => new Date(a.date) - new Date(b.date));

  if (!sessions.length) {
    $('#progressChart').innerHTML = '<div class="empty">Sin datos para este ejercicio.</div>';
    return;
  }

  const ex = findExercise(state.progressExercise);
  const isCardio = ex?.type === 'cardio';
  const unit = unitLabel();

  const allSets = sessions.flatMap(s => s.block.sets);
  const best1RM = Math.max(...sessions.map(s => s.best1RM));
  const bestSet = allSets.reduce((best, s) =>
    ((s.w || 0) > (best.w || 0) ? s : best), { w:0, reps:0 });
  const totalVol = sessions.reduce((a,s) => a + s.volume, 0);
  const totalSessions = sessions.length;

  if (isCardio) {
    const totalMin = sessions.reduce((a,s) => a + Math.round(s.totalDuration / 60), 0);
    const totalKm = sessions.reduce((a,s) => a + s.totalDistance, 0);
    const maxMin = Math.max(...sessions.map(s => Math.round(s.totalDuration / 60)));
    $('#progressStats').innerHTML = `
      <div class="pstat"><span>Mejor sesión</span><b>${maxMin} min</b></div>
      <div class="pstat"><span>Tiempo total</span><b>${totalMin} min</b></div>
      <div class="pstat"><span>Distancia total</span><b>${totalKm.toFixed(1)} km</b></div>
      <div class="pstat"><span>Sesiones</span><b>${totalSessions}</b></div>
    `;
  } else {
    $('#progressStats').innerHTML = `
      <div class="pstat"><span>PR estimado</span><b>${kgToDisplay(best1RM)} ${unit}</b></div>
      <div class="pstat"><span>Mejor serie</span><b>${kgToDisplay(bestSet.w || 0)} ${unit} × ${bestSet.reps || 0}</b></div>
      <div class="pstat"><span>Volumen total</span><b>${(kgToDisplay(totalVol)/1000).toFixed(1)} t</b></div>
      <div class="pstat"><span>Sesiones</span><b>${totalSessions}</b></div>
    `;
  }

  const points = sessions.map(s => ({
    x: s.date,
    y: isCardio
      ? (state.progressMode === '1rm' ? Math.round(s.totalDuration / 60) : s.totalDistance)
      : (state.progressMode === '1rm' ? kgToDisplay(s.best1RM) : kgToDisplay(s.volume))
  }));
  const chartUnit = isCardio
    ? (state.progressMode === '1rm' ? 'min' : 'km')
    : (state.progressMode === '1rm' ? unit : `${unit}·rep`);
  const color = state.progressMode === '1rm' ? state.settings.accent : '#ff9f4a';

  const toggleLabels = isCardio
    ? ['Minutos', 'Distancia']
    : ['1RM estimado', 'Volumen'];
  $$('.toggle').forEach((t, i) => {
    t.textContent = toggleLabels[i];
    t.dataset.mode = i === 0 ? '1rm' : 'volume';
  });

    const valueFormatter = state.progressMode === '1rm'
    ? (v => v.toLocaleString('es-CR', { minimumFractionDigits: 0, maximumFractionDigits: 1 }))
    : (v => Math.round(v).toLocaleString('es-CR'));

  $('#progressChart').innerHTML = points.length >= 2
    ? drawLineChart(points, {
        color,
        height: 280,
        valueFormat: valueFormatter,
        xFormat: d => {
          const date = new Date(d);
          return `${date.getDate()}/${date.getMonth() + 1}`;
        }
      })
    : '<div class="empty" style="padding:20px 0">Necesitas 2+ sesiones para ver la gráfica.</div>';

  const recent = [...sessions].reverse().slice(0,5);
  $('#progressList').innerHTML = recent.map(s => {
    const sets = s.block.sets.map(x => {
      if (isCardio) return `${Math.round((x.duration_sec || 0) / 60)}min${x.distance_km ? `/${x.distance_km}km` : ''}`;
      return x.duration_sec ? `${x.duration_sec}s` : `${kgToDisplay(x.w || 0)}×${x.reps || 0}`;
    }).join(' · ');
    const isPR = !isCardio && Math.abs(s.best1RM - best1RM) < 0.01;
    return `
      <div class="hist-set">
        <span class="statline">${fmtDate(s.date)}</span>
        <span class="hs-val" style="flex:1">${sets}</span>
        ${!isCardio ? `<span class="hs-rpe">1RM ${kgToDisplay(s.best1RM)}</span>` : ''}
        ${isPR ? '<span class="tag">PR</span>' : ''}
        <button class="secondary" style="padding:6px 10px;min-height:32px" data-rep-date="${s.date}">↻</button>
      </div>`;
  }).join('');

  $$('#progressList [data-rep-date]').forEach(b => {
    b.onclick = () => {
      const date = b.dataset.repDate;
      const w = state.db.workouts.find(x => x.date === date);
      if (!w) return;
      if (_onRepeatWorkout) _onRepeatWorkout(w);
    };
  });

  $$('.toggle').forEach(t => {
    t.classList.toggle('active', t.dataset.mode === state.progressMode);
    t.onclick = () => {
      state.progressMode = t.dataset.mode;
      renderProgressExercise();
    };
  });
}
