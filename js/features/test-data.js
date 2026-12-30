// =========================================================
// js/features/test-data.js
// Datos de prueba: llena TU cuenta con ~4 meses de entrenos, peso corporal,
// medidas, rutinas (una con plan por ciclos) y apnea, para revisar todas las
// pantallas. Solo se usa desde Más › Admin.
//
// Todo lo que se crea queda marcado para poder borrarlo sin tocar lo demás:
// - Los ids se guardan en user_settings.settings.testData.
// - Además, cada fila lleva una marca propia (notas = "Datos de prueba",
//   rutinas terminan en "(prueba)", apnea con id "ap_test_…"), así se
//   pueden encontrar aunque la lista de ids no se haya guardado.
// Solo se escriben filas con tu usuario (las reglas de Supabase igual no
// dejan tocar las de otros). No se cambia el esquema.
// =========================================================
import { state } from '../core/state.js';
import { activeExercises } from '../core/utils.js';
import { saveLocal } from '../core/persistence.js';
import { saveLocalSettings } from '../core/theme.js';
import { USE_SUPABASE } from '../../config.js';
import { guideFor } from './workout/exercise-guide.js';
import { STANDARDS } from './body/strength-score.js';
import { getApnea, saveApnea } from './apnea/data.js';
import { encodeSetNote } from '../core/set-kind.js';

export const TEST_MARK = 'Datos de prueba';
const ROUTINE_SUFFIX = ' (prueba)';
const APNEA_PREFIX = 'ap_test_';
const WEEKS = 16;
const DAY = 86400000;

// ---------------------------------------------------------
// Plan de entreno: cada hueco acepta varios ejercicios de la guía (el
// primero que exista en tu catálogo). sets/reps: rango de reps de trabajo.
// lvl: nivel inicial respecto al estándar "intermedio" (sube con las semanas).
// ---------------------------------------------------------
const DAYS = [
  { name: 'Empuje', slots: [
    { keys: ['bench', 'bench_machine', 'bench_db'], sets: 4, reps: [5, 8], warm: true },
    { keys: ['bench_incline_db', 'bench_incline', 'bench_incline_smith'], sets: 3, reps: [8, 10] },
    { keys: ['ohp', 'ohp_db', 'ohp_machine', 'arnold'], sets: 3, reps: [6, 10] },
    { keys: ['lateral'], sets: 3, reps: [12, 15], finisher: 'drop' },
    { keys: ['fly_cable', 'fly_machine', 'fly_db'], sets: 3, reps: [10, 12] },
    { keys: ['tri_pushdown', 'tri_rope', 'tri_overhead', 'tri_skull'], sets: 3, reps: [10, 12], finisher: 'failure' },
    { keys: ['dips', 'pushup'], sets: 2, reps: [8, 12] }
  ]},
  { name: 'Jalón', slots: [
    { keys: ['pullup', 'chinup', 'pulldown'], sets: 4, reps: [6, 10], warm: true },
    { keys: ['row_bb', 'row_tbar', 'row_machine', 'row_db'], sets: 4, reps: [6, 10] },
    { keys: ['pulldown', 'pulldown_close', 'row_cable'], sets: 3, reps: [10, 12] },
    { keys: ['facepull', 'reardelt'], sets: 3, reps: [12, 15] },
    { keys: ['curl', 'curl_db', 'curl_cable', 'curl_preacher'], sets: 3, reps: [8, 12], finisher: 'drop' },
    { keys: ['curl_hammer'], sets: 2, reps: [10, 12] },
    { keys: ['shrug', 'farmer'], sets: 2, reps: [10, 12] }
  ]},
  { name: 'Pierna', slots: [
    { keys: ['squat', 'squat_smith', 'squat_hack', 'legpress'], sets: 4, reps: [5, 8], warm: true },
    { keys: ['deadlift_romanian', 'deadlift', 'goodmorning'], sets: 3, reps: [6, 10] },
    { keys: ['legpress', 'squat_bulgarian', 'lunge'], sets: 3, reps: [10, 12] },
    { keys: ['legcurl', 'legcurl_seated'], sets: 3, reps: [10, 12] },
    { keys: ['legext'], sets: 3, reps: [12, 15], finisher: 'failure' },
    { keys: ['hipthrust', 'glutebridge'], sets: 3, reps: [8, 12] },
    { keys: ['calf', 'calf_seated'], sets: 3, reps: [12, 15] },
    { keys: ['crunch_cable', 'crunch_machine', 'plank', 'legraise_hanging', 'crunch'], sets: 3, reps: [12, 15] }
  ]}
];

