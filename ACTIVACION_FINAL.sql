-- Fuente de Luz SS: activación única de los dos pendientes.
-- Aplicar solo después de las migraciones anteriores ya ejecutadas.
-- Recalcula resultados derivados y habilita Usuarios; no crea ejemplos ni cuentas Auth.

begin;

-- Fuente de Luz SS: cierre académico definitivo.
-- Ejecutar DESPUÉS de las migraciones ya aplicadas. No repetir las anteriores.
-- Regla: todas las notas, promedio sin redondear >= 70 y todos los versículos
-- asignados entregados en la lección correcta. Consultar no escribe.
-- Este SQL no crea ejemplos ni elimina notas/entregas. Recalcula los campos
-- derivados nota_final, resultado y fecha_cierre de las inscripciones existentes.


create or replace view public.resultados_cursos
with (security_invoker = true) as
with lecciones as (
  select curso_id, count(*) filter (where activo)::integer as total
  from public.lecciones group by curso_id
), notas as (
  select i.id as inscripcion_id,
    count(a.nota) filter (where a.nota between 0 and 100)::integer as total,
    avg(a.nota) filter (where a.nota between 0 and 100) as promedio,
    (count(a.nota) > count(distinct a.leccion_id) filter (where a.nota is not null)
      or count(a.nota) filter (where not (a.nota between 0 and 100)) > 0) as invalidas
  from public.inscripciones i
  left join public.lecciones l on l.curso_id = i.curso_id and l.activo
  left join public.avance_academico a on a.inscripcion_id = i.id and a.leccion_id = l.id
  group by i.id
), requisitos as (
  select cv.curso_id, count(distinct cv.versiculo_id)::integer as total,
    (count(*) filter (where l.id is null or not l.activo or v.id is null)
      + case when count(*) > count(distinct cv.versiculo_id) then 1 else 0 end)::integer as invalidos
  from public.curso_versiculos cv
  left join public.lecciones l on l.id = cv.leccion_id and l.curso_id = cv.curso_id
  left join public.versiculos v on v.id = cv.versiculo_id
  group by cv.curso_id
), entregas as (
  select i.id as inscripcion_id, count(distinct cv.versiculo_id)::integer as total
  from public.inscripciones i
  join public.curso_versiculos cv on cv.curso_id = i.curso_id
  join public.lecciones l on l.id = cv.leccion_id and l.curso_id = i.curso_id and l.activo
  join public.entregas_versiculos ev on ev.inscripcion_id = i.id
    and ev.versiculo_id = cv.versiculo_id and ev.leccion_id = cv.leccion_id
    and ev.estado in ('entregado','revisado','aprobado')
  group by i.id
), datos as (
  select i.id as inscripcion_id, i.estudiante_id, i.curso_id,
    n.promedio, n.total as notas_registradas,
    greatest(c.cantidad_lecciones, coalesce(l.total,0))::integer as lecciones_requeridas,
    coalesce(r.total,0)::integer as versiculos_requeridos,
    coalesce(e.total,0)::integer as versiculos_cumplidos,
    (c.cantidad_lecciones > 0 and c.cantidad_lecciones = coalesce(l.total,0)
      and n.total = c.cantidad_lecciones and not n.invalidas) as notas_completas,
    (c.cantidad_lecciones > 0 and c.cantidad_lecciones = coalesce(l.total,0)
      and coalesce(r.total,0) > 0 and coalesce(r.invalidos,0) = 0 and not n.invalidas) as configuracion_valida
  from public.inscripciones i
  join public.cursos c on c.id = i.curso_id
  join notas n on n.inscripcion_id = i.id
  left join lecciones l on l.curso_id = i.curso_id
  left join requisitos r on r.curso_id = i.curso_id
  left join entregas e on e.inscripcion_id = i.id
)
select inscripcion_id, estudiante_id, curso_id,
  case when notas_completas
    then round(promedio,2)::numeric(5,2) else null::numeric(5,2) end as nota_final,
  versiculos_requeridos, versiculos_cumplidos,
  coalesce(configuracion_valida and notas_registradas = lecciones_requeridas
    and promedio >= 70 and versiculos_cumplidos = versiculos_requeridos,false) as puede_aprobar,
  case when notas_completas
    then promedio else null::numeric end as promedio_exacto,
  notas_registradas, lecciones_requeridas,
  greatest(lecciones_requeridas-notas_registradas,0)::integer as notas_faltantes,
  greatest(versiculos_requeridos-versiculos_cumplidos,0)::integer as versiculos_faltantes,
  configuracion_valida,
  (case when not configuracion_valida or notas_registradas <> lecciones_requeridas
      or versiculos_cumplidos <> versiculos_requeridos then 'pendiente'
    when promedio >= 70 then 'aprobado' else 'reprobado' end)::varchar(20) as resultado_calculado
from datos;

revoke all on public.resultados_cursos from anon, public;
grant select on public.resultados_cursos to authenticated;

