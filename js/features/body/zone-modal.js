// =========================================================
// js/features/body/zone-modal.js
// Modal de progreso por zona.
// Modo "cuerpo": zonas generales + gráfica de medidas.
// Modo "ejercicios": zonas musculares + stats + lista de ejercicios.
// =========================================================
import { esc, kgToDisplay, unitLabel, fmtDate } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { drawLineChart } from '../../charts/line.js';
import { LEGACY_GROUP_TO_ZONE, zoneLabel } from './muscle-map.js';
import { GENERAL_ZONES, generalZoneMuscles, generalZoneLabel } from './general-zones.js';
import { isGeneralZoneMeasurable, openMeasureInput, lastMeasureValue, measureLabel } from '../progress/measurements.js';

// ---------------------------------------------------------
// Abre el modal de progreso para una zona
// ---------------------------------------------------------
export function openZoneModal(zoneId, pieceLabel, opts = {}) {
  const mode = opts.mode || 'ejercicios';
  const modal = document.createElement('div');
  modal.className = 'zone-modal';
  modal.dataset.mode = mode;
  modal.innerHTML = `
    <div class="zone-modal-box">
      <div class="panel-head">
        <h2 id="zmTitle">${esc(pieceLabel || zoneLabel(zoneId))}</h2>
        <button class="close" type="button" data-close>×</button>
      </div>
      <div id="zmBody"></div>
    </div>`;
  document.body.appendChild(modal);

  modal.querySelector('[data-close]').onclick = () => modal.remove();
  modal.onclick = e => { if (e.target === modal) modal.remove(); };

  if (mode === 'cuerpo') {
    renderGeneralZoneLevel(modal, zoneId);
  } else {
    renderMuscleZoneLevel(modal, zoneId);
  }
}

// =========================================================
// MODO CUERPO — Nivel 1: zona general
// =========================================================
function renderGeneralZoneLevel(modal, generalZoneId) {
  const body = modal.querySelector('#zmBody');
  const title = modal.querySelector('#zmTitle');
  title.textContent = generalZoneLabel(generalZoneId);

  const zoneDef = GENERAL_ZONES[generalZoneId];
  if (!zoneDef) {
    body.innerHTML = '<div class="empty">Zona no encontrada.</div>';
    return;
  }

  // Bloque de medidas
  let measureHtml = '';
  let chartHtml = '';

  if (isGeneralZoneMeasurable(generalZoneId)) {
    const measures = [];
    zoneDef.measure.forEach(key => {
      const v = lastMeasureValue(key);
      if (v != null) measures.push({ key, label: measureLabel(key), value: v });
    });

    measureHtml = `
      <div class="zone-measures">
        ${measures.length
          ? measures.map(m => `
              <div class="zone-measure-item">
                <span>${esc(m.label)}</span>
                <b>${m.value} cm</b>
              </div>`).join('')
          : '<div class="muted" style="font-size:13px">Sin medidas registradas</div>'}
        <button class="secondary" id="zmMeasure" type="button">Registrar medida</button>
      </div>`;

    // Gráfica de evolución de las medidas
    const series = buildMeasuresSeries(zoneDef.measure);
    chartHtml = series.points.length >= 2
      ? `<div class="chart-wrap">${drawLineChart(series.points, {
          color: state.settings.accent,
          height: 240,
          valueFormat: v => v.toLocaleString('es-CR', { minimumFractionDigits: 1, maximumFractionDigits: 1 }),
          xFormat: d => {
            const date = new Date(d);
            return `${date.getDate()}/${date.getMonth() + 1}`;
          }
        })}</div>`
      : '<div class="empty" style="padding:20px 0">Registra la medida 2+ veces para ver la evolución.</div>';
  } else {
    measureHtml = `<div class="muted" style="font-size:13px;text-align:center;padding:20px 0">Esta zona no tiene medidas asociadas.</div>`;
  }

  body.innerHTML = `
    ${measureHtml}
    ${chartHtml}
  `;

  // Bind medida
  const measureBtn = body.querySelector('#zmMeasure');
  if (measureBtn) {
    measureBtn.onclick = () => {
      openMeasureInput(generalZoneId, () => {
        // Re-renderizar el modal tras guardar
        renderGeneralZoneLevel(modal, generalZoneId);
      });
    };
  }
}

