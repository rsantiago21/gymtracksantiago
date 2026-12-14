-- =========================================================
-- GymTrack — proteger datos (14 dic 2026)
-- Pegar completo en Supabase > SQL Editor y ejecutar una vez.
-- Va dentro de una transacción: si algo falla, no se aplica nada.
-- Se puede volver a ejecutar sin problema.
--
-- Qué hace:
--  1. admin_users: cada usuario solo puede ver su propia fila, y nadie puede
--     agregarse, cambiarse ni borrarse desde la app. Sin esto, cualquiera con
--     la clave pública podría anotarse como administrador.
--  2. exercise_anatomy y exercise_meta: se ven las de los ejercicios globales
--     y las de tus ejercicios; solo se cambian las de tus ejercicios.
--  3. workout_sets: la base ya no deja borrar un ejercicio que tiene series
--     en el historial (antes las series quedaban sin ejercicio y no se veían).
--
-- Las reglas nuevas usan "restrictive": se combinan con las que ya existan,
-- de modo que una regla vieja demasiado abierta deja de tener efecto, sin
-- borrar las reglas que ya tenías.
-- El SQL Editor y las funciones del servidor (service_role) no pasan por
-- estas reglas, así que la función de resetear contraseñas sigue andando.
-- =========================================================

begin;

-- ---------------------------------------------------------
-- 1) admin_users
-- ---------------------------------------------------------
alter table public.admin_users enable row level security;

drop policy if exists gt_admin_users_ver_propio   on public.admin_users;
drop policy if exists gt_admin_users_tope_ver     on public.admin_users;
drop policy if exists gt_admin_users_tope_agregar on public.admin_users;
drop policy if exists gt_admin_users_tope_cambiar on public.admin_users;
drop policy if exists gt_admin_users_tope_borrar  on public.admin_users;

create policy gt_admin_users_ver_propio on public.admin_users
  for select to authenticated
  using (user_id = (select auth.uid()));

create policy gt_admin_users_tope_ver on public.admin_users
  as restrictive for select to public
  using (user_id = (select auth.uid()));
create policy gt_admin_users_tope_agregar on public.admin_users
  as restrictive for insert to public
  with check (false);
create policy gt_admin_users_tope_cambiar on public.admin_users
  as restrictive for update to public
  using (false) with check (false);
create policy gt_admin_users_tope_borrar on public.admin_users
  as restrictive for delete to public
  using (false);

-- ---------------------------------------------------------
-- 2) exercise_anatomy y exercise_meta
-- ---------------------------------------------------------
do $$
declare
  t text;
  visible text;
  propio text;
begin
  foreach t in array array['exercise_anatomy', 'exercise_meta'] loop
    -- El ejercicio es global (sin dueño) o es tuyo.
    visible := format(
      'exists (select 1 from public.exercises e where e.id = %I.exercise_id '
      'and (e.user_id is null or e.user_id = (select auth.uid())))', t);
    -- El ejercicio es tuyo.
    propio := format(
      'exists (select 1 from public.exercises e where e.id = %I.exercise_id '
      'and e.user_id = (select auth.uid()))', t);

    execute format('alter table public.%I enable row level security', t);

    execute format('drop policy if exists %I on public.%I', 'gt_' || t || '_ver', t);
    execute format('drop policy if exists %I on public.%I', 'gt_' || t || '_agregar', t);
    execute format('drop policy if exists %I on public.%I', 'gt_' || t || '_cambiar', t);
    execute format('drop policy if exists %I on public.%I', 'gt_' || t || '_borrar', t);
    execute format('drop policy if exists %I on public.%I', 'gt_' || t || '_tope_ver', t);
    execute format('drop policy if exists %I on public.%I', 'gt_' || t || '_tope_agregar', t);
    execute format('drop policy if exists %I on public.%I', 'gt_' || t || '_tope_cambiar', t);
    execute format('drop policy if exists %I on public.%I', 'gt_' || t || '_tope_borrar', t);

    -- Lo que la app necesita.
    execute format('create policy %I on public.%I for select to authenticated using (%s)',
                   'gt_' || t || '_ver', t, visible);
    execute format('create policy %I on public.%I for insert to authenticated with check (%s)',
                   'gt_' || t || '_agregar', t, propio);
    execute format('create policy %I on public.%I for update to authenticated using (%s) with check (%s)',
                   'gt_' || t || '_cambiar', t, propio, propio);
    execute format('create policy %I on public.%I for delete to authenticated using (%s)',
                   'gt_' || t || '_borrar', t, propio);

    -- Topes: aunque exista otra regla más abierta, no se pasa de esto.
    execute format('create policy %I on public.%I as restrictive for select to public using (%s)',
                   'gt_' || t || '_tope_ver', t, visible);
    execute format('create policy %I on public.%I as restrictive for insert to public with check (%s)',
                   'gt_' || t || '_tope_agregar', t, propio);
    execute format('create policy %I on public.%I as restrictive for update to public using (%s) with check (%s)',
                   'gt_' || t || '_tope_cambiar', t, propio, propio);
    execute format('create policy %I on public.%I as restrictive for delete to public using (%s)',
                   'gt_' || t || '_tope_borrar', t, propio);
  end loop;
end $$;

-- ---------------------------------------------------------
-- 3) No perder series al borrar un ejercicio
--    "no action": la base no deja borrar un ejercicio con series.
--    "initially deferred": se revisa al final de la operación, así que borrar
--    una cuenta entera sigue funcionando (sus entrenos y series se borran
--    en la misma operación).
--    "not valid": no revisa las filas viejas, solo protege de acá en adelante.
-- ---------------------------------------------------------
do $$
declare c record;
begin
  for c in
    select con.conname
    from pg_constraint con
    join pg_attribute a on a.attrelid = con.conrelid and a.attnum = any (con.conkey)
    where con.conrelid = 'public.workout_sets'::regclass
      and con.confrelid = 'public.exercises'::regclass
      and con.contype = 'f'
      and a.attname = 'exercise_id'
  loop
    execute format('alter table public.workout_sets drop constraint %I', c.conname);
  end loop;

  alter table public.workout_sets
    add constraint workout_sets_exercise_id_fkey
    foreign key (exercise_id) references public.exercises (id)
    on delete no action
    deferrable initially deferred
    not valid;
end $$;

commit;
