// Corre el código de la web con datos inventados y guarda lo que da en progreso.json.
// Uso, desde la raíz del repo: TZ=UTC node ios-native/Tests/GymTrackCoreTests/Datos/progreso-generar.mjs
import fs from 'node:fs';
const root = process.cwd();
const rnd = (s => () => ((s = Math.imul(s ^ (s >>> 15), 2246822519) + 0x9e3779b9 | 0) >>> 0) / 2 ** 32)(42);
const NOW = Date.parse('2026-12-30T15:00:00Z');
const RealDate = Date;
class FakeDate extends RealDate { constructor(...a) { super(...(a.length ? a : [NOW])); } static now() { return NOW; } }
globalThis.Date = FakeDate;

// Un módulo de la web sin sus import/export; devuelve las funciones pedidas.
function load(path, names, deps = {}) {
  let src = fs.readFileSync(`${root}/${path}`, 'utf8')
    .replace(/^import[\s\S]*?from\s*'[^']+';\s*$/gm, '').replace(/^export (async )?(function|const|class)/gm, '$1$2');
  return new Function(...Object.keys(deps), `${src}\nreturn { ${names.join(', ')} };`)(...Object.values(deps));
}
const state = { db: {}, settings: { units: 'kg' } };
const window = {}, document = { addEventListener() {}, dispatchEvent() {} };
const U = load('js/core/utils.js', ['kgToDisplay', 'unitLabel', 'fmtDateLong', 'esc', 'todayLocalISO', 'startOfWeek', 'inRange', 'lastNDays'], { state, document });
const BM = load('js/core/body-metrics.js', ['calcBMI', 'bmiCategory', 'calcIdealWeight', 'calcBMR', 'calcTDEE', 'calcNavyBodyFat', 'ageFromBirthdate', 'calcTMI', 'tmiCategory', 'bmiCategoryForActivity', 'waistRisk', 'waistRiskLabel']);
const SK = load('js/core/set-kind.js', ['normKind', 'workSets']);
const REC = load('js/core/records.js', ['exerciseRecords'], { normKind: SK.normKind });
const G = load('js/features/progress/goals.js', ['bodyFatInfo', 'bodyGoals', 'fmtGoal'], { ...U, state, calcNavyBodyFat: BM.calcNavyBodyFat, document, CustomEvent: class {} });
const box = { innerHTML: '', querySelector: () => ({}), querySelectorAll: () => [] };
const BW = load('js/features/progress/bodyweight.js', ['weeklyTrend', 'renderSummary'], { ...U, ...G, ...BM, state, $: () => box, $$: () => [], document, CustomEvent: class {} });
const Z = load('js/features/body/general-zones.js', ['GENERAL_ZONES', 'generalZoneForMuscle', 'generalZoneMuscles', 'generalZoneLabel']);
const legacy = { Pecho: 'chest', Espalda: 'lats', Hombros: 'front_delts', 'Bíceps': 'biceps_long', 'Tríceps': 'triceps_long', Piernas: 'quads', 'Glúteos': 'glutes', Core: 'abs', Cuello: 'neck' };
const ZM = load('js/features/body/zone-modal.js', ['exercisesForMuscles', 'aggregateZoneStats', 'zoneVolumeSeries'],
  { ...U, ...Z, state, workSets: SK.workSets, LEGACY_GROUP_TO_ZONE: legacy, document });
const PH = load('js/features/progress/photos.js', ['weightNear', 'daysAgo'], { ...U, state, document, window, parseNum: x => x });

const r = (a, b, d = 1) => +(a + rnd() * (b - a)).toFixed(d);
const iso = back => new Date(NOW - back * 864e5).toISOString().slice(0, 10);
const out = { metrics: [], summaries: [], now: new Date(NOW).toISOString() };

for (let i = 0; i < 120; i++) {
  const sex = i % 2 ? 'm' : 'f', act = ['sedentary', 'light', 'moderate', 'active', 'very_active', null][i % 6];
  const x = { sex, act, kg: i === 0 ? null : r(42, 140), h: i === 1 ? null : r(145, 205), neck: r(30, 45), waist: r(60, 120), hips: i % 7 ? r(80, 130) : null, birth: `${1950 + Math.floor(rnd() * 60)}-${String(1 + Math.floor(rnd() * 12)).padStart(2, '0')}-${String(1 + Math.floor(rnd() * 28)).padStart(2, '0')}` };
  const bmi = BM.calcBMI(x.kg, x.h), tmi = BM.calcTMI(x.kg, x.h), age = BM.ageFromBirthdate(x.birth), bmr = BM.calcBMR(x.kg, x.h, age, sex), risk = BM.waistRisk(x.waist, sex);
  out.metrics.push({ in: x, bmi, cat: BM.bmiCategory(bmi), catAct: BM.bmiCategoryForActivity(bmi, act), tmi, tmiCat: BM.tmiCategory(tmi), age, bmr, tdee: BM.calcTDEE(bmr, act),
    ideal: BM.calcIdealWeight(x.h, sex), navy: BM.calcNavyBodyFat({ sex, heightCm: x.h, neck: x.neck, waist: x.waist, hips: x.hips }), risk: BM.waistRiskLabel(risk) });
}

