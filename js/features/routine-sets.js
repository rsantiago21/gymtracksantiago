// =========================================================
// js/features/routine-sets.js
// Series y reps de cada ejercicio de una rutina (opcional).
//
// Al crear o editar una rutina, cada ejercicio puede llevar sus series y
// sus reps (un número o un rango, "8-10"; en ejercicios por tiempo son
// segundos). Arriba hay una fila "Todos" que llena los ejercicios de una vez.
// Al empezar la rutina se abren esas series con las reps como meta en gris:
// nada queda anotado hasta marcar la serie.
//
// Se guarda en los ajustes del usuario, sin tablas nuevas:
//   settings.routineSets[idRutina] = {
//     all: { sets, reps },
//     ex:  { [idEjercicio]: { sets, reps | sec, n: 'nombre en minúsculas' } }
//   }
// La clave es el id del ejercicio, así sigue bien si le cambian el nombre
// (n es el respaldo cuando no hay id).
// Si la rutina tiene encendido el plan por ciclos, manda el plan.
// =========================================================
import { state } from '../core/state.js';
import { esc, findExerciseByName } from '../core/utils.js';
import { activePlan, targetsFor } from './routine-plan.js';

export const MAX_SETS = 20;

const lower = s => String(s || '').toLowerCase();

// ---------------------------------------------------------
// Números y rangos
// ---------------------------------------------------------
// Mientras se escribe: solo dígitos y un guion. El teclado de números del
// iPhone no trae guion, así que la coma, el punto o un espacio hacen de guion.
export function typeRange(v) {
  const s = String(v ?? '').replace(/[^\d]+/g, '-').replace(/^-/, '');
  const [a, ...rest] = s.split('-');
  return rest.length ? `${a.slice(0, 3)}-${rest.join('').slice(0, 3)}` : a.slice(0, 3);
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
  return findExerciseByName(name)?.type || 'weight';
}

// { sets: número o null, target: lo que toca en cada serie } o null si el
// ejercicio no tiene nada puesto.
export function goalFor(routine, name) {
  const e = entryFor(getRoutineSets(routine?.id), name);
  const type = typeOf(name);
  if (!e || type === 'cardio') return null;
  const sets = cleanSets(e.sets);
  const r = parseRange(type === 'time' ? e.sec : e.reps);
  if (!sets && !r) return null;
  const target = !r ? {} : type === 'time' ? { sec: r.lo } : { w: null, reps: r.lo };
  if (r && r.hi > r.lo) target[type === 'time' ? 'secMax' : 'repsMax'] = r.hi;
  return { sets, target };
}

// Cuántas series abre la rutina en ese ejercicio (null = como siempre).
export function plannedSets(routine, name) {
  const plan = activePlan(routine);
  return (plan && targetsFor(plan, name)?.targets.length) || goalFor(routine, name)?.sets || null;
}

