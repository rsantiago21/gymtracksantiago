// supabase-client.js
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { SUPABASE_URL, SUPABASE_ANON_KEY } from './config.js';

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
export function onAuthChange(cb) {
  return supabase.auth.onAuthStateChange((_evt, session) => cb(session));
}

// ---------- Fetch maestro ----------
export async function fetchAll() {
  const [ex, rt, rte, wk, wks, bw, goals, settings] = await Promise.all([
    supabase.from('exercises').select('*').order('name'),
    supabase.from('routines').select('*').order('created_at'),
    supabase.from('routine_exercises').select('*').order('position'),
    supabase.from('workouts').select('*').order('performed_at', { ascending: false }),
    supabase.from('workout_sets').select('*').order('set_number'),
    supabase.from('bodyweight_logs').select('*').order('measured_at'),
    supabase.from('user_goals').select('*').maybeSingle(),
    supabase.from('user_settings').select('settings').maybeSingle()
  ]);
  for (const r of [ex, rt, rte, wk, wks, bw]) if (r.error) throw r.error;
  if (goals.error && goals.error.code !== 'PGRST116') throw goals.error;
  if (settings.error && settings.error.code !== 'PGRST116') throw settings.error;

  const exercises = ex.data.map(e => ({
    id: e.id,
    name: e.name,
    muscle_group: e.muscle_group || '',
    type: e.type || 'weight',
    notes: e.notes || ''
  }));
  const exById = Object.fromEntries(exercises.map(e => [e.id, e]));

  const routines = rt.data.map(r => ({
    id: r.id,
    name: r.name,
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
    duration_minutes: w.duration_minutes != null ? +w.duration_minutes : null,
    distance_km: w.distance_km != null ? +w.distance_km : null,
    notes: w.notes || '',
    ex: []
  }));
  const wkById = Object.fromEntries(workouts.map(w => [w.id, w]));

  wks.data.forEach(s => {
    const w = wkById[s.workout_id];
    if (!w) return;
    const exercise = exById[s.exercise_id];
    if (!exercise) return;
    let block = w.ex.find(b => b.name === exercise.name);
    if (!block) {
      block = {
        name: exercise.name,
        muscle_group: exercise.muscle_group,
        type: exercise.type,
        sets: []
      };
      w.ex.push(block);
    }
    block.sets.push({
      w: +s.weight_kg || 0,
      reps: s.reps || 0,
      rpe: s.rpe ?? null,
      duration_sec: s.duration_sec ?? null,
      distance_km: s.distance_km != null ? +s.distance_km : null,
      note: s.note || ''
    });
  });

  const bodyweight = bw.data.map(b => ({
    id: b.id,
    weight: +b.weight_kg,
    body_fat_pct: b.body_fat_pct != null ? +b.body_fat_pct : null,
    date: b.measured_at,
    note: b.note || ''
  }));

  const userGoals = goals.data ? {
    target_weight_kg: goals.data.target_weight_kg != null ? +goals.data.target_weight_kg : null,
    target_body_fat_pct: goals.data.target_body_fat_pct != null ? +goals.data.target_body_fat_pct : null
  } : { target_weight_kg: null, target_body_fat_pct: null };

  const userSettings = settings.data?.settings || {};

  return { exercises, routines, workouts, bodyweight, userGoals, userSettings };
}

// ---------- User Settings ----------
export async function upsertUserSettings(settings) {
  const { data: { user } } = await supabase.auth.getUser();
  const { error } = await supabase.from('user_settings').upsert({
    user_id: user.id,
    settings,
    updated_at: new Date().toISOString()
  });
  if (error) throw error;
}

// ---------- Exercises ----------
export async function addExercise({ name, muscle_group, type, notes }) {
  const { data: { user } } = await supabase.auth.getUser();
  const { data, error } = await supabase.from('exercises')
    .insert({ user_id: user.id, name, muscle_group, type, notes })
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

// ---------- Routines ----------
export async function addRoutine(name, exerciseNames, allExercises) {
  const { data: { user } } = await supabase.auth.getUser();
  const { data: routine, error: e1 } = await supabase.from('routines')
    .insert({ user_id: user.id, name }).select().single();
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
export async function deleteRoutine(id) {
  const { error } = await supabase.from('routines').delete().eq('id', id);
  if (error) throw error;
}

// ---------- Workouts ----------
export async function saveWorkout(name, exBlocks, allExercises) {
  const { data: { user } } = await supabase.auth.getUser();
  const { data: workout, error: e1 } = await supabase.from('workouts')
    .insert({
      user_id: user.id,
      name,
      workout_type: 'strength',
      performed_at: new Date().toISOString()
    })
    .select().single();
  if (e1) throw e1;

  const rows = [];
  exBlocks.forEach(block => {
    const ex = allExercises.find(e => e.name.toLowerCase() === block.name.toLowerCase());
    if (!ex) return;
    block.sets.forEach((s, i) => {
      rows.push({
        workout_id: workout.id,
        exercise_id: ex.id,
        set_number: i + 1,
        weight_kg: s.w || null,
        reps: s.reps || null,
        rpe: s.rpe ?? null,
        duration_sec: s.duration_sec ?? null,
        distance_km: s.distance_km ?? null,
        note: s.note || null
      });
    });
  });

  if (rows.length) {
    const { error: e2 } = await supabase.from('workout_sets').insert(rows);
    if (e2) throw e2;
  }
  return workout;
}
export async function deleteWorkout(id) {
  const { error } = await supabase.from('workouts').delete().eq('id', id);
  if (error) throw error;
}

// ---------- Bodyweight ----------
export async function upsertBodyweight(weight, date, bodyFatPct = null, note = '') {
  const { data: { user } } = await supabase.auth.getUser();
  const { data, error } = await supabase
    .from('bodyweight_logs')
    .upsert(
      {
        user_id: user.id,
        weight_kg: weight,
        body_fat_pct: bodyFatPct,
        measured_at: date,
        note
      },
      { onConflict: 'user_id,measured_at' }
    )
    .select()
    .single();
  if (error) throw error;
  return data;
}
export async function deleteBodyweight(id) {
  const { error } = await supabase.from('bodyweight_logs').delete().eq('id', id);
  if (error) throw error;
}

// ---------- Goals ----------
export async function upsertGoals(targetWeight, targetBodyFat) {
  const { data: { user } } = await supabase.auth.getUser();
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

// ---------- Actualizar rutina (nombre + ejercicios en orden) ----------
export async function updateRoutine(id, name, exerciseNames, allExercises) {
  const { error: e1 } = await supabase.from('routines')
    .update({ name })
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
