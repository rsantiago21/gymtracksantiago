// =========================================================
// js/features/plan-import.js
// Cargar un plan de la semana (gimnasio, correr, estirar y apnea) pegando
// un texto. Pedido de Santiago (30 dic): tener el plan de cada día en su cuenta.
//
//   PLAN GYMTRACK
//   Apnea: miércoles, domingo
//
//   Cuádriceps (lunes)
//   - Sentadilla: 3 x 6-8
//   - Estirar cuádriceps: 2 x 30 s
//   - Correr: 25 min
//
// Para que cambie cada semana (usa "Planificar por ciclos" de cada rutina):
//   Empieza: 2027-01-11
//   Series por semana: +0, +0, +0, +1, +1, -1     los que no siguen un ciclo
//   - Sentadilla: ciclo volver, sube, smolovjr o smolov   ids de plan-cycles.js: el
//                                                  primero ya, los otros después
//   - Sentadilla: 5 x 5 al 60% | 5 x 5 al 65%      o las semanas a mano
//   - Caminar: 60 min | 70 min | 80 min
//
// Solo agrega: crea rutinas nuevas y los ejercicios que falten (con su guía). No
// cambia ni borra rutinas, entrenos ni ejercicios que ya existan. Cuál ejercicio de
// tu catálogo es cada uno lo decide plan-match.js, y se puede cambiar antes de agregar.
// Una rutina con el mismo nombre que una tuya no se vuelve a crear, así pegar
// el plan dos veces no lo duplica.
//
// La única excepción es el interruptor "Reemplazar", que dice qué rutinas quita:
// las del plan anterior (settings.planRoutines), las que se llaman igual y las
// de una línea "Reemplaza: nombre, nombre". Solo viene prendido si todas son del
// plan anterior. El historial no depende de las rutinas: queda igual.
// =========================================================
import { state, DAY_LABELS } from '../core/state.js';
import { modal, closeModal } from '../core/ui.js';
import { saveLocal } from '../core/persistence.js';
import { USE_SUPABASE } from '../../config.js';
import * as SB from '../../supabase-client.js';
import { $, $$, esc, activeExercises, parseNum, kgToDisplay, displayToKg, unitLabel, todayLocalISO } from '../core/utils.js';
import { matchGuide, guideFor } from './workout/exercise-guide.js';
import { plain, fits, findInCatalog, newExercise, freeName } from './plan-match.js';
import { cleanSets, rangeText, setRoutineSets } from './routine-sets.js';
import { persistSettings, estimateMax, nextText } from './routine-plan.js';
import { cycleById, cyclePhases } from './plan-cycles.js';
import { showAuthScreen } from './auth.js';
import { getApnea, savePlanDays } from './apnea/data.js';
import { WEEK_DAYS } from './apnea/plan.js';

const MAX_ROUTINES = 30;
// El texto queda guardado en este aparato hasta que el plan entra: si algo falla, no
// hay que pegarlo otra vez. 'volver' = al iniciar sesión se abre solo donde estaba.
const DRAFT_KEY = 'gymtrack_plan_texto', RETURN_KEY = 'gymtrack_plan_volver', LEFT_KEY = 'gymtrack_plan_restos';
const stored = {
  get(k) { try { return localStorage.getItem(k) || ''; } catch { return ''; } },
  set(k, v) { try { if (v) localStorage.setItem(k, v); else localStorage.removeItem(k); } catch {} }
};

// ---------------------------------------------------------
// Leer el texto
// ---------------------------------------------------------
function readDays(text) {
  const words = plain(text).split(' ').filter(w => w && w !== 'y');
  const days = [];
  for (const w of words) {
    const day = WEEK_DAYS.find(d => plain(DAY_LABELS[d]) === w);
    if (!day) return null;
    days.push(day);
  }
  return WEEK_DAYS.filter(d => days.includes(d));
}