// Pesos de las mancuernas / máquinas redondeados como en el gym.
const round = (kg, step = 2.5) => Math.max(step, Math.round(kg / step) * step);
const rnd = (a, b) => a + Math.random() * (b - a);
const irnd = (a, b) => Math.floor(rnd(a, b + 1));
const pick = arr => arr[Math.floor(Math.random() * arr.length)];
const isoDate = d => {
  const y = d.getFullYear(), m = String(d.getMonth() + 1).padStart(2, '0'), day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
};

// ---------------------------------------------------------
// Elegir ejercicios de tu catálogo
// ---------------------------------------------------------
function catalogByKey() {
  const map = {};
  activeExercises()
    .filter(e => ['weight', 'reps', 'time', undefined, null, ''].includes(e.type))
    .forEach(e => {
      const g = guideFor(e);
      if (!g) return;
      // Preferir tus ejercicios propios sobre los globales.
      if (!map[g.key] || (map[g.key].user_id == null && e.user_id != null)) map[g.key] = e;
    });
  return map;
}

export function planPreview() {
  const map = catalogByKey();
  const used = new Set();
  return DAYS.map(d => ({
    name: d.name,
    slots: d.slots.map(s => {
      const key = s.keys.find(k => map[k] && !used.has(map[k].id));
      if (!key) return null;
      used.add(map[key].id);
      // Cada ejercicio con su propio nivel, para que los grupos no salgan iguales.
      return { ...s, key, ex: map[key], std: STANDARDS[key] || null, factor: rnd(0.78, 1.22) };
    }).filter(Boolean)
  })).filter(d => d.slots.length);
}

