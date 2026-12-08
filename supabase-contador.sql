-- Guía Celeste · contador de visitas anónimo
-- Pegar TODO esto en Supabase > SQL Editor y tocar "Run" (una sola vez).
-- ANTES de correrlo: cambiá  TU-CLAVE  (aparece una sola vez, abajo) por la clave que quieras para entrar al panel.

create table if not exists public.guia_visitas (
  id         bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  visitante  text not null check (char_length(visitante) between 8 and 64),
  instalada  boolean not null default false,
  idioma     text check (idioma in ('es','en','pt')),
  origen     text check (origen in ('web','qr'))
);
create index if not exists guia_visitas_fecha on public.guia_visitas (created_at);
create index if not exists guia_visitas_visitante on public.guia_visitas (visitante, created_at);

-- La página solo puede AGREGAR visitas, nunca leerlas ni borrarlas.
alter table public.guia_visitas enable row level security;
drop policy if exists "guia: agregar visitas" on public.guia_visitas;
create policy "guia: agregar visitas" on public.guia_visitas for insert to anon with check (true);
grant insert on public.guia_visitas to anon;

-- Si el mismo celular abre la guía varias veces en 30 minutos, cuenta una sola.
create or replace function public.guia_visitas_sin_repetir() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from public.guia_visitas
             where visitante = new.visitante and created_at > now() - interval '30 minutes') then
    return null;
  end if;
  return new;
end $$;
drop trigger if exists guia_visitas_sin_repetir on public.guia_visitas;
create trigger guia_visitas_sin_repetir before insert on public.guia_visitas
  for each row execute function public.guia_visitas_sin_repetir();

-- Números para el panel (solo con la clave).
create or replace function public.estadisticas_guia(p_clave text) returns json
language plpgsql security definer set search_path = public as $$
declare
  hoy date := (now() at time zone 'America/Montevideo')::date;
  r json;
begin
  if p_clave is distinct from 'TU-CLAVE' then
    raise exception 'Clave incorrecta';
  end if;
  with v as (
    select visitante, instalada, idioma, origen,
           (created_at at time zone 'America/Montevideo')::date as dia
    from public.guia_visitas
  ),
  primera as (select visitante, min(dia) as dia from v group by visitante),
  dias as (select (hoy - g)::date as dia from generate_series(0, 29) as g)
  select json_build_object(
    'hoy_personas',       (select count(distinct visitante) from v where dia = hoy),
    'hoy_visitas',        (select count(*) from v where dia = hoy),
    'semana_personas',    (select count(distinct visitante) from v where dia > hoy - 7),
    'mes_personas',       (select count(distinct visitante) from v where dia > hoy - 30),
    'total_personas',     (select count(distinct visitante) from v),
    'instalada_personas', (select count(distinct visitante) from v where instalada and dia > hoy - 30),
    'qr_personas',        (select count(distinct visitante) from v where origen = 'qr' and dia > hoy - 30),
    'idiomas', (select coalesce(json_object_agg(idioma, n), '{}'::json) from (
                  select coalesce(idioma, 'es') as idioma, count(distinct visitante) as n
                  from v where dia > hoy - 30 group by 1) t),
    'por_dia', (select json_agg(json_build_object(
                  'dia', d.dia,
                  'personas', (select count(distinct visitante) from v where v.dia = d.dia),
                  'nuevas',   (select count(*) from primera p where p.dia = d.dia),
                  'visitas',  (select count(*) from v where v.dia = d.dia)) order by d.dia)
                from dias d)
  ) into r;
  return r;
end $$;
revoke all on function public.estadisticas_guia(text) from public;
grant execute on function public.estadisticas_guia(text) to anon;
