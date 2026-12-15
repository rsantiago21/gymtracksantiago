// =========================================================
// js/features/routine-plan.js
// Planificación por ciclos (opcional, por rutina).
//
// Una rutina puede tener un plan: una lista de ciclos (fases) que duran
// N días cada uno (15 por defecto). Cada ciclo dice cuántas series, cuántas
// repeticiones y a qué porcentaje del peso de referencia de cada ejercicio.
// Al entrenar, cada serie muestra el peso y las reps que tocan hoy.
//
// Se guarda en los ajustes del usuario (user_settings.settings.routinePlans),
// así no hace falta ninguna tabla nueva y cada cuenta tiene sus propios planes.
// Sin plan activado, la rutina funciona igual que siempre (peso manual).
// =========================================================
import { state } from '../core/state.js';
import { workSets } from '../core/set-kind.js';
import { esc, kgToDisplay, displayToKg, unitLabel, parseNum, todayLocalISO, findExerciseByName } from '../core/utils.js';
import { saveLocalSettings } from '../core/theme.js';
import { USE_SUPABASE } from '../../config.js';
import * as SB from '../../supabase-client.js';

const DAY_MS = 24 * 60 * 60 * 1000;

export const DEFAULT_PHASES = [
  { sets: 3, reps: '12', pct: '65' },
  { sets: 4, reps: '10', pct: '70' },
  { sets: 4, reps: '8',  pct: '75' },
  { sets: 5, reps: '5',  pct: '82,5' }
];

function plansMap() {
  return state.settings.routinePlans || (state.settings.routinePlans = {});
}

export function getPlan(routineId) {
  if (routineId == null) return null;
  return plansMap()[String(routineId)] || null;
}

export function activePlan(routine) {
  const p = routine ? getPlan(routine.id) : null;
  return p && p.enabled && Array.isArray(p.phases) && p.phases.length ? p : null;
}

async function persist() {
  saveLocalSettings();
  if (USE_SUPABASE) await SB.upsertUserSettings(state.settings);
}

export async function savePlan(routineId, plan) {
  const map = plansMap();
  if (plan) map[String(routineId)] = plan;
  else delete map[String(routineId)];
  await persist();
}

export async function deletePlan(routineId) {
  const map = plansMap();
  if (!(String(routineId) in map)) return;
  delete map[String(routineId)];
  try { await persist(); } catch (e) { console.warn('No se pudo borrar el plan', e); }
}

// ---------------------------------------------------------
// Listas "10/8/6" → [10, 8, 6]. Se acepta coma decimal (82,5).
// ---------------------------------------------------------
export function parseList(v) {
  return String(v ?? '').split('/').map(s => parseNum(s.trim())).filter(n => n != null && n > 0);
}

function pick(list, i) {
  if (!list.length) return null;
  return list[Math.min(i, list.length - 1)];
}

function localDate(iso) {
  const [y, m, d] = String(iso || todayLocalISO()).split('-').map(Number);
  return new Date(y, (m || 1) - 1, d || 1);
}

function fmtShort(d) {
  return d.toLocaleDateString('es-CR', { day: 'numeric', month: 'short' });
}

// ¿En qué ciclo va el plan en una fecha? Al terminar el último, vuelve al primero.
export function currentPhase(plan, when = new Date()) {
  const len = Math.max(1, Math.round(+plan.cycleDays || 15));
  const start = localDate(plan.startDate);
  const today = new Date(when); today.setHours(0, 0, 0, 0);
  const days = Math.round((today - start) / DAY_MS);
  if (days < 0) {
    return { index: 0, phase: plan.phases[0], round: 1, notStarted: true,
      startsOn: start, nextChange: start, total: plan.phases.length };
  }
  const cycleNo = Math.floor(days / len);
  const index = cycleNo % plan.phases.length;
  const nextChange = new Date(start.getTime() + (cycleNo + 1) * len * DAY_MS);
  return { index, phase: plan.phases[index], round: Math.floor(cycleNo / plan.phases.length) + 1,
    nextChange, total: plan.phases.length };
}

function phaseSummary(phase) {
  const reps = parseList(phase.reps).join('/');
  const pct = parseList(phase.pct).map(n => String(n).replace('.', ',')).join('/');
  return `${phase.sets}×${reps || '?'}${pct ? ` al ${pct}%` : ''}`;
}

export function planLabel(plan, when = new Date()) {
  const c = currentPhase(plan, when);
  if (c.notStarted) return `Ciclo 1 de ${c.total} · empieza el ${fmtShort(c.startsOn)}`;
  return `Ciclo ${c.index + 1} de ${c.total} · ${phaseSummary(c.phase)} · cambia el ${fmtShort(c.nextChange)}`;
}

