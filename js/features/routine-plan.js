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
//
// Campos opcionales (Santiago, 30 dic: que el plan se mueva solo cada semana):
//   phases[i].more  lo que toca el 2.º, 3.º... día de esa semana ({ sets, reps, pct })
//   add             (en un día) kilos fijos de más; sets 0 = ese día no toca
//   phases[i].newMax  al llegar a esa semana se pide el máximo nuevo
//   asked           última semana en la que ya se pidió, "vuelta.semana"
//   once            no se repite: al terminar no toca nada hasta elegir otro ciclo
//   only            ejercicios que siguen los ciclos (en minúsculas); sin él, todos
//   others          series que suman o restan los demás en cada ciclo, p. ej. [0,0,1,-1]
//   min             minutos de cardio por ciclo: { 'caminar con subidas': [60, 70] };
//                   sigue de una vuelta a la otra hasta terminar la lista
//   raised          última vuelta en la que ya se preguntó al terminar
//   name            nombre del ciclo listo (plan-cycles.js)
//   next            ids de los ciclos listos que siguen (una lista adentro = elegir
//                   uno). Nunca empiezan solos: al terminar se pregunta
// La app nativa lee lo mismo (RoutinePlan.swift).
// =========================================================
import { state } from '../core/state.js';
import { workSets } from '../core/set-kind.js';
import { esc, kgToDisplay, displayToKg, unitLabel, parseNum, todayLocalISO, findExerciseByName } from '../core/utils.js';
import { saveLocalSettings } from '../core/theme.js';
import { saveLocal } from '../core/persistence.js';
import { USE_SUPABASE } from '../../config.js';
import { DAY_KEYS, DAY_LABELS } from '../core/state.js';
import { READY_CYCLES, cyclePhases, cycleById, othersFor } from './plan-cycles.js';
import { guideFor } from './workout/exercise-guide.js';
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
  // days: los días de la rutina, para saber qué sesión de la semana es
  return p && p.enabled && Array.isArray(p.phases) && p.phases.length ? { ...p, days: routine.scheduled_day || '' } : null;
}

// Guarda los ajustes (planes y series de las rutinas) en el teléfono y la cuenta.
export async function persistSettings() {
  saveLocalSettings();
  if (USE_SUPABASE) await SB.upsertUserSettings(state.settings);
}