// Construye la serie para la gráfica de medidas.
// Si hay dos medidas (bilaterales), las une por fecha.
function buildMeasuresSeries(measureKeys) {
  // Recolectar todas las fechas con al menos una medida
  const byDate = {};
  state.db.body_measurements.forEach(m => {
    const hasAny = measureKeys.some(k => m[k] != null);
    if (!hasAny) return;
    if (!byDate[m.date]) byDate[m.date] = { date: m.date };
    measureKeys.forEach(k => {
      if (m[k] != null) byDate[m.date][k] = m[k];
    });
  });

  // Ordenar por fecha
  const sorted = Object.values(byDate).sort((a,b) => a.date.localeCompare(b.date));

  // Si solo hay una medida, hacemos una serie simple
  if (measureKeys.length === 1) {
    const key = measureKeys[0];
    const points = sorted
      .filter(d => d[key] != null)
      .map(d => ({ x: d.date, y: d[key] }));
    return { points };
  }

  // Para dos medidas, tomamos la primera (para que la gráfica funcione con
  // drawLineChart que espera una sola serie). El valor mostrado será el
  // promedio de las medidas disponibles ese día.
  const points = sorted
    .map(d => {
      const vals = measureKeys.map(k => d[k]).filter(v => v != null);
      if (!vals.length) return null;
      const avg = vals.reduce((a,b) => a + b, 0) / vals.length;
      return { x: d.date, y: +avg.toFixed(1) };
    })
    .filter(Boolean);

  return { points };
}

// =========================================================
// MODO EJERCICIOS — Nivel 1: zona muscular
// =========================================================
function renderMuscleZoneLevel(modal, zoneId) {
  const body = modal.querySelector('#zmBody');
  const title = modal.querySelector('#zmTitle');
  title.textContent = zoneLabel(zoneId);

  const exercises = exercisesForMuscles([zoneId]);

  if (!exercises.length) {
    body.innerHTML = `
      <div class="empty" style="padding:30px 0">
        No hay ejercicios registrados para esta zona todavía.
      </div>`;
    return;
  }

  const stats = aggregateZoneStats(exercises, 30);
  const points = zoneVolumeSeries(exercises);
  const chartHtml = points.length >= 2
    ? drawLineChart(points, {
        color: state.settings.accent,
        height: 220,
        valueFormat: v => Math.round(v).toLocaleString('es-CR'),
        xFormat: d => {
          const date = new Date(d);
          return `${date.getDate()}/${date.getMonth() + 1}`;
        }
      })
    : '<div class="empty" style="padding:20px 0">Registra más sesiones para ver la evolución.</div>';

  body.innerHTML = `
    <div class="zone-stats">
      <div class="pstat"><span>Sets (30d)</span><b>${stats.sets}</b></div>
      <div class="pstat"><span>Volumen (30d)</span><b>${Math.round(kgToDisplay(stats.volume)).toLocaleString()} ${unitLabel()}</b></div>
      <div class="pstat"><span>PR estimado</span><b>${kgToDisplay(stats.best1RM)} ${unitLabel()}</b></div>
    </div>
    <div class="chart-wrap">${chartHtml}</div>
    <div class="panel-head" style="margin-top:16px">
      <h2 style="font-size:14px">Ejercicios</h2>
    </div>
    <div class="zone-ex-list">
      ${exercises.map(ex => `
        <button class="zone-ex-item" data-ex-id="${ex.id}" type="button">
          <div>
            <div class="zone-ex-name">${esc(ex.name)}</div>
            <div class="zone-ex-sub muted">${ex.sessionCount} sesiones · ${Math.round(kgToDisplay(ex.volume)).toLocaleString()} ${unitLabel()}</div>
          </div>
          <span class="zone-ex-chev">›</span>
        </button>
      `).join('')}
    </div>`;

  body.querySelectorAll('.zone-ex-item').forEach(btn => {
    btn.onclick = () => {
      const exId = +btn.dataset.exId;
      const ex = state.db.exercises.find(e => e.id === exId);
      if (ex) renderExerciseLevel(modal, zoneId, ex);
    };
  });
}