// Redondea al disco más cercano en la unidad que usa la persona.
function roundToPlates(kg) {
  const step = unitLabel() === 'lb' ? 5 : 2.5;
  const disp = kgToDisplay(kg);
  const r = Math.round(disp / step) * step;
  return displayToKg(r);
}

function exKey(name) { return String(name || '').toLowerCase(); }

// Lo que toca hoy para un ejercicio de la rutina:
// { targets: [{ w, reps }], info } o null si el ejercicio no lleva plan.
export function targetsFor(plan, exerciseName, when = new Date()) {
  if (!plan) return null;
  const ex = findExerciseByName(exerciseName);
  const type = ex?.type || 'weight';
  if (type === 'time' || type === 'cardio') return null;
  const c = currentPhase(plan, when);
  const phase = c.phase;
  const sets = Math.max(1, Math.round(+phase.sets || 1));
  const repsList = parseList(phase.reps);
  const pctList = parseList(phase.pct);
  const ref = plan.refs?.[exKey(exerciseName)];
  const refKg = ref != null && ref !== '' ? +ref : null;
  const targets = [];
  for (let i = 0; i < sets; i++) {
    const reps = pick(repsList, i);
    const pct = pick(pctList, i);
    const w = type === 'weight' && refKg && pct ? roundToPlates(refKg * pct / 100) : null;
    targets.push({ w, reps: reps != null ? Math.round(reps) : null, pct: type === 'weight' ? pct : null });
  }
  let info = planLabel(plan, when);
  if (type === 'weight' && !refKg) info += ' · sin peso de referencia';
  return { targets, info };
}

// Máximo de 1 repetición estimado con lo último que hiciste (Epley).
export function estimateMax(exerciseName) {
  const n = exKey(exerciseName);
  for (const w of state.db.workouts || []) {
    const b = (w.ex || []).find(e => exKey(e.name) === n);
    const ws = b ? workSets(b) : [];   // sin calentamientos
    if (!ws.length) continue;
    const best = Math.max(...ws.map(s => (s.w || 0) * (1 + Math.min(s.reps || 0, 12) / 30)));
    if (best > 0) return best;
  }
  return null;
}

// ---------------------------------------------------------
// Editor dentro del modal de rutina
// ---------------------------------------------------------
export function newPlan() {
  return {
    enabled: false,
    startDate: todayLocalISO(),
    cycleDays: 15,
    phases: DEFAULT_PHASES.map(p => ({ ...p })),
    refs: {}
  };
}

function fmtDispNum(n) {
  return n == null ? '' : String(n).replace('.', ',');
}

export function planEditorHtml(plan) {
  const on = !!plan.enabled;
  return `
    <label class="plan-toggle">
      <input type="checkbox" id="planEnabled" ${on ? 'checked' : ''}>
      <span><b>Planificar por ciclos</b><small>Peso y reps de cada serie según el ciclo. Si lo dejás apagado, anotás el peso a mano como siempre.</small></span>
    </label>
    <div id="planBox" class="plan-box ${on ? '' : 'hidden'}">
      <div class="plan-row2">
        <label><span class="muted">Empieza</span>
          <input id="planStart" class="input" type="date" value="${esc(plan.startDate || todayLocalISO())}"></label>
        <label><span class="muted">Días por ciclo</span>
          <input id="planDays" class="input" type="text" inputmode="numeric" data-numeric="integer" value="${esc(plan.cycleDays || 15)}"></label>
      </div>
      <div class="plan-phases-head"><span>Ciclo</span><span>Series</span><span>Reps</span><span>% peso</span><span></span></div>
      <div id="planPhases"></div>
      <button class="secondary" id="planAddPhase" type="button">+ Ciclo</button>
      <small class="muted plan-hint">Podés poner 10/8/6 en reps o 70/75/80 en % para que cambie en cada serie. Al terminar el último ciclo vuelve al primero.</small>
      <div class="plan-refs-head">
        <b>Peso de referencia</b>
        <small class="muted">El 100% de cada ejercicio, normalmente tu máximo de 1 repetición (${esc(unitLabel())}). Si está vacío te sugiero uno con tu historial.</small>
      </div>
      <div id="planRefs" class="plan-refs"></div>
      <div id="planNow" class="plan-now muted"></div>
    </div>`;
}

