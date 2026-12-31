// =========================================================
// js/features/rutas/run.js
// Correr: carreras preparadas (series, metas), vueltas a la pista y
// kilómetros. Sin pantallas. Es la misma lógica que RunWorkout.swift y
// RunEngine.swift (ios-native): si cambia una, cambia la otra.
//
// Las carreras propias viven en settings.runWorkouts:
//   { id, name, warm?, reps, work, rest?, cool? }
// y una meta es { s: segundos }, { m: metros } o {} (hasta tocar Siguiente).
// Para apuntar a una desde otro lado (un plan semanal) basta su id: findRun(id).
// =========================================================
import { fmtDuration } from './geo.js';

export const MAX_REPS = 50, NAME_MAX = 60;
const num = (v, d) => String(+v.toFixed(d)).replace('.', ',');
export const fmtMeters = m => m < 1000 ? `${Math.round(m)} m` : `${num(m / 1000, 2)} km`;
export function fmtSecs(s) {
  const t = Math.round(s);
  if (t < 60) return `${t} s`;
  return t % 60 === 0 ? `${t / 60} min` : `${fmtDuration(s)} min`;
}
const sayMeters = m => m < 1000 ? `${Math.round(m)} metros` : m === 1000 ? 'un kilómetro' : `${num(m / 1000, 2)} kilómetros`;
export function saySecs(s) {
  const t = Math.max(0, Math.round(s)), h = Math.floor(t / 3600), m = Math.floor(t % 3600 / 60), sec = t % 60;
  const p = [];
  if (h) p.push(h === 1 ? 'una hora' : `${h} horas`);
  if (m) p.push(m === 1 ? 'un minuto' : `${m} minutos`);
  if (sec) p.push(sec === 1 ? 'un segundo' : `${sec} segundos`);
  return p.join(' ') || 'cero segundos';
}

export const isOpen = g => !!g && g.s == null && g.m == null;
export const goalText = g => g.s != null ? fmtSecs(g.s) : g.m != null ? fmtMeters(g.m) : 'sin límite';
const goalSay = g => g.s != null ? saySecs(g.s) : g.m != null ? sayMeters(g.m) : '';

export const KIND = { warm: 'Calentar', work: 'Rápido', rest: 'Descanso', cool: 'Enfriar', lap: 'Vuelta', km: 'Km', extra: 'Extra' };
export const stepTitle = s => s.kind === 'work' ? (s.reps > 1 ? `Rápido ${s.rep} de ${s.reps}` : 'Correr') : KIND[s.kind];
export function stepSay(s) {
  const what = s.kind === 'work' ? (s.reps > 1 ? (s.rep === s.reps ? 'Última. Rápido' : 'Rápido') : 'A correr') : KIND[s.kind];
  return isOpen(s.goal) ? what : `${what}. ${goalSay(s.goal)}`;
}
export function lapTitle(l) {
  if ((l.kind === 'lap' || l.kind === 'km') && !l.n) return 'Final';   // el pedazo que quedó al terminar
  if (l.kind === 'work' && !l.n) return 'Correr';                      // una sola meta: no es una serie
  return l.n ? `${KIND[l.kind]} ${l.n}` : KIND[l.kind];
}

