// Corre las cuentas de la web (routine-plan.js y routine-sets.js) y guarda los
// resultados en rutinas-web.json, para comparar con la versión Swift.
//   TZ=America/Costa_Rica node rutinas.mjs <carpeta del repo>
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const repo = path.resolve(process.argv[2] || '.');
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'gt-rutinas-'));
fs.cpSync(path.join(repo, 'js'), path.join(tmp, 'js'), { recursive: true });
fs.writeFileSync(path.join(tmp, 'package.json'), '{"type":"module"}');
fs.writeFileSync(path.join(tmp, 'config.js'), 'export const USE_SUPABASE = false;');
fs.writeFileSync(path.join(tmp, 'supabase-client.js'), 'export const upsertUserSettings = () => {};');
fs.writeFileSync(path.join(tmp, 'js/core/theme.js'), 'export const saveLocalSettings = () => {}; export const saveSettings = () => {};');
globalThis.document = { querySelector: () => null, querySelectorAll: () => [], addEventListener() {} };
const load = f => import(pathToFileURL(path.join(tmp, 'js', f)));
const { state } = await load('core/state.js');
const plan = await load('features/routine-plan.js');
const sets = await load('features/routine-sets.js');
const cyc = await load('features/plan-cycles.js');

const exercises = [
  { id: 1, user_id: null, name: 'Press de banca', type: 'weight' }, { id: 2, user_id: 'yo', name: 'press de banca', type: 'weight' },
  { id: 3, user_id: null, name: 'Dominadas', type: 'reps' }, { id: 4, user_id: null, name: 'Plancha', type: 'time' },
  { id: 5, user_id: null, name: 'Bicicleta', type: 'cardio' }, { id: 6, user_id: 'yo', name: 'Sentadilla', type: 'weight' },
  { id: 7, user_id: 'yo', name: 'Remo', type: 'weight' }];
const s = (w, reps, kind = 'normal') => ({ w, reps, kind });
const workouts = [
  { ex: [{ name: 'Press de banca', sets: [s(60, 10, 'warmup')] }, { name: 'Dominadas', sets: [s(0, 9)] }] },
  { ex: [{ name: 'Press de banca', sets: [s(40, 10, 'warmup'), s(82.5, 6), s(80, 8), s(70, 20)] }, { name: 'Sentadilla', sets: [s(101.3, 3), s(95, 7)] }] },
  { ex: [{ name: 'Press de banca', sets: [s(200, 1)] }] }];
const plans = {
  1: { enabled: true, startDate: '2026-12-01', cycleDays: 15, phases: plan.DEFAULT_PHASES, refs: { 'press de banca': 100, sentadilla: 143.3 } },
  2: { enabled: true, startDate: '2027-01-10', cycleDays: 7, phases: [{ sets: '3', reps: '10/8/6', pct: '70/75,5/80.25' }, { sets: 5, reps: '5', pct: '' }], refs: { 'press de banca': '97.5' } },
  3: { enabled: false, startDate: '2026-12-01', cycleDays: 15, phases: plan.DEFAULT_PHASES, refs: {} },
  4: { enabled: true, startDate: '2026-11-20', cycleDays: 1, phases: [{ sets: 2, reps: '8x/12', pct: '60' }, { sets: 3, reps: '', pct: '1/99' }, { sets: 1, reps: '15', pct: '100' }] },
};
const routineSets = {
  10: { ex: { 1: { sets: 4, reps: '8-10', n: 'press de banca' }, 4: { sets: 3, sec: '30-45', n: 'plancha' }, 5: { sets: 2, n: 'bicicleta' },
    3: { reps: '12', n: 'dominadas' }, 99: { sets: 5, n: 'sentadilla' }, 6000: { sets: 1, n: 'remo' } } },
  11: { ex: { 6: { sets: 40, reps: '10-8', n: 'remo' }, remo: { sets: '1', reps: '6', n: 'remo' }, 4: { sec: '60', n: 'plancha' } } },
  13: { ex: { 1: { sets: 3, list: [21, 15, 9], reps: '9-21', w: 43, n: 'press de banca' }, 3: { sets: 5, reps: '1', tip: '20 m', n: 'dominadas' },
    4: { sets: 2, sec: '20', tip: 'por lado', n: 'plancha' }, 5: { sets: 5, tip: '400 m', n: 'bicicleta' }, 5000: { w: 62.25, n: 'sentadilla' },
    6000: { sets: 3, reps: '8-10', w: 20, tip: 'por brazo', n: 'remo' } }, note: 'Por tiempo' },
  1: { ex: { 4: { sets: 3, sec: '30', n: 'plancha' }, 1: { sets: 9, reps: '9', n: 'press de banca' } } },
};
state.db.exercises = exercises; state.db.workouts = workouts;
const out = { exercises, workouts, plans, routineSets, plan: [], sets: [], max: [], lists: [], ranges: [] };
const names = ['Press de banca', 'Dominadas', 'Plancha', 'Bicicleta', 'Sentadilla', 'Remo'];
const days = ['2026-11-25T12:00:00', '2026-12-01T00:10:00', '2026-12-15T23:30:00', '2026-12-16T08:00:00', '2027-01-20T18:00:00', '2027-03-02T09:00:00'];
for (const units of ['kg', 'lb']) {
  state.settings = { units, routinePlans: plans, routineSets };
  for (const id of Object.keys(plans)) for (const d of days) {
    const when = new Date(d), c = plan.currentPhase(plans[id], when), p = plan.activePlan({ id });
    out.plan.push({ units, id: +id, day: d.slice(0, 10), hour: when.getHours(), active: !!p, index: c.index, round: c.round, notStarted: !!c.notStarted, label: plan.planLabel(plans[id], when),
      targets: Object.fromEntries(names.map(n => [n, plan.targetsFor(plans[id], n, when)])) });
  }
  for (const n of names) out.max.push({ units, name: n, max: plan.estimateMax(n) });
}
state.settings.units = 'kg';
for (const id of [1, 2, 10, 11, 12, 13]) for (const n of names) {
  const g = sets.goalFor({ id }, n);
  const day = state.settings.routinePlans[id] ? null : sets.goalLabel({ id }, n);
  out.sets.push({ id, name: n, goal: g, text: g ? sets.goalText(g.target) : '', label: day });
}
for (const v of ['10/8/6', '82,5', '70/75,5/80.25', 'a/ -5/0/12x', '', '1,2,3', '3.5.1/ 9 ', '.5', '-']) out.lists.push({ v, list: plan.parseList(v) });
for (const v of ['8-10', '10-8', '8-', '8,', '8.10', '-9', '1234-5678', '8 10 12', '', '0-5', '0', 'abc', '12 ', '20', '21', ' 4', '21-15-9', '21,15,9,', '5-4-3-2-1', '10-0-8']) out.ranges.push({ v, typed: sets.typeRange(v), text: sets.rangeText(v), list: sets.repsList(v), sets: sets.cleanSets(v) });

