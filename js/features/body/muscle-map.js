// =========================================================
// js/features/body/muscle-map.js
// Taxonomía de zonas funcionales + mapeos + helpers.
// Fuente de verdad del sistema muscular.
// =========================================================

// ---------------------------------------------------------
// Zonas funcionales (21)
// Espejo exacto de la tabla `zones` en Supabase.
// ---------------------------------------------------------
export const ZONES = {
  neck:              { label:'Cuello',                 muscle:'neck',       view:'front', measurable:true,  measureKey:'neck' },
  traps:             { label:'Trapecio',               muscle:'traps',      view:'back',  measurable:false, measureKey:null },
  front_delts:       { label:'Deltoides frontal',      muscle:'delts',      view:'front', measurable:true,  measureKey:'shoulders' },
  rear_delts:        { label:'Deltoides posterior',    muscle:'delts',      view:'back',  measurable:false, measureKey:null },
  chest:             { label:'Pecho',                  muscle:'chest',      view:'front', measurable:true,  measureKey:'chest' },
  biceps_long:       { label:'Bíceps cabeza larga',    muscle:'biceps',     view:'front', measurable:true,  measureKey:'biceps_l' },
  biceps_short:      { label:'Bíceps cabeza corta',    muscle:'biceps',     view:'front', measurable:true,  measureKey:'biceps_r' },
  triceps_long:      { label:'Tríceps cabeza larga',   muscle:'triceps',    view:'back',  measurable:false, measureKey:null },
  triceps_lateral:   { label:'Tríceps cabeza lateral', muscle:'triceps',    view:'back',  measurable:false, measureKey:null },
  forearm_flexors:   { label:'Antebrazo flexores',     muscle:'forearms',   view:'front', measurable:true,  measureKey:'forearm_l' },
  forearm_extensors: { label:'Antebrazo extensores',   muscle:'forearms',   view:'back',  measurable:true,  measureKey:'forearm_r' },
  abs:               { label:'Abdomen',                muscle:'core',       view:'front', measurable:true,  measureKey:'abdomen' },
  obliques:          { label:'Oblicuos',               muscle:'core',       view:'front', measurable:true,  measureKey:'waist' },
  hip_flexors:       { label:'Flexores de cadera',     muscle:'hip',        view:'front', measurable:false, measureKey:null },
  quads:             { label:'Cuádriceps',             muscle:'quads',      view:'front', measurable:true,  measureKey:'thigh_l' },
  hamstrings:        { label:'Isquios',                muscle:'hamstrings', view:'back',  measurable:true,  measureKey:'thigh_r' },
  glutes:            { label:'Glúteos',                muscle:'glutes',     view:'back',  measurable:true,  measureKey:'hips' },
  lower_back:        { label:'Lumbar',                 muscle:'lower_back', view:'back',  measurable:false, measureKey:null },
  lats:              { label:'Dorsal',                 muscle:'lats',       view:'back',  measurable:false, measureKey:null },
  tibialis:          { label:'Tibial anterior',        muscle:'tibialis',   view:'front', measurable:false, measureKey:null },
  calves:            { label:'Gemelos',                muscle:'calves',     view:'back',  measurable:true,  measureKey:'calf_l' }
};

// ---------------------------------------------------------
// Mapeo zona funcional → piezas del SVG
// Espejo exacto de la tabla `zone_pieces` en Supabase.
// ---------------------------------------------------------
export const ZONE_TO_PIECES = {
  neck:              ['front-trapezius-left', 'front-trapezius-right'],
  traps:             ['back-trapezius-left', 'back-trapezius-right'],
  front_delts:       ['front-shoulder-left', 'front-shoulder-right'],
  rear_delts:        ['back-shoulder-left-gray', 'back-shoulder-right-gray'],
  chest:             ['front-chest-left', 'front-chest-right'],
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

// ---------------------------------------------------------
// Mapeo inverso: pieza → zona
// ---------------------------------------------------------
export const PIECE_TO_ZONE = Object.fromEntries(
  Object.entries(ZONE_TO_PIECES).flatMap(([zone, pieces]) =>
    pieces.map(p => [p, zone])
  )
);

// ---------------------------------------------------------
// Piezas decorativas (no asignables, sin heatmap)
// ---------------------------------------------------------
export const DECORATIVE_PIECES = ['front-head', 'back-head', 'front-knee-left', 'front-knee-right', 'back-knee-left', 'back-knee-right'];

// ---------------------------------------------------------
// Intensidades (categorías → valor numérico)
// ---------------------------------------------------------
export const INTENSITY = {
  primary:      { label:'Principal',     value:100 },
  secondary:    { label:'Secundario',    value:60  },
  assistant:    { label:'Asistente',     value:30  },
  stabilizer:   { label:'Estabilizador', value:10  }
};

export function intensityLabel(value) {
  if (value >= 90) return INTENSITY.primary.label;
  if (value >= 50) return INTENSITY.secondary.label;
  if (value >= 20) return INTENSITY.assistant.label;
  return INTENSITY.stabilizer.label;
}

// ---------------------------------------------------------
// Helpers
// ---------------------------------------------------------
export function zoneLabel(zoneId) {
  return ZONES[zoneId]?.label || zoneId;
}

export function zoneMuscle(zoneId) {
  return ZONES[zoneId]?.muscle || null;
}

export function zoneView(zoneId) {
  return ZONES[zoneId]?.view || null;
}

export function zonesForMuscle(muscle) {
  return Object.keys(ZONES).filter(z => ZONES[z].muscle === muscle);
}

export function zonesForView(view) {
  return Object.keys(ZONES).filter(z => ZONES[z].view === view);
}

export function piecesForZone(zoneId) {
  return ZONE_TO_PIECES[zoneId] || [];
}

export function zoneForPiece(pieceId) {
  return PIECE_TO_ZONE[pieceId] || null;
}

export function isDecorative(pieceId) {
  return DECORATIVE_PIECES.includes(pieceId);
}

// ---------------------------------------------------------
// Mapeo legacy muscle_group → zona (para migración)
// ---------------------------------------------------------
export const LEGACY_GROUP_TO_ZONE = {
  'Pecho':    'chest',
  'Espalda':  'lats',
  'Hombros':  'front_delts',
  'Bíceps':   'biceps_long',
  'Tríceps':  'triceps_long',
  'Piernas':  'quads',
  'Glúteos':  'glutes',
  'Core':     'abs'
  // Cardio y Otro → sin zona
};