// ---------------------------------------------------------
// Generar (sin guardar)
// ---------------------------------------------------------
export function buildTestData(now = new Date()) {
  const plan = planPreview();
  if (!plan.length) throw new Error('No encontré ejercicios conocidos en tu catálogo para armar entrenos.');

  const end = new Date(now); end.setHours(0, 0, 0, 0);
  const start = new Date(end.getTime() - WEEKS * 7 * DAY);

  // Peso corporal: baja de ~82 a ~78,5 kg con ruido; grasa de 19 a 16 %.
  const bwStart = 82, bwEnd = 78.5;
  const bwAt = t => bwStart + (bwEnd - bwStart) * t;
  const bodyweight = [];
  for (let d = new Date(start); d < end; d = new Date(d.getTime() + irnd(2, 4) * DAY)) {
    const t = (d - start) / (end - start);
    bodyweight.push({
      date: isoDate(d),
      weight: +(bwAt(t) + rnd(-0.6, 0.6)).toFixed(1),
      body_fat_pct: Math.random() < 0.35 ? +(19 - 3 * t + rnd(-0.4, 0.4)).toFixed(1) : null
    });
  }

  // Medidas: una cada 4 semanas.
  const measurements = [];
  for (let w = 0; w <= WEEKS; w += 4) {
    const t = w / WEEKS;
    const d = new Date(start.getTime() + w * 7 * DAY + DAY);
    if (d >= end) break;
    const arm = 35 + 1.2 * t, fore = 29.5 + 0.5 * t, thigh = 57 + 1.5 * t, calf = 37.5 + 0.5 * t;
    measurements.push({
      date: isoDate(d),
      neck: +(39 + rnd(-0.2, 0.2)).toFixed(1),
      shoulders: +(118 + 3 * t).toFixed(1),
      chest: +(101 + 2 * t).toFixed(1),
      abdomen: +(90 - 4 * t).toFixed(1),
      waist: +(86 - 4 * t).toFixed(1),
      hips: +(99 - 1.5 * t).toFixed(1),
      biceps_l: +(arm - 0.3).toFixed(1), biceps_r: +arm.toFixed(1),
      forearm_l: +(fore - 0.2).toFixed(1), forearm_r: +fore.toFixed(1),
      thigh_l: +thigh.toFixed(1), thigh_r: +(thigh + 0.3).toFixed(1),
      calf_l: +calf.toFixed(1), calf_r: +calf.toFixed(1)
    });
  }

  // Entrenos: 3 a 5 por semana rotando Empuje/Jalón/Pierna. Una semana de
  // descanso a la mitad y una de descarga (pesos más bajos) antes.
  const workouts = [];
  const offWeek = Math.floor(WEEKS / 2), deloadWeek = offWeek - 1;
  const dayOptions = [[1, 3, 5], [1, 2, 4, 5], [1, 2, 3, 5, 6], [1, 2, 4, 5, 6]];
  let rot = 0;
  for (let w = 0; w < WEEKS; w++) {
    if (w === offWeek) continue;
    const days = pick(dayOptions);
    for (const dow of days) {
      const d = new Date(start.getTime() + w * 7 * DAY);
      // Ir al día de la semana pedido (lunes = 1).
      d.setDate(d.getDate() + ((dow - d.getDay() + 7) % 7));
      d.setHours(irnd(6, 19), pick([0, 10, 15, 30, 40, 45]), 0, 0);
      if (d >= end || d < start) continue;
      const t = (d - start) / (end - start);
      const bw = bwAt(t);
      const tmpl = plan[rot % plan.length]; rot++;
      const deload = w === deloadWeek ? 0.85 : 1;
      const blocks = tmpl.slots.map(s => buildBlock(s, t, bw, deload));
      workouts.push({
        name: tmpl.name + ROUTINE_SUFFIX,
        date: d.toISOString(),
        durationMinutes: irnd(48, 78),
        ex: blocks
      });
    }
  }
  // Un entreno ayer para que "esta semana" y el mapa de calor tengan datos.
  const yest = new Date(end.getTime() - DAY); yest.setHours(18, 30, 0, 0);
  if (!workouts.some(w => isoDate(new Date(w.date)) === isoDate(yest))) {
    const tmpl = plan[rot % plan.length];
    workouts.push({
      name: tmpl.name + ROUTINE_SUFFIX, date: yest.toISOString(), durationMinutes: 62,
      ex: tmpl.slots.map(s => buildBlock(s, 1, bwEnd, 1))
    });
  }
  workouts.sort((a, b) => new Date(a.date) - new Date(b.date));

  // Rutinas: una para cada día de la semana (domingo incluido), así
  // cualquier día hay una rutina "de hoy" para probar el entreno.
  // Lunes a sábado rotan Empuje/Jalón/Pierna; el domingo es cuerpo completo
  // con los dos primeros ejercicios de cada día.
  const WEEK = [['monday', 'Lunes'], ['tuesday', 'Martes'], ['wednesday', 'Miércoles'],
    ['thursday', 'Jueves'], ['friday', 'Viernes'], ['saturday', 'Sábado']];
  const routines = WEEK.map(([day, label], i) => {
    const p = plan[i % plan.length];
    return { name: `${label} · ${p.name}${ROUTINE_SUFFIX}`, day, tmpl: p.name, ex: p.slots.map(s => s.ex) };
  });
  const full = [];
  plan.forEach(p => p.slots.slice(0, 2).forEach(s => { if (!full.includes(s.ex)) full.push(s.ex); }));
  routines.push({ name: `Domingo · Cuerpo completo${ROUTINE_SUFFIX}`, day: 'sunday', tmpl: 'Cuerpo completo', ex: full });

  // Apnea: récords que mejoran y algunas tablas.
  const apneaRecords = [], apneaSessions = [];
  const stamp = Date.now().toString(36);   // ids nuevos cada vez (los borrados quedan en la lista de borrados)
  let pb = 95;
  for (let w = 0; w < WEEKS; w += 2) {
    const d = new Date(start.getTime() + w * 7 * DAY + 2 * DAY); d.setHours(7, 0, 0, 0);
    if (d >= end) break;
    pb = Math.round(pb + rnd(2, 8));
    apneaRecords.push({ id: APNEA_PREFIX + stamp + '_r' + w, date: d.toISOString(), sec: pb, contraction: Math.round(pb * rnd(0.55, 0.7)), manual: false });
    for (const [k, type] of [[4, 'co2'], [5, 'o2']]) {
      const ds = new Date(d.getTime() + k * DAY);
      if (ds >= end) continue;
      const rounds = Array.from({ length: 8 }, (_, i) => {
        const hold = type === 'co2' ? Math.round(pb * 0.5) : Math.round(pb * (0.4 + i * 0.05));
        const breathe = type === 'co2' ? Math.max(15, 120 - i * 15) : 120;
        const full = i < 7 || Math.random() < 0.6;
        return { breathe, hold, held: full ? hold : Math.round(hold * 0.8), full };
      });
      apneaSessions.push({
        id: APNEA_PREFIX + stamp + '_' + type + w, date: ds.toISOString(), type, pb,
        rounds, completed: rounds.every(r => r.full), stopped: false
      });
    }
  }

  return { bodyweight, measurements, workouts, routines, apneaRecords, apneaSessions, start, end };
}