// '5 x 5 al 60%' → { sets, reps, pct } o null
function readPct(text) {
  const m = String(text).trim().toLowerCase().replace(/×/g, 'x').match(/^(\d{1,2})\s*x\s*(\d{1,3})\s*(?:al\s*)?(\d{1,3}(?:[.,]\d{1,2})?)\s*%$/);
  return m && cleanSets(m[1]) ? { sets: cleanSets(m[1]), reps: m[2], pct: m[3].replace('.', ',') } : null;
}

// Lo de cada semana, separado por "|", o un ciclo listo. Agrega al objetivo:
// phases y next (peso por ciclos) o mins (cardio).
function readWeeks(text) {
  const t = String(text || '').trim();
  const ready = t.match(/^ciclos?\s+(.+)$/i);
  if (ready) {
    // "a, b o c": primero a; después, a elegir entre b y c
    const list = ready[1].toLowerCase().split(',').map(x => x.trim().split(/\s+o\s+/));
    if (list[0].length > 1 || list.flat().some(id => !cycleById(id))) return null;
    const c = cycleById(list[0][0]);
    return { kind: 'reps', phases: cyclePhases(c), cycle: c.name, once: c.once, next: list.slice(1).map(x => x.length > 1 ? x : x[0]) };
  }
  const parts = t.split('|');
  const pct = parts.map(readPct);
  if (pct.every(Boolean)) return { kind: 'reps', phases: pct, next: [] };
  const goals = parts.map(readGoal);
  if (goals.some(g => !g)) return null;
  if (goals.length === 1) return goals[0];
  return goals.every(g => g.kind === 'cardio') ? { ...goals[0], mins: goals.map(g => g.min) } : null;
}

// '3 x 6-8' · '2 x 30 s' · '25 min' → { sets, reps | sec, min } o null
function readGoal(text) {
  const t = String(text || '').trim().toLowerCase().replace(/[–—]/g, '-').replace(/×/g, 'x');
  let m = t.match(/^(\d{1,3})\s*(?:min|minutos)$/);
  if (m) return { kind: 'cardio', min: +m[1] };
  m = t.match(/^(\d{1,2})\s*x\s*(\d{1,3}(?:\s*-\s*\d{1,3})?)\s*(s|seg|segundos|reps)?$/);
  if (!m) return null;
  const sets = cleanSets(m[1]), range = rangeText(m[2]);
  if (!sets || !range) return null;
  return m[3] && m[3] !== 'reps' ? { kind: 'time', sets, sec: range } : { kind: 'reps', sets, reps: range };
}