// Conecta el editor. getExercises() devuelve los nombres de la rutina en orden.
// Devuelve { read(), renderRefs() }.
export function bindPlanEditor(root, plan, getExercises) {
  const q = s => root.querySelector(s);
  const phases = plan.phases.map(p => ({ ...p }));
  const refs = { ...(plan.refs || {}) };

  const syncNow = () => {
    const p = read();
    const el = q('#planNow');
    if (!el) return;
    el.textContent = p.phases.length ? 'Hoy: ' + planLabel(p) : '';
  };

  const renderPhases = () => {
    q('#planPhases').innerHTML = phases.map((p, i) => `
      <div class="plan-phase" data-i="${i}">
        <span class="plan-phase-n">${i + 1}</span>
        <input class="input" data-k="sets" type="text" inputmode="numeric" data-numeric="integer" value="${esc(p.sets)}" aria-label="Series del ciclo ${i + 1}">
        <input class="input" data-k="reps" type="text" inputmode="decimal" value="${esc(p.reps)}" aria-label="Reps del ciclo ${i + 1}">
        <input class="input" data-k="pct" type="text" inputmode="decimal" value="${esc(p.pct)}" aria-label="Porcentaje del ciclo ${i + 1}">
        <button class="danger plan-del" type="button" aria-label="Quitar ciclo ${i + 1}" ${phases.length < 2 ? 'disabled' : ''}>×</button>
      </div>`).join('');
    q('#planPhases').querySelectorAll('.plan-phase').forEach(row => {
      const i = +row.dataset.i;
      row.querySelectorAll('input').forEach(inp => {
        inp.oninput = () => { phases[i][inp.dataset.k] = inp.value; syncNow(); };
      });
      row.querySelector('.plan-del').onclick = () => { phases.splice(i, 1); renderPhases(); syncNow(); };
    });
  };

  const renderRefs = () => {
    const names = getExercises();
    const rows = names.map(name => {
      const ex = findExerciseByName(name);
      const type = ex?.type || 'weight';
      if (type !== 'weight') return '';
      const key = exKey(name);
      const val = refs[key] != null && refs[key] !== '' ? kgToDisplay(+refs[key]) : '';
      const est = estimateMax(name);
      const ph = est ? String(kgToDisplay(roundToPlates(est))) : unitLabel();
      return `
        <label class="plan-ref">
          <span>${esc(name)}</span>
          <input class="input" data-ref="${esc(key)}" type="text" inputmode="decimal" data-numeric="decimal"
            value="${esc(fmtDispNum(val))}" placeholder="${esc(fmtDispNum(ph))}">
        </label>`;
    }).join('');
    q('#planRefs').innerHTML = rows || '<div class="muted">Añadí ejercicios con peso para ponerles referencia.</div>';
    q('#planRefs').querySelectorAll('input[data-ref]').forEach(inp => {
      inp.oninput = () => {
        const n = parseNum(inp.value);
        if (n == null) delete refs[inp.dataset.ref];
        else refs[inp.dataset.ref] = displayToKg(n);
      };
    });
  };

  const read = () => {
    const names = getExercises();
    const keep = new Set(names.map(exKey));
    const outRefs = {};
    names.forEach(name => {
      const key = exKey(name);
      if (refs[key] != null) { outRefs[key] = refs[key]; return; }
      // Sin valor: usar la sugerencia del historial (la que se ve en gris).
      const ex = findExerciseByName(name);
      if ((ex?.type || 'weight') !== 'weight') return;
      const est = estimateMax(name);
      if (est) outRefs[key] = roundToPlates(est);
    });
    Object.keys(outRefs).forEach(k => { if (!keep.has(k)) delete outRefs[k]; });
    return {
      enabled: q('#planEnabled').checked,
      startDate: q('#planStart').value || todayLocalISO(),
      cycleDays: Math.max(1, parseInt(q('#planDays').value, 10) || 15),
      phases: phases
        .map(p => ({ sets: Math.max(1, parseInt(p.sets, 10) || 1), reps: String(p.reps || '').trim(), pct: String(p.pct || '').trim() }))
        .filter(p => parseList(p.reps).length),
      refs: outRefs
    };
  };

  q('#planEnabled').onchange = () => {
    q('#planBox').classList.toggle('hidden', !q('#planEnabled').checked);
    renderRefs(); syncNow();
  };
  q('#planAddPhase').onclick = () => {
    const last = phases[phases.length - 1] || DEFAULT_PHASES[0];
    phases.push({ ...last });
    renderPhases(); syncNow();
  };
  q('#planStart').onchange = syncNow;
  q('#planDays').oninput = syncNow;

  renderPhases();
  renderRefs();
  syncNow();
  return { read, renderRefs };
}
