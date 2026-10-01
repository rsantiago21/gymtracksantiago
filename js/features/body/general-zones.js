// =========================================================
// js/features/body/general-zones.js
// Zonas generales para el modo "Cuerpo" de Progreso.
// Agrupan las 22 zonas musculares en 10 zonas más amplias.
// =========================================================

export const GENERAL_ZONES = {
  cuello: {
    label: 'Cuello',
    muscles: ['neck'],
    measure: ['neck']
  },
  hombros: {
    label: 'Hombros',
    muscles: ['front_delts', 'side_delts', 'rear_delts'],
    measure: ['shoulders']
  },
  pecho: {
    label: 'Pecho',
    muscles: ['chest'],
    measure: ['chest']
  },
  espalda: {
    label: 'Espalda',
    muscles: ['lats', 'lower_back', 'traps'],
    measure: []
  },
  brazo: {
    label: 'Brazo',
    muscles: ['biceps_long', 'biceps_short', 'triceps_long', 'triceps_lateral'],
    measure: ['biceps_l', 'biceps_r']
  },
  antebrazo: {
    label: 'Antebrazo',
    muscles: ['forearm_flexors', 'forearm_extensors'],
    measure: ['forearm_l', 'forearm_r']
  },
  abdomen: {
    label: 'Abdomen',
    muscles: ['abs', 'obliques'],
    measure: ['abdomen']
  },
  cadera: {
    label: 'Cadera',
    muscles: ['hip_flexors', 'glutes'],
    measure: ['hips']
  },
  muslo: {
    label: 'Muslo',
    muscles: ['quads', 'hamstrings'],
    measure: ['thigh_l', 'thigh_r']
  },
  pantorrilla: {
    label: 'Pantorrilla',
    muscles: ['calves', 'tibialis'],
    measure: ['calf_l', 'calf_r']
  }
};

// Mapa inverso: zona muscular → zona general
const MUSCLE_TO_GENERAL = (() => {
  const out = {};
  Object.entries(GENERAL_ZONES).forEach(([generalId, def]) => {
    def.muscles.forEach(m => { out[m] = generalId; });
  });
  return out;
})();

export function generalZoneForMuscle(muscleZoneId) {
  return MUSCLE_TO_GENERAL[muscleZoneId] || null;
}

export function isGeneralZone(zoneId) {
  return !!GENERAL_ZONES[zoneId];
}

export function generalZoneLabel(zoneId) {
  return GENERAL_ZONES[zoneId]?.label || zoneId;
}

export function generalZoneMuscles(zoneId) {
  return GENERAL_ZONES[zoneId]?.muscles || [];
}

export function generalZoneMeasure(zoneId) {
  return GENERAL_ZONES[zoneId]?.measure || [];
}
