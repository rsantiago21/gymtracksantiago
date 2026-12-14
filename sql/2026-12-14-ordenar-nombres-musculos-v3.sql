-- =========================================================
-- VERSIÓN 3 — Ordenar los nombres de músculo (exercise_anatomy.muscle_text).
-- (Reemplaza a las versiones 1 y 2. La 2 usaba tablas temporales que el
-- editor SQL de Supabase no conserva; esta es una sola instrucción.)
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
-- Si un ejercicio ya tiene una fila con el nombre nuevo (por ejemplo, el
-- ejercicio 100 tiene "Antebrazos" y también "Flexores del Antebrazo"),
-- las dos se juntan en una sola: se suman sus porcentajes, queda el rol
-- más importante y se borra la fila sobrante. Así el total del ejercicio
-- no cambia.
--
-- Todo es una sola instrucción: si algo falla, no se aplica nada.
--
-- "Pectoral Superior" y "Pectoral Inferior" se dejan como están: la app
-- usa esas palabras para pintar la parte de arriba o de abajo del pecho.
-- =========================================================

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
),
-- Filas que cambian de nombre (las que ya tienen el nombre exacto se dejan).
mapa as (
  select a.id, a.exercise_id, c.nuevo
    from exercise_anatomy a
    join cambios c
      on a.zone_id = c.zona
     and lower(trim(a.muscle_text)) = lower(c.viejo)
   where a.muscle_text <> c.nuevo
),
-- Una fila final por ejercicio y nombre nuevo: la que ya tenía ese nombre
-- (aunque cambie una mayúscula o un espacio) o, si no hay, la primera de
-- las que se renombran.
grupos as (
  select m.exercise_id, m.nuevo,
         coalesce(
           (select e.id from exercise_anatomy e
             where e.exercise_id = m.exercise_id
               and lower(trim(e.muscle_text)) = lower(m.nuevo)
               and e.id not in (select id from mapa)
             order by (e.muscle_text = m.nuevo) desc, e.id
             limit 1),
           min(m.id)) as keeper_id
    from mapa m
   group by m.exercise_id, m.nuevo
),
-- Todo lo que se junta en cada fila final.
todos as (
  select g.keeper_id, a.id, a.estimate_percent, a.role
    from grupos g
    join mapa m on m.exercise_id = g.exercise_id and m.nuevo = g.nuevo
    join exercise_anatomy a on a.id = m.id
  union
  select g.keeper_id, a.id, a.estimate_percent, a.role
    from grupos g
    join exercise_anatomy a on a.id = g.keeper_id
),
suma as (
  select t.keeper_id, g.nuevo,
         sum(t.estimate_percent) as pct,
         (array_agg(t.role order by case t.role::text
            when 'primary' then 1 when 'secondary' then 2
            when 'assistant' then 3 when 'stabilizer' then 4 else 5 end))[1] as rol
    from todos t
    join grupos g on g.keeper_id = t.keeper_id
   group by t.keeper_id, g.nuevo
),
-- Borra las filas que se juntaron en otra.
borradas as (
  delete from exercise_anatomy a
   using todos t
   where a.id = t.id
     and a.id <> t.keeper_id
  returning a.id
),
-- Deja la fila final con el nombre nuevo, la suma y el rol más importante.
cambiadas as (
  update exercise_anatomy a
     set muscle_text = s.nuevo,
         estimate_percent = s.pct,
         role = s.rol
    from suma s
   where a.id = s.keeper_id
  returning a.id
)
select (select count(*) from cambiadas) as filas_renombradas,
       (select count(*) from borradas)  as filas_juntadas;

-- Revisión final: debe decir "Success. No rows returned" (0 filas). Si aparece alguna, quedó un
-- nombre vago sin cambiar (no pasa nada grave, solo avisame).
select zone_id, muscle_text, count(*) as filas
  from exercise_anatomy
 where trim(muscle_text) in ('Core', 'Cadena Posterior', 'Tren Inferior',
         'Hombros/Brazos', 'Bíceps/Tríceps', 'Dedos', 'Fuerza de Agarre',
         'Trapecio/Core', 'Deltoides (Completo)', 'Hombros/Trapecios')
    or muscle_text like '%Branquial%'
 group by zone_id, muscle_text;
