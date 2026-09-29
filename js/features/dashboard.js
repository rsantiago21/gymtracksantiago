// =========================================================
// js/features/dashboard.js
// Dashboard: 4 tarjetas + últimos entrenos + resumen semanal.
// =========================================================
import { $, esc, fmtDateLong, kgToDisplay, unitLabel } from '../core/utils.js';
import { state } from '../core/state.js';

function findExercise(name) {
  return state.db.exercises.find(e => e.name.toLowerCase() === name.toLowerCase());
}

export function renderDashboard() {
  const ws = state.db.workouts;
  $('#statWorkouts').textContent = ws.length;

  const vol = ws.reduce((a,w) => a + (w.ex || []).reduce((x,e) =>
    x + e.sets.reduce((z,s) => z + (s.w || 0) * (s.reps || 0), 0), 0), 0);
  $('#statVolume').textContent = Math.round(kgToDisplay(vol)).toLocaleString() + ' ' + unitLabel();

  const exSet = new Set();
  ws.forEach(w => (w.ex || []).forEach(e => exSet.add(e.name)));
  $('#statExercises').textContent = exSet.size;

  let prs = 0;
  for (const ex of state.db.exercises) {
    let best = 0;
    ws.flatMap(w => (w.ex || []).filter(e => e.name === ex.name)).forEach(e =>
      e.sets.forEach(s => {
        const est = (s.w || 0) * (1 + (s.reps || 0) / 30);
        if (est > best) best = est;
      })
    );
    if (best) prs++;
  }
  $('#statPRs').textContent = prs;

  $('#recent').innerHTML = ws.slice(0,5).map(w => {
    const cardioMin = (w.ex || []).reduce((a,e) =>
      a + e.sets.reduce((z,s) => z + (s.duration_sec ? Math.round(s.duration_sec / 60) : 0), 0), 0);
    const totalSets = (w.ex || []).reduce((a,e) => a + e.sets.length, 0);
    const hasCardio = (w.ex || []).some(e => {
      const ex = findExercise(e.name);
      return ex?.type === 'cardio';
    });

    return `<div class="row">
       <div>
         <b>${esc(w.name)}</b>
         <div class="statline">
           ${w.ex.length} ejercicios · ${totalSets} series${hasCardio ? ` · ${cardioMin} min cardio` : ''}
         </div>
       </div>
       <span class="date">${fmtDateLong(w.date)}</span>
     </div>`;
  }).join('') || '<div class="empty">Todavía no hay entrenamientos.</div>';

  const now = new Date(), days = [];
  for (let i = 6; i >= 0; i--) {
    const d = new Date(now); d.setDate(now.getDate() - i);
    const count = ws.filter(w => new Date(w.date).toDateString() === d.toDateString()).length;
    days.push({ d, count });
  }
  const mx = Math.max(1, ...days.map(x => x.count));
  $('#week').innerHTML = days.map(x =>
    `<div class="day">
       <div class="bar" style="height:${10 + x.count / mx * 105}px"></div>
       <span>${x.d.toLocaleDateString('es-CR',{weekday:'short'}).slice(0,2)}</span>
     </div>`
  ).join('');
}