// { routines: [{ name, days, ex: [{ name, goal }] }], apnea: [días] | null, replaces: [nombres], start, others }
// Lanza un error con la línea que no se entiende.
export function parsePlan(text) {
  const out = { routines: [], apnea: null, replaces: [], start: null, others: null };
  let current = null;
  const lines = String(text || '').split(/\r?\n/).map(l => l.trim()).filter(l => l && !l.startsWith('```'));
  for (const line of lines) {
    if (plain(line) === 'plan gymtrack') continue;
    const bad = why => { throw new Error(`${why}: «${line.slice(0, 80)}»`); };

    const ap = line.match(/^apnea\s*:\s*(.+)$/i);
    if (ap) {
      const days = readDays(ap[1]);
      if (!days?.length) bad('No entiendo los días de apnea');
      out.apnea = days;
      continue;
    }
    const st = line.match(/^empieza\s*:\s*(.+)$/i);
    if (st) {
      const d = st[1].trim().match(/^(\d{4})-(\d{2})-(\d{2})$/), date = d && new Date(+d[1], +d[2] - 1, +d[3]);
      if (!date || date.getMonth() !== +d[2] - 1) bad('Escribí la fecha así: 2027-01-11');
      out.start = d[0];
      continue;
    }
    const sw = line.match(/^series por semana\s*:\s*(.+)$/i);
    if (sw) {
      out.others = sw[1].split(',').map(x => x.trim());
      if (out.others.length > 52 || out.others.some(x => !/^[+-]?[0-3]$/.test(x))) bad('No entiendo las series por semana');
      out.others = out.others.map(Number);
      continue;
    }
    const rep = line.match(/^reemplaza\s*:\s*(.+)$/i);
    if (rep) { out.replaces.push(...rep[1].split(',').map(x => x.trim()).filter(Boolean)); continue; }
    if (/^[-•*]\s*/.test(line)) {
      if (!current) bad('Este ejercicio no está en ninguna rutina');
      const body = line.replace(/^[-•*]\s*/, '');
      const cut = body.lastIndexOf(':');
      const name = (cut > 0 ? body.slice(0, cut) : body).trim().slice(0, 80);
      const goal = cut > 0 ? readWeeks(body.slice(cut + 1)) : null;
      if (!name || !goal) bad('No entiendo las series de este ejercicio');
      if (goal.phases && current.ex.some(e => e.goal.phases)) bad('Solo un ejercicio por rutina puede llevar ciclo');
      current.ex.push({ name, goal });
      continue;
    }
    const head = line.match(/^(.+?)\s*\(([^()]+)\)$/);
    const days = head ? readDays(head[2]) : null;
    if (!days?.length) bad('No entiendo esta línea');
    if (out.routines.length >= MAX_ROUTINES) bad('Son demasiadas rutinas');
    current = { name: head[1].trim().slice(0, 60), days, ex: [] };
    if (out.routines.some(r => plain(r.name) === plain(current.name))) bad('Esta rutina está dos veces');
    out.routines.push(current);
  }
  const empty = out.routines.find(r => !r.ex.length);
  if (empty) throw new Error(`La rutina «${empty.name}» no tiene ejercicios`);
  if (!out.routines.length && !out.apnea) throw new Error('No encontré un plan en ese texto');
  return out;
}

// ---------------------------------------------------------
// Qué se agrega
// ---------------------------------------------------------
// Rutinas tuyas que este plan puede reemplazar.
export function replaceable(plan) {
  const ids = new Set((state.settings.planRoutines || []).map(String));
  const names = new Set([...plan.routines.map(r => r.name), ...plan.replaces].map(plain));
  const list = (state.db.routines || []).filter(r => ids.has(String(r.id)) || names.has(plain(r.name)));
  return { list, allFromPlan: list.length > 0 && list.every(r => ids.has(String(r.id))) };
}

// El plan por ciclos de una rutina nueva (sin las referencias), o null.
function planFor(ex, { start, others }) {
  const lift = ex.find(e => e.goal.phases), cardio = ex.filter(e => e.goal.kind === 'cardio');
  const more = others && ex.some(e => e.goal.kind === 'reps' && !e.goal.phases);
  const weekly = cardio.some(e => e.goal.mins);
  if (!lift && !more && !weekly) return null;
  // Sin ciclo propio, las semanas solo sirven para contar
  const n = others?.length || Math.max(1, ...cardio.map(e => e.goal.mins?.length || 1));
  const phases = lift ? lift.goal.phases : Array.from({ length: n }, () => ({ sets: 3, reps: '10', pct: '' }));
  return {
    enabled: true, startDate: start || todayLocalISO(), cycleDays: 7, phases, refs: {},
    only: lift ? [lift.found.name.toLowerCase()] : [],
    ...(more ? { others } : {}),
    ...(cardio.length ? { min: Object.fromEntries(cardio.map(e => [e.found.name.toLowerCase(), e.goal.mins || [e.goal.min]])) } : {}),
    ...(lift?.goal.cycle ? { name: lift.goal.cycle } : {}),
    ...(lift?.goal.once ? { once: true } : {}),
    ...(lift?.goal.next?.length ? { next: lift.goal.next } : {})
  };
}

