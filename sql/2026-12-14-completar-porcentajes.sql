-- =========================================================
-- Completar y ordenar los porcentajes de músculo (exercise_anatomy).
-- Revisado con el export completo del 14 dic 2026.
--
-- 1. En 65 ejercicios falta la "porción larga" del tríceps o del bíceps:
--    está la otra mitad ("Tríceps Branquial" / "Bíceps Branquial") y el
--    hueco para llegar a 100 es justo ese mismo valor. Se agrega la
--    porción larga con el mismo porcentaje, así suman 100 y la silueta
--    enciende también esa parte del brazo.
-- 2. Corrige la palabra "Branquial" (es "Braquial").
-- 3. Ocho ejercicios nuevos (171 a 185) suman más de 100 (principal 100 +
--    secundarios). Se reescalan para que sumen 100 sin cambiar la
--    proporción entre músculos.
--
-- No toca los ejercicios 104, 156, 157, 160, 162 y 163, que suman menos
-- de 100 por otra razón; la app ya los reescala al dibujar la silueta.
-- Todo va en una transacción: si algo falla, no cambia nada.
-- =========================================================
begin;

-- 1. Porción larga que falta
insert into exercise_anatomy (exercise_id, muscle_text, zone_id, role, estimate_percent)
select a.exercise_id,
       case a.zone_id when 'triceps_lateral' then 'Tríceps Braquial (Porción Larga)'
                      else 'Bíceps Braquial (Porción Larga)' end,
       case a.zone_id when 'triceps_lateral' then 'triceps_long' else 'biceps_long' end,
       a.role,
       a.estimate_percent
from exercise_anatomy a
where a.exercise_id in (2,3,4,5,6,7,8,15,16,17,18,19,20,22,24,25,26,28,29,31,
                        32,33,34,35,36,37,38,39,40,41,42,43,45,46,47,48,58,59,
                        60,61,62,73,74,75,76,77,78,79,82,84,85,86,87,88,89,94,
                        95,96,97,98,143,148,159,161,164)
  and trim(a.muscle_text) in ('Tríceps Branquial', 'Bíceps Branquial')
  and (   (a.zone_id = 'triceps_lateral' and not exists (
             select 1 from exercise_anatomy b
             where b.exercise_id = a.exercise_id and b.zone_id = 'triceps_long'))
       or (a.zone_id = 'biceps_short' and not exists (
             select 1 from exercise_anatomy b
             where b.exercise_id = a.exercise_id and b.zone_id = 'biceps_long')));

-- 2. Nombres
update exercise_anatomy set muscle_text = 'Tríceps Braquial (Porción Lateral)'
 where trim(muscle_text) = 'Tríceps Branquial';
update exercise_anatomy set muscle_text = 'Bíceps Braquial (Porción Corta)'
 where trim(muscle_text) = 'Bíceps Branquial';
update exercise_anatomy set muscle_text = replace(muscle_text, 'Branquial', 'Braquial')
 where muscle_text like '%Branquial%';

-- 3. Reescalar los que pasan de 100
update exercise_anatomy a
   set estimate_percent = round(a.estimate_percent * 100.0 / s.total, 2)
  from (select exercise_id, sum(estimate_percent) as total
          from exercise_anatomy
         where exercise_id in (171,176,177,178,181,182,184,185)
         group by exercise_id) s
 where a.exercise_id = s.exercise_id
   and s.total > 100;

-- Comprobación: ejercicios que todavía no suman 100 (deberían ser solo
-- 104, 156, 157, 160, 162 y 163, más diferencias de redondeo de 0,01).
select exercise_id, sum(estimate_percent) as suma
  from exercise_anatomy
 group by exercise_id
having abs(sum(estimate_percent) - 100) > 0.05
 order by exercise_id;

commit;