const text = h => h.replace(/<[^>]*>/g, '\n').split('\n').map(s => s.trim()).filter(Boolean);
for (let i = 0; i < 60; i++) {
  const n = [0, 1, 2, 3, 8, 20, 40][i % 7], slope = r(-0.12, 0.12, 3), start = r(60, 100), step = 1 + Math.floor(rnd() * 6), off = Math.floor(rnd() * 12);
  const logs = [];
  for (let k = n - 1; k >= 0; k--) logs.push({ id: 'b' + k, date: iso(off + k * step), weight: +(start + slope * (n - k) * step + r(-0.4, 0.4)).toFixed(1), body_fat_pct: rnd() < 0.2 ? r(10, 30) : null });
  const ms = []; for (let k = 0; k < i % 4; k++) ms.push({ id: 'm' + k, date: iso(off + k * 25 + 3), neck: r(34, 42), waist: r(70, 100), hips: rnd() < 0.8 ? r(85, 110) : null });
  state.settings.units = i % 3 === 2 ? 'lb' : 'kg';
  state.db = { bodyweight: logs, body_measurements: ms, userProfile: { sex: i % 2 ? 'm' : 'f', height_cm: r(150, 195), birthdate: '1998-06-15' },
    userGoals: { target_weight_kg: i % 5 ? r(start - 8, start + 8) : null, target_body_fat_pct: i % 4 ? r(8, 25) : null } };
  box.innerHTML = ''; BW.renderSummary(logs, state.db.userGoals.target_weight_kg, state.settings.units);
  const g = G.bodyGoals();
  out.summaries.push({ in: { ...state.db, units: state.settings.units }, html: text(box.innerHTML), trend: BW.weeklyTrend(logs), goals: g,
    near: logs.length ? PH.weightNear(iso(off + 2)) : null, nearDate: iso(off + 2) });
}

// Entrenos: récords, series por semana y progreso por músculo
const names = ['Press de banca', 'Sentadilla', 'Remo con barra', 'Dominadas', 'Plancha', 'Curl con barra'];
const exercises = names.map((name, i) => ({ id: i + 1, name, muscle_group: ['Pecho', 'Piernas', 'Espalda', 'Espalda', 'Core', 'Bíceps'][i], type: name === 'Plancha' ? 'time' : 'weight' }));
const anatomy = [[1, 'chest'], [1, 'triceps_long'], [2, 'quads'], [2, 'glutes'], [3, 'lats'], [3, 'biceps_long']].map(([exercise_id, zone_id]) => ({ exercise_id, zone_id, estimate_percent: 50 }));
const workouts = [];
for (let d = 95; d >= 0; d -= 1 + Math.floor(rnd() * 3)) {
  const ex = [...exercises].sort(() => rnd() - 0.5).slice(0, 3).map(e => ({
    exercise_id: rnd() < 0.1 ? null : e.id, name: rnd() < 0.05 ? e.name.toUpperCase() : e.name, muscle_group: e.muscle_group,
    sets: Array.from({ length: 2 + Math.floor(rnd() * 3) }, (_, k) => ({ w: ['Dominadas', 'Plancha'].includes(e.name) ? 0 : 2.5 * Math.floor(8 + rnd() * 24),
      reps: e.name === 'Plancha' ? 0 : 4 + Math.floor(rnd() * 10), duration_sec: e.name === 'Plancha' ? 30 + Math.floor(rnd() * 60) : null, kind: k === 0 && rnd() < 0.4 ? 'warmup' : 'normal' })) }));
  workouts.unshift({ id: 'w' + d, name: 'Entreno', date: new Date(NOW - d * 864e5 - Math.floor(rnd() * 36e5)).toISOString(), ex });
}
state.settings.units = 'kg'; state.db = { workouts, exercises, exerciseAnatomy: anatomy };
const mk = x => x && { w: x.w, reps: x.reps, date: x.date };
const weekStart = U.startOfWeek(new Date());
const setsWeek = Array.from({ length: 6 }, (_, k) => { const d = new Date(weekStart); d.setDate(d.getDate() - 7 * (5 - k)); const e = new Date(d); e.setDate(e.getDate() + 6); e.setHours(23, 59, 59, 999);
  return workouts.filter(w => U.inRange(w.date, d, e)).reduce((a, w) => a + w.ex.reduce((x, b) => x + SK.workSets(b).length, 0), 0); });
const month = U.lastNDays(30);
out.training = { in: { workouts, exercises, anatomy }, setsWeek, month: workouts.filter(w => U.inRange(w.date, month.desde, month.hasta)).length,
  records: REC.exerciseRecords(workouts).map(x => ({ name: x.name, key: x.key, sets: x.sets, last: x.lastRecordDate, heaviest: mk(x.heaviest), mostReps: mk(x.mostReps), best: mk(x.best1rm) })),
  zones: ['chest', 'quads', 'lats', 'biceps_long', 'abs', 'neck'].map(z => { const ex = ZM.exercisesForMuscles([z]);
    return { zone: z, rows: ex.map(e => [e.id, e.sessionCount, e.volume]), stats: ZM.aggregateZoneStats(ex, 30), series: ZM.zoneVolumeSeries(ex) }; }) };
const PF = load('js/features/progress/profile.js', ['GOAL_OPTIONS', 'DEFAULT_GOALS_BY_OBJ', 'MUSCLE_LABELS', 'GOAL_MAX_SETS'], { state, document });
out.profile = PF;
fs.writeFileSync(`${root}/ios-native/Tests/GymTrackCoreTests/Datos/progreso.json`, JSON.stringify(out));
console.log(out.metrics.length, out.summaries.length, workouts.length);
