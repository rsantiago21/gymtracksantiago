// =========================================================
// js/core/state.js
// Estado mutable compartido por todos los módulos.
// =========================================================

export const defaults = {
  exercises: [],
  routines: [],
  workouts: [],
  bodyweight: [],
  body_measurements: [],
  exerciseZones: [],   // <-- NUEVO
  userGoals: { target_weight_kg: null, target_body_fat_pct: null },
  userProfile: { sex: null, birthdate: null, height_cm: null, activity_level: null, goal: null }
};

export const DEFAULT_SETTINGS = {
  version: 2,
  theme: 'dark',
  accent: '#b7ff3c',
  units: 'kg',
  weeklySessionGoal: 5,
  trainingGoals: {
    chest: 12, back: 12, legs: 12,
    shoulders: 6, core: 6, arms: 4
  }
};

export const state = {
  db: structuredClone(defaults),
  settings: structuredClone(DEFAULT_SETTINGS),
  session: null,
  progressExercise: null,
  progressMode: '1rm',
  progressRange: 30,
  historyContext: 'dashboard',
  calcPlateMode: 'bar',
  calcPlateSub: 'how-much'
};

// =========================================================
// Días de la semana (helpers compartidos)
// =========================================================
export const DAY_KEYS = ['sunday','monday','tuesday','wednesday','thursday','friday','saturday'];

export const DAY_LABELS = {
  monday:'Lunes', tuesday:'Martes', wednesday:'Miércoles',
  thursday:'Jueves', friday:'Viernes', saturday:'Sábado', sunday:'Domingo'
};

export function todayDayKey() {
  return DAY_KEYS[new Date().getDay()];
}

export function dayLabel(key) {
  return DAY_LABELS[key] || '';
}
