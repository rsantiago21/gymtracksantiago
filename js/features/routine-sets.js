// =========================================================
// js/features/routine-sets.js
// Series y reps de cada ejercicio de una rutina (opcional).
//
// Al crear o editar una rutina, cada ejercicio puede llevar sus series y
// sus reps (un número o un rango, "8-10"; en ejercicios por tiempo son
// segundos). Un ejercicio recién agregado empieza vacío.
// Al empezar la rutina se abren esas series con las reps como meta en gris:
// nada queda anotado hasta marcar la serie.
//
// Se guarda en los ajustes del usuario, sin tablas nuevas:
//   settings.routineSets[idRutina] = {
//     ex:  { [idEjercicio]: { sets, reps | sec, n: 'nombre en minúsculas' } },
//     note: 'AMRAP 12 min'           cómo se hace (opcional)
//   }
// La clave es el id del ejercicio, así sigue bien si le cambian el nombre
// (n es el respaldo cuando no hay id).
// Un entreno escrito con palabras (routine-text.js) puede traer además:
//   list: [21, 15, 9]  las reps de cada serie (reps lleva el rango, para las versiones viejas)
//   w: 43              el peso en kg
//   tip: '400 m'       distancia, calorías, por lado...
// Si la rutina tiene encendido el plan por ciclos, manda el plan.
// =========================================================
import { state } from '../core/state.js';
import { esc, findExerciseByName, kgToDisplay, unitLabel, displayToKg, parseNum } from '../core/utils.js';
import { crossfitMove } from './workout/crossfit-moves.js';
import { activePlan, targetsFor, othersDelta, minutesFor } from './routine-plan.js';

export const MAX_SETS = 20;

const lower = s => String(s || '').toLowerCase();

// ---------------------------------------------------------
// Números y rangos
// ---------------------------------------------------------
// Mientras se escribe: solo dígitos y un guion. El teclado de números del
// iPhone no trae guion, así que la coma, el punto o un espacio hacen de guion.
// Con tres números o más son las reps de cada serie: 21-15-9.
export function typeRange(v) {
  const s = String(v ?? '').replace(/[^\d]+/g, '-').replace(/^-/, '');
  return s.split('-').slice(0, MAX_SETS).map(x => x.slice(0, 3)).join('-');
}

// '21-15-9' → [21, 15, 9] · uno o dos números → null
export function repsList(v) {
  const n = String(v ?? '').split(/[^\d]+/).filter(Boolean).map(Number).filter(x => x > 0).slice(0, MAX_SETS);
  return n.length > 2 ? n : null;
}

// '8-10' → { lo: 8, hi: 10 } · '10-8' se ordena · '8-' → 8 · vacío → null
export function parseRange(v) {
  const n = String(v ?? '').split(/[^\d]+/).filter(Boolean).map(Number).filter(x => x > 0).slice(0, 2);
  if (!n.length) return null;
  return { lo: Math.min(...n), hi: Math.max(...n) };
}

export function rangeText(v) {
  const r = parseRange(v);
  return !r ? '' : (r.lo === r.hi ? String(r.lo) : `${r.lo}-${r.hi}`);
}

export function cleanSets(v) {
  const n = parseInt(v, 10);
  return n > 0 ? Math.min(MAX_SETS, n) : null;
}

// ---------------------------------------------------------
// Guardado
// ---------------------------------------------------------
function setsMap() {
  return state.settings.routineSets || (state.settings.routineSets = {});
}

export function getRoutineSets(routineId) {
  return routineId == null ? null : (state.settings.routineSets?.[String(routineId)] || null);
}

