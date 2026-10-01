// =========================================================
// js/features/body/zone-modal.js
// Modal de progreso por zona. Nivel 1: zona.
// Nivel 2: ejercicio dentro de la zona.
// =========================================================
import { esc, kgToDisplay, unitLabel, fmtDate } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { drawLineChart } from '../../charts/line.js';
import { ZONES, ZONE_TO_PIECES, LEGACY_GROUP_TO_ZONE, zoneLabel } from './muscle-map.js';
import { isZoneMeasurable, openMeasureInput, lastMeasureValue } from '../progress/measurements.js';

// ---------------------------------------------------------
// Abre el modal de progreso para una zona
// ---------------------------------------------------------
export function openZoneModal(zoneId, pieceLabel) {
  const modal = document.createElement('div');
  modal.className = 'zone-modal';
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

  renderZoneLevel(modal, zoneId);
}

// ---------------------------------------------------------
// Nivel 1: zona
// ---------------------------------------------------------
function renderZoneLevel(modal, zoneId) {
  const body = modal.querySelector('#zmBody');
  const title = modal.querySelector('#zmTitle');
  title.textContent = zoneLabel(zoneId);

  // Ejercicios de esta zona
  const exercises = exercisesForZone(zoneId);

  if (!exercises.length) {
    body.innerHTML = `
      <div class="empty" style="padding:30px 0">
        No hay ejercicios registrados para esta zona todavía.
      </div>`;
    return;
  }

  // Stats agregadas (últimos 30 días)
  const stats = aggregateZoneStats(exercises, 30);

  // Gráfica de volumen por sesión de la zona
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

  // Botón de medida (si aplica)
  const measurable = isZoneMeasurable(zoneId);
  let measureHtml = '';
  if (measurable) {
    const measures = [];
    ['neck','shoulders','chest','abdomen','waist','hips','biceps_l','biceps_r','forearm_l','forearm_r','thigh_l','thigh_r','calf_l','calf_r']
      .forEach(k => {
        if (ZONES[zoneId]?.measureKey === k) {
          const v = lastMeasureValue(k);
          if (v != null) measures.push({ key:k, label:k, value:v });
        }
      });
    // Si es bilateral, buscar los dos lados
    const bilateralKeys = {
      biceps_long: ['biceps_l','biceps_r'],
      forearm_flexors: ['forearm_l','forearm_r'],
      forearm_extensors: ['forearm_l','forearm_r'],
      quads: ['thigh_l','thigh_r'],
      hamstrings: ['thigh_l','thigh_r'],
      calves: ['calf_l','calf_r']
    }[zoneId];

    if (bilateralKeys) {
      measures.length = 0;
      bilateralKeys.forEach(k => {
        const v = lastMeasureValue(k);
        if (v != null) measures.push({ key:k, label:measureLabel(k), value:v });
      });
    }

    measureHtml = `
      <div class="zone-measures">
        ${measures.length ? measures.map(m => `
          <div class="zone-measure-item">
            <span>${esc(m.label)}</span>
            <b>${m.value} cm</b>
          </div>
        `).join('') : '<div class="muted" style="font-size:13px">Sin medidas registradas</div>'}
        <button class="secondary" id="zmMeasure" type="button">Registrar medida</button>
      </div>`;
  }

  body.innerHTML = `
    <div class="zone-stats">
      <div class="pstat"><span>Sets (30d)</span><b>${stats.sets}</b></div>
      <div class="pstat"><span>Volumen (30d)</span><b>${Math.round(kgToDisplay(stats.volume)).toLocaleString()} ${unitLabel()}</b></div>
      <div class="pstat"><span>PR estimado</span><b>${kgToDisplay(stats.best1RM)} ${unitLabel()}</b></div>
    </div>

    <div class="chart-wrap">${chartHtml}</div>

    ${measureHtml}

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

  // Bind medida
  const measureBtn = body.querySelector('#zmMeasure');
  if (measureBtn) {
    measureBtn.onclick = () => {
      // Cierra este modal y abre el de medida
      modal.remove();
      openMeasureInput(zoneId);
    };
  }

  // Bind ejercicios → nivel 2
  body.querySelectorAll('.zone-ex-item').forEach(btn => {
    btn.onclick = () => {
      const exId = +btn.dataset.exId;
      const ex = state.db.exercises.find(e => e.id === exId);
      if (ex) renderExerciseLevel(modal, zoneId, ex);
    };
  });
}

// ---------------------------------------------------------
// Nivel 2: ejercicio
// ---------------------------------------------------------
function renderExerciseLevel(modal, zoneId, ex) {
  const body = modal.querySelector('#zmBody');
  const title = modal.querySelector('#zmTitle');

  title.innerHTML = `
    <button class="zone-back" id="zmBack" type="button">‹</button>
    ${esc(ex.name)}
  `;

  // Recolectar sesiones del ejercicio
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

  // Gráfica 1RM o volumen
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

  // Botón volver
  body.parentElement.querySelector('#zmBack').onclick = () => renderZoneLevel(modal, zoneId);
}

// ---------------------------------------------------------
// Helpers
// ---------------------------------------------------------
function exercisesForZone(zoneId) {
  const ez = state.db.exerciseZones || [];
  const allEx = state.db.exercises || [];

  // Ejercicios con esta zona en exercise_zones
  const direct = allEx.filter(ex => ez.some(z => z.exercise_id === ex.id && z.zone_id === zoneId));

  // Fallback legacy
  const legacy = allEx.filter(ex =>
    !ez.some(z => z.exercise_id === ex.id) &&
    LEGACY_GROUP_TO_ZONE[ex.muscle_group] === zoneId
  );

  const all = [...direct, ...legacy];

  // Calcular stats por ejercicio
  return all.map(ex => {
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
  // Suma volumen por fecha de workout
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

function measureLabel(key) {
  return {
    neck:'Cuello', shoulders:'Hombros', chest:'Pecho', abdomen:'Abdomen',
    waist:'Cintura', hips:'Cadera',
    biceps_l:'Bíceps izq.', biceps_r:'Bíceps der.',
    forearm_l:'Antebrazo izq.', forearm_r:'Antebrazo der.',
    thigh_l:'Muslo izq.', thigh_r:'Muslo der.',
    calf_l:'Pantorrilla izq.', calf_r:'Pantorrilla der.'
  }[key] || key;
}
