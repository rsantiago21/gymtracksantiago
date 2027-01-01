// supabase-client.js
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { SUPABASE_URL, SUPABASE_ANON_KEY } from './config.js';
import { decodeSetNote, encodeSetNote } from './js/core/set-kind.js';

export const supabase = createClient(SUPABASE_URL, SUPABASE_ANON_KEY);

// ---------- Auth ----------
export async function signUp(email, password, displayName) {
  const { data, error } = await supabase.auth.signUp({
    email, password,
    options: { data: { display_name: displayName } }
  });
  if (error) throw error;
  return data;
}
export async function signIn(email, password) {
  const { data, error } = await supabase.auth.signInWithPassword({ email, password });
  if (error) throw error;
  return data;
}
export async function signOut() { await supabase.auth.signOut(); }
export async function getSession() {
  const { data } = await supabase.auth.getSession();
  return data.session;
}
// Quién está escribiendo. Antes se le preguntaba a la red (getUser) y, si la sesión
// se había cerrado en otro aparato o vencido, daba "Cannot read properties of null".
// getSession usa la guardada y la renueva si hace falta. Si no hay, lo dice claro:
// code 'NO_SESSION' = hay que entrar otra vez.
export async function needUser() {
  let session = null;
  try { ({ data: { session } } = await supabase.auth.getSession()); } catch {}
  if (session?.user) return session.user;
  // Sigue guardada pero no se pudo renovar: es la conexión, no la sesión.
  if (getStoredUser()) throw new Error('No pude conectar con tu cuenta. Revisá la señal y probá otra vez.');
  throw noSession();
}
function noSession() {
  return Object.assign(new Error('Tu sesión se cerró en este navegador. Iniciá sesión otra vez.'), { code: 'NO_SESSION' });
}
// Errores de la base que en realidad son una sesión vencida.
function dbError(e) { return ['PGRST301', 'PGRST303'].includes(e?.code) || /jwt expired/i.test(e?.message || '') ? noSession() : e; }

// Usuario guardado en el teléfono por Supabase, sin pedir nada a la red.
// Sirve para abrir la app sin señal aunque el token haya vencido: Supabase
// lo renueva solo cuando vuelve la conexión. Si cerraste sesión, ya no está.
export function getStoredUser() {
  try {
    const ref = new URL(SUPABASE_URL).hostname.split('.')[0];
    const key = `sb-${ref}-auth-token`;
    const raw = JSON.parse(localStorage.getItem(key) || 'null');
    const user = raw?.user || raw?.currentSession?.user ||
      JSON.parse(localStorage.getItem(key + '-user') || 'null')?.user || null;
    return user?.id ? { id: user.id, email: user.email, user_metadata: user.user_metadata || {} } : null;
  } catch { return null; }
}
export function onAuthChange(cb) {
  return supabase.auth.onAuthStateChange((evt, session) => cb(session, evt));
}

// ---------- Lectura completa por partes ----------
// Supabase entrega como máximo 1000 filas por consulta. Se piden partes hasta
// tenerlas todas. El orden debe ser único (terminar en una clave) para que
// ninguna fila se repita ni se salte entre una parte y la siguiente.
const PAGE_SIZE = 1000;
async function fetchRows(table, orders) {
  const rows = [];
  while (true) {
    let q = supabase.from(table).select('*', { count: 'exact' });
    for (const [col, opts] of orders) q = q.order(col, opts);
    const { data, error, count } = await q.range(rows.length, rows.length + PAGE_SIZE - 1);
    if (error) return { data: null, error };
    rows.push(...data);
    if (!data.length || rows.length >= count) return { data: rows, error: null };
  }
}