// Lo guardado para un ejercicio: por id y, si no, por nombre.
function entryFor(saved, name) {
  if (!saved?.ex) return null;
  const all = state.db.exercises || [];
  const n = lower(name);
  const own = findExerciseByName(name);
  // También el otro ejercicio con el mismo nombre (el global y tu copia)
  for (const e of [own, ...all.filter(e => lower(e.name) === n)]) {
    if (e?.id != null && saved.ex[String(e.id)]) return saved.ex[String(e.id)];
  }
  // Por nombre solo si esa entrada no es de otro ejercicio que sigue existiendo
  const hit = Object.entries(saved.ex).find(([k, e]) => e?.n === n && !all.some(x => String(x.id) === k));
  return hit ? hit[1] : null;
}

// Cambia los ajustes en memoria (quien llama los guarda). Dice si hubo cambio.
export function setRoutineSets(routineId, data) {
  const key = String(routineId);
  const before = JSON.stringify(getRoutineSets(routineId));
  if (data) setsMap()[key] = data;
  else if (state.settings.routineSets) delete state.settings.routineSets[key];
  return JSON.stringify(getRoutineSets(routineId)) !== before;
}

// ---------------------------------------------------------
// Lo que toca al entrenar
// ---------------------------------------------------------
export function typeOf(name) {
  return (findExerciseByName(name) || crossfitMove(name))?.type || 'weight';
}

// { sets: número o null, target: lo que toca en cada serie, list?, tip? } o null
// si el ejercicio no tiene nada puesto.
export function goalFor(routine, name) {
  const e = entryFor(getRoutineSets(routine?.id), name);
  const type = typeOf(name);
  const tip = e?.tip ? { tip: String(e.tip) } : {};
  if (e?.tip && type === 'cardio') return { sets: cleanSets(e.sets), target: {}, ...tip };
  if (!e || type === 'cardio') return null;
  // Con plan, los que no siguen los ciclos suman o restan alguna serie según la semana
  const delta = type === 'time' ? 0 : othersDelta(activePlan(routine));
  const list = type !== 'time' && Array.isArray(e.list) && e.list.length ? { list: e.list.map(Number) } : {};
  const w = type !== 'time' && +e.w > 0 ? { w: +e.w } : null;
  const base = cleanSets(e.sets) || list.list?.length || null;
  const sets = base && Math.max(1, base + delta);
  const r = parseRange(type === 'time' ? e.sec : e.reps);
  if (!sets && !r && !w && !e.tip) return null;
  const target = !r ? {} : type === 'time' ? { sec: r.lo } : { w: null, reps: r.lo };
  if (r && r.hi > r.lo) target[type === 'time' ? 'secMax' : 'repsMax'] = r.hi;
  if (w) target.w = w.w; else if (!r) delete target.w;
  return { sets, target, ...list, ...tip };
}

// La meta de cada serie (las reps de 21-15-9 cambian en cada una).
export function goalTargets({ sets, target, list }) {
  return Array.from({ length: sets || 1 }, (_, i) => {
    if (!list) return { ...target };
    const { repsMax, ...t } = target;
    return { ...t, reps: list[Math.min(i, list.length - 1)] };
  });
}

// "AMRAP 12 min", o ''.
export function routineNote(routine) { return String(getRoutineSets(routine?.id)?.note || ''); }

// Cuántas series abre la rutina en ese ejercicio (null = como siempre).
export function plannedSets(routine, name) {
  const plan = activePlan(routine);
  const t = plan ? targetsFor(plan, name)?.targets : null;
  return t ? t.length : goalFor(routine, name)?.sets || null;
}

