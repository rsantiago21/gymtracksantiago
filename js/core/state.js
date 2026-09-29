// =========================================================
// js/core/state.js
// Estado mutable compartido por todos los módulos.
// =========================================================

export const defaults = {
  exercises: [], routines: [], workouts: [], bodyweight: [],
  userGoals: { target_weight_kg: null, target_body_fat_pct: null }
};

export const DEFAULT_SETTINGS = {
  version: 1,
  theme: 'dark',
  accent: '#b7ff3c',
  units: 'kg'
};

export const state = {
  db: structuredClone(defaults),
  settings: { ...DEFAULT_SETTINGS },
  session: null,
  progressExercise: null,
  progressMode: '1rm',
  historyContext: 'dashboard',
  calcPlateMode: 'bar',
  calcPlateSub: 'how-much'
};