function buildBlock(slot, t, bw, deload) {
  const ex = slot.ex;
  const std = slot.std;
  const type = ex.type || 'weight';
  const sets = [];
  // De ~0,72 a ~1,02 del nivel intermedio, por el nivel propio del ejercicio.
  const progress = (0.72 + 0.3 * t) * deload * (slot.factor || 1);
  const [rLo, rHi] = slot.reps;

  if (type === 'time') {
    for (let i = 0; i < slot.sets; i++) sets.push({ w: 0, reps: 0, duration_sec: Math.round((30 + 40 * t) / 5) * 5, distance_km: null, note: '', kind: 'normal' });
    return blockOf(ex, sets);
  }

  // Carga de trabajo (kg anotados) a partir del estándar del ejercicio.
  let work = 0;
  if (std && !std.bw) {
    const reps = (rLo + rHi) / 2;
    const e1rm = std.r * bw * progress;
    work = e1rm / (1 + reps / 30);
  } else if (!std) {
    work = 20 * progress;
  }
  const step = work < 20 ? 1 : 2.5;
  const isBw = std?.bw || type === 'reps';

  if (slot.warm && !isBw && work > 20) {
    sets.push({ w: round(work * 0.5, step), reps: 10, kind: 'warmup' });
  }
  for (let i = 0; i < slot.sets; i++) {
    const last = i === slot.sets - 1;
    let reps = irnd(rLo, rHi) - (last ? irnd(0, 2) : 0);
    if (isBw) reps = Math.max(3, Math.round((rLo + rHi) / 2 * (0.7 + 0.5 * t) * (slot.factor || 1)) - Math.floor(i / 2));
    reps = Math.max(1, reps);
    const w = isBw ? 0 : round(work, step);
    const kind = last && slot.finisher && Math.random() < 0.6 ? slot.finisher : 'normal';
    sets.push({ w, reps, kind });
    if (kind === 'drop' && !isBw) sets.push({ w: round(w * 0.7, step), reps: reps + irnd(2, 4), kind: 'drop' });
  }
  return blockOf(ex, sets.map(s => ({ duration_sec: null, distance_km: null, note: '', kind: 'normal', ...s })));
}