// ---------- Carreras ----------
// Listas para usar. Los id no cambian: un plan puede apuntar a ellos.
export const READY_RUNS = [
  { id: 'suave-30', name: 'Suave 30 min', reps: 1, work: { s: 1800 } },
  { id: '5k', name: '5 km', reps: 1, work: { m: 5000 } },
  { id: '10x1min', name: '10 × 1 min', warm: { s: 600 }, reps: 10, work: { s: 60 }, rest: { s: 60 }, cool: { s: 300 } },
  { id: '8x400', name: '8 × 400 m', warm: { s: 600 }, reps: 8, work: { m: 400 }, rest: { s: 90 }, cool: { s: 300 } },
  { id: '5x1000', name: '5 × 1 km', warm: { s: 600 }, reps: 5, work: { m: 1000 }, rest: { s: 120 }, cool: { s: 300 } },
  { id: 'ritmo-20', name: 'Ritmo 20 min', warm: { s: 600 }, reps: 1, work: { s: 1200 }, cool: { s: 300 } },
];
const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, Math.round(v)));
function tidyGoal(g) {
  if (!g || typeof g !== 'object') return null;
  if (+g.s > 0 && Number.isFinite(+g.s)) return { s: clamp(+g.s, 5, 36000) };
  if (+g.m > 0 && Number.isFinite(+g.m)) return { m: clamp(+g.m, 50, 200000) };
  return {};
}
export function tidyRun(j) {
  if (!j || !/^[A-Za-z0-9-]{1,64}$/.test(j.id || '')) return null;
  const work = tidyGoal(j.work);
  if (!work || isOpen(work)) return null;
  const w = { id: j.id, name: String(j.name || '').trim().slice(0, NAME_MAX), reps: clamp(+j.reps || 1, 1, MAX_REPS), work };
  for (const k of ['warm', 'rest', 'cool']) { const g = tidyGoal(j[k]); if (g) w[k] = g; }
  w.name = w.name || autoName(w);
  return w;
}
export const autoName = w => w.reps > 1 ? `${w.reps} × ${goalText(w.work)}` : goalText(w.work);
export function runDetail(w) {
  const p = [];
  if (w.warm) p.push(isOpen(w.warm) ? 'Calentar' : `Calentar ${goalText(w.warm)}`);
  p.push(autoName(w));
  if (w.rest && w.reps > 1) p.push(isOpen(w.rest) ? 'descanso libre' : `descanso ${goalText(w.rest)}`);
  if (w.cool) p.push(isOpen(w.cool) ? 'enfriar' : `enfriar ${goalText(w.cool)}`);
  return p.join(' · ');
}
export function ownRuns(settings) {
  const seen = new Set(READY_RUNS.map(r => r.id));
  return (Array.isArray(settings?.runWorkouts) ? settings.runWorkouts : []).map(tidyRun).filter(w => w && !seen.has(w.id) && seen.add(w.id));
}
export const findRun = (id, settings) => READY_RUNS.find(r => r.id === id) || ownRuns(settings).find(r => r.id === id) || null;
export function putRun(w, settings) {
  const list = Array.isArray(settings.runWorkouts) ? [...settings.runWorkouts] : [];
  const i = list.findIndex(x => x?.id === w.id);
  if (i >= 0) list[i] = w; else list.push(w);
  settings.runWorkouts = list;
}
export function dropRun(id, settings) { settings.runWorkouts = (settings.runWorkouts || []).filter(x => x?.id !== id); }

// Después de la última rápida no hay descanso: se pasa a enfriar.
export function runSteps(w) {
  const out = [], reps = w.reps;
  if (w.warm) out.push({ kind: 'warm', rep: 0, reps, goal: w.warm });
  for (let i = 1; i <= reps; i++) {
    out.push({ kind: 'work', rep: i, reps, goal: w.work });
    if (w.rest && i < reps) out.push({ kind: 'rest', rep: i, reps, goal: w.rest });
  }
  if (w.cool) out.push({ kind: 'cool', rep: 0, reps, goal: w.cool });
  return out;
}

// ---------- Lo que queda guardado con la ruta ----------
// route.run = { workout?, name?, lapM?, laps: [{ kind, n, s, m }] }
const r1 = v => Math.round(v * 10) / 10;
export function runText(run) {
  const o = { laps: run.laps.map(l => ({ kind: l.kind, n: l.n, s: r1(l.s), m: r1(l.m) })) };
  if (run.workout) o.workout = run.workout;
  if (run.name) o.name = run.name;
  if (run.lapM) o.lapM = run.lapM;
  return JSON.stringify(o);
}
export function parseRun(text) {
  try {
    if (!text || text.length > 200000) return null;
    const r = JSON.parse(text);
    if (!Array.isArray(r.laps) || !r.laps.every(l => KIND[l.kind] && Number.isInteger(l.n) && l.s >= 0 && l.m >= 0)) return null;
    return { ...(typeof r.workout === 'string' ? { workout: r.workout } : {}), ...(typeof r.name === 'string' ? { name: r.name } : {}),
      ...(r.lapM > 0 ? { lapM: +r.lapM } : {}), laps: r.laps.map(l => ({ kind: l.kind, n: l.n, s: +l.s, m: +l.m })) };
  } catch { return null; }
}
export const runDistance = run => run.laps.reduce((a, l) => a + l.m, 0);
// Los descansos parado no cuentan para el ritmo.
export const runMoving = run => run.laps.reduce((a, l) => a + (l.kind === 'rest' && l.m < l.s * 0.5 ? 0 : l.s), 0);
export function runFast(run) {
  const f = run.laps.filter(l => l.kind === 'work');
  return f.length > 1 ? { s: f.reduce((a, l) => a + l.s, 0) / f.length, m: f.reduce((a, l) => a + l.m, 0) / f.length, count: f.length } : null;
}
// Una carrera en pista guarda como mucho el lugar: no hay nada que dibujar.
export const hasLine = route => (route.segments || []).some(s => s.some(p => p[0] !== s[0][0] || p[1] !== s[0][1]));

