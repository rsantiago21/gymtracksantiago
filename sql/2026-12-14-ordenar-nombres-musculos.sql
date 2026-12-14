-- =========================================================
-- Ordenar los nombres de músculo (exercise_anatomy.muscle_text).
-- Revisado con el export completo del 14 dic 2026.
--
-- Cambia nombres vagos o repetidos por el nombre del músculo que de
-- verdad pinta esa zona en la silueta. Ejemplos:
--   "Core" (en Abdomen)            -> "Recto Abdominal"
--   "Cadena Posterior" (en Isquios) -> "Isquiotibiales"
--   "Tren Inferior" (en Cuádriceps) -> "Cuádriceps"
--   "Dedos" / "Fuerza de Agarre"   -> "Flexores/Extensores del Antebrazo"
--   "Bíceps/Tríceps" (en tríceps)  -> "Tríceps Braquial (Porción Larga)"
--
-- Solo cambia el texto. No toca zonas, porcentajes ni roles, así que la
-- silueta y las series por músculo quedan igual. Se puede correr más de
-- una vez sin problema.
--
-- "Pectoral Superior" y "Pectoral Inferior" se dejan como están: la app
-- usa esas palabras para pintar la parte de arriba o de abajo del pecho.
-- =========================================================

begin;

with cambios(zona, viejo, nuevo) as (values
  ('abs',               'Core',                                'Recto Abdominal'),
  ('abs',               'Core (Estabilización)',               'Transverso Abdominal'),
  ('abs',               'Core y Estabilizadores',              'Transverso Abdominal'),
  ('abs',               'Core/Estabilizadores',                'Transverso Abdominal'),
  ('abs',               'Core/Abdomen',                        'Recto Abdominal'),
  ('abs',               'Abdomen',                             'Recto Abdominal'),
  ('biceps_short',      'Bíceps Branquial',                    'Bíceps Braquial (Porción Corta)'),
  ('biceps_short',      'Bíceps Braquial',                     'Bíceps Braquial (Porción Corta)'),
  ('biceps_short',      'Bíceps (Porción Corta)',              'Bíceps Braquial (Porción Corta)'),
  ('biceps_short',      'Bíceps Branquial (Porción Corta)',    'Bíceps Braquial (Porción Corta)'),
  ('biceps_short',      'Bíceps cabeza corta',                 'Bíceps Braquial (Porción Corta)'),
  ('biceps_long',       'Bíceps Branquial (Porción Larga)',    'Bíceps Braquial (Porción Larga)'),
  ('biceps_long',       'Bíceps cabeza larga',                 'Bíceps Braquial (Porción Larga)'),
  ('triceps_lateral',   'Tríceps Branquial',                   'Tríceps Braquial (Porción Lateral)'),
  ('triceps_lateral',   'Tríceps Braquial',                    'Tríceps Braquial (Porción Lateral)'),
  ('triceps_lateral',   'Tríceps (Porción Lateral)',           'Tríceps Braquial (Porción Lateral)'),
  ('triceps_lateral',   'Tríceps cabeza lateral',              'Tríceps Braquial (Porción Lateral)'),
  ('triceps_long',      'Bíceps/Tríceps',                      'Tríceps Braquial (Porción Larga)'),
  ('triceps_long',      'Tríceps (Porción Larga)',             'Tríceps Braquial (Porción Larga)'),
  ('triceps_long',      'Tríceps cabeza larga',                'Tríceps Braquial (Porción Larga)'),
  ('chest',             'Pecho',                               'Pectoral Mayor'),
  ('chest',             'Pectoral Mayor (Apoyo)',              'Pectoral Mayor'),
  ('forearm_flexors',   'Antebrazos',                          'Flexores del Antebrazo'),
  ('forearm_flexors',   'Antebrazo flexores',                  'Flexores del Antebrazo'),
  ('forearm_flexors',   'Dedos',                               'Flexores del Antebrazo'),
  ('forearm_flexors',   'Fuerza de Agarre',                    'Flexores del Antebrazo'),
  ('forearm_extensors', 'Dedos',                               'Extensores del Antebrazo'),
  ('front_delts',       'Hombros',                             'Deltoides Anterior'),
  ('front_delts',       'Hombros/Brazos',                      'Deltoides Anterior'),
  ('front_delts',       'Deltoides frontal',                   'Deltoides Anterior'),
  ('side_delts',        'Deltoides (Completo)',                'Deltoides Medio'),
  ('rear_delts',        'Deltoides posterior',                 'Deltoides Posterior'),
  ('glutes',            'Glúteos',                             'Glúteo Mayor'),
  ('glutes',            'Glúteo Mayor y Adductores',           'Glúteo Mayor'),
  ('hamstrings',        'Cadena Posterior',                    'Isquiotibiales'),
  ('hamstrings',        'Cadena Posterior e Inferior',         'Isquiotibiales'),
  ('hamstrings',        'Isquios',                             'Isquiotibiales'),
  ('hip_flexors',       'Flexores de cadera',                  'Flexores de Cadera'),
  ('hip_flexors',       'Flexores de Cadera (Psoas)',          'Psoas Ilíaco'),
  ('lats',              'Dorsal',                              'Dorsal Ancho'),
  ('lower_back',        'Core y Erectores',                    'Erectores Espinales'),
  ('lower_back',        'Lumbar',                              'Erectores Espinales'),
  ('neck',              'Esternocleidomastoideo (Unilateral)', 'Esternocleidomastoideo'),
  ('obliques',          'Oblicuo Interno y Externo',           'Oblicuos'),
  ('quads',             'Tren Inferior',                       'Cuádriceps'),
  ('calves',            'Gemelos',                             'Gastrocnemio'),
  ('traps',             'Hombros/Trapecios',                   'Trapecio'),
  ('traps',             'Trapecio/Core',                       'Trapecio'),
  ('traps',             'Trapecio Inferior/Medio',             'Trapecio Medio/Inferior'),
  ('traps',             'Trapecio Medio e Inferior',           'Trapecio Medio/Inferior')
)
update exercise_anatomy a
   set muscle_text = c.nuevo
  from cambios c
 where a.zone_id = c.zona
   and lower(trim(a.muscle_text)) = lower(c.viejo);

-- Revisión final: tiene que mostrar 0 filas. Si aparece alguna, quedó un
-- nombre vago sin cambiar (no pasa nada grave, solo avisame).
select zone_id, muscle_text, count(*) as filas
  from exercise_anatomy
 where trim(muscle_text) in ('Core', 'Cadena Posterior', 'Tren Inferior',
         'Hombros/Brazos', 'Bíceps/Tríceps', 'Dedos', 'Fuerza de Agarre',
         'Trapecio/Core', 'Deltoides (Completo)', 'Hombros/Trapecios')
    or muscle_text like '%Branquial%'
 group by zone_id, muscle_text;

commit;