function blockOf(ex, sets) {
  return {
    exercise_id: ex.id, name: ex.name, muscle_group: ex.muscle_group || '',
    radar_group: ex.radar_group || null, type: ex.type || 'weight', sets
  };
}

// ---------------------------------------------------------
// Estado
// ---------------------------------------------------------
export function testDataInfo() {
  const td = state.settings.testData;
  const workouts = (state.db.workouts || []).filter(w => w.notes === TEST_MARK || (td?.workouts || []).some(id => String(id) === String(w.id)));
  return {
    exists: !!(td && td.createdAt) || workouts.length > 0,
    createdAt: td?.createdAt || null,
    workouts: workouts.length,
    bodyweight: (state.db.bodyweight || []).filter(b => b.note === TEST_MARK).length
  };
}

// ---------------------------------------------------------
// Guardar
// ---------------------------------------------------------
export async function loadTestData(onProgress = () => {}) {
  if (USE_SUPABASE && (state.offlineData || !navigator.onLine)) {
    throw new Error('Hace falta conexión para cargar los datos de prueba.');
  }
  const data = buildTestData();
  const td = { createdAt: new Date().toISOString(), workouts: [], bodyweight: [], measurements: [], routines: [], apnea: [], profileFields: [], goalFields: [] };

  // Fechas que ya tienen peso o medidas: no se pisan.
  const bwTaken = new Set((state.db.bodyweight || []).map(b => String(b.date).slice(0, 10)));
  const mTaken = new Set((state.db.body_measurements || []).map(m => String(m.date).slice(0, 10)));
  data.bodyweight = data.bodyweight.filter(b => !bwTaken.has(b.date));
  data.measurements = data.measurements.filter(m => !mTaken.has(m.date));

  // Perfil y meta: solo se llenan los campos vacíos.
  const profilePatch = {};
  const p = state.db.userProfile || {};
  if (!p.sex) profilePatch.sex = 'm';
  if (!p.height_cm) profilePatch.height_cm = 176;
  if (!p.birthdate) profilePatch.birthdate = '1998-06-15';
  if (!p.activity_level) profilePatch.activity_level = 'moderate';
  if (!p.goal) profilePatch.goal = 'recomp';
  td.profileFields = Object.keys(profilePatch);
  const g = state.db.userGoals || {};
  const goalPatch = {};
  if (g.target_weight_kg == null) goalPatch.target_weight_kg = 76;
  if (g.target_body_fat_pct == null) goalPatch.target_body_fat_pct = 14;
  td.goalFields = Object.keys(goalPatch);

  // Guardar la lista desde el inicio: si algo falla a la mitad, "Borrar"
  // igual encuentra lo creado (además de las marcas en las filas).
  state.settings.testData = td;

  if (USE_SUPABASE) await saveRemote(data, td, profilePatch, goalPatch, onProgress);
  else saveLocalMode(data, td, profilePatch, goalPatch);

  // Plan por ciclos en la primera rutina de Pierna (o la primera), con
  // referencias sacadas de los pesos generados.
  const legsIdx = Math.max(0, data.routines.findIndex(r => r.tmpl === 'Pierna'));
  const legs = td.routines[legsIdx] ?? null;
  if (legs != null) {
    const routine = data.routines[legsIdx];
    const refs = {};
    routine.ex.forEach(ex => {
      for (let i = data.workouts.length - 1; i >= 0; i--) {
        const b = data.workouts[i].ex.find(x => x.exercise_id === ex.id);
        if (b) {
          const top = Math.max(...b.sets.filter(s => s.kind !== 'warmup').map(s => s.w || 0));
          if (top > 0) refs[ex.name.toLowerCase()] = top;
          break;
        }
      }
    });
    const plans = state.settings.routinePlans || (state.settings.routinePlans = {});
    plans[String(legs)] = {
      enabled: true,
      startDate: isoDate(new Date(Date.now() - 20 * DAY)),
      cycleDays: 15,
      phases: [
        { sets: 3, reps: '12', pct: '65' },
        { sets: 4, reps: '10', pct: '70' },
        { sets: 4, reps: '8', pct: '75' },
        { sets: 5, reps: '5', pct: '82,5' }
      ],
      refs
    };
  }

  // Apnea (va dentro de los ajustes).
  onProgress('Apnea…');
  const ap = getApnea();
  ap.records.push(...data.apneaRecords);
  ap.sessions.push(...data.apneaSessions);
  td.apnea = [...data.apneaRecords, ...data.apneaSessions].map(x => x.id);
  await saveApnea(ap);   // también guarda todos los ajustes (testData y planes)

  saveLocalSettings();
  return {
    workouts: td.workouts.length, bodyweight: td.bodyweight.length,
    measurements: td.measurements.length, routines: td.routines.length,
    apnea: td.apnea.length
  };
}