// ---------- Fetch maestro ----------
export async function fetchAll() {
 const [ex, rt, rte, wk, wks, bw, bm, prof, goals, settings, an, mt, au] = await Promise.all([
  fetchRows('exercises', [['name'], ['id']]),
  fetchRows('routines', [['created_at'], ['id']]),
  fetchRows('routine_exercises', [['position'], ['routine_id'], ['exercise_id']]),
  fetchRows('workouts', [['performed_at', { ascending: false }], ['id']]),
  fetchRows('workout_sets', [['set_number'], ['id']]),
  fetchRows('bodyweight_logs', [['measured_at'], ['id']]),
  fetchRows('body_measurements', [['measured_at'], ['id']]),
  supabase.from('user_profile').select('*').maybeSingle(),
  supabase.from('user_goals').select('*').maybeSingle(),
  supabase.from('user_settings').select('settings').maybeSingle(),
  fetchRows('exercise_anatomy', [['id']]),
  fetchRows('exercise_meta', [['exercise_id']]),
  supabase.from('admin_users').select('*')
]);
for (const r of [ex, rt, rte, wk, wks, bw, bm, an, mt, au]) if (r.error) throw r.error;
  if (prof.error && prof.error.code !== 'PGRST116') throw prof.error;
  if (goals.error && goals.error.code !== 'PGRST116') throw goals.error;
  if (settings.error && settings.error.code !== 'PGRST116') throw settings.error;

  const exercises = ex.data.map(e => ({
    id: e.id,
    user_id: e.user_id,
    name: e.name,
    muscle_group: e.muscle_group || '',
    radar_group: e.radar_group || null,
    type: e.type || 'weight',
    notes: e.notes || ''
  }));
  const exById = Object.fromEntries(exercises.map(e => [e.id, e]));

  const routines = rt.data.map(r => ({
    id: r.id,
    name: r.name,
    scheduled_day: r.scheduled_day || null,
    ex: rte.data.filter(x => x.routine_id === r.id)
                .sort((a,b) => a.position - b.position)
                .map(x => exById[x.exercise_id])
                .filter(Boolean)
  }));

  const workouts = wk.data.map(w => ({
    id: w.id,
    name: w.name,
    date: w.performed_at,
    type: w.workout_type || 'strength',
    notes: w.notes || '',
    ex: []
  }));
  const wkById = Object.fromEntries(workouts.map(w => [w.id, w]));

  wks.data.forEach(s => {
    const w = wkById[s.workout_id];
    if (!w) return;
    // Series de un ejercicio que ya no existe (borrado antes de este arreglo):
    // se muestran como "Ejercicio eliminado" en vez de desaparecer del historial.
    const exercise = exById[s.exercise_id] || {
      id: null, name: 'Ejercicio eliminado', muscle_group: '', radar_group: null, type: 'weight'
    };
    let block = w.ex.find(b => b.exercise_id === exercise.id);
    if (!block) {
      block = {
        exercise_id: exercise.id,
        name: exercise.name,
        muscle_group: exercise.muscle_group,
        radar_group: exercise.radar_group,
        type: exercise.type,
        sets: []
      };
      w.ex.push(block);
    }
    block.sets.push({
      id: s.id,
      w: +s.weight_kg || 0,
      reps: s.reps || 0,
      duration_sec: s.duration_sec ?? null,
      distance_km: s.distance_km != null ? +s.distance_km : null,
      // El tipo de serie viaja como etiqueta al inicio de la nota.
      ...decodeSetNote(s.note)
    });
  });

  const bodyweight = bw.data.map(b => ({
    id: b.id,
    weight: +b.weight_kg,
    body_fat_pct: b.body_fat_pct != null ? +b.body_fat_pct : null,
    date: b.measured_at,
    note: b.note || ''
  }));

  const bodyMeasurements = bm.data.map(m => ({
    id: m.id,
    date: m.measured_at,
    neck: numOrNull(m.neck), shoulders: numOrNull(m.shoulders),
    chest: numOrNull(m.chest), abdomen: numOrNull(m.abdomen),
    waist: numOrNull(m.waist), hips: numOrNull(m.hips),
    biceps_l: numOrNull(m.biceps_l), biceps_r: numOrNull(m.biceps_r),
    forearm_l: numOrNull(m.forearm_l), forearm_r: numOrNull(m.forearm_r),
    thigh_l: numOrNull(m.thigh_l), thigh_r: numOrNull(m.thigh_r),
    calf_l: numOrNull(m.calf_l), calf_r: numOrNull(m.calf_r),
    notes: m.notes || ''
  }));

  const exerciseAnatomy = an.data.map(row => ({
    exercise_id: row.exercise_id,
    muscle_text: row.muscle_text,
    zone_id: row.zone_id,
    role: row.role,
    estimate_percent: +row.estimate_percent
  }));

  const exerciseMeta = mt.data.map(row => ({
    exercise_id: row.exercise_id,
    movement_pattern: row.movement_pattern || '',
    equipment: row.equipment || '',
    focus: row.focus || ''
  }));

  const userProfile = prof.data ? {
    sex: prof.data.sex || null,
    birthdate: prof.data.birthdate || null,
    height_cm: prof.data.height_cm != null ? +prof.data.height_cm : null,
    activity_level: prof.data.activity_level || null,
    goal: prof.data.goal || null
  } : {
    sex: null, birthdate: null, height_cm: null, activity_level: null, goal: null
  };

  const userGoals = goals.data ? {
    target_weight_kg: goals.data.target_weight_kg != null ? +goals.data.target_weight_kg : null,
    target_body_fat_pct: goals.data.target_body_fat_pct != null ? +goals.data.target_body_fat_pct : null
  } : { target_weight_kg: null, target_body_fat_pct: null };

  const userSettings = settings.data?.settings || {};

  const adminUsers = (au.data || []).map(row => ({
  user_id: row.user_id,
  created_at: row.created_at
      }));
  return {
  exercises, routines, workouts, bodyweight, bodyMeasurements,
  exerciseAnatomy, exerciseMeta, adminUsers,
  userProfile, userGoals, userSettings
};
}

