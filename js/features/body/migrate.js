// =========================================================
// js/features/body/migrate.js
// Migración única: asigna zonas a los ejercicios que no las tengan.
// Se ejecuta la primera vez que se abre la app tras el deploy.
// El flag se guarda en user_settings para no repetirla.
// =========================================================
import { state } from '../../core/state.js';
import { LEGACY_GROUP_TO_ZONE } from './muscle-map.js';
import { USE_SUPABASE } from '../../../config.js';
import * as SB from '../../../supabase-client.js';

const FLAG_KEY = 'zonesMigratedV1';

// ---------------------------------------------------------
// Detecta los ejercicios sin zonas asignadas y les asigna
// la zona derivada de su muscle_group legacy.
// ---------------------------------------------------------
export async function runMigrationOnce(onProgress) {
  // Si ya se hizo, salir
  if (state.settings?.[FLAG_KEY]) return;

  // Ejercicios que ya tienen al menos una zona en BD
  const withZones = new Set((state.db.exerciseZones || []).map(z => z.exercise_id));

  // Ejercicios pendientes de migrar
  const pending = (state.db.exercises || []).filter(e => !withZones.has(e.id));

  if (!pending.length) {
    // Nada que migrar, pero marcamos el flag igualmente
    state.settings[FLAG_KEY] = true;
    if (USE_SUPABASE) {
      try { await SB.upsertUserSettings(state.settings); } catch {}
    }
    return;
  }

  let done = 0;

  for (const ex of pending) {
    const zone = LEGACY_GROUP_TO_ZONE[ex.muscle_group];

    // Si no hay zona derivable (Cardio, Otro, vacío), saltamos
    if (!zone) {
      done++;
      if (onProgress) onProgress(done, pending.length);
      continue;
    }

    try {
      if (USE_SUPABASE) {
        await SB.setExerciseZones(ex.id, [{ zone_id: zone, intensity: 100 }]);
      }
      // Reflejar en memoria (aplica también en modo local)
      state.db.exerciseZones.push({
        exercise_id: ex.id,
        zone_id: zone,
        intensity: 100
      });
    } catch (e) {
      console.warn('Migración falló para', ex.name, e);
    }

    done++;
    if (onProgress) onProgress(done, pending.length);
  }

  // Marcar el flag y persistirlo
  state.settings[FLAG_KEY] = true;
  if (USE_SUPABASE) {
    try { await SB.upsertUserSettings(state.settings); } catch {}
  }
}

// ---------------------------------------------------------
// Utilidad: ¿ya se migró?
// ---------------------------------------------------------
export function isMigrated() {
  return !!state.settings?.[FLAG_KEY];
}

// ---------------------------------------------------------
// Utilidad: forzar re-migración (por si hace falta reiniciar)
// ---------------------------------------------------------
export function resetMigrationFlag() {
  if (state.settings) delete state.settings[FLAG_KEY];
}