// Qué se va a agregar, con lo que falta y lo que ya existe.
// removed: rutinas que se van a quitar (no cuentan como repetidas).
// picks: lo elegido a mano, { nombre en el plan: id del ejercicio o 'new' }.
export function previewPlan(plan, removed = [], picks = {}) {
  const have = new Set((state.db.routines || []).filter(r => !removed.includes(r)).map(r => plain(r.name)));
  const created = new Map(), missing = new Set(), choices = new Map();
  const routines = [], repeated = [];
  for (const r of plan.routines) {
    if (have.has(plain(r.name))) { repeated.push(r.name); continue; }
    const seen = new Set(), ex = [];
    for (const item of r.ex) {
      const key = plain(item.name), pick = picks[key];
      let found = pick === 'new' ? null
        : (pick && activeExercises().find(e => String(e.id) === pick && fits(e, item.goal))) || findInCatalog(item.name, item.goal);
      // Lo que falta se crea si se sabe qué es: tiempo, cardio, con guía o elegido a mano.
      if (!found && (item.goal.kind !== 'reps' || pick === 'new' || matchGuide(item.name))) {
        const name = freeName(item.name, item.goal), old = findInCatalog(name, item.goal);
        found = (name !== item.name && old && plain(old.name) === plain(name) && old) || created.get(plain(name)) || newExercise(name, item.goal);
        if (found.isNew) created.set(plain(name), found);
      }
      if (item.goal.kind === 'reps' && !choices.has(key)) choices.set(key, { key, name: item.name, goal: item.goal, found });
      if (!found) { missing.add(item.name); continue; }
      const id = found.isNew ? 'new:' + plain(found.name) : String(found.id);
      if (seen.has(id)) continue;   // la base guarda cada ejercicio una vez por rutina
      seen.add(id);
      ex.push({ found, goal: item.goal, asked: item.name });
    }
    if (ex.length) routines.push({ name: r.name, days: r.days, ex, plan: planFor(ex, plan) });
  }
  const used = new Set(routines.flatMap(r => r.ex.map(e => e.found)));
  return {
    routines, repeated, missing: [...missing], choices: [...choices.values()],
    created: [...created.values()].filter(e => used.has(e)),
    apnea: plan.apnea, start: plan.start
  };
}

// ---------------------------------------------------------
// Guardar (solo agrega)
// ---------------------------------------------------------
// Rutinas a medias de un intento que se cortó sin señal: ni esa vez se pudieron quitar.
async function cleanLeftovers() {
  const ids = stored.get(LEFT_KEY).split(',').filter(Boolean);
  if (!ids.length) return;
  await SB.deleteRows('routines', ids);
  state.db.routines = state.db.routines.filter(r => !ids.includes(String(r.id)));
  stored.set(LEFT_KEY, '');
}