// ---------- Ciclos listos, días de la semana, los demás ejercicios y cardio ----------
const base = { enabled: true, startDate: '2027-01-11', cycleDays: 7, refs: { sentadilla: 100 }, only: ['sentadilla'] };
const ready = id => { const c = cyc.cycleById(id); return { ...base, phases: cyc.cyclePhases(c), name: c.name, ...(c.once ? { once: true } : {}) }; };
out.cycles = { list: cyc.READY_CYCLES.map(c => ({ ...c, weeks: undefined, phases: cyc.cyclePhases(c) })), others: [1, 2, 3, 4, 6, 13].map(n => ({ n, list: cyc.othersFor(n) })), rows: [] };
const cases = [
  { days: 'tuesday,thursday', plan: { ...ready('volver'), others: [0, 0, 0, 1, 1, -1], min: { bicicleta: [25, 25, 28, 30, 30, 20, 30, 32] }, next: ['sube', ['smolovjr', 'smolov']] } },
  { days: '', plan: ready('texas') },
  { days: 'monday,wednesday,friday', plan: { ...ready('ruso'), next: ['volver'] } },
  { days: 'monday,wednesday,friday,saturday', plan: { ...ready('smolovjr'), asked: '1.0', next: ['volver'] } },
  { days: 'monday,wednesday,friday,saturday', plan: { ...ready('smolov'), asked: '1.0', next: ['volver'] } },
  { days: 'monday', plan: { ...base, only: [], phases: [{ sets: 3, reps: '10', pct: '' }, { sets: 3, reps: '10', pct: '' }, { sets: 3, reps: '10', pct: '' }], others: [0, 1, -1] } }
];
const ex2 = { ex: { 1: { sets: 3, reps: '8-10', n: 'press de banca' }, 4: { sets: 3, sec: '30', n: 'plancha' } } };
for (const units of ['kg', 'lb']) cases.forEach((c, i) => {
  const id = 100 + i;
  const r = { id, name: 'R', scheduled_day: c.days || null, ex: names };
  state.settings = { units, routinePlans: { [id]: c.plan }, routineSets: { [id]: ex2 } };
  for (let d = new Date(2027, 0, 9, 12); d < new Date(2027, 3, 20); d.setDate(d.getDate() + 1)) {
    if (units === 'lb' && d.getDate() % 5) continue;
    const when = new Date(d), p = plan.activePlan(r), t = plan.targetsFor(p, 'Sentadilla', when), ask = plan.pendingRaise(r, when);
    out.cycles.rows.push({ units, id, days: c.days, plan: i, day: [when.getFullYear(), String(when.getMonth() + 1).padStart(2, '0'), String(when.getDate()).padStart(2, '0')].join('-'),
      label: plan.planLabel(p, when), done: !!plan.currentPhase(p, when).done, other: plan.othersDelta(p, when), min: plan.minutesFor(p, 'Bicicleta', when),
      sets: t ? t.targets.map(x => [x.reps, x.w]) : null, ask: ask ? { kind: ask.kind, round: ask.round, mark: ask.mark || null, items: ask.items.map(x => [x.key, x.from, x.to ?? null]), next: ask.next.map(x => x.id) } : null });
  }
});
out.cycles.plans = cases.map(c => c.plan); out.cycles.sets = ex2;
fs.writeFileSync(path.join(path.dirname(fileURLToPath(import.meta.url)), 'rutinas-web.json'), JSON.stringify(out));
fs.rmSync(tmp, { recursive: true });