function numOrNull(v) { return v != null ? +v : null; }

// ---------- User Settings ----------
export async function upsertUserSettings(settings) {
  const user = await needUser();
  const { error } = await supabase.from('user_settings').upsert({
    user_id: user.id,
    settings,
    updated_at: new Date().toISOString()
  });
  if (error) throw error;
}

// ---------- User Profile ----------
export async function upsertUserProfile(profile) {
  const user = await needUser();
  const { error } = await supabase.from('user_profile').upsert({
    user_id: user.id,
    sex: profile.sex,
    birthdate: profile.birthdate,
    height_cm: profile.height_cm,
    activity_level: profile.activity_level,
    goal: profile.goal,
    updated_at: new Date().toISOString()
  });
  if (error) throw error;
}

// ---------- Exercises ----------
export async function addExercise({ name, muscle_group, radar_group, type, notes }) {
  const user = await needUser();
  const { data, error } = await supabase.from('exercises')
    .insert({ user_id: user.id, name, muscle_group, radar_group, type, notes })
    .select().single();
  if (error) throw error;
  return data;
}
export async function updateExercise(id, patch) {
  const { error } = await supabase.from('exercises').update(patch).eq('id', id);
  if (error) throw error;
}
export async function deleteExercise(id) {
  const { error } = await supabase.from('exercises').delete().eq('id', id);
  if (error) throw error;
}
export async function removeExerciseFromRoutines(exerciseId) {
  const { error } = await supabase.from('routine_exercises').delete().eq('exercise_id', exerciseId);
  if (error) throw error;
}

// ---------- Exercise Anatomy ----------
export async function setExerciseAnatomy(exerciseId, rows) {
  const { error: e1 } = await supabase
    .from('exercise_anatomy')
    .delete()
    .eq('exercise_id', exerciseId);
  if (e1) throw e1;
  if (!rows.length) return;
  const payload = rows.map(r => ({
    exercise_id: exerciseId,
    muscle_text: r.muscle_text,
    zone_id: r.zone_id,
    role: r.role,
    estimate_percent: r.estimate_percent
  }));
  const { error: e2 } = await supabase.from('exercise_anatomy').insert(payload);
  if (e2) throw e2;
}

// ---------- Exercise Meta ----------
export async function setExerciseMeta(exerciseId, meta) {
  const { error } = await supabase
    .from('exercise_meta')
    .upsert({
      exercise_id: exerciseId,
      movement_pattern: meta.movement_pattern || null,
      equipment: meta.equipment || null,
      focus: meta.focus || null
    }, { onConflict: 'exercise_id' });
  if (error) throw error;
}