-- Rutina privada: nunca se concede EXECUTE al navegador.
-- La inscripción se bloquea antes de leer/recalcular. El UPDATE condicional
-- impide recursión infinita en el trigger de la propia inscripción.
create or replace function public.recalcular_resultado_academico(p_inscripcion_id bigint)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  actual public.inscripciones%rowtype;
  calculo record;
  fecha date;
begin
  select * into actual from public.inscripciones where id = p_inscripcion_id for no key update;
  if not found then return; end if;
  select * into calculo from public.resultados_cursos where inscripcion_id = p_inscripcion_id;
  if not found then return; end if;
  fecha := case when calculo.resultado_calculado = 'aprobado'
    then coalesce(actual.fecha_cierre, (now() at time zone 'America/Costa_Rica')::date)
    else null end;
  update public.inscripciones set
    nota_final = calculo.nota_final,
    resultado = calculo.resultado_calculado,
    fecha_cierre = fecha
  where id = p_inscripcion_id and (
    nota_final is distinct from calculo.nota_final
    or resultado is distinct from calculo.resultado_calculado
    or fecha_cierre is distinct from fecha
  );
end;
$$;
revoke all on function public.recalcular_resultado_academico(bigint) from public, anon, authenticated;

create or replace function public.recalcular_academico_por_inscripcion()
returns trigger language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  anterior bigint;
  siguiente bigint;
  objetivo bigint;
begin
  if tg_table_name = 'inscripciones' then
    if tg_op <> 'DELETE' then siguiente := new.id; end if;
  else
    if tg_op <> 'INSERT' then anterior := old.inscripcion_id; end if;
    if tg_op <> 'DELETE' then siguiente := new.inscripcion_id; end if;
  end if;
  for objetivo in select distinct id from unnest(array[anterior,siguiente]) ids(id)
    where id is not null order by id loop
    perform public.recalcular_resultado_academico(objetivo);
  end loop;
  return null;
end;
$$;
revoke all on function public.recalcular_academico_por_inscripcion() from public, anon, authenticated;

create or replace function public.recalcular_academico_por_curso()
returns trigger language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  anterior bigint;
  siguiente bigint;
  objetivo bigint;
begin
  if tg_table_name = 'cursos' then
    if tg_op <> 'INSERT' then anterior := old.id; end if;
    if tg_op <> 'DELETE' then siguiente := new.id; end if;
  else
    if tg_op <> 'INSERT' then anterior := old.curso_id; end if;
    if tg_op <> 'DELETE' then siguiente := new.curso_id; end if;
  end if;
  for objetivo in select id from public.inscripciones
    where curso_id = anterior or curso_id = siguiente order by id loop
    perform public.recalcular_resultado_academico(objetivo);
  end loop;
  return null;
end;
$$;
revoke all on function public.recalcular_academico_por_curso() from public, anon, authenticated;

-- Los triggers se ejecutan solo tras escrituras autorizadas por las RLS existentes.
drop trigger if exists resultado_academico_notas on public.avance_academico;
create trigger resultado_academico_notas after insert or update or delete
  on public.avance_academico for each row execute function public.recalcular_academico_por_inscripcion();
drop trigger if exists resultado_academico_versiculos on public.entregas_versiculos;
create trigger resultado_academico_versiculos after insert or update or delete
  on public.entregas_versiculos for each row execute function public.recalcular_academico_por_inscripcion();
drop trigger if exists resultado_academico_inscripcion on public.inscripciones;
create trigger resultado_academico_inscripcion after insert or update
  on public.inscripciones for each row execute function public.recalcular_academico_por_inscripcion();
drop trigger if exists resultado_academico_lecciones on public.lecciones;
create trigger resultado_academico_lecciones after insert or update or delete
  on public.lecciones for each row execute function public.recalcular_academico_por_curso();
drop trigger if exists resultado_academico_asignaciones on public.curso_versiculos;
create trigger resultado_academico_asignaciones after insert or update or delete
  on public.curso_versiculos for each row execute function public.recalcular_academico_por_curso();
drop trigger if exists resultado_academico_curso on public.cursos;
create trigger resultado_academico_curso after update of cantidad_lecciones
  on public.cursos for each row execute function public.recalcular_academico_por_curso();

-- Mantener resultados coherentes si cambia una nota, una entrega o el curso;
-- no cambia estado activa/finalizada ni certifica la graduación administrativa.
do $$
declare objetivo bigint;
begin
  for objetivo in select id from public.inscripciones order by id loop
    perform public.recalcular_resultado_academico(objetivo);
  end loop;
end;
$$;

notify pgrst, 'reload schema';


-- Fuente de Luz SS: administración de perfiles y roles.
-- Requiere las migraciones anteriores. No crea cuentas Auth, no almacena
-- contraseñas y no modifica perfiles existentes al ejecutarse.