// =========================================================
// Nivel 2: ejercicio
// =========================================================
function renderExerciseLevel(modal, zoneId, ex) {
  const body = modal.querySelector('#zmBody');
  const title = modal.querySelector('#zmTitle');

  title.innerHTML = `
    <button class="zone-back" id="zmBack" type="button">‹</button>
    ${esc(ex.name)}
  `;

  const sessions = [];
  state.db.workouts.forEach(w => {
    const block = (w.ex || []).find(b => b.exercise_id === ex.id || b.name === ex.name);
    if (!block) return;
    const best1RM = Math.max(...block.sets.map(s => (s.w || 0) * (1 + (s.reps || 0) / 30)), 0);
    const volume = block.sets.reduce((a,s) => a + (s.w || 0) * (s.reps || 0), 0);
    sessions.push({ date: w.date, name: w.name, block, best1RM, volume });
  });
  sessions.sort((a,b) => new Date(a.date) - new Date(b.date));

  if (!sessions.length) {
    body.innerHTML = '<div class="empty" style="padding:30px 0">Sin sesiones registradas.</div>';
    return;
  }

  const isCardio = ex.type === 'cardio';
  const unit = unitLabel();
  const best1RM = Math.max(...sessions.map(s => s.best1RM));
  const allSets = sessions.flatMap(s => s.block.sets);
  const bestSet = allSets.reduce((best, s) => ((s.w || 0) > (best.w || 0) ? s : best), { w:0, reps:0 });
  const totalVol = sessions.reduce((a,s) => a + s.volume, 0);

  const points = sessions.map(s => ({
    x: s.date,
    y: isCardio
      ? (s.block.sets.reduce((a,x) => a + (x.duration_sec || 0), 0) / 60)
      : kgToDisplay(s.best1RM)
  }));

  const chartHtml = points.length >= 2
    ? drawLineChart(points, {
        color: state.settings.accent,
        height: 240,
        valueFormat: v => Math.round(v).toLocaleString('es-CR'),
        xFormat: d => {
          const date = new Date(d);
          return `${date.getDate()}/${date.getMonth() + 1}`;
        }
      })
    : '<div class="empty" style="padding:20px 0">Necesitas 2+ sesiones para ver la gráfica.</div>';

  body.innerHTML = `
    <div class="zone-stats">
      <div class="pstat"><span>PR estimado</span><b>${kgToDisplay(best1RM)} ${unit}</b></div>
      <div class="pstat"><span>Mejor serie</span><b>${kgToDisplay(bestSet.w || 0)} ${unit} × ${bestSet.reps || 0}</b></div>
      <div class="pstat"><span>Volumen total</span><b>${(kgToDisplay(totalVol)/1000).toFixed(1)} t</b></div>
    </div>
    <div class="chart-wrap">${chartHtml}</div>
    <div class="panel-head" style="margin-top:16px">
      <h2 style="font-size:14px">Últimas sesiones</h2>
    </div>
    <div class="zone-sessions-list">
      ${[...sessions].reverse().slice(0, 8).map(s => `
        <div class="zone-session-item">
          <span class="statline">${fmtDate(s.date)}</span>
          <span style="flex:1;text-align:right">${s.block.sets.map(x =>
            isCardio
              ? `${Math.round((x.duration_sec || 0)/60)}min`
              : `${kgToDisplay(x.w || 0)}×${x.reps || 0}`
          ).join(' · ')}</span>
        </div>
      `).join('')}
    </div>`;

  body.parentElement.querySelector('#zmBack').onclick = () => {
    if (modal.dataset.mode === 'cuerpo') renderGeneralZoneLevel(modal, zoneId);
    else renderMuscleZoneLevel(modal, zoneId);
  };
}

// =========================================================
// Helpers
// =========================================================
function exercisesForMuscles(muscleZoneIds) {
  const anatomy = state.db.exerciseAnatomy || [];
  const allEx = state.db.exercises || [];

  const direct = allEx.filter(ex => {
    const rows = anatomy.filter(a => a.exercise_id === ex.id);
    if (rows.length) return rows.some(a => muscleZoneIds.includes(a.zone_id));
    const legacy = LEGACY_GROUP_TO_ZONE[ex.muscle_group];
    return legacy && muscleZoneIds.includes(legacy);
  });

  return direct.map(ex => {
    let sessionCount = 0;
    let volume = 0;
    state.db.workouts.forEach(w => {
      const block = (w.ex || []).find(b => b.exercise_id === ex.id || b.name === ex.name);
      if (!block) return;
      sessionCount++;
      volume += block.sets.reduce((a,s) => a + (s.w || 0) * (s.reps || 0), 0);
    });
    return { ...ex, sessionCount, volume };
  }).filter(ex => ex.sessionCount > 0);
}

function aggregateZoneStats(exercises, days) {
  const cutoff = new Date();
  cutoff.setDate(cutoff.getDate() - days);
  let sets = 0, volume = 0, best1RM = 0;

  exercises.forEach(ex => {
    state.db.workouts.forEach(w => {
      if (new Date(w.date) < cutoff) return;
      const block = (w.ex || []).find(b => b.exercise_id === ex.id || b.name === ex.name);
      if (!block) return;
      sets += block.sets.length;
      block.sets.forEach(s => {
        volume += (s.w || 0) * (s.reps || 0);
        const est = (s.w || 0) * (1 + (s.reps || 0) / 30);
        if (est > best1RM) best1RM = est;
      });
    });
  });

  return { sets, volume, best1RM };
}

function zoneVolumeSeries(exercises) {
  const byDate = {};
  exercises.forEach(ex => {
    state.db.workouts.forEach(w => {
      const block = (w.ex || []).find(b => b.exercise_id === ex.id || b.name === ex.name);
      if (!block) return;
      const vol = block.sets.reduce((a,s) => a + (s.w || 0) * (s.reps || 0), 0);
      byDate[w.date] = (byDate[w.date] || 0) + vol;
    });
  });
  return Object.entries(byDate)
    .map(([x, y]) => ({ x, y: kgToDisplay(y) }))
    .sort((a,b) => new Date(a.x) - new Date(b.x));
}