// Texto corto para la vista previa: "4 × 8-10", "3 × 30 s", "4 series".
export function goalLabel(routine, name) {
  const plan = activePlan(routine);
  const t = plan ? targetsFor(plan, name)?.targets : null;
  if (t) {
    const reps = t.map(x => x.reps).filter(Boolean);
    const list = new Set(reps).size > 1 ? reps.join('/') : reps[0];
    return list ? `${t.length} × ${list}` : `${t.length} series`;
  }
  const g = goalFor(routine, name);
  if (!g) return '';
  const goal = goalText(g.target);
  if (g.sets && goal) return `${g.sets} × ${goal.replace(' reps', '')}`;
  return goal || `${g.sets} ${g.sets === 1 ? 'serie' : 'series'}`;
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
export function bindSetsEditor({ routineId, allRow, list, names, planOn }) {
  const saved = getRoutineSets(routineId);
  const all = { sets: String(saved?.all?.sets ?? ''), reps: saved?.all?.reps ?? '' };
  const vals = new Map();   // nombre → { sets, reps, sec } (texto de los cuadros)
  const initial = new Set(names().map(lower));   // los que ya estaban en la rutina

  const valOf = (name) => {
    const k = lower(name);
    if (!vals.has(k)) {
      const e = entryFor(saved, name);
      vals.set(k, initial.has(k)
        ? { sets: String(e?.sets ?? ''), reps: e?.reps ?? '', sec: e?.sec ?? '' }
        : { sets: all.sets, reps: all.reps, sec: '' });   // recién agregado: lo de "Todos"
    }
    return vals.get(k);
  };

  // Con el plan por ciclos encendido, los de peso o reps los decide el plan.
  const byPlan = type => planOn() && type !== 'time';

  // Celdas de la fila de un ejercicio (series × reps)
  const cellsHtml = (name) => {
    const type = typeOf(name);
    if (type === 'cardio') return '<span class="rt-goal"></span>';
    if (byPlan(type)) return '<span class="rt-goal rt-goal-plan">ciclo</span>';
    const v = valOf(name);
    const f = type === 'time' ? 'sec' : 'reps';
    return `<span class="rt-goal">
      <input class="input rt-in" data-f="sets" type="text" inputmode="numeric" maxlength="2" placeholder="–" value="${esc(v.sets)}" aria-label="Series de ${esc(name)}">
      <span class="rt-x" aria-hidden="true">×</span>
      <input class="input rt-in" data-f="${f}" type="text" inputmode="decimal" maxlength="7" placeholder="${f === 'sec' ? 'seg' : '–'}" value="${esc(v[f])}" aria-label="${f === 'sec' ? 'Segundos' : 'Reps'} de ${esc(name)}">
    </span>`;
  };

  const clean = (f, v) => f === 'sets' ? String(v).replace(/\D/g, '').slice(0, 2) : typeRange(v);
  const finish = (f, v) => f === 'sets' ? String(cleanSets(v) ?? '') : rangeText(v);

  const wire = (inp, onValue) => {
    const f = inp.dataset.f;
    const set = v => { if (inp.value !== v) inp.value = v; onValue(f, v); };
    inp.addEventListener('focus', () => { try { inp.select(); } catch {} });
    inp.addEventListener('input', () => set(clean(f, inp.value)));
    inp.addEventListener('blur', () => { if (inp.isConnected) set(finish(f, inp.value)); });
  };

  // Después de pintar la lista
  const bindRows = () => {
    list.querySelectorAll('.rt-item').forEach(row => {
      const name = names()[+row.dataset.idx];
      row.querySelectorAll('.rt-in').forEach(inp => wire(inp, (f, v) => { valOf(name)[f] = v; }));
    });
    const some = names().some(n => typeOf(n) !== 'cardio' && !byPlan(typeOf(n)));
    allRow.hidden = !names().length || (!some && !planOn());
    allRow.classList.toggle('is-plan', planOn());
  };

  // Fila "Todos": llena los ejercicios que tienen lo mismo que "Todos" (o
  // están vacíos, si "Todos" está vacío) y respeta los que ya son distintos.
  // Si todos son distintos, los cambia todos.
  allRow.querySelectorAll('.rt-in').forEach(inp => {
    const f = inp.dataset.f;
    inp.value = all[f];
    let follow = null;
    const pick = () => {
      const can = names().filter(n => { const t = typeOf(n); return t !== 'cardio' && (f === 'sets' || t !== 'time'); });
      const same = can.filter(n => valOf(n)[f] === all[f]);
      follow = same.length ? same : can;
    };
    inp.addEventListener('focus', pick);
    wire(inp, (_, v) => {
      if (v === all[f]) return;
      if (!follow) pick();
      all[f] = v;
      follow.forEach(n => {
        valOf(n)[f] = v;
        const el = list.querySelector(`.rt-item[data-idx="${names().indexOf(n)}"] .rt-in[data-f="${f}"]`);
        if (el) el.value = v;
      });
    });
    inp.addEventListener('blur', () => { follow = null; });
  });

  // Lo que se guarda (null si no hay nada puesto)
  const read = () => {
    const ex = {};
    names().forEach(name => {
      const v = valOf(name);
      const e = {};
      const sets = cleanSets(v.sets);
      if (sets) e.sets = sets;
      if (rangeText(v.reps)) e.reps = rangeText(v.reps);
      if (rangeText(v.sec)) e.sec = rangeText(v.sec);
      if (!Object.keys(e).length) return;
      e.n = lower(name);
      ex[String(findExerciseByName(name)?.id ?? e.n)] = e;
    });
    const a = {};
    if (cleanSets(all.sets)) a.sets = cleanSets(all.sets);
    if (rangeText(all.reps)) a.reps = rangeText(all.reps);
    if (!Object.keys(ex).length && !Object.keys(a).length) return null;
    return { all: a, ex };
  };

  return { cellsHtml, bindRows, read };
}
