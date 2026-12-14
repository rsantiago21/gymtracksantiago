-- =========================================================
-- GymTrack — schema.sql
-- =========================================================

-- ---------------------------------------------------------
-- Perfiles y usuario
-- ---------------------------------------------------------
create table profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  created_at timestamptz default now()
);

create table user_profile (
  user_id uuid primary key references auth.users(id) on delete cascade,
  sex text,
  birthdate date,
  height_cm numeric,
  activity_level text,
  goal text,
  updated_at timestamptz default now()
);

create table user_goals (
  user_id uuid primary key references auth.users(id) on delete cascade,
  target_weight_kg numeric,
  target_body_fat_pct numeric,
  updated_at timestamptz default now()
);

create table user_settings (
  user_id uuid primary key references auth.users(id) on delete cascade,
  settings jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

-- ---------------------------------------------------------
-- Zonas musculares (catálogo global)
-- ---------------------------------------------------------
create table zones (
  id text primary key,
  label text not null,
  muscle text not null,
  view text not null check (view in ('front','back')),
  is_measurable boolean default false,
  measure_key text,
  sort_order int default 0
);

-- Mapeo zona funcional → piezas del SVG
create table zone_pieces (
  zone_id text not null references zones(id) on delete cascade,
  piece_id text not null,
  primary key (zone_id, piece_id)
);

create index on zone_pieces (piece_id);

-- ---------------------------------------------------------
-- Ejercicios y zonas
-- ---------------------------------------------------------
create table exercises (
  id bigint generated always as identity primary key,
  user_id uuid references auth.users(id) on delete cascade,
  name text not null,
  muscle_group text,
  radar_group text,
  type text default 'weight',
  notes text,
  created_at timestamptz default now()
);

create table exercise_zones (
  id bigint generated always as identity primary key,
  exercise_id bigint not null references exercises(id) on delete cascade,
  zone_id text not null references zones(id) on delete cascade,
  intensity smallint not null check (intensity between 0 and 100),
  unique (exercise_id, zone_id)
);

create index on exercise_zones (exercise_id);
create index on exercise_zones (zone_id);

-- ---------------------------------------------------------
-- Rutinas
-- ---------------------------------------------------------
create table routines (
  id bigint generated always as identity primary key,
  user_id uuid references auth.users(id) on delete cascade,
  name text not null,
  scheduled_day text,
  created_at timestamptz default now()
);

create table routine_exercises (
  routine_id bigint not null references routines(id) on delete cascade,
  exercise_id bigint not null references exercises(id) on delete cascade,
  position int not null,
  primary key (routine_id, exercise_id)
);

-- ---------------------------------------------------------
-- Workouts
-- ---------------------------------------------------------
create table workouts (
  id bigint generated always as identity primary key,
  user_id uuid references auth.users(id) on delete cascade,
  name text not null,
  performed_at timestamptz default now(),
  duration_minutes int,
  workout_type text default 'strength',
  distance_km numeric,
  notes text
);

create table workout_sets (
  id bigint generated always as identity primary key,
  workout_id bigint references workouts(id) on delete cascade,
  -- Sin "on delete": la base no deja borrar un ejercicio que tiene series.
  -- La app archiva esos ejercicios en vez de borrarlos.
  exercise_id bigint references exercises(id) deferrable initially deferred,
  set_number int not null,
  weight_kg numeric,
  reps int,
  rpe numeric,
  duration_sec int,
  distance_km numeric,
  note text
);

create index on workout_sets (workout_id);
create index on workout_sets (exercise_id);

-- ---------------------------------------------------------
-- Peso corporal y medidas
-- ---------------------------------------------------------
create table bodyweight_logs (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  weight_kg numeric not null,
  body_fat_pct numeric,
  measured_at date not null default current_date,
  note text
);

create table body_measurements (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  measured_at date not null,
  neck numeric,
  shoulders numeric,
  chest numeric,
  abdomen numeric,
  waist numeric,
  hips numeric,
  biceps_l numeric,
  biceps_r numeric,
  forearm_l numeric,
  forearm_r numeric,
  thigh_l numeric,
  thigh_r numeric,
  calf_l numeric,
  calf_r numeric,
  notes text,
  created_at timestamptz default now()
);

-- ---------------------------------------------------------
-- RLS
-- ---------------------------------------------------------
alter table profiles         enable row level security;
alter table user_profile     enable row level security;
alter table user_goals       enable row level security;
alter table user_settings    enable row level security;
alter table exercises        enable row level security;
alter table exercise_zones   enable row level security;
alter table routines         enable row level security;
alter table routine_exercises enable row level security;
alter table workouts         enable row level security;
alter table workout_sets     enable row level security;
alter table bodyweight_logs  enable row level security;
alter table body_measurements enable row level security;

-- zones y zone_pieces son catálogo global: lectura pública, sin escritura desde cliente
alter table zones            enable row level security;
alter table zone_pieces      enable row level security;

create policy "zones_read"        on zones        for select using (true);
create policy "zone_pieces_read"  on zone_pieces  for select using (true);

-- El resto: cada usuario ve y modifica solo lo suyo
create policy "profiles_own"       on profiles         for all using (auth.uid() = id)          with check (auth.uid() = id);
create policy "user_profile_own"   on user_profile     for all using (auth.uid() = user_id)     with check (auth.uid() = user_id);
create policy "user_goals_own"     on user_goals       for all using (auth.uid() = user_id)     with check (auth.uid() = user_id);
create policy "user_settings_own"  on user_settings    for all using (auth.uid() = user_id)     with check (auth.uid() = user_id);

create policy "exercises_own"      on exercises        for all using (auth.uid() = user_id)     with check (auth.uid() = user_id);
create policy "exercise_zones_own" on exercise_zones   for all
  using (exists (select 1 from exercises e where e.id = exercise_id and e.user_id = auth.uid()))
  with check (exists (select 1 from exercises e where e.id = exercise_id and e.user_id = auth.uid()));

create policy "routines_own"       on routines         for all using (auth.uid() = user_id)     with check (auth.uid() = user_id);
create policy "routine_exercises_own" on routine_exercises for all
  using (exists (select 1 from routines r where r.id = routine_id and r.user_id = auth.uid()))
  with check (exists (select 1 from routines r where r.id = routine_id and r.user_id = auth.uid()));

create policy "workouts_own"       on workouts         for all using (auth.uid() = user_id)     with check (auth.uid() = user_id);
create policy "workout_sets_own"   on workout_sets     for all
  using (exists (select 1 from workouts w where w.id = workout_id and w.user_id = auth.uid()))
  with check (exists (select 1 from workouts w where w.id = workout_id and w.user_id = auth.uid()));

create policy "bodyweight_own"     on bodyweight_logs  for all using (auth.uid() = user_id)     with check (auth.uid() = user_id);
create policy "measurements_own"   on body_measurements for all using (auth.uid() = user_id)    with check (auth.uid() = user_id);

-- ---------------------------------------------------------
-- admin_users, exercise_anatomy y exercise_meta se crearon fuera de este
-- archivo. Sus reglas de acceso están en sql/2026-12-14-proteger-datos.sql.
-- ---------------------------------------------------------