// ---------- Clonar ejercicio global ----------
export async function cloneExerciseFromGlobal(globalExerciseId, patch = {}) {
  const user = await needUser();

  const { data: src, error: e1 } = await supabase
    .from('exercises')
    .select('*')
    .eq('id', globalExerciseId)
    .single();
  if (e1) throw e1;

  const { data: created, error: e2 } = await supabase
    .from('exercises')
    .insert({
      user_id: user.id,
      name: patch.name ?? src.name,
      muscle_group: patch.muscle_group ?? src.muscle_group,
      radar_group: patch.radar_group ?? src.radar_group,
      type: patch.type ?? src.type,
      notes: patch.notes ?? src.notes
    })
    .select()
    .single();
  if (e2) throw e2;

  const { data: anatomy } = await supabase
    .from('exercise_anatomy')
    .select('*')
    .eq('exercise_id', globalExerciseId);

  if (anatomy?.length) {
    const rows = anatomy.map(a => ({
      exercise_id: created.id,
      muscle_text: a.muscle_text,
      zone_id: a.zone_id,
      role: a.role,
      estimate_percent: a.estimate_percent
    }));
    await supabase.from('exercise_anatomy').insert(rows);
  }

  const { data: meta } = await supabase
    .from('exercise_meta')
    .select('*')
    .eq('exercise_id', globalExerciseId)
    .maybeSingle();

  if (meta) {
    await supabase.from('exercise_meta').insert({
      exercise_id: created.id,
      movement_pattern: meta.movement_pattern,
      equipment: meta.equipment,
      focus: meta.focus
    });
  }

  return created;
}

// ---------- Routines ----------
export async function addRoutine(name, exerciseNames, allExercises, scheduledDay = null) {
  const user = await needUser();
  const { data: routine, error: e1 } = await supabase.from('routines')
    .insert({ user_id: user.id, name, scheduled_day: scheduledDay })
    .select().single();
  if (e1) throw e1;

  const links = exerciseNames.map((n, i) => {
    const ex = allExercises.find(e => e.name.toLowerCase() === n.toLowerCase());
    return ex ? { routine_id: routine.id, exercise_id: ex.id, position: i + 1 } : null;
  }).filter(Boolean);

  if (links.length) {
    const { error: e2 } = await supabase.from('routine_exercises').insert(links);
    if (e2) throw e2;
  }
  return routine;
}

// ---------- Cargar un plan: todo de una vez ----------
// Cada llamada agrega todas sus filas o ninguna. Devuelven { nombre: id }.
export async function addExercises(rows) {
  const user = await needUser();
  const { data, error } = await supabase.from('exercises')
    .insert(rows.map(r => ({ user_id: user.id, ...r }))).select('id,name');
  if (error) throw dbError(error);
  return Object.fromEntries(data.map(e => [e.name, e.id]));
}
export async function addAnatomy(rows) {
  const { error } = await supabase.from('exercise_anatomy').insert(rows);
  if (error) throw dbError(error);
}
export async function addMeta(rows) {
  const { error } = await supabase.from('exercise_meta').upsert(rows, { onConflict: 'exercise_id' });
  if (error) throw dbError(error);
}
export async function addRoutines(rows) {
  const user = await needUser();
  const { data, error } = await supabase.from('routines')
    .insert(rows.map(r => ({ user_id: user.id, ...r }))).select('id,name');
  if (error) throw dbError(error);
  return Object.fromEntries(data.map(r => [r.name, r.id]));
}
// links: [{ routine_id, exercise_id, position }]
export async function addRoutineLinks(links) {
  const { error } = await supabase.from('routine_exercises').insert(links);
  if (error) throw dbError(error);
}
export async function deleteRows(table, ids) {
  if (!ids.length) return;
  const { error } = await supabase.from(table).delete().in('id', ids);
  if (error) throw error;
}

export async function updateRoutine(id, name, exerciseNames, allExercises, scheduledDay = null) {
  const { error: e1 } = await supabase.from('routines')
    .update({ name, scheduled_day: scheduledDay })
    .eq('id', id);
  if (e1) throw e1;

  const { error: e2 } = await supabase.from('routine_exercises')
    .delete()
    .eq('routine_id', id);
  if (e2) throw e2;

  const links = exerciseNames.map((n, i) => {
    const ex = allExercises.find(e => e.name.toLowerCase() === n.toLowerCase());
    return ex ? { routine_id: id, exercise_id: ex.id, position: i + 1 } : null;
  }).filter(Boolean);

  if (links.length) {
    const { error: e3 } = await supabase.from('routine_exercises').insert(links);
    if (e3) throw e3;
  }
}

export async function setRoutineDays(id, scheduledDay) {
  const { error } = await supabase.from('routines').update({ scheduled_day: scheduledDay }).eq('id', id);
  if (error) throw error;
}

