-- =========================================================
-- GymTrack — Comida (OPCIONAL, para más adelante)
-- Hoy la sección Comida guarda todo en el teléfono (localStorage) y
-- funciona sin esto. Ejecutar solo si la prueba gusta y se quiere
-- guardar la comida en la cuenta (se ve en otros dispositivos y no se
-- pierde al borrar datos del navegador). La app todavía no usa esta
-- tabla: falta conectar el código cuando se decida.
-- Pegar en Supabase > SQL Editor y ejecutar.
-- =========================================================

create table if not exists public.food_log (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  date        date not null,
  name        text not null default 'Comida' check (char_length(name) <= 80),
  protein_g   numeric(6,1) not null default 0 check (protein_g >= 0),
  kcal        integer not null default 0 check (kcal >= 0),
  created_at  timestamptz not null default now()
);

create index if not exists food_log_user_date_idx on public.food_log (user_id, date);

-- Metas diarias (una fila por usuario)
create table if not exists public.food_goals (
  user_id    uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  protein_g  numeric(6,1) check (protein_g is null or protein_g > 0),
  kcal       integer check (kcal is null or kcal > 0),
  updated_at timestamptz not null default now()
);

-- Seguridad: cada usuario solo ve y cambia lo suyo
alter table public.food_log   enable row level security;
alter table public.food_goals enable row level security;

drop policy if exists "food_log propio" on public.food_log;
create policy "food_log propio" on public.food_log
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

drop policy if exists "food_goals propio" on public.food_goals;
create policy "food_goals propio" on public.food_goals
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());