async function saveRemote(data, td, profilePatch, goalPatch, onProgress) {
  const { supabase, upsertUserSettings } = await import('../../supabase-client.js');
  const { data: { session } } = await supabase.auth.getSession();
  const uid = session?.user?.id;
  if (!uid) throw new Error('Sin sesión: vuelve a entrar.');
  const saveTd = () => upsertUserSettings(state.settings).catch(e => console.warn(e));
  await saveTd();

  // Rutinas
  onProgress('Rutinas…');
  for (let i = 0; i < data.routines.length; i++) {
    const r = data.routines[i];
    const { data: row, error } = await supabase.from('routines')
      .insert({ user_id: uid, name: r.name, scheduled_day: r.day || null }).select('id').single();
    if (error) throw error;
    td.routines.push(row.id);
    const links = r.ex.map((ex, j) => ({ routine_id: row.id, exercise_id: ex.id, position: j + 1 }));
    if (links.length) {
      const { error: e2 } = await supabase.from('routine_exercises').insert(links);
      if (e2) throw e2;
    }
  }
  await saveTd();

  // Entrenos
  onProgress('Entrenos…');
  const base = data.workouts.map(w => ({
    user_id: uid, name: w.name, workout_type: 'strength', performed_at: w.date,
    duration_minutes: w.durationMinutes, notes: TEST_MARK
  }));
  let res = await supabase.from('workouts').insert(base).select('id, performed_at');
  if (res.error && /duration_minutes/.test(res.error.message || '')) {
    res = await supabase.from('workouts').insert(base.map(({ duration_minutes, ...b }) => b)).select('id, performed_at');
  }
  if (res.error) throw res.error;
  const idByTime = new Map(res.data.map(r => [new Date(r.performed_at).getTime(), r.id]));
  td.workouts = res.data.map(r => r.id);
  await saveTd();

  const rows = [];
  data.workouts.forEach(w => {
    const wid = idByTime.get(new Date(w.date).getTime());
    if (!wid) return;
    w.ex.forEach(b => b.sets.forEach((s, i) => rows.push({
      workout_id: wid, exercise_id: b.exercise_id, set_number: i + 1,
      weight_kg: s.w || null, reps: s.reps || null,
      duration_sec: s.duration_sec ?? null, distance_km: s.distance_km ?? null,
      note: encodeSetNote(s.kind, s.note)
    })));
  });
  for (let i = 0; i < rows.length; i += 500) {
    onProgress(`Series ${Math.min(i + 500, rows.length)}/${rows.length}…`);
    const { error } = await supabase.from('workout_sets').insert(rows.slice(i, i + 500));
    if (error) throw error;
  }

  // Peso corporal
  onProgress('Peso corporal…');
  if (data.bodyweight.length) {
    const { data: bw, error } = await supabase.from('bodyweight_logs').insert(data.bodyweight.map(b => ({
      user_id: uid, weight_kg: b.weight, body_fat_pct: b.body_fat_pct, measured_at: b.date, note: TEST_MARK
    }))).select('id');
    if (error) throw error;
    td.bodyweight = bw.map(r => r.id);
  }

  // Medidas
  onProgress('Medidas…');
  if (data.measurements.length) {
    const { data: ms, error } = await supabase.from('body_measurements').insert(data.measurements.map(m => {
      const { date, ...rest } = m;
      return { user_id: uid, measured_at: date, ...rest, notes: TEST_MARK };
    })).select('id');
    if (error) throw error;
    td.measurements = ms.map(r => r.id);
  }
  await saveTd();

  // Perfil y meta
  if (td.profileFields.length) {
    const p = { ...(state.db.userProfile || {}), ...profilePatch };
    const { error } = await supabase.from('user_profile').upsert({
      user_id: uid, sex: p.sex, birthdate: p.birthdate, height_cm: p.height_cm,
      activity_level: p.activity_level, goal: p.goal, updated_at: new Date().toISOString()
    });
    if (error) console.warn(error);
  }
  if (td.goalFields.length) {
    const g = { ...(state.db.userGoals || {}), ...goalPatch };
    const { error } = await supabase.from('user_goals').upsert({
      user_id: uid, target_weight_kg: g.target_weight_kg, target_body_fat_pct: g.target_body_fat_pct,
      updated_at: new Date().toISOString()
    });
    if (error) console.warn(error);
  }
}