export async function deleteRoutine(id) {
  const { error } = await supabase.from('routines').delete().eq('id', id);
  if (error) throw error;
}

// ---------- Workouts ----------
// Guarda un entreno. Cada bloque trae exercise_id (si lo conoce) y name.
// - Se busca el ejercicio por id primero; por nombre solo como respaldo,
//   prefiriendo el ejercicio propio sobre el global si hay dos con el mismo nombre.
// - Si algún ejercicio no existe, se avisa en vez de perder sus series en silencio.
// - Las notas del ejercicio se guardan en la nota de su primera serie.
// - Si fallan las series, se borra el entreno vacío para no dejar basura.
//
// opts.performedAt: hora fija del entreno. Si viene, antes de insertar se
// busca un entreno tuyo con esa misma hora: si ya está (p. ej. se subió pero
// se cortó la señal antes de la respuesta) no se vuelve a crear, así reintentar
// nunca duplica. Si el entreno quedó sin series, se completan.
export async function saveWorkout(name, exBlocks, allExercises, opts = {}) {
  const { data: { session } } = await supabase.auth.getSession();
  const user = session?.user;
  if (!user) throw new Error('Sin sesión: vuelve a entrar para subir el entreno.');

  const byId = new Map(allExercises.map(e => [String(e.id), e]));
  const byName = (n) => {
    const m = allExercises.filter(e => e.name.toLowerCase() === String(n).toLowerCase());
    return m.find(e => e.user_id != null) || m[0];
  };

  const missing = [];
  const resolved = exBlocks.map(block => {
    const ex = (block.exercise_id != null && byId.get(String(block.exercise_id))) || byName(block.name);
    if (!ex) missing.push(block.name);
    return { block, ex };
  });
  if (missing.length) {
    throw new Error('No encontré estos ejercicios en tu catálogo: ' + missing.join(', ') +
      '. Puede que se hayan renombrado o borrado. Cámbialos en el entreno y vuelve a guardar.');
  }

  const performedAt = opts.performedAt || new Date().toISOString();
  const base = {
    user_id: user.id,
    name,
    workout_type: 'strength',
    performed_at: performedAt
  };
  const duration = Number.isFinite(opts.durationMinutes) && opts.durationMinutes > 0 && opts.durationMinutes < 600
    ? Math.round(opts.durationMinutes) : null;

  let workout = null;
  if (opts.performedAt) {
    const { data: found, error: eF } = await supabase.from('workouts')
      .select('*').eq('user_id', user.id).eq('performed_at', performedAt).limit(1);
    if (eF) throw eF;
    workout = found?.[0] || null;
    if (workout) {
      const { count, error: eC } = await supabase.from('workout_sets')
        .select('id', { count: 'exact', head: true }).eq('workout_id', workout.id);
      if (eC) throw eC;
      if (count > 0) return workout;   // ya estaba completo
    }
  }

  if (!workout) {
    let e1;
    ({ data: workout, error: e1 } = await supabase.from('workouts')
      .insert(duration ? { ...base, duration_minutes: duration } : base)
      .select().single());
    // Si la columna duration_minutes no existe en la base, guardar sin ella.
    if (e1 && duration && /duration_minutes/.test(e1.message || '')) {
      ({ data: workout, error: e1 } = await supabase.from('workouts').insert(base).select().single());
    }
    if (e1) throw e1;
  }

  const rows = [];
  resolved.forEach(({ block, ex }) => {
    const blockNote = (block.notes || '').trim();
    block.sets.forEach((s, i) => {
      rows.push({
        workout_id: workout.id,
        exercise_id: ex.id,
        set_number: i + 1,
        weight_kg: s.w || null,
        reps: s.reps || null,
        duration_sec: s.duration_sec ?? null,
        distance_km: s.distance_km ?? null,
        note: encodeSetNote(s.kind, (i === 0 && blockNote) ? blockNote : s.note)
      });
    });
  });

  if (rows.length) {
    const { error: e2 } = await supabase.from('workout_sets').insert(rows);
    if (e2) {
      // Si fue por falta de señal, el entreno se queda: el reintento
      // (misma hora) lo encuentra y le agrega las series.
      if (!opts.performedAt || !/fetch|network|load failed|timeout/i.test(e2.message || '')) {
        await supabase.from('workouts').delete().eq('id', workout.id);
      }
      throw e2;
    }
  }
  return workout;
}
// Corregir un entreno guardado. before/after: bloques { exercise_id, sets }.
// Toca solo las series que cambiaron: primero corrige, después agrega y al
// final quita. Si se corta la señal, lo que faltó queda como estaba.
export async function updateWorkoutSets(workoutId, before, after) {
  const row = (b, s, i) => ({
    exercise_id: b.exercise_id, set_number: i + 1,
    weight_kg: s.w || null, reps: s.reps || null,
    duration_sec: s.duration_sec ?? null, distance_km: s.distance_km ?? null,
    note: encodeSetNote(s.kind, s.note)
  });
  const old = new Map();
  before.forEach(b => b.sets.forEach((s, i) => old.set(s.id, JSON.stringify(row(b, s, i)))));
  const kept = new Set(), changes = [], adds = [];
  after.forEach(b => b.sets.forEach((s, i) => {
    const r = row(b, s, i);
    if (s.id == null) { adds.push({ workout_id: workoutId, ...r }); return; }
    kept.add(s.id);
    if (old.get(s.id) !== JSON.stringify(r)) changes.push([s.id, r]);
  }));
  const gone = [...old.keys()].filter(id => !kept.has(id));

  for (const [id, r] of changes) {
    const { exercise_id, ...patch } = r;       // el ejercicio no cambia
    const { data, error } = await supabase.from('workout_sets').update(patch).eq('id', id).select('id');
    if (error) throw error;
    if (!data?.length) throw new Error('esta serie ya no está. Cerrá y abrí el historial.');
  }
  if (adds.length) {
    const { error } = await supabase.from('workout_sets').insert(adds);
    if (error) throw error;
  }
  if (gone.length) {
    const { error } = await supabase.from('workout_sets').delete().in('id', gone);
    if (error) throw error;
  }
}
export async function deleteWorkout(id) {
  const { error } = await supabase.from('workouts').delete().eq('id', id);
  if (error) throw error;
}