async function save(pre, { apnea, removed = [], refs = {} }) {
  const before = state.settings.planRoutines || [];
  const fresh = pre.created.filter(e => e.isNew);
  const rowOf = e => ({ name: e.name, muscle_group: e.muscle_group, radar_group: e.radar_group, type: e.type, notes: '' });
  let madeEx = [], madeRoutines = [];
  try {
    // 1. Ejercicios, 2. rutinas, 3. qué lleva cada una. Cada paso entra entero o nada.
    if (USE_SUPABASE) {
      await cleanLeftovers();
      const ids = fresh.length ? await SB.addExercises(fresh.map(rowOf)) : {};
      madeEx = Object.values(ids);
      fresh.forEach(e => { e.id = ids[e.name]; });
    } else fresh.forEach((e, i) => { e.id = Date.now() + i; madeEx.push(e.id); });
    const uid = USE_SUPABASE ? state.session?.user?.id || 'mine' : 'local';
    fresh.forEach(e => { e.isNew = false; state.db.exercises.push({ ...rowOf(e), id: e.id, user_id: uid }); });

    if (USE_SUPABASE && pre.routines.length) {
      const ids = await SB.addRoutines(pre.routines.map(r => ({ name: r.name, scheduled_day: r.days.join(',') })));
      madeRoutines = pre.routines.map(r => ids[r.name]);
      await SB.addRoutineLinks(pre.routines.flatMap((r, n) => r.ex.map((e, i) => ({ routine_id: madeRoutines[n], exercise_id: e.found.id, position: i + 1 }))));
    } else madeRoutines = pre.routines.map((r, i) => Date.now() + 1000 + i);

    pre.routines.forEach((r, n) => {
      const id = madeRoutines[n];
      if (!USE_SUPABASE) state.db.routines.push({ id, name: r.name, ex: r.ex.map(e => e.found.name), scheduled_day: r.days.join(',') });
      const ex = {};
      r.ex.forEach(({ found, goal }) => {
        if (goal.kind === 'cardio' || goal.phases) return;
        ex[String(found.id)] = { sets: goal.sets, ...(goal.kind === 'time' ? { sec: goal.sec } : { reps: goal.reps }), n: found.name.toLowerCase() };
      });
      if (Object.keys(ex).length) setRoutineSets(id, { ex });
      if (r.plan) {
        const mine = Object.fromEntries(Object.entries(refs).filter(([k]) => r.plan.only.includes(k)));
        (state.settings.routinePlans || (state.settings.routinePlans = {}))[String(id)] = structuredClone({ ...r.plan, refs: mine });
      }
    });
    if (!USE_SUPABASE) saveLocal();
    // Sin reemplazar, el plan anterior sigue ahí y también es del plan.
    if (madeRoutines.length) state.settings.planRoutines = [...before, ...madeRoutines];
    await persistSettings();
  } catch (err) {
    // Que no quede medio plan: fuera las rutinas y los ejercicios recién creados (solo esos).
    state.settings.planRoutines = before;
    for (const id of madeRoutines) {
      setRoutineSets(id, null);
      if (state.settings.routinePlans) delete state.settings.routinePlans[String(id)];
    }
    let clean = true;
    if (USE_SUPABASE) {
      try { await SB.deleteRows('routines', madeRoutines); } catch { clean = false; stored.set(LEFT_KEY, madeRoutines.join(',')); }
      if (clean) try { await SB.deleteRows('exercises', madeEx); } catch { clean = false; }
    } else state.db.routines = state.db.routines.filter(r => !madeRoutines.includes(r.id));
    // Si un ejercicio no se pudo quitar, queda con su id y el próximo intento lo usa.
    if (clean) {
      state.db.exercises = state.db.exercises.filter(e => !madeEx.includes(e.id));
      fresh.forEach(e => { e.isNew = true; delete e.id; });
    }
    if (!USE_SUPABASE) saveLocal();
    throw err;
  }
  // Lo viejo se quita al final, cuando lo nuevo ya está guardado.
  pre.saved = true;
  stored.set(DRAFT_KEY, '');
  if (removed.length) {
    for (const r of removed) {
      if (USE_SUPABASE) await SB.deleteRoutine(r.id);
      state.db.routines = state.db.routines.filter(x => x !== r);
      setRoutineSets(r.id, null);
      if (state.settings.routinePlans) delete state.settings.routinePlans[String(r.id)];
      state.settings.planRoutines = (state.settings.planRoutines || []).filter(id => String(id) !== String(r.id));
    }
    if (!USE_SUPABASE) saveLocal();
    await persistSettings();
  }
  if (apnea) await savePlanDays(pre.apnea);
}

// ---------------------------------------------------------
// Ventanas
// ---------------------------------------------------------
const dayList = days => days.map(d => DAY_LABELS[d].toLowerCase()).join(', ');
const goalTxt = g => g.phases ? (g.cycle ? g.cycle : `${g.phases.length} semanas`) : g.mins ? `${g.mins[0]} min y cambia` : g.kind === 'cardio' ? `${g.min} min` : g.kind === 'time' ? `${g.sets} × ${g.sec} s` : `${g.sets} × ${g.reps}`;
const dateText = iso => { const [y, m, d] = iso.split('-').map(Number); return new Date(y, m - 1, d).toLocaleDateString('es-CR', { weekday: 'long', day: 'numeric', month: 'long' }); };
const count = (n, one, many) => `${n} ${n === 1 ? one : many}`;