function saveLocalMode(data, td, profilePatch, goalPatch) {
  let id = Date.now();
  data.routines.forEach((r, i) => {
    const rid = id++;
    state.db.routines.push({ id: rid, name: r.name, ex: r.ex, scheduled_day: r.day || null });
    td.routines.push(rid);
  });
  data.workouts.forEach(w => {
    const wid = id++;
    state.db.workouts.push({ id: wid, name: w.name, date: w.date, type: 'strength', notes: TEST_MARK, ex: w.ex });
    td.workouts.push(wid);
  });
  state.db.workouts.sort((a, b) => new Date(b.date) - new Date(a.date));
  data.bodyweight.forEach(b => {
    const bid = id++;
    state.db.bodyweight.push({ id: bid, weight: b.weight, body_fat_pct: b.body_fat_pct, date: b.date, note: TEST_MARK });
    td.bodyweight.push(bid);
  });
  data.measurements.forEach(m => {
    const mid = id++;
    state.db.body_measurements.push({ id: mid, ...m, notes: TEST_MARK });
    td.measurements.push(mid);
  });
  state.db.userProfile = { ...(state.db.userProfile || {}), ...profilePatch };
  state.db.userGoals = { ...(state.db.userGoals || {}), ...goalPatch };
  saveLocal();
}

