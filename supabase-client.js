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

// ---------- Datos ----------
export async function fetchAll() {
  const [ex, rt, rte, wk, wks] = await Promise.all([
    supabase.from('exercises').select('*').order('name'),
    supabase.from('routines').select('*').order('created_at'),
    supabase.from('routine_exercises').select('*').order('position'),
    supabase.from('workouts').select('*').order('performed_at', { ascending: false }),
    supabase.from('workout_sets').select('*').order('set_number')
  ]);
  for (const r of [ex, rt, rte, wk, wks]) if (r.error) throw r.error;

  const exercises = ex.data.map(e => ({ id: e.id, name: e.name }));
  const exById = Object.fromEntries(exercises.map(e => [e.id, e.name]));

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
    ex: [] // se llenará abajo
  }));
  const wkById = Object.fromEntries(workouts.map(w => [w.id, w]));
  wks.data.forEach(s => {
    const w = wkById[s.workout_id];
    if (!w) return;
    let block = w.ex.find(b => b.name === exById[s.exercise_id]);
    if (!block) { block = { name: exById[s.exercise_id], sets: [] }; w.ex.push(block); }
    block.sets.push({ w: +s.weight_kg || 0, reps: s.reps || 0, rpe: s.rpe ?? null });
  });

  return { exercises, routines, workouts };
}

export async function addExercise(name) {
  const { data: { user } } = await supabase.auth.getUser();
  const { data, error } = await supabase.from('exercises')
    .insert({ user_id: user.id, name })
    .select().single();
  if (error) throw error;
  return data;
}

export async function deleteExercise(id) {
  const { error } = await supabase.from('exercises').delete().eq('id', id);
  if (error) throw error;
}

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

export async function saveWorkout(name, exBlocks, allExercises) {
  const { data: { user } } = await supabase.auth.getUser();
  const { data: workout, error: e1 } = await supabase.from('workouts')
    .insert({ user_id: user.id, name, performed_at: new Date().toISOString() })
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
        weight_kg: s.w,
        reps: s.reps,
        rpe: s.rpe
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