export async function savePlan(routineId, plan) {
  const map = plansMap();
  if (plan) map[String(routineId)] = plan;
  else delete map[String(routineId)];
  await persistSettings();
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

function isoLocal(d) {
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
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
  const round = Math.floor(cycleNo / plan.phases.length) + 1;
  return { index, phase: plan.phases[index], round, done: !!plan.once && round > 1,
    nextChange, total: plan.phases.length };
}

// Lo que toca hoy dentro del ciclo: el primer día de la rutina va en el ciclo y
// los siguientes en "more". Sin días elegidos, se reparten a lo largo del ciclo.
export function sessionOf(plan, when = new Date()) {
  const c = currentPhase(plan, when);
  const all = [c.phase, ...(Array.isArray(c.phase.more) ? c.phase.more : [])];
  if (all.length < 2 || c.notStarted) return c.phase;
  const len = Math.max(1, Math.round(+plan.cycleDays || 15));
  const today = new Date(when); today.setHours(0, 0, 0, 0);
  const from = new Date(c.nextChange); from.setDate(from.getDate() - len);
  const days = String(plan.days || '').split(',').map(d => d.trim()).filter(Boolean);
  if (!days.length) return all[Math.min(all.length - 1, Math.floor(Math.round((today - from) / DAY_MS) * all.length / len))];
  let n = 0;
  for (const d = new Date(from); d < today; d.setDate(d.getDate() + 1)) if (days.includes(DAY_KEYS[d.getDay()])) n++;
  if (!days.includes(DAY_KEYS[today.getDay()])) n = Math.max(0, n - 1);
  return all[n % all.length];
}

// ¿Este ejercicio sigue los ciclos? Sin lista, todos.
export function followsPlan(plan, name) {
  return !Array.isArray(plan?.only) || plan.only.includes(exKey(name));
}
// Series que suman o restan hoy los ejercicios que no siguen los ciclos.
export function othersDelta(plan, when = new Date()) {
  const o = plan?.others;
  if (!Array.isArray(o) || !o.length) return 0;
  const c = currentPhase(plan, when);
  return c.done ? 0 : Math.round(+o[c.index % o.length] || 0);
}
// Minutos que tocan hoy en un ejercicio de cardio, o null.
export function minutesFor(plan, name, when = new Date()) {
  const list = plan?.min?.[exKey(name)];
  if (!Array.isArray(list) || !list.length) return null;
  const c = currentPhase(plan, when);
  return +list[((c.round - 1) * c.total + c.index) % list.length] || null;
}
export const phaseWord = plan => Math.round(+plan.cycleDays || 15) === 7 ? 'Semana' : 'Ciclo';

const isRest = d => d.sets !== '' && +d.sets === 0;
function phaseSummary(phase) {
  if (isRest(phase)) return 'hoy no toca';
  const reps = parseList(phase.reps);
  const nums = parseList(phase.pct), pct = nums.map(n => String(n).replace('.', ','));
  const kg = +phase.add ? ` + ${String(kgToDisplay(+phase.add)).replace('.', ',')} ${unitLabel()}` : '';
  // Series distintas entre sí: basta con hasta dónde llega
  if (nums.length > 3) return `${phase.sets} series, hasta ${String(Math.max(...nums)).replace('.', ',')}%${kg}`;
  return `${phase.sets}×${reps.join('/') || '?'}${pct.length ? ` al ${pct.join('/')}%` : ''}${kg}`;
}

export function planLabel(plan, when = new Date()) {
  const c = currentPhase(plan, when);
  const word = phaseWord(plan);
  if (c.done) return `Terminaste ${plan.name || 'el ciclo'}`;
  if (c.notStarted) return `${word} 1 de ${c.total} · empieza el ${fmtShort(c.startsOn)}`;
  const what = plan.only && !plan.only.length ? '' : ` · ${phaseSummary(sessionOf(plan, when))}`;
  return `${word} ${c.index + 1} de ${c.total}${what} · cambia el ${fmtShort(c.nextChange)}`;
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
  if (type === 'time' || type === 'cardio' || !followsPlan(plan, exerciseName)) return null;
  if (currentPhase(plan, when).done) return null;
  const phase = sessionOf(plan, when);
  if (isRest(phase)) return { targets: [], info: planLabel(plan, when) };
  const sets = Math.max(1, Math.round(+phase.sets || 1));
  const repsList = parseList(phase.reps);
  const pctList = parseList(phase.pct);
  const ref = plan.refs?.[exKey(exerciseName)];
  const refKg = ref != null && ref !== '' ? +ref : null;
  const targets = [];
  for (let i = 0; i < sets; i++) {
    const reps = pick(repsList, i);
    const pct = pick(pctList, i);
    const w = type === 'weight' && refKg && pct ? roundToPlates(refKg * pct / 100 + (+phase.add || 0)) : null;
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
// Al terminar todos los ciclos: preguntar si subir la referencia
// ---------------------------------------------------------
function legLift(name) {
  return /^(squat|legpress|deadlift|hipthrust|glutebridge)/.test(guideFor(findExerciseByName(name))?.key || '');
}
function raiseStep(plan, name) {
  // 5 kg en piernas y 2,5 en el resto; si la vuelta es de una sola semana, siempre 2,5.
  const big = legLift(name) && plan.phases.length > 1;
  return displayToKg(unitLabel() === 'lb' ? (big ? 10 : 5) : (big ? 5 : 2.5));
}
// null si no hay nada que preguntar. { round, kind, items, next }
//   kind 'max': llegó a una semana que se calcula con el máximo nuevo
//   kind 'end': terminó la vuelta. items: lo que subiría; next: ciclos para elegir
export function pendingRaise(routine, when = new Date()) {
  const plan = activePlan(routine);
  if (!plan) return null;
  const c = currentPhase(plan, when);
  if (c.notStarted) return null;
  const lifts = (routine.ex || []).map(e => typeof e === 'string' ? e : e.name)
    .filter(n => followsPlan(plan, n) && (findExerciseByName(n)?.type || 'weight') === 'weight');
  if (!c.done) {
    let at = c.index;
    while (at >= 0 && !plan.phases[at].newMax) at--;
    const mark = `${c.round}.${at}`;
    if (at >= 0 && lifts.length && plan.asked !== mark) return { round: c.round, kind: 'max', mark, items: lifts.map(n => ({ key: exKey(n), name: n, from: +plan.refs?.[exKey(n)] || null })), next: [] };
  }
  if (c.round < 2 || (+plan.raised || 1) >= c.round) return null;
  const first = plan.next?.[0];
  const next = (Array.isArray(first) ? first : [first]).map(cycleById).filter(Boolean);
  const items = c.done ? [] : lifts.filter(n => +plan.refs?.[exKey(n)] > 0)
    .map(n => { const from = +plan.refs[exKey(n)]; return { key: exKey(n), name: n, from, to: roundToPlates(from + raiseStep(plan, n)) }; });
  return items.length || next.length ? { round: c.round, kind: 'end', items, next } : null;
}

const daysText = d => d.split(',').map(k => DAY_LABELS[k]?.toLowerCase()).join(', ');
// Días a los que pasa la rutina si el ciclo pide unos fijos (null = los que tiene).
function daysForCycle(cycle, routine) {
  return cycle.weekdays && cycle.weekdays !== routine.scheduled_day ? cycle.weekdays : null;
}
// Lo que deja puesto un ciclo listo al empezar.
function useCycle(p, cycle) {
  p.phases = cyclePhases(cycle);
  p.cycleDays = 7;
  p.name = cycle.name;
  if (cycle.once) p.once = true; else delete p.once;
  delete p.raised; delete p.asked;
}

// raise: subir la referencia. next: id del ciclo que empieza (sin él, se repite este).
// refs: máximos nuevos en kg, { ejercicio: kg }.
export async function answerRaise(routine, { raise = false, next = null, refs = null } = {}, when = new Date()) {
  const ask = pendingRaise(routine, when);
  if (!ask) return;
  const p = getPlan(routine.id);
  p.refs = p.refs || {};
  if (ask.kind === 'max') {
    p.asked = ask.mark;
    ask.items.forEach(a => { if (refs?.[a.key] > 0) p.refs[a.key] = refs[a.key]; });
    return persistSettings();
  }
  const cycle = ask.next.find(c => c.id === next);
  if (raise) ask.items.forEach(a => { p.refs[a.key] = a.to; });
  if (cycle) {
    const days = daysForCycle(cycle, routine);
    if (days) {
      // Primero los días: si falla la red, el ciclo no queda a medias.
      if (USE_SUPABASE) await SB.setRoutineDays(routine.id, days);
      routine.scheduled_day = days;
      if (!USE_SUPABASE) saveLocal();
    }
    const len = Math.max(1, Math.round(+p.cycleDays || 15));
    const from = new Date(currentPhase(p, when).nextChange); from.setDate(from.getDate() - len);
    p.startDate = isoLocal(from);
    const rest = (p.next || []).slice(1);
    useCycle(p, cycle);
    p.next = rest.length ? rest : cycle.once ? ['volver'] : [];
    if (!p.next.length) delete p.next;
    if (p.others) { p.others = othersFor(p.phases.length); if (!p.others) delete p.others; }
  } else p.raised = ask.round;
  await persistSettings();
}

export function raiseHtml(routine) {
  const ask = pendingRaise(routine);
  if (!ask) return '';
  const plan = getPlan(routine.id);
  const u = unitLabel(), n = kg => String(kgToDisplay(kg)).replace('.', ',');
  const name = plan.name ? `«${esc(plan.name)}»` : 'el ciclo';
  if (ask.kind === 'max') return `<div class="plan-raise" data-raise="${esc(routine.id)}">
    <b>${name}: poné tu máximo de ahora</b>
    <span>Los pesos de estas semanas salen de ahí. Se aconseja poner un 10 % menos de lo que levantás.</span>
    ${ask.items.map(i => `<label class="plan-raise-max"><span>${esc(i.name)} (${u})</span><input class="input" data-max="${esc(i.key)}" type="text" inputmode="decimal" data-numeric="decimal" value="${i.from ? n(i.from) : ''}"></label>`).join('')}
    <div><button type="button" class="primary">Guardar</button></div>
  </div>`;
  const lift = ask.items.map(i => `${esc(i.name)}: ${n(i.from)} → ${n(i.to)} ${u}`).join('<br>');
  const doneNow = currentPhase(plan).done;
  return `<div class="plan-raise" data-raise="${esc(routine.id)}">
    <b>Terminaste ${name}</b>
    ${ask.next.map(c => {
      const days = daysForCycle(c, routine);
      return `<span><b>Sigue «${esc(c.name)}»</b> · ${esc(c.level.toLowerCase())}, ${c.weeks.length} semanas. ${esc(c.text)}${c.care ? ` ${esc(c.care)}` : ''}${days ? ` La rutina pasa a ${esc(daysText(days))}.` : ''}</span>`;
    }).join('')}
    ${lift ? `<label><input type="checkbox" checked><span>Subir la referencia<br>${lift}</span></label>` : ''}
    <div>${ask.next.map(c => `<button type="button" class="primary" data-next="${c.id}">Empezar ${esc(c.name)}</button>`).join('')}${
      ask.next.length ? `<button type="button" class="secondary">${doneNow ? 'Ahora no' : 'Repetir este'}</button>` : '<button type="button" class="primary">Listo</button>'}</div>
  </div>`;
}
// "Después: 5×5 que sube, 5×5 todos los días"
export function nextText(plan) {
  const names = (plan?.next || []).map(x => [].concat(x).map(id => cycleById(id)?.name).filter(Boolean).join(' o ')).filter(Boolean);
  return names.length ? `Después: ${names.join(', ')}` : '';
}
export function bindRaise(root, onDone) {
  root.querySelectorAll('.plan-raise button').forEach(b => {
    b.onclick = async () => {
      const box = b.closest('.plan-raise');
      const r = (state.db.routines || []).find(x => String(x.id) === box.dataset.raise);
      box.querySelectorAll('button').forEach(x => { x.disabled = true; });
      const raise = !!box.querySelector('input[type=checkbox]')?.checked;
      const refs = {};
      box.querySelectorAll('[data-max]').forEach(i => { const v = parseNum(i.value); if (v > 0) refs[i.dataset.max] = displayToKg(v); });
      try { await answerRaise(r, { raise, next: b.dataset.next || null, refs }); }
      catch (e) { alert('No se pudo guardar en tu cuenta: ' + e.message); }
      onDone?.();
    };
  });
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
      <details class="plan-ready" id="planReady">
        <summary>Elegir un ciclo listo<small id="planReadyName">${esc(plan.name || '')}</small></summary>
        ${READY_CYCLES.map(c => `<button type="button" class="plan-ready-item" data-cycle="${c.id}">
          <b>${esc(c.name)}</b><span class="tag">${esc(c.level)}</span>
          <small>${c.days} días por semana · ${c.weeks.length === 1 ? 'se repite cada semana' : `${c.weeks.length} semanas`}</small>
          <small>${esc(c.text)}${c.care ? ` ${esc(c.care)}` : ''}</small><small class="plan-ready-src">Fuente: ${esc(c.source)}</small>
        </button>`).join('')}
      </details>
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
        <b>Qué ejercicios siguen el ciclo</b>
        <small class="muted">Al lado va su peso de referencia: el 100% de cada ejercicio, normalmente tu máximo de 1 repetición (${esc(unitLabel())}). Si está vacío te sugiero uno con tu historial.</small>
      </div>
      <div id="planRefs" class="plan-refs"></div>
      <label class="plan-others" id="planOthersRow" hidden><input type="checkbox" id="planOthers"><span>Los demás: una serie más antes del final y una menos la última semana</span></label>
      <div id="planNow" class="plan-now muted"></div>
    </div>`;
}

// Conecta el editor. getExercises() devuelve los nombres de la rutina en orden.
// Devuelve { read(), renderRefs() }.
export function bindPlanEditor(root, plan, getExercises, { getDays = () => '', setDays = () => {}, onFollow = () => {} } = {}) {
  const q = s => root.querySelector(s);
  const copy = p => ({ ...p, ...(Array.isArray(p.more) ? { more: p.more.map(m => ({ ...m })) } : {}) });
  let phases = plan.phases.map(copy);
  let only = Array.isArray(plan.only) ? new Set(plan.only) : null;   // null = todos
  let others = Array.isArray(plan.others) ? [...plan.others] : null;
  let cycleName = plan.name || '';
  let once = !!plan.once;
  let next = Array.isArray(plan.next) ? [...plan.next] : [];
  const follows = name => !only || only.has(exKey(name));
  const refs = { ...(plan.refs || {}) };

  const syncNow = () => {
    const p = read();
    const el = q('#planNow');
    if (!el) return;
    el.textContent = p.phases.length ? 'Hoy: ' + planLabel({ ...p, days: getDays() }) : '';
  };

  const renderPhases = () => {
    // Una fila por día: el 1.º de la semana y, si hay, los que siguen (1·2, 1·3)
    const row = (p, i, d) => `
      <div class="plan-phase" data-i="${i}" data-d="${d}">
        <span class="plan-phase-n">${i + 1}${d || phases[i].more?.length ? `·${d + 1}` : ''}</span>
        <input class="input" data-k="sets" type="text" inputmode="numeric" data-numeric="integer" value="${esc(p.sets)}" aria-label="Series del ciclo ${i + 1}${d ? `, día ${d + 1}` : ''}">
        <input class="input" data-k="reps" type="text" inputmode="decimal" value="${esc(p.reps)}" aria-label="Reps del ciclo ${i + 1}${d ? `, día ${d + 1}` : ''}">
        <input class="input" data-k="pct" type="text" inputmode="decimal" value="${esc(p.pct)}" aria-label="Porcentaje del ciclo ${i + 1}${d ? `, día ${d + 1}` : ''}">
        ${d ? '<span></span>' : `<button class="danger plan-del" type="button" aria-label="Quitar ciclo ${i + 1}" ${phases.length < 2 ? 'disabled' : ''}>×</button>`}
      </div>`;
    q('#planPhases').innerHTML = phases.map((p, i) => row(p, i, 0) + (p.more || []).map((m, j) => row(m, i, j + 1)).join('')
      + (+p.add ? `<small class="muted plan-add">Ciclo ${i + 1}: ${esc(fmtDispNum(kgToDisplay(+p.add)))} ${esc(unitLabel())} más en cada serie.</small>` : '')).join('');
    q('#planPhases').querySelectorAll('.plan-phase').forEach(el => {
      const i = +el.dataset.i, d = +el.dataset.d;
      const target = d ? phases[i].more[d - 1] : phases[i];
      el.querySelectorAll('input').forEach(inp => {
        inp.oninput = () => { target[inp.dataset.k] = inp.value; syncNow(); };
      });
      const del = el.querySelector('.plan-del');
      if (del) del.onclick = () => { phases.splice(i, 1); renderPhases(); syncNow(); };
    });
    const none = only && !getExercises().some(follows);
    [q('.plan-phases-head'), q('#planPhases'), q('#planAddPhase'), q('.plan-hint')].forEach(el => { el.hidden = !!none; });
  };

  const renderRefs = () => {
    const names = getExercises();
    const rows = names.map(name => {
      const ex = findExerciseByName(name);
      const type = ex?.type || 'weight';
      if (type !== 'weight' && type !== 'reps') return '';
      const on = follows(name);
      const check = `<input type="checkbox" data-follow="${esc(exKey(name))}" ${on ? 'checked' : ''} aria-label="${esc(name)} sigue el ciclo">`;
      if (type === 'reps') return `<div class="plan-ref">${check}<span>${esc(name)}</span><small class="muted">solo reps</small></div>`;
      const key = exKey(name);
      const val = refs[key] != null && refs[key] !== '' ? kgToDisplay(+refs[key]) : '';
      const est = estimateMax(name);
      const ph = est ? String(kgToDisplay(roundToPlates(est))) : unitLabel();
      return `
        <div class="plan-ref">
          ${check}<span>${esc(name)}</span>
          <input class="input" aria-label="Peso de referencia de ${esc(name)}" ${on ? '' : 'disabled'} data-ref="${esc(key)}" type="text" inputmode="decimal" data-numeric="decimal"
            value="${esc(fmtDispNum(val))}" placeholder="${esc(on ? fmtDispNum(ph) : '–')}">
        </div>`;
    }).join('');
    q('#planRefs').innerHTML = rows || '<div class="muted">Añadí ejercicios con peso para ponerles referencia.</div>';
    q('#planRefs').querySelectorAll('input[data-follow]').forEach(inp => {
      inp.onchange = () => {
        const keys = names.filter(n => ['weight', 'reps'].includes(findExerciseByName(n)?.type || 'weight')).map(exKey);
        const now = new Set(keys.filter(follows));
        if (inp.checked) now.add(inp.dataset.follow); else now.delete(inp.dataset.follow);
        only = now.size === keys.length ? null : now;
        renderRefs(); renderPhases(); syncNow(); onFollow();
      };
    });
    q('#planOthersRow').hidden = !only;
    q('#planOthers').checked = !!others;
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
      if ((ex?.type || 'weight') !== 'weight' || !follows(name)) return;
      const est = estimateMax(name);
      if (est) outRefs[key] = roundToPlates(est);
    });
    Object.keys(outRefs).forEach(k => { if (!keep.has(k)) delete outRefs[k]; });
    const clean = p => ({ ...(+p.add ? { add: +p.add } : {}), ...(p.newMax ? { newMax: true } : {}), sets: isRest(p) ? 0 : Math.max(1, parseInt(p.sets, 10) || 1), reps: String(p.reps || '').trim(), pct: String(p.pct || '').trim() });
    const startDate = q('#planStart').value || todayLocalISO();
    const extra = {};
    if (only) { extra.only = names.map(exKey).filter(k => only.has(k)); if (others) extra.others = [...others]; }
    if (plan.min) {
      const min = Object.fromEntries(Object.entries(plan.min).filter(([k]) => keep.has(k)));
      if (Object.keys(min).length) extra.min = min;
    }
    // Si cambia la fecha, la cuenta de vueltas empieza de nuevo
    if (plan.raised && startDate === plan.startDate && cycleName === (plan.name || '')) extra.raised = plan.raised;
    if (plan.asked && startDate === plan.startDate && cycleName === (plan.name || '')) extra.asked = plan.asked;
    if (once) extra.once = true;
    if (cycleName) extra.name = cycleName;
    if (next.length) extra.next = next;
    return {
      enabled: q('#planEnabled').checked,
      startDate,
      cycleDays: Math.max(1, parseInt(q('#planDays').value, 10) || 15),
      phases: phases
        .filter(p => isRest(p) || parseList(p.reps).length)
        .map(p => { const more = (p.more || []).filter(m => isRest(m) || parseList(m.reps).length).map(clean); return { ...clean(p), ...(more.length ? { more } : {}) }; }),
      refs: outRefs,
      ...extra
    };
  };

  q('#planEnabled').onchange = () => {
    q('#planBox').classList.toggle('hidden', !q('#planEnabled').checked);
    renderRefs(); syncNow();
  };
  q('#planOthers').onchange = () => { others = q('#planOthers').checked ? othersFor(phases.length) : null; syncNow(); };
  root.querySelectorAll('[data-cycle]').forEach(b => {
    b.onclick = () => {
      const c = cycleById(b.dataset.cycle);
      phases = cyclePhases(c);
      cycleName = c.name;
      once = !!c.once;
      q('#planDays').value = '7';
      // Son para un solo ejercicio: la sentadilla si está; si no, el primero con peso.
      const lifts = getExercises().filter(n => (findExerciseByName(n)?.type || 'weight') === 'weight');
      const main = lifts.find(n => /^squat/.test(guideFor(findExerciseByName(n))?.key || '')) || lifts[0];
      only = lifts.length > 1 || getExercises().length > lifts.length ? new Set(main ? [exKey(main)] : []) : null;
      others = only ? othersFor(phases.length) : null;
      next = c.once ? ['volver'] : [];
      if (c.weekdays) setDays(c.weekdays);
      q('#planReadyName').textContent = c.name;
      q('#planReady').open = false;
      renderPhases(); renderRefs(); syncNow(); onFollow();
    };
  });
  q('#planAddPhase').onclick = () => {
    const last = phases[phases.length - 1] || DEFAULT_PHASES[0];
    phases.push(copy(last));
    renderPhases(); syncNow();
  };
  q('#planStart').onchange = syncNow;
  q('#planDays').oninput = syncNow;

  renderPhases();
  renderRefs();
  syncNow();
  return { read, renderRefs, follows };
}