create or replace function public.usuarios_admin_version()
returns integer language plpgsql stable security definer
set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.perfiles p join public.usuario_roles ur on ur.usuario_id=p.id
    join public.roles r on r.id=ur.rol_id
    where p.id=auth.uid() and p.activo and r.nombre='Administrador'
  ) then raise exception 'Solo un Administrador activo puede gestionar cuentas.' using errcode='42501'; end if;
  return 1;
end;
$$;
revoke all on function public.usuarios_admin_version() from public, anon;
grant execute on function public.usuarios_admin_version() to authenticated;

create or replace function public.listar_usuarios_admin(
  p_busqueda text default '', p_limite integer default 100, p_offset integer default 0
) returns table(id uuid, email text, nombre_completo text, activo boolean, rol text, created_at timestamptz)
language plpgsql stable security definer set search_path=public,pg_temp as $$
begin
  perform public.usuarios_admin_version();
  if p_limite is null or p_offset is null or p_limite<1 or p_limite>100 or p_offset<0 then
    raise exception 'Paginación no válida.';
  end if;
  return query
  select u.id, u.email::text, p.nombre_completo::text, coalesce(p.activo,false),
    case when exists(select 1 from public.usuario_roles ur join public.roles r on r.id=ur.rol_id
      where ur.usuario_id=u.id and r.nombre='Administrador') then 'Administrador'
    when exists(select 1 from public.usuario_roles ur join public.roles r on r.id=ur.rol_id
      where ur.usuario_id=u.id and r.nombre='Usuario') then 'Usuario' else null end,
    u.created_at
  from auth.users u left join public.perfiles p on p.id=u.id
  where coalesce(p_busqueda,'')='' or u.email ilike '%'||left(p_busqueda,200)||'%'
    or p.nombre_completo ilike '%'||left(p_busqueda,200)||'%'
  order by u.created_at, u.id limit p_limite offset p_offset;
end;
$$;
revoke all on function public.listar_usuarios_admin(text,integer,integer) from public, anon;
grant execute on function public.listar_usuarios_admin(text,integer,integer) to authenticated;

create or replace function public.guardar_usuario_admin(
  p_usuario_id uuid, p_nombre text, p_rol text, p_activo boolean
) returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare
  rol_id_elegido bigint;
  era_admin boolean;
  administradores integer;
begin
  -- Serializar cambios de acceso y revalidar DESPUÉS de obtener el bloqueo.
  perform pg_advisory_xact_lock(7611061400::bigint);
  perform public.usuarios_admin_version();
  if p_usuario_id is null or p_rol is null or p_rol not in ('Administrador','Usuario')
    or p_activo is null or p_nombre is null or length(trim(p_nombre))<2 or length(trim(p_nombre))>200 then
    raise exception 'Nombre, rol y estado son obligatorios y deben ser válidos.';
  end if;
  if not exists(select 1 from auth.users where auth.users.id=p_usuario_id) then
    raise exception 'La cuenta no existe en Supabase Auth.';
  end if;
  if p_usuario_id=auth.uid() and (not p_activo or p_rol<>'Administrador') then
    raise exception 'No puedes desactivar tu propia cuenta ni quitarte el rol Administrador.';
  end if;
  select exists(select 1 from public.perfiles p join public.usuario_roles ur on ur.usuario_id=p.id
    join public.roles r on r.id=ur.rol_id where p.id=p_usuario_id and p.activo and r.nombre='Administrador') into era_admin;
  if era_admin and (not p_activo or p_rol<>'Administrador') then
    select count(distinct p.id)::integer into administradores from public.perfiles p
      join public.usuario_roles ur on ur.usuario_id=p.id join public.roles r on r.id=ur.rol_id
      where p.activo and r.nombre='Administrador';
    if administradores<=1 then raise exception 'Debe quedar al menos un Administrador activo.'; end if;
  end if;
  select r.id into rol_id_elegido from public.roles r where r.nombre=p_rol;
  if rol_id_elegido is null then raise exception 'El rol solicitado no está configurado.'; end if;
  insert into public.perfiles(id,nombre_completo,activo) values(p_usuario_id,trim(p_nombre),p_activo)
    on conflict(id) do update set nombre_completo=excluded.nombre_completo,activo=excluded.activo;
  delete from public.usuario_roles where usuario_id=p_usuario_id;
  insert into public.usuario_roles(usuario_id,rol_id) values(p_usuario_id,rol_id_elegido);
  return p_usuario_id;
end;
$$;
revoke all on function public.guardar_usuario_admin(uuid,text,text,boolean) from public, anon;
grant execute on function public.guardar_usuario_admin(uuid,text,text,boolean) to authenticated;
-- Las mutaciones pasan por la RPC protegida; no se puede omitir su bloqueo
-- y protección del último Administrador con un UPDATE/DELETE directo de REST.
-- SELECT y las funciones/trigger propietarios de la base conservan su acceso.
revoke insert, update, delete on public.perfiles, public.usuario_roles from public, anon, authenticated;
notify pgrst, 'reload schema';


commit;
