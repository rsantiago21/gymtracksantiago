// =========================================================
// js/core/persistence.js
// Persistencia local del db (modo sin Supabase).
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
      userGoals:  stored.userGoals || { target_weight_kg:null, target_body_fat_pct:null }
    };
  } catch { return structuredClone(defaults); }
}

export function saveLocal() {
  localStorage.setItem(KEY, JSON.stringify(state.db));
}