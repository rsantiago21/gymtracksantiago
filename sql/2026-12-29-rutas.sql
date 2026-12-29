-- =========================================================
-- sql/2026-12-29-rutas.sql
-- Rutas (senderismo, correr, bici): guardar rutas y puntos en tu cuenta.
-- Correr UNA vez en Supabase → SQL Editor. Se puede correr de nuevo sin
-- problema. Sin esto, Rutas igual funciona y guarda en el teléfono.
--
-- Qué crea:
--  - Tabla public.routes: un renglón por ruta (nombre, deporte, números,
--    una copia liviana de la línea para el mapa y los puntos/checkpoints).
--  - Carpeta privada "rutas" en Storage: el archivo GPX completo de cada
--    ruta, en rutas/<tu id>/<id de la ruta>.gpx
--  - Reglas (RLS): cada persona ve y cambia solo lo suyo.
-- =========================================================

create table if not exists public.routes (
  id          uuid primary key,
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name        text not null default 'Ruta' check (char_length(name) <= 120),
  sport       text not null default 'senderismo'
              check (sport in ('caminata','senderismo','correr','bici')),
  source      text not null default 'recorded' check (source in ('recorded','imported')),
  started_at  timestamptz,
  distance_m  numeric(10,1) not null default 0 check (distance_m >= 0),
  moving_s    integer not null default 0 check (moving_s >= 0),
  total_s     integer not null default 0 check (total_s >= 0),
  gain_m      numeric(7,1) not null default 0,
  loss_m      numeric(7,1) not null default 0,
  bbox        jsonb,            -- [[lon,lat],[lon,lat]]
  preview     jsonb,            -- línea liviana [[lon,lat], ...] para el mapa
  waypoints   jsonb not null default '[]'::jsonb,  -- checkpoints
  gpx_path    text,             -- archivo completo en Storage
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create index if not exists routes_user_started_idx on public.routes (user_id, started_at desc);

alter table public.routes enable row level security;

drop policy if exists routes_own_select on public.routes;
drop policy if exists routes_own_insert on public.routes;
drop policy if exists routes_own_update on public.routes;
drop policy if exists routes_own_delete on public.routes;
create policy routes_own_select on public.routes for select to authenticated using (auth.uid() = user_id);
create policy routes_own_insert on public.routes for insert to authenticated with check (auth.uid() = user_id);
create policy routes_own_update on public.routes for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy routes_own_delete on public.routes for delete to authenticated using (auth.uid() = user_id);

-- Carpeta privada para los GPX (máximo 10 MB por archivo)
insert into storage.buckets (id, name, public, file_size_limit)
values ('rutas', 'rutas', false, 10485760)
on conflict (id) do update set public = false, file_size_limit = 10485760;

drop policy if exists rutas_files_select on storage.objects;
drop policy if exists rutas_files_insert on storage.objects;
drop policy if exists rutas_files_update on storage.objects;
drop policy if exists rutas_files_delete on storage.objects;
create policy rutas_files_select on storage.objects for select to authenticated
  using (bucket_id = 'rutas' and (storage.foldername(name))[1] = auth.uid()::text);
create policy rutas_files_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'rutas' and (storage.foldername(name))[1] = auth.uid()::text);
create policy rutas_files_update on storage.objects for update to authenticated
  using (bucket_id = 'rutas' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'rutas' and (storage.foldername(name))[1] = auth.uid()::text);
create policy rutas_files_delete on storage.objects for delete to authenticated
  using (bucket_id = 'rutas' and (storage.foldername(name))[1] = auth.uid()::text);
