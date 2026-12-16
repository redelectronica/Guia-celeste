-- Guía Uruguay Digital · visitas por chofer
-- Pegar TODO esto en Supabase > SQL Editor y tocar "Run" (una sola vez).
-- No hace falta cambiar nada: usa la misma clave del panel que ya tenés.

-- 1) Columna con el código del chofer que trajo al turista (solo letras, números y guiones; nunca un teléfono)
alter table public.guia_visitas add column if not exists chofer text;
alter table public.guia_visitas drop constraint if exists guia_visitas_chofer_check;
alter table public.guia_visitas add constraint guia_visitas_chofer_check
  check (chofer is null or chofer ~ '^[a-z0-9-]{1,24}$');

-- 2) Aceptar también francés, italiano y japonés en el idioma
alter table public.guia_visitas drop constraint if exists guia_visitas_idioma_check;
alter table public.guia_visitas add constraint guia_visitas_idioma_check
  check (idioma is null or idioma in ('es','en','pt','fr','it','ja'));

-- 3) Ranking de choferes para el panel (solo con la clave del panel)
create or replace function public.visitas_por_chofer(p_clave text) returns json
language plpgsql security definer set search_path = public as $$
declare
  hoy date := (now() at time zone 'America/Montevideo')::date;
  r json;
begin
  perform public.estadisticas_guia(p_clave);  -- si la clave está mal, corta acá
  select coalesce(json_agg(t order by t.d30 desc, t.total desc, t.chofer), '[]'::json) into r
  from (
    select chofer,
      count(distinct visitante) filter (where (created_at at time zone 'America/Montevideo')::date = hoy)      as hoy,
      count(distinct visitante) filter (where (created_at at time zone 'America/Montevideo')::date > hoy - 7)  as d7,
      count(distinct visitante) filter (where (created_at at time zone 'America/Montevideo')::date > hoy - 30) as d30,
      count(distinct visitante) as total
    from public.guia_visitas
    where chofer is not null
    group by chofer
  ) t;
  return r;
end $$;
revoke all on function public.visitas_por_chofer(text) from public;
grant execute on function public.visitas_por_chofer(text) to anon;