// ---------- Mientras corre ----------
// Recibe los segundos grabados (sin pausas) y los metros que midió el teléfono.
// En la pista la distancia NO sale del GPS: cada vuelta vale lo que mide la pista,
// y un paso por distancia termina al marcarlo. Avisos que devuelve:
//   { t: 'step', step } | 'tick' | 'ten' | 'hundred' | 'lap' {n, s} | 'km' {n, s} | 'done'
export function createRunEngine({ workout = null, track = null, saved = null } = {}) {
  const st = saved ? structuredClone(saved) : {
    workout, track: track ? Math.min(2000, Math.max(50, track)) : null, index: 0, laps: [], lapCount: 0, lastLap: null, lapStart: 0, stepLaps: 0,
    t0: 0, d0: 0, t: 0, raw: 0, base: 0, mark: 0, km: 0,
  };
  const steps = st.workout ? runSteps(st.workout) : [];
  const step = () => steps[st.index] || null;
  const distance = () => st.track == null ? st.raw : st.base + Math.max(0, st.raw - st.mark);
  const stepLapsTotal = () => {
    const m = step()?.goal.m;
    if (!st.track || m == null) return null;
    const n = Math.round(m / st.track);
    return n >= 1 && Math.abs(m - n * st.track) < 1 ? n : null;
  };
  const lapLength = () => !st.track ? 0 : step()?.goal.m != null && stepLapsTotal() == null ? step().goal.m : st.track;

  function close(end) {
    const d = distance(), s = step(), kind = s?.kind || (st.workout ? 'extra' : st.track == null ? 'km' : 'lap');
    st.laps.push({ kind, n: kind === 'work' && s.reps > 1 ? s.rep : 0, s: Math.max(0, end - st.t0), m: Math.max(0, d - st.d0) });
    st.t0 = end; st.d0 = d;
  }
  function advance() {
    st.index++; st.stepLaps = 0;
    const s = step();
    // Un paso por distancia en la pista se cuenta desde donde empieza.
    if (st.track && s?.goal.m != null) { st.base = distance(); st.mark = st.raw; st.lapStart = st.t0; st.d0 = st.base; }
    return s ? { t: 'step', step: s } : { t: 'done' };
  }
  function warn(a, b, end, s, out) {
    const crossed = x => a < end - x && b >= end - x;
    if (b - a >= 2) return;                                  // venía dormida: esos avisos ya no sirven
    if (s.goal.s >= 10) for (const x of [3, 2, 1]) if (crossed(x)) out.push({ t: 'tick' });
    if ((s.kind === 'rest' || s.kind === 'warm') && s.goal.s >= 20 && crossed(10)) out.push({ t: 'ten' });
  }

  return {
    get workout() { return st.workout; }, get track() { return st.track; }, get laps() { return st.laps; },
    get lapCount() { return st.lapCount; }, get lastLap() { return st.lastLap; },
    get step() { return step(); }, get next() { return steps[st.index + 1] || null; },
    get isDone() { return !!st.workout && st.index >= steps.length; },
    get distance() { return distance(); }, get sinceMark() { return Math.max(0, st.raw - st.mark); },
    get stepLapsTotal() { return stepLapsTotal(); }, get lapLength() { return lapLength(); },
    get lapLabel() {
      const m = step()?.goal.m;
      if (m == null) return 'Vuelta';
      const n = stepLapsTotal();
      if (n == null) return `Listo: ${fmtMeters(m)}`;
      return n > 1 ? `Vuelta ${st.stepLaps + 1} de ${n}` : 'Vuelta';
    },
    stepTime: e => Math.max(0, e - st.t0),
    lapTime: e => Math.max(0, e - st.lapStart),
    left(e) {
      const g = step()?.goal;
      if (!g) return null;
      if (g.s != null) return { s: Math.max(0, g.s - Math.max(0, e - st.t0)) };
      if (g.m != null) return { m: Math.max(0, g.m - Math.max(0, distance() - st.d0)) };
      return null;
    },
    progress(e) {
      const g = step()?.goal;
      if (!g) return st.workout && !step() ? 1 : 0;
      if (g.s != null) return Math.min(1, Math.max(0, e - st.t0) / g.s);
      if (g.m != null) return Math.min(1, Math.max(0, distance() - st.d0) / g.m);
      return 0;
    },
    snapshot: () => structuredClone(st),
    start: () => step() ? [{ t: 'step', step: step() }] : [],

    update(elapsed, meters) {
      if (!Number.isFinite(elapsed) || !Number.isFinite(meters)) return [];
      const now = Math.max(st.t, elapsed), far = Math.max(st.raw, meters), ta = st.t, ra = st.raw, out = [];
      const rawAt = x => now > ta ? ra + (far - ra) * Math.min(1, Math.max(0, (x - ta) / (now - ta))) : far;
      const timeAt = m => far > ra ? ta + (now - ta) * Math.min(1, Math.max(0, (m - ra) / (far - ra))) : now;
      for (let s = step(); s; s = step()) {
        if (s.goal.s != null) {
          const end = st.t0 + s.goal.s;
          if (now < end) { warn(Math.max(st.t, st.t0), now, end, s, out); break; }
          st.t = end; st.raw = Math.max(st.raw, rawAt(end)); close(end); out.push(advance());
        } else if (s.goal.m != null && !st.track) {
          const end = st.d0 + s.goal.m;
          if (s.goal.m >= 300 && s.kind === 'work' && Math.max(st.raw, st.d0) < end - 100 && far >= end - 100 && far < end) out.push({ t: 'hundred' });
          if (far < end) break;
          st.t = Math.max(st.t, timeAt(end)); st.raw = Math.max(st.raw, end); close(st.t); out.push(advance());
        } else break;
      }
      st.t = now; st.raw = far;
      // Kilómetros: en una carrera libre o con una sola meta, con GPS.
      if (!st.track && !(st.workout?.reps > 1)) {
        while (st.raw >= (st.km + 1) * 1000) {
          st.km++;
          const at = timeAt(st.km * 1000), s = at - st.lapStart;
          st.lapStart = at; st.lastLap = s;
          if (!st.workout) { st.laps.push({ kind: 'km', n: st.km, s, m: 1000 }); st.t0 = at; st.d0 = st.km * 1000; }
          out.push({ t: 'km', n: st.km, s });
        }
      }
      return out;
    },

    lap(when) {
      if (!st.track) return [];
      const at = Math.max(st.lapStart, when);
      if (at - st.lapStart < 5) return [];                   // un toque doble no son dos vueltas
      let count = 1, finished = false;
      const guess = Math.max(1, Math.round(Math.max(0, st.raw - st.mark) / st.track));   // si se olvidó de marcar alguna
      if (step()?.goal.m != null) {
        const n = stepLapsTotal();
        if (n) { count = Math.min(guess, n - st.stepLaps); st.stepLaps += count; finished = st.stepLaps >= n; } else finished = true;
        st.base += count * lapLength();
      } else { count = guess; st.base += count * st.track; }
      st.mark = st.raw;
      const s = (at - st.lapStart) / count;
      st.lapCount += count; st.lastLap = s; st.lapStart = at;
      if (finished) { const was = st.t; st.t = at; close(at); const e = advance(); st.t = Math.max(was, at); return [e]; }
      if (!st.workout) {
        for (let i = 0; i < count; i++) st.laps.push({ kind: 'lap', n: st.lapCount - count + 1 + i, s, m: st.track });
        st.t0 = at; st.d0 = distance();
      }
      return [{ t: 'lap', n: st.lapCount, s }];
    },
    skip(when) {
      if (!step()) return [];
      st.t = Math.max(st.t, when); close(st.t);
      return [advance()];
    },
    finish(when) {
      const end = Math.max(st.t, when);
      if (end - st.t0 >= 5 || distance() - st.d0 >= 20) close(end);
      return { ...(st.workout ? { workout: st.workout.id, name: st.workout.name } : {}), ...(st.track ? { lapM: st.track } : {}), laps: st.laps };
    },
  };
}

// ---------- Vueltas solas ----------
// El GPS no mide bien una vuelta de 400 m, pero sí sabe que volviste a pasar por el
// mismo lugar. Devuelve la hora (ms) en que pasaste más cerca, o null.
export function createLapWatch(distM) {
  let spot = null, away = false, best = null;
  const good = r => r && r.acc >= 0 && r.acc <= 15;
  return {
    reset(r) { spot = good(r) ? [r.lat, r.lon] : null; away = false; best = null; },
    feed(r, run, lap) {
      if (!good(r)) return null;
      if (!spot) { spot = [r.lat, r.lon]; return null; }
      const d = distM(spot, [r.lat, r.lon]);
      if (d > Math.max(35, lap * 0.12)) away = true;
      if (!away || run < lap * 0.6) { best = null; return null; }
      if (d <= 20 && d <= (best?.d ?? Infinity)) { best = { d, at: r.time }; return null; }
      if (!best || !(d > best.d + 3 || r.time - best.at > 4000)) return null;
      const at = best.at;
      away = false; best = null;
      return at;
    },
  };
}
