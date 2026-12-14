// =========================================================
// js/features/body/muscle-names.js
// Nombres que se muestran en la app para cada músculo, como se dicen en
// el gimnasio (Costa Rica). Solo cambia lo que se ve: la base de datos
// sigue usando los ids de la izquierda. Para cambiar un nombre, editá el
// texto de la derecha. MUSCLE_DETAILS es la parte específica que sale
// abajo, entre paréntesis; si un músculo no la tiene, no sale nada.
// =========================================================
export const MUSCLE_NAMES = {
  neck:              'Cuello',
  traps:             'Trapecio',
  front_delts:       'Hombro de frente',
  side_delts:        'Hombro de lado',
  rear_delts:        'Hombro de atrás',
  chest:             'Pecho',
  chest_upper:       'Pecho alto',
  chest_mid:         'Pecho medio',
  chest_lower:       'Pecho bajo',
  biceps_long:       'Bíceps exterior',
  biceps_short:      'Bíceps interior',
  triceps_long:      'Tríceps interno',
  triceps_lateral:   'Tríceps externo',
  forearm_flexors:   'Antebrazo por dentro',
  forearm_extensors: 'Antebrazo por fuera',
  abs:               'Abdomen',
  obliques:          'Oblicuos',
  hip_flexors:       'Cadera (frente)',
  quads:             'Cuádriceps',
  hamstrings:        'Femorales',
  glutes:            'Glúteos',
  lower_back:        'Espalda baja',
  lats:              'Dorsales',
  tibialis:          'Espinilla',
  calves:            'Pantorrillas'
};

export const MUSCLE_DETAILS = {
  front_delts:       'deltoides anterior',
  side_delts:        'deltoides medio',
  rear_delts:        'deltoides posterior',
  biceps_long:       'cabeza larga',
  biceps_short:      'cabeza corta',
  triceps_long:      'cabeza larga',
  triceps_lateral:   'cabeza lateral',
  forearm_flexors:   'flexores',
  forearm_extensors: 'extensores',
  abs:               'recto abdominal',
  hip_flexors:       'psoas ilíaco',
  quads:             'recto femoral y vastos',
  hamstrings:        'isquiotibiales',
  glutes:            'glúteo mayor y medio',
  lower_back:        'erectores espinales',
  lats:              'dorsal ancho',
  tibialis:          'tibial anterior',
  calves:            'gemelos y sóleo'
};

export function muscleDetail(zoneId) { return MUSCLE_DETAILS[zoneId] || ''; }