// Texto corto para la vista previa: "4 × 8-10", "3 × 30 s", "4 series".
export function goalLabel(routine, name) {
  const plan = activePlan(routine);
  const t = plan ? targetsFor(plan, name)?.targets : null;
  if (t && !t.length) return 'hoy no toca';
  if (t) {
    const reps = t.map(x => x.reps).filter(Boolean);
    const list = new Set(reps).size > 1 ? (reps.length > 4 ? `${Math.min(...reps)}-${Math.max(...reps)}` : reps.join('/')) : reps[0];
    return list ? `${t.length} × ${list}` : `${t.length} series`;
  }
  const min = plan ? minutesFor(plan, name) : null;
  if (min) return `${min} min`;
  const g = goalFor(routine, name);
  if (!g) return '';
  const goal = g.list ? g.list.join('-') : goalText(g.target);
  const kg = g.target.w ? `${String(kgToDisplay(g.target.w)).replace('.', ',')} ${unitLabel()}` : '';
  // "5 × 400 m": la medida va en lugar de las reps
  const size = g.tip && (!goal || goal === '1 reps') ? g.tip : '';
  const main = g.list ? goal : g.sets && (size || goal) ? `${g.sets} × ${size || goal.replace(' reps', '')}` : size || goal || (g.sets ? `${g.sets} ${g.sets === 1 ? 'serie' : 'series'}` : '');
  return [main, size ? '' : g.tip, kg].filter(Boolean).join(' · ');
}

// "8-10 reps", "30 s" (o '' si la meta no dice reps ni tiempo).
export function goalText(t) {
  if (t?.reps) return `${repsGoal(t)} reps`;
  if (t?.sec) return `${secGoal(t)} s`;
  return '';
}
export function repsGoal(t) { return t?.reps ? (t.repsMax ? `${t.reps}-${t.repsMax}` : String(t.reps)) : ''; }
export function secGoal(t) { return t?.sec ? (t.secMax ? `${t.sec}-${t.secMax}` : String(t.sec)) : ''; }

// Al marcar una serie sin escribir: lo de la vez anterior si cae dentro de la
// meta; si no, la meta (el número más bajo del rango).
export function goalValue(lo, hi, prev) {
  return hi && prev >= lo && prev <= hi ? prev : lo;
}