// ---------- Bodyweight ----------
export async function upsertBodyweight(weight, date, bodyFatPct = null, note = '') {
  const user = await needUser();
  const { data, error } = await supabase
    .from('bodyweight_logs')
    .upsert(
      { user_id: user.id, weight_kg: weight, body_fat_pct: bodyFatPct, measured_at: date, note },
      { onConflict: 'user_id,measured_at' }
    )
    .select().single();
  if (error) throw error;
  return data;
}
export async function deleteBodyweight(id) {
  const { error } = await supabase.from('bodyweight_logs').delete().eq('id', id);
  if (error) throw error;
}

// ---------- Body measurements ----------
export async function upsertMeasurement(date, patch) {
  const user = await needUser();
  const row = {
    user_id: user.id,
    measured_at: date,
    neck: patch.neck, shoulders: patch.shoulders,
    chest: patch.chest, abdomen: patch.abdomen,
    waist: patch.waist, hips: patch.hips,
    biceps_l: patch.biceps_l, biceps_r: patch.biceps_r,
    forearm_l: patch.forearm_l, forearm_r: patch.forearm_r,
    thigh_l: patch.thigh_l, thigh_r: patch.thigh_r,
    calf_l: patch.calf_l, calf_r: patch.calf_r,
    notes: patch.notes || null
  };
  const { data, error } = await supabase
    .from('body_measurements')
    .upsert(row, { onConflict: 'user_id,measured_at' })
    .select().single();
  if (error) throw error;
  return data;
}
export async function deleteMeasurement(id) {
  const { error } = await supabase.from('body_measurements').delete().eq('id', id);
  if (error) throw error;
}

// ---------- Goals ----------
export async function upsertGoals(targetWeight, targetBodyFat) {
  const user = await needUser();
  const { error } = await supabase.from('user_goals').upsert({
    user_id: user.id,
    target_weight_kg: targetWeight,
    target_body_fat_pct: targetBodyFat,
    updated_at: new Date().toISOString()
  });
  if (error) throw error;
}

// ---------- Último desempeño ----------
export function lastPerformanceFor(exerciseName, workouts) {
  for (const w of workouts) {
    const block = w.ex.find(e => e.name.toLowerCase() === exerciseName.toLowerCase());
    if (block && block.sets.length) return block.sets;
  }
  return null;
}

