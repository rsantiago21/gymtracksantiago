import { MUSCLE_NAMES } from '../features/body/muscle-names.js';
// =========================================================
// js/features/body/muscle-map.js
// =========================================================
export const ZONES = {
  neck:              { label:'Cuello',                 muscle:'neck',       view:'front', measurable:true,  measureKey:'neck' },
  traps:             { label:'Trapecio',               muscle:'traps',      view:'back',  measurable:false, measureKey:null },
  front_delts:       { label:'Hombro frontal',         muscle:'delts',      view:'front', measurable:true,  measureKey:'shoulders' },
  side_delts:        { label:'Hombro lateral',         muscle:'delts',      view:'front', measurable:false, measureKey:null },
  rear_delts:        { label:'Hombro posterior',       muscle:'delts',      view:'back',  measurable:false, measureKey:null },
  chest:             { label:'Pecho',                  muscle:'chest',      view:'front', measurable:true,  measureKey:'chest' },
  biceps_long:       { label:'Bíceps cabeza larga',    muscle:'biceps',     view:'front', measurable:true,  measureKey:'biceps_l' },
  biceps_short:      { label:'Bíceps cabeza corta',    muscle:'biceps',     view:'front', measurable:true,  measureKey:'biceps_r' },
  triceps_long:      { label:'Tríceps cabeza larga',   muscle:'triceps',    view:'back',  measurable:false, measureKey:null },
  triceps_lateral:   { label:'Tríceps cabeza lateral', muscle:'triceps',    view:'back',  measurable:false, measureKey:null },
  forearm_flexors:   { label:'Antebrazo (interior)',   muscle:'forearms',   view:'front', measurable:true,  measureKey:'forearm_l' },
  forearm_extensors: { label:'Antebrazo (exterior)',   muscle:'forearms',   view:'back',  measurable:true,  measureKey:'forearm_r' },
  abs:               { label:'Abdomen',                muscle:'core',       view:'front', measurable:true,  measureKey:'abdomen' },
  obliques:          { label:'Oblicuos',               muscle:'core',       view:'front', measurable:true,  measureKey:'waist' },
  hip_flexors:       { label:'Psoas',                  muscle:'hip',        view:'front', measurable:false, measureKey:null },
  quads:             { label:'Cuádriceps',             muscle:'quads',      view:'front', measurable:true,  measureKey:'thigh_l' },
  hamstrings:        { label:'Femorales',              muscle:'hamstrings', view:'back',  measurable:true,  measureKey:'thigh_r' },
  glutes:            { label:'Glúteos',                muscle:'glutes',     view:'back',  measurable:true,  measureKey:'hips' },
  lower_back:        { label:'Lumbares',               muscle:'lower_back', view:'back',  measurable:false, measureKey:null },
  lats:              { label:'Dorsal',                 muscle:'lats',       view:'back',  measurable:false, measureKey:null },
  tibialis:          { label:'Tibial',                 muscle:'tibialis',   view:'front', measurable:false, measureKey:null },
  calves:            { label:'Pantorrillas',           muscle:'calves',     view:'back',  measurable:true,  measureKey:'calf_l' }
};

// Nombres de gimnasio (ver muscle-names.js) en lugar de los técnicos.
Object.entries(MUSCLE_NAMES).forEach(([z, name]) => { if (ZONES[z]) ZONES[z].label = name; });

export const ZONE_TO_PIECES = {
  neck:              ['front-trapezius-left', 'front-trapezius-right'],
  traps:             ['back-trapezius-left', 'back-trapezius-right'],
  front_delts:       ['front-shoulder-left', 'front-shoulder-right'],
  side_delts:        ['front-shoulder-left', 'front-shoulder-right'],
  rear_delts:        ['back-shoulder-left-gray', 'back-shoulder-right-gray'],
  chest:             ['front-chest-left-upper', 'front-chest-right-upper', 'front-chest-left-mid', 'front-chest-right-mid', 'front-chest-left', 'front-chest-right'],
  chest_upper:       ['front-chest-left-upper', 'front-chest-right-upper'],
  chest_mid:         ['front-chest-left-mid', 'front-chest-right-mid'],
  chest_lower:       ['front-chest-left', 'front-chest-right'],
  biceps_long:       ['front-upper-arm-right-highlight', 'front-upper-arm-left-highlight'],
  biceps_short:      ['front-upper-arm-right-gray', 'front-upper-arm-left-gray'],
  triceps_long:      ['back-upper-arm-right-highlight', 'back-upper-arm-left-highlight'],
  triceps_lateral:   ['back-arm-right', 'back-arm-left'],
  forearm_flexors:   ['front-forearm-right-inner', 'front-forearm-right-outer',
                      'front-forearm-left-inner', 'front-forearm-left-outer'],
  forearm_extensors: ['back-forearm-right-inner', 'back-forearm-right-outer',
                      'back-forearm-left-inner', 'back-forearm-left-outer'],
  abs:               ['front-abdomen-center-left', 'front-abdomen-center-right',
                      'front-upper-abdomen-left', 'front-upper-abdomen-right'],
  obliques:          ['front-abdomen-left-side', 'front-abdomen-right-side'],
  hip_flexors:       ['front-hip-left-outer', 'front-hip-right-outer'],
  quads:             ['front-thigh-left-inner', 'front-thigh-left-outer',
                      'front-thigh-right-inner', 'front-thigh-right-outer'],
  hamstrings:        ['back-hamstring-left', 'back-hamstring-right',
                      'back-thigh-center-left', 'back-thigh-center-right',
                      'back-thigh-right-outer', 'back-thigh-left-outer'],
  glutes:            ['back-glute-left', 'back-glute-right'],
  lower_back:        ['back-lumbar-left', 'back-lumbar-right'],
  lats:              ['back-upper-back-left', 'back-upper-back-right'],
  tibialis:          ['front-lower-leg-left-inner', 'front-lower-leg-left-outer',
                      'front-lower-leg-right-inner', 'front-lower-leg-right-outer'],
  calves:            ['back-lower-leg-left-inner', 'back-lower-leg-left-outer',
                      'back-lower-leg-right-inner', 'back-lower-leg-right-outer']
};