// ---------------------------------------------------------
// Editor (dentro del modal de rutina)
// ---------------------------------------------------------
// Guarda lo escrito por nombre mientras el modal está abierto y lo pasa a
// ids al leerlo. names() devuelve los ejercicios de la rutina en orden.
export function bindSetsEditor({ routineId, list, names, planOn, follows = () => true }) {
  const saved = getRoutineSets(routineId);
  const vals = new Map();   // nombre → { sets, reps, sec, w, tip } (texto de los cuadros)
  const kgText = kg => +kg > 0 ? String(kgToDisplay(kg)).replace('.', ',') : '';

  const valOf = (name) => {
    const k = lower(name);
    if (!vals.has(k)) {
      const e = entryFor(saved, name);   // recién agregado: vacío
      vals.set(k, { sets: String(e?.sets ?? ''), reps: Array.isArray(e?.list) ? e.list.join('-') : e?.reps ?? '', sec: e?.sec ?? '', w: kgText(e?.w), tip: e?.tip ?? '' });
    }
    return vals.get(k);
  };

  // Con el plan por ciclos encendido, los de peso o reps los decide el plan.
  const byPlan = (type, name) => planOn() && type !== 'time' && follows(name);

  // Celdas de la fila de un ejercicio (series × reps)
  const cellsHtml = (name) => {
    const type = typeOf(name);
    if (byPlan(type, name)) return '<span class="rt-goal rt-goal-plan">Por ciclo</span>';
    const v = valOf(name);
    const f = type === 'time' ? 'sec' : 'reps';
    const box = (key, label, long) => `<label><small>${label}</small><input class="input rt-in" data-f="${key}" type="text"
        inputmode="${key === 'sets' ? 'numeric' : 'decimal'}" maxlength="${key === 'sets' ? 2 : key === 'reps' ? 40 : 7}" ${String(v[key]).length > 5 ? `data-long="${String(v[key]).length > 8 ? 2 : 1}"` : ''} placeholder="–" value="${esc(v[key])}" aria-label="${long} de ${esc(name)}"></label>`;
    // Cardio: solo cuántas veces, y nada más si trae medida ("5 × 400 m")
    if (type === 'cardio') return `<span class="rt-goal rt-goal-one">${v.tip ? box('sets', 'Series', 'Series') : ''}</span>`;
    return `<span class="rt-goal">
      ${box('sets', 'Series', 'Series')}
      <span class="rt-x" aria-hidden="true">×</span>
      ${f === 'sec' ? box('sec', 'Seg', 'Segundos') : box('reps', 'Reps', 'Reps')}
    </span>`;
  };

  // Segunda línea de la fila: el peso y el detalle ("400 m") que trajo un entreno escrito.
  const moreHtml = (name) => {
    const v = valOf(name);
    if (byPlan(typeOf(name), name) || (!v.w && !v.tip)) return '';
    return `${v.w ? `<label class="rt-kg">Peso <input class="input rt-in" data-f="w" type="text" inputmode="decimal" data-numeric="decimal" maxlength="6" value="${esc(v.w)}" aria-label="Peso de ${esc(name)}"> ${esc(unitLabel())}</label>` : ''}
      ${v.tip ? `<input class="input rt-in rt-tip" data-f="tip" type="text" maxlength="60" value="${esc(v.tip)}" aria-label="Detalle de ${esc(name)}" autocomplete="off">` : ''}`;
  };
  // Lo que trae un entreno escrito, o pasar lo de un ejercicio a otro.
  const put = (name, x) => vals.set(lower(name), { sets: String(x.sets ?? ''), reps: x.list ? x.list.join('-') : x.reps ?? '', sec: x.sec ?? '', w: kgText(x.w), tip: x.tip ?? '' });
  const rename = (from, to) => { vals.set(lower(to), { ...valOf(from) }); };

  const clean = (f, v) => f === 'tip' || f === 'w' ? v : f === 'sets' ? String(v).replace(/\D/g, '').slice(0, 2) : f === 'sec' ? typeRange(v).split('-').slice(0, 2).join('-') : typeRange(v);
  const finish = (f, v) => f === 'tip' || f === 'w' ? String(v).trim() : f === 'sets' ? String(cleanSets(v) ?? '') : f === 'reps' && repsList(v) ? repsList(v).join('-') : rangeText(v);

  const wire = (inp, onValue) => {
    const f = inp.dataset.f;
    const set = v => { if (inp.value !== v) inp.value = v; onValue(f, v); };
    inp.addEventListener('focus', () => { if (f !== 'tip') try { inp.select(); } catch {} });
    inp.addEventListener('input', () => set(clean(f, inp.value)));
    inp.addEventListener('blur', () => { if (inp.isConnected) set(finish(f, inp.value)); });
  };

  // Después de pintar la lista
  const bindRows = () => {
    list.querySelectorAll('.rt-item').forEach(row => {
      const name = names()[+row.dataset.idx];
      row.querySelectorAll('.rt-in').forEach(inp => wire(inp, (f, v) => { valOf(name)[f] = v; }));
    });
  };

  // Lo que se guarda (null si no hay nada puesto)
  const read = () => {
    const ex = {};
    names().forEach(name => {
      const v = valOf(name);
      const e = {};
      const sets = cleanSets(v.sets);
      if (sets) e.sets = sets;
      const list = repsList(v.reps);
      if (list) { e.list = list; e.reps = `${Math.min(...list)}-${Math.max(...list)}`; if (!e.sets) e.sets = list.length; }
      else if (rangeText(v.reps)) e.reps = rangeText(v.reps);
      const kg = displayToKg(parseNum(v.w));
      if (kg > 0) e.w = Math.round(kg * 100) / 100;
      if (String(v.tip || '').trim()) e.tip = String(v.tip).trim();
      if (rangeText(v.sec)) e.sec = rangeText(v.sec);
      if (!Object.keys(e).length) return;
      e.n = lower(name);
      ex[String(findExerciseByName(name)?.id ?? e.n)] = e;
    });
    return Object.keys(ex).length ? { ex } : null;
  };

  return { cellsHtml, moreHtml, bindRows, read, put, rename };
}
