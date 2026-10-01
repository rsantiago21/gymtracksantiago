// =========================================================
// js/core/persistence.js
// =========================================================
import { state, defaults } from './state.js';

const KEY = 'gymtrack_v1';

export function loadLocal() {
  try {
    const stored = JSON.parse(localStorage.getItem(KEY) || 'null');
    if (!stored) return structuredClone(defaults);
    return {
      exercises:  Array.isArray(stored.exercises)  ? stored.exercises  : [],
      routines:   Array.isArray(stored.routines)   ? stored.routines   : [],
      workouts:   Array.isArray(stored.workouts)   ? stored.workouts   : [],
      bodyweight: Array.isArray(stored.bodyweight) ? stored.bodyweight : [],
      body_measurements: Array.isArray(stored.body_measurements) ? stored.body_measurements : [],
      exerciseAnatomy: Array.isArray(stored.exerciseAnatomy) ? stored.exerciseAnatomy : [],
      exerciseMeta: Array.isArray(stored.exerciseMeta) ? stored.exerciseMeta : [],
      adminUsers: Array.isArray(stored.adminUsers) ? stored.adminUsers : [],
      userGoals:  stored.userGoals || { target_weight_kg:null, target_body_fat_pct:null },
      userProfile: stored.userProfile || {
        sex:null, birthdate:null, height_cm:null, activity_level:null, goal:null
      }
    };
  } catch { return structuredClone(defaults); }
}

export function saveLocal() {
  localStorage.setItem(KEY, JSON.stringify(state.db));
}

export function saveLocal() {
  localStorage.setItem(KEY, JSON.stringify(state.db));
}