export const PIECE_TO_ZONE = (() => {
  const out = {};
  Object.entries(ZONE_TO_PIECES).forEach(([zone, pieces]) => {
    pieces.forEach(p => { if (!out[p]) out[p] = zone; });
  });
  return out;
})();

export const LEGACY_GROUP_TO_ZONES = {
  'Pecho':   ['chest'],
  'Espalda': ['lats', 'lower_back', 'traps'],
  'Hombros': ['front_delts', 'side_delts', 'rear_delts'],
  'Bíceps':  ['biceps_long', 'biceps_short', 'forearm_flexors'],
  'Tríceps': ['triceps_long', 'triceps_lateral'],
  'Piernas': ['quads', 'hamstrings', 'calves', 'tibialis'],
  'Glúteos': ['glutes'],
  'Core':    ['abs', 'obliques'],
  'Cuello':  ['neck'],
  'Cardio':  [],
  'Otro':    []
};

export const LEGACY_GROUP_TO_ZONE = {
  'Pecho':   'chest',
  'Espalda': 'lats',
  'Hombros': 'front_delts',
  'Bíceps':  'biceps_long',
  'Tríceps': 'triceps_long',
  'Piernas': 'quads',
  'Glúteos': 'glutes',
  'Core':    'abs',
  'Cuello':  'neck'
};

export const INTENSITY = {
  primary:      { label:'Principal',     value:100 },
  secondary:    { label:'Secundario',    value:60  },
  assistant:    { label:'Asistente',     value:30  },
  stabilizer:   { label:'Estabilizador', value:10  }
};
// ---------------------------------------------------------
// Labels específicos por pieza del SVG
// (para piezas que representan un músculo distinto al del grupo)
// ---------------------------------------------------------
export const PIECE_LABELS = {
  // Muslo posterior (grupo hamstrings)
  'back-hamstring-left': 'Bíceps femoral',
  'back-hamstring-right': 'Bíceps femoral',
  'back-thigh-center-left': 'Semitendinoso',
  'back-thigh-center-right': 'Semitendinoso',
  'back-thigh-left-outer': 'Semimembranoso',
  'back-thigh-right-outer': 'Semimembranoso',

  // Muslo frontal (grupo quads)
  'front-thigh-left-inner': 'Vasto medial',
  'front-thigh-right-inner': 'Vasto medial',
  'front-thigh-left-outer': 'Vasto lateral',
  'front-thigh-right-outer': 'Vasto lateral',

  // Pierna inferior frontal (grupo tibialis)
  'front-lower-leg-left-inner': 'Tibial anterior',
  'front-lower-leg-right-inner': 'Tibial anterior',
  'front-lower-leg-left-outer': 'Tibial anterior',
  'front-lower-leg-right-outer': 'Tibial anterior',

  // Pierna inferior trasera (grupo calves)
  'back-lower-leg-left-inner': 'Gastrocnemio interno',
  'back-lower-leg-right-inner': 'Gastrocnemio interno',
  'back-lower-leg-left-outer': 'Gastrocnemio externo',
  'back-lower-leg-right-outer': 'Gastrocnemio externo'
};

export function pieceLabel(pieceId) {
  return PIECE_LABELS[pieceId] || null;
}

// Partes del pecho que solo usa el mapa de calor (no se guardan en la base
// de datos: allí todo sigue siendo "chest").
export const SUB_ZONES = {
  chest_upper: { label:'Pecho superior', parent:'chest' },
  chest_mid:   { label:'Pecho medio',    parent:'chest' },
  chest_lower: { label:'Pecho inferior', parent:'chest' }
};
export function zoneLabel(zoneId) { return MUSCLE_NAMES[zoneId] || ZONES[zoneId]?.label || SUB_ZONES[zoneId]?.label || zoneId; }
export function zoneMuscle(zoneId) { return ZONES[zoneId]?.muscle || null; }
export function zoneView(zoneId) { return ZONES[zoneId]?.view || null; }
export function zonesForMuscle(muscle) { return Object.keys(ZONES).filter(z => ZONES[z].muscle === muscle); }
export function zonesForView(view) { return Object.keys(ZONES).filter(z => ZONES[z].view === view); }
export function piecesForZone(zoneId) { return ZONE_TO_PIECES[zoneId] || []; }
export function zoneForPiece(pieceId) { return PIECE_TO_ZONE[pieceId] || null; }
export function zonesForLegacyGroup(group) { return LEGACY_GROUP_TO_ZONES[group] || []; }