// ---------------------------------------------------------
// Borrar solo lo de prueba
// ---------------------------------------------------------
export async function clearTestData(onProgress = () => {}) {
  if (USE_SUPABASE && (state.offlineData || !navigator.onLine)) {
    throw new Error('Hace falta conexión para borrar los datos de prueba.');
  }
  const td = state.settings.testData || {};
  const ids = k => (td[k] || []).map(String);
  const isTestRoutine = r => ids('routines').includes(String(r.id)) || String(r.name).endsWith(ROUTINE_SUFFIX);
  const routineIds = (state.db.routines || []).filter(isTestRoutine).map(r => r.id);
  const allRoutineIds = [...new Set([...ids('routines'), ...routineIds.map(String)])];
  const count = { workouts: 0, bodyweight: 0, measurements: 0, routines: allRoutineIds.length };

  if (USE_SUPABASE) {
    const { supabase } = await import('../../supabase-client.js');
    const { data: { session } } = await supabase.auth.getSession();
    const uid = session?.user?.id;
    if (!uid) throw new Error('Sin sesión: vuelve a entrar.');

    const delIds = async (table, list) => {
      for (let i = 0; i < list.length; i += 200) {
        const { error } = await supabase.from(table).delete().eq('user_id', uid).in('id', list.slice(i, i + 200));
        if (error) throw error;
      }
    };
    onProgress('Entrenos…');
    await delIds('workouts', ids('workouts'));
    let r = await supabase.from('workouts').delete().eq('user_id', uid).eq('notes', TEST_MARK).select('id');
    if (r.error) throw r.error;
    count.workouts = new Set([...ids('workouts'), ...(r.data || []).map(x => String(x.id))]).size;

    onProgress('Peso y medidas…');
    await delIds('bodyweight_logs', ids('bodyweight'));
    r = await supabase.from('bodyweight_logs').delete().eq('user_id', uid).eq('note', TEST_MARK);
    if (r.error) throw r.error;
    await delIds('body_measurements', ids('measurements'));
    r = await supabase.from('body_measurements').delete().eq('user_id', uid).eq('notes', TEST_MARK);
    if (r.error) throw r.error;
    count.bodyweight = ids('bodyweight').length;
    count.measurements = ids('measurements').length;

    onProgress('Rutinas…');
    await delIds('routines', allRoutineIds);

    if (td.profileFields?.length) {
      const p = { ...(state.db.userProfile || {}) };
      td.profileFields.forEach(f => { p[f] = null; });
      const { error } = await supabase.from('user_profile').upsert({
        user_id: uid, sex: p.sex, birthdate: p.birthdate, height_cm: p.height_cm,
        activity_level: p.activity_level, goal: p.goal, updated_at: new Date().toISOString()
      });
      if (error) console.warn(error);
    }
    if (td.goalFields?.length) {
      const g = { ...(state.db.userGoals || {}) };
      td.goalFields.forEach(f => { g[f] = null; });
      const { error } = await supabase.from('user_goals').upsert({
        user_id: uid, target_weight_kg: g.target_weight_kg, target_body_fat_pct: g.target_body_fat_pct,
        updated_at: new Date().toISOString()
      });
      if (error) console.warn(error);
    }
  } else {
    const wIds = new Set(ids('workouts'));
    const before = state.db.workouts.length;
    state.db.workouts = state.db.workouts.filter(w => !wIds.has(String(w.id)) && w.notes !== TEST_MARK);
    count.workouts = before - state.db.workouts.length;
    const b0 = state.db.bodyweight.length;
    state.db.bodyweight = state.db.bodyweight.filter(b => b.note !== TEST_MARK && !ids('bodyweight').includes(String(b.id)));
    count.bodyweight = b0 - state.db.bodyweight.length;
    const m0 = state.db.body_measurements.length;
    state.db.body_measurements = state.db.body_measurements.filter(m => m.notes !== TEST_MARK && !ids('measurements').includes(String(m.id)));
    count.measurements = m0 - state.db.body_measurements.length;
    state.db.routines = state.db.routines.filter(r => !allRoutineIds.includes(String(r.id)));
    (td.profileFields || []).forEach(f => { if (state.db.userProfile) state.db.userProfile[f] = null; });
    (td.goalFields || []).forEach(f => { if (state.db.userGoals) state.db.userGoals[f] = null; });
    saveLocal();
  }

  // Planes de las rutinas borradas
  const plans = state.settings.routinePlans || {};
  allRoutineIds.forEach(id => { delete plans[String(id)]; delete state.settings.routineSets?.[String(id)]; });

  // Apnea
  onProgress('Apnea…');
  const ap = getApnea();
  const gone = [...ap.records, ...ap.sessions].filter(x => String(x.id).startsWith(APNEA_PREFIX)).map(x => x.id);
  ap.records = ap.records.filter(x => !String(x.id).startsWith(APNEA_PREFIX));
  ap.sessions = ap.sessions.filter(x => !String(x.id).startsWith(APNEA_PREFIX));
  ap.deleted = [...ap.deleted, ...gone].slice(-400);
  count.apnea = gone.length;

  delete state.settings.testData;
  await saveApnea(ap);   // guarda también los ajustes sin testData
  saveLocalSettings();
  return count;
}