let _onDone = null;
// Después de iniciar sesión: volver al plan que quedó a medias, con lo que ya se había puesto.
export function resumePlanImport(onDone) {
  const saved = stored.get(RETURN_KEY), text = stored.get(DRAFT_KEY);
  stored.set(RETURN_KEY, '');
  if (!saved || !text) return false;
  try { showPreview(parsePlan(text), text, onDone || _onDone, JSON.parse(saved)); return true; } catch { return false; }
}

export function openPlanImport({ onDone } = {}, text = stored.get(DRAFT_KEY)) {
  _onDone = onDone || _onDone;
  modal('Cargar un plan', `
    <div class="form plan-in">
      <p class="muted">Pegá el texto del plan. Antes de agregarlo vas a ver la semana completa.</p>
      <textarea id="planText" class="input" rows="8" placeholder="PLAN GYMTRACK" autocomplete="off" autocorrect="off" spellcheck="false" aria-label="Texto del plan"></textarea>
      <p class="plan-in-error" id="planError" role="alert" hidden></p>
      <button class="primary" id="planSee" type="button">Ver el plan</button>
    </div>`, () => {
    const box = $('#planText'), error = $('#planError');
    box.value = text;
    $('#planSee').onclick = () => {
      try {
        const plan = parsePlan(box.value);
        stored.set(DRAFT_KEY, box.value);
        showPreview(plan, box.value, onDone);
      } catch (e) { error.textContent = e.message; error.hidden = false; }
    };
  });
}

