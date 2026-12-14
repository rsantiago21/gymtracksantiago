-- Solo lectura. Lista los porcentajes de músculo de TODOS los ejercicios,
-- con el nombre del ejercicio, para poder revisarlos.
-- En el SQL Editor de Supabase, cambiá el límite de filas de los resultados
-- (viene en 100) a "sin límite" antes de exportar a CSV.
select
  e.id                as exercise_id,
  e.name              as ejercicio,
  e.muscle_group      as grupo,
  (e.user_id is null) as es_global,
  a.id                as anatomy_id,
  a.muscle_text,
  a.zone_id,
  a.role,
  a.estimate_percent,
  sum(a.estimate_percent) over (partition by e.id) as suma_ejercicio
from exercises e
left join exercise_anatomy a on a.exercise_id = e.id
order by e.id, a.id;
