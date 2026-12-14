-- =========================================================
-- GymTrack — revisión de seguridad (solo lectura, no cambia nada)
-- Pegar en Supabase > SQL Editor y ejecutar ANTES y DESPUÉS de
-- 2026-12-14-proteger-datos.sql. Conviene guardar el resultado de "antes".
-- =========================================================

-- 1) Tablas públicas y si tienen RLS activado.
--    Toda tabla con rls_activado = false la puede leer y cambiar cualquiera
--    que tenga la clave pública de la app (está en config.js, en GitHub).
select c.relname as tabla,
       c.relrowsecurity as rls_activado,
       (select count(*) from pg_policies p
         where p.schemaname = 'public' and p.tablename = c.relname) as politicas
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind = 'r'
order by c.relrowsecurity, c.relname;

-- 2) Reglas (políticas) de las tablas que no están en schema.sql y de exercises.
select tablename as tabla, policyname as regla, permissive as tipo, roles, cmd as accion,
       qual as puede_ver, with_check as puede_escribir
from pg_policies
where schemaname = 'public'
  and tablename in ('admin_users', 'exercise_anatomy', 'exercise_meta', 'exercises', 'workout_sets')
order by tablename, policyname;

-- 3) Qué pasa con las series cuando se borra un ejercicio.
--    a = no deja borrar (bien), n = deja la serie sin ejercicio, c = borra la serie.
select con.conname as regla, con.confdeltype as al_borrar_ejercicio
from pg_constraint con
where con.conrelid = 'public.workout_sets'::regclass
  and con.confrelid = 'public.exercises'::regclass
  and con.contype = 'f';

-- 4) Series que ya quedaron sin ejercicio (borrados anteriores).
select count(*) as series_sin_ejercicio
from public.workout_sets
where exercise_id is null;