// opts: { replace, picks, maxes (texto escrito, por nombre en el plan), apnea, open } para
// volver a pintar sin perder nada.
function showPreview(plan, text, onDone, opts = {}) {
  const old = replaceable(plan), picks = opts.picks || {}, maxes = opts.maxes || {};
  const replace = opts.replace ?? old.allFromPlan;
  const removed = replace ? old.list : [];
  const pre = previewPlan(plan, removed, picks);
  const apneaNow = getApnea().plan.days;
  const apneaSame = !!pre.apnea && pre.apnea.join() === apneaNow.join();
  const newDays = new Set(pre.routines.flatMap(r => r.days));
  const clash = (state.db.routines || []).filter(r => !old.list.includes(r) && String(r.scheduled_day || '').split(',').some(d => newDays.has(d.trim())));
  const nothing = !pre.routines.length && (!pre.apnea || apneaSame);

  const week = WEEK_DAYS.map(d => {
    const today = pre.routines.filter(r => r.days.includes(d));
    const apnea = pre.apnea?.includes(d);
    const names = [...today.map(r => esc(r.name)), ...(apnea ? ['Apnea'] : [])].join(' + ');
    if (!today.length) return `<div class="plan-in-day"><b>${DAY_LABELS[d]}</b><span class="${names ? '' : 'muted'}">${names || 'Descanso'}</span></div>`;
    const items = today.flatMap(r => r.ex).map(e => `<li><span>${esc(e.found.name)}${e.found.isNew ? ' <i>nuevo</i>' : ''}</span><small>${goalTxt(e.goal)}</small></li>`).join('');
    return `<details class="plan-in-day"><summary><b>${DAY_LABELS[d]}</b><span>${names}</span></summary><ul>${items}</ul></details>`;
  }).join('');

  // El 100 % de los que siguen un ciclo: se propone el máximo estimado con el historial
  const lifts = [...new Map(pre.routines.flatMap(r => r.ex).filter(e => e.goal.phases && (e.found.type || 'weight') === 'weight')
    .map(e => [e.found.name.toLowerCase(), e])).entries()];
  const step = unitLabel() === 'lb' ? 5 : 2.5;
  const refRows = lifts.map(([key, e]) => {
    const name = e.found.name, typed = maxes[plain(e.asked)], est = typed ? null : estimateMax(name);
    const v = typed ? typed : est ? String(Math.round(kgToDisplay(est) / step) * step).replace('.', ',') : '';
    return `<label class="plan-ref plan-in-ref"><span>Tu máximo de ahora en ${esc(name)} (${esc(unitLabel())})</span>
      <input class="input" data-plan-ref="${esc(key)}" data-asked="${esc(plain(e.asked))}" type="text" inputmode="decimal" data-numeric="decimal" value="${esc(v)}"></label>`;
  }).join('');
  const later = pre.routines.map(r => r.plan).filter(p => p?.next?.length)
    .map(p => `Primero «${p.name}». Después: ${nextText(p).replace('Después: ', '')}. El siguiente empieza solo si vos lo tocás.`);

  const notes = [
    pre.start && pre.routines.some(r => r.plan) && `Las semanas se cuentan desde el ${dateText(pre.start)}.`,
    ...later,
    pre.routines.length && `Se agregan ${count(pre.routines.length, 'rutina', 'rutinas')}${pre.created.length ? ` y ${count(pre.created.length, 'ejercicio nuevo', 'ejercicios nuevos')}` : ''}. ${removed.length ? 'Tu historial queda igual.' : 'Tus rutinas y tu historial quedan igual.'}`,
    pre.repeated.length && `Ya tenés: ${pre.repeated.join(', ')}. No se agregan otra vez.`,
    pre.missing.length && `No conozco estos y quedan fuera: ${pre.missing.join(', ')}. Elegilos abajo, en «Revisar los ejercicios».`,
    clash.length && `Esos días ya tienen rutina: ${clash.map(r => r.name).join(', ')}. Van a salir juntas; si no querés, quitale los días a la vieja con Editar.`
  ].filter(Boolean).map(t => `<p class="muted">${esc(t)}</p>`).join('');

  const apneaRow = pre.apnea && !apneaSame ? `
    <label class="load-rt-switch"><span>Apnea: ${esc(dayList(pre.apnea))}${apneaNow.length ? `<br><small class="muted">Ahora: ${esc(dayList(apneaNow))}</small>` : ''}</span>
      <input type="checkbox" role="switch" id="planApnea" ${(opts.apnea ?? !apneaNow.length) ? 'checked' : ''}></label>` : '';

  const replaceRow = old.list.length ? `
    <label class="load-rt-switch"><span>Reemplazar las que ya tenés<br><small class="muted">${replace ? 'Se quitan' : 'Se quitarían'}: ${esc(old.list.map(r => r.name).join(', '))}</small></span>
      <input type="checkbox" role="switch" id="planReplace" ${replace ? 'checked' : ''}></label>` : '';

  // Cada ejercicio del plan con el tuyo al lado, para cambiarlo si no es ese.
  const catalog = activeExercises().filter(e => fits(e, { kind: 'reps' })).sort((a, b) => a.name.localeCompare(b.name, 'es'));
  const pickRow = c => {
    const g = matchGuide(c.name)?.key, first = plain(c.name).split(' ')[0];
    const near = catalog.filter(e => e === c.found || (g && guideFor(e)?.key === g) || plain(e.name).split(' ').includes(first));
    const now = !c.found ? '' : c.found.isNew ? 'new' : String(c.found.id);
    const opt = e => `<option value="${esc(e.id)}" ${String(e.id) === now ? 'selected' : ''}>${esc(e.name)}</option>`;
    return `<label class="plan-pick"><span>${esc(c.name)}</span>
      <select class="input" data-pick="${esc(c.key)}" aria-label="Ejercicio para ${esc(c.name)}">
        ${c.found ? '' : '<option value="" selected>Queda fuera</option>'}
        <option value="new" ${now === 'new' ? 'selected' : ''}>Crear «${esc(c.name)}»</option>
        ${near.length ? `<optgroup label="Parecidos">${near.map(opt).join('')}</optgroup>` : ''}
        <optgroup label="Todos">${catalog.filter(e => !near.includes(e)).map(opt).join('')}</optgroup>
      </select></label>`;
  };
  const picker = pre.choices.length ? `
    <details class="plan-picks" id="planPicks" ${opts.open || pre.missing.length ? 'open' : ''}><summary>Revisar los ejercicios</summary>
      <p class="muted">Arriba, lo que dice el plan; abajo, el que se usa. Si no es ese, cambialo.</p>
      ${pre.choices.map(pickRow).join('')}</details>` : '';

  modal('Tu semana', `
    <div class="plan-in">
      <div class="plan-in-week">${week}</div>
      ${picker}
      ${refRows}${refRows ? '<p class="muted">Poné lo que podés hacer hoy, no tu mejor marca. Los pesos salen de ahí.</p>' : ''}${notes}${replaceRow}${apneaRow}
      <p class="plan-in-error" id="planError" role="alert" hidden></p>
      <button class="primary" id="planAdd" type="button" ${nothing ? 'disabled' : ''}>${nothing ? 'Ya está en tu cuenta' : 'Agregar a mi cuenta'}</button>
      <button class="primary" id="planLogin" type="button" hidden>Iniciar sesión</button>
      <button class="secondary" id="planBack" type="button">Volver</button>
    </div>`, () => {
    const sw = $('#planReplace'), scroller = $('#modalBody').closest('.modal-box');
    if (opts.scroll && scroller) scroller.scrollTop = opts.scroll;
    const now = extra => ({
      replace: sw ? sw.checked : replace, picks,
      maxes: { ...maxes, ...Object.fromEntries($$('#modalBody [data-plan-ref]').map(i => [i.dataset.asked, i.value])) },
      ...($('#planApnea') ? { apnea: $('#planApnea').checked } : {}),
      open: !!$('#planPicks')?.open, scroll: scroller?.scrollTop || 0, ...extra
    });
    if (sw) sw.onchange = () => showPreview(plan, text, onDone, now());
    $$('#modalBody [data-pick]').forEach(s => { s.onchange = () => showPreview(plan, text, onDone, now({ picks: { ...picks, [s.dataset.pick]: s.value } })); });
    // La sesión se cerró (en este navegador o desde otro aparato): entrar y seguir acá mismo.
    const askLogin = e => {
      $('#planError').textContent = `${e.message} El plan queda guardado y se abre solo cuando entrés.`;
      $('#planError').hidden = false; $('#planAdd').hidden = true; $('#planLogin').hidden = false;
      $('#planLogin').onclick = () => {
        stored.set(DRAFT_KEY, text); stored.set(RETURN_KEY, JSON.stringify(now()));
        closeModal(); showAuthScreen();
      };
    };
    if (USE_SUPABASE && navigator.onLine !== false) SB.needUser().catch(e => { if (e.code === 'NO_SESSION' && $('#planLogin')) askLogin(e); });
    $('#planBack').onclick = () => openPlanImport({ onDone }, text);
    $('#planAdd').onclick = async () => {
      const btn = $('#planAdd'), error = $('#planError');
      if (USE_SUPABASE && navigator.onLine === false) { error.textContent = 'Necesitás internet para agregar el plan.'; error.hidden = false; return; }
      const apnea = !!$('#planApnea')?.checked;
      const refs = {};
      for (const inp of $$('#modalBody [data-plan-ref]')) {
        const v = parseNum(inp.value);
        if (!(v > 0)) { error.textContent = 'Falta tu máximo: puede ser aproximado.'; error.hidden = false; inp.focus(); return; }
        refs[inp.dataset.planRef] = displayToKg(v);
      }
      if (!pre.routines.length && !apnea) { closeModal(); return; }
      btn.disabled = true; $('#planBack').disabled = true; if (sw) sw.disabled = true;
      btn.innerHTML = '<span class="spinner"></span>Agregando...';
      error.hidden = true;
      try {
        await save(pre, { apnea, removed, refs });
      } catch (e) {
        if (e.code === 'NO_SESSION' && !pre.saved) { $('#planBack').disabled = false; if (sw) sw.disabled = false; askLogin(e); return; }
        error.textContent = 'No se pudo agregar: ' + e.message; error.hidden = false; if (sw) sw.disabled = false;
        btn.disabled = false; $('#planBack').disabled = false; btn.textContent = 'Probar otra vez';
        if (pre.saved) { btn.disabled = true; btn.textContent = 'El plan ya está agregado'; if (onDone) await onDone(); }
        return;
      }
      closeModal();
      if (onDone) await onDone();
    };
  });
}
