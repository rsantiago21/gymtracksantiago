-- =========================================================
-- sql/2026-12-21-avisos-push.sql
-- Avisos con la pantalla bloqueada (fin de descanso y fases de apnea)
-- sin pausar la música. Correr UNA vez en Supabase → SQL Editor,
-- después de instalar las funciones "push" y "push-send".
--
-- ANTES de correrlo, cambiar abajo PON_AQUI_TU_SECRETO por el mismo texto
-- que pusiste en el secreto PUSH_CRON_SECRET de las Edge Functions.
-- =========================================================

-- Teléfonos suscritos (uno por instalación de la app)
create table if not exists public.push_subscriptions (
  endpoint   text primary key,
  user_id    uuid not null references auth.users(id) on delete cascade,
  p256dh     text not null,
  auth       text not null,
  updated_at timestamptz not null default now()
);
create index if not exists push_subscriptions_user on public.push_subscriptions(user_id);

-- Avisos pendientes con su hora
create table if not exists public.push_queue (
  id      bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  grp     text not null,
  send_at timestamptz not null,
  title   text not null,
  body    text not null default '',
  tag     text not null default ''
);
create index if not exists push_queue_send_at on public.push_queue(send_at);
create index if not exists push_queue_user_grp on public.push_queue(user_id, grp);

-- Solo las funciones (con la clave de servicio) tocan estas tablas.
alter table public.push_subscriptions enable row level security;
alter table public.push_queue enable row level security;
revoke all on public.push_subscriptions from anon, authenticated;
revoke all on public.push_queue from anon, authenticated;

-- Tarea cada 5 segundos: si hay avisos que ya tocan, llama a push-send.
-- (Cuando no hay nada pendiente no llama a nada: no gasta invocaciones.)
create extension if not exists pg_cron;
create extension if not exists pg_net;

select vault.create_secret('PON_AQUI_TU_SECRETO', 'push_cron_secret')
where not exists (select 1 from vault.secrets where name = 'push_cron_secret');

create or replace function public.gymtrack_push_tick()
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if exists (select 1 from public.push_queue where send_at <= now() + interval '1 second') then
    perform net.http_post(
      url := 'https://ctfxvknetueqxwbcqhxk.supabase.co/functions/v1/push-send',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'push_cron_secret')
      ),
      body := '{}'::jsonb,
      timeout_milliseconds := 10000
    );
  end if;
end;
$$;
revoke all on function public.gymtrack_push_tick() from public, anon, authenticated;

select cron.unschedule('gymtrack-push')
where exists (select 1 from cron.job where jobname = 'gymtrack-push');
select cron.schedule('gymtrack-push', '5 seconds', 'select public.gymtrack_push_tick()');

-- Para revisar: select * from cron.job_run_details order by start_time desc limit 5;
-- Para cambiar el secreto después:
--   select vault.update_secret((select id from vault.secrets where name = 'push_cron_secret'), 'NUEVO');

-- El historial de la tarea crece rápido (una fila cada 5 s): limpiarlo a diario.
select cron.unschedule('gymtrack-push-limpiar')
where exists (select 1 from cron.job where jobname = 'gymtrack-push-limpiar');
select cron.schedule('gymtrack-push-limpiar', '0 4 * * *',
  $$delete from cron.job_run_details where end_time < now() - interval '1 day'$$);
