begin;
alter table public.acr_crusher_audit add column if not exists changes jsonb not null default '{}';
alter table public.acr_crusher_audit add column if not exists actor_label text not null default '';
create or replace function acr_private.save_crusher_workspace(oid uuid,eq text,expected integer,body jsonb,operation text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); old public.acr_crusher_workspaces; c jsonb;r jsonb;o jsonb; lim numeric;initial numeric;value numeric; t timestamptz; start_t timestamptz; end_t timestamptz; reason text; edits jsonb; actor_name text;
begin
 if uid is null or not acr_private.has_platform_access(uid) or not acr_private.is_org_admin(oid,uid) or not exists(select 1 from public.acr_organizations where id=oid and active) then raise exception 'Solo administradores de esta compañía.' using errcode='42501';end if;
 if eq is null or eq not in ('mk2-lomas1','mk2-lomas2','symons','mp1000-l1','mp1000-l2') then raise exception 'Equipo no válido.';end if;
 if body is null or jsonb_typeof(body)<>'object' or jsonb_typeof(body->'campaigns') is distinct from 'array' or jsonb_typeof(body->'readings') is distinct from 'array' or jsonb_typeof(body->'commitments') is distinct from 'array' or octet_length(body::text)>4000000 then raise exception 'Datos incompletos o archivo demasiado grande.';end if;
 if operation is null or length(operation)>100 then raise exception 'Operación no válida.';end if;
 perform pg_advisory_xact_lock(hashtextextended(oid::text||eq,0));
 select * into old from public.acr_crusher_workspaces where organization_id=oid and equipment=eq for update;
 if coalesce(old.revision,0) is distinct from expected then raise exception 'Otra persona modificó este equipo. Actualiza antes de guardar.' using errcode='40001';end if;
 reason:=btrim(coalesce(body->>'correctionReason',''));if length(reason)>2000 then raise exception 'Motivo demasiado largo.';end if;body:=body-'correctionReason';
 -- IDs, intervals and values are verified independently of the browser.
 if exists(select 1 from jsonb_array_elements(body->'campaigns') a group by a->>'id' having count(*)>1) or exists(select 1 from jsonb_array_elements(body->'readings') a group by (a->>'at')::timestamptz having count(*)>1) then raise exception 'Hay campañas o registros duplicados.';end if;
 for c in select * from jsonb_array_elements(body->'campaigns') loop
  if coalesce(c->>'id','')='' or length(coalesce(c->>'number','')) not between 1 and 60 or c->>'component' is null or (eq like 'mk2-%' and c->>'component' not in ('poste','concavas')) or (eq not like 'mk2-%' and c->>'component'<>'revestimientos') then raise exception 'Campaña o componente no válido.';end if;
  if length(coalesce(c->>'provider',''))>120 or length(coalesce(c->>'profile',''))>120 then raise exception 'Proveedor o perfil demasiado largo.';end if;
  start_t:=(c->>'start')::timestamptz;end_t:=nullif(c->>'end','')::timestamptz;
  if start_t is null or not isfinite(start_t) or (end_t is not null and (not isfinite(end_t) or end_t<start_t or end_t>now()+interval '5 minutes')) or start_t>now()+interval '5 minutes' then raise exception 'Fechas de campaña no válidas.';end if;
  if end_t is not null and exists(select 1 from jsonb_array_elements(body->'readings') b where (b->>'at')::timestamptz>start_t and (b->>'at')::timestamptz>end_t and exists(select 1 from jsonb_array_elements(coalesce(old.payload->'campaigns','[]')) oc where oc->>'id'=c->>'id' and oc->>'end' is null) and not exists(select 1 from jsonb_array_elements(body->'campaigns') nc where nc->>'component'=c->>'component' and (nc->>'start')::timestamptz>=end_t and (nc->>'start')::timestamptz<(b->>'at')::timestamptz)) then raise exception 'La finalización deja registros fuera de campaña.';end if;
  if c->>'component'<>'concavas' then
   initial:=(c->>'initial')::numeric;lim:=(c->>'limit')::numeric;
   if initial is null or lim is null or initial::text='NaN' or lim::text='NaN' or initial<0 or initial>100000 or lim<=0 or lim>100000 or (eq like 'mk2-%' and (initial>=lim or lim>100)) or (eq not like 'mk2-%' and initial<lim) then raise exception 'Altura de entrada o límite no válido.';end if;
  end if;
  if exists(select 1 from jsonb_array_elements(body->'campaigns') b where b->>'id'<>c->>'id' and b->>'component'=c->>'component' and (b->>'start')::timestamptz<coalesce(end_t,'infinity') and coalesce(nullif(b->>'end','')::timestamptz,'infinity')>start_t) then raise exception 'Las campañas del mismo componente no pueden superponerse.';end if;
 end loop;
 for r in select * from jsonb_array_elements(body->'readings') loop
  t:=(r->>'at')::timestamptz;value:=(r->>'tonnes')::numeric;
  if t is null or not isfinite(t) or t>now()+interval '5 minutes' or value is null or value::text='NaN' or value<0 or value>1000000 or length(coalesce(r->>'author','')) not between 1 and 160 or length(coalesce(r->>'notes',''))>2000 then raise exception 'Registro diario no válido.';end if;
  if not exists(select 1 from jsonb_array_elements(body->'campaigns') b where b->>'component' in ('poste','revestimientos') and t>(b->>'start')::timestamptz and t<=coalesce(nullif(b->>'end','')::timestamptz,'infinity')) then raise exception 'El registro debe corresponder a una campaña de poste o revestimientos.';end if;
  if r->>'kind' is null or r->>'kind' not in ('measurement','adjustment') then raise exception 'Tipo de registro no válido.';end if;
  if r->>'value' is not null then
   value:=(r->>'value')::numeric;
   select b into c from jsonb_array_elements(body->'campaigns') b where b->>'component' in ('poste','revestimientos') and t>(b->>'start')::timestamptz and t<=coalesce(nullif(b->>'end','')::timestamptz,'infinity');
   if value::text='NaN' or value<0 or (eq like 'mk2-%' and value>100) or (eq not like 'mk2-%' and value>(c->>'initial')::numeric) then raise exception 'Medición fuera del rango del componente.';end if;
  end if;
  if r->>'setting' is not null and ((r->>'setting')::numeric<0 or (r->>'setting')::numeric>100000 or (r->>'setting')::numeric::text='NaN') then raise exception 'Setting no válido.';end if;
 end loop;
 -- Existing identities cannot be deleted or silently moved to another component.
 for c in select * from jsonb_array_elements(coalesce(old.payload->'campaigns','[]')) loop
  select b into o from jsonb_array_elements(body->'campaigns') b where b->>'id'=c->>'id';
  if o is null then raise exception 'No se eliminan campañas; finalízalas para conservar el historial.';end if;
  if o->>'component' is distinct from c->>'component' then raise exception 'No se cambia el componente de una campaña existente.';end if;
  if c->>'end' is not null then
   if o->>'end' is distinct from c->>'end' then raise exception 'Una campaña finalizada no se reabre ni cambia su fecha de cierre.';end if;
   if c is distinct from o or
    (select coalesce(jsonb_agg(b order by b->>'at'),'[]') from jsonb_array_elements(coalesce(old.payload->'readings','[]')) b where (b->>'at')::timestamptz>(c->>'start')::timestamptz and (b->>'at')::timestamptz<=(c->>'end')::timestamptz)
    is distinct from
    (select coalesce(jsonb_agg(b order by b->>'at'),'[]') from jsonb_array_elements(body->'readings') b where (b->>'at')::timestamptz>(c->>'start')::timestamptz and (b->>'at')::timestamptz<=(c->>'end')::timestamptz)
   then if length(reason)<10 then raise exception 'Para corregir un dato histórico de campaña finalizada, explica el motivo (mínimo 10 caracteres).';end if;end if;
  end if;
 end loop;
 for c in select * from jsonb_array_elements(body->'campaigns') loop
  if length(coalesce(c->>'retirementNotes',''))>2000 or length(coalesce(c->>'retirementReason',''))>120 then raise exception 'Motivo u observaciones de retiro demasiado largos.';end if;
  if c->>'end' is not null then
   if c->>'component'<>'concavas' then
    value:=nullif(c->>'retirementValue','')::numeric;
    if value is not null and (value::text='NaN' or value<0 or (eq like 'mk2-%' and value>100) or (eq not like 'mk2-%' and value>(c->>'initial')::numeric)) then raise exception 'Medición de retiro fuera de rango.';end if;
    if not exists(select 1 from jsonb_array_elements(coalesce(old.payload->'campaigns','[]')) b where b->>'id'=c->>'id' and b->>'end' is not null) and (value is null or coalesce(c->>'retirementReason','')='') then raise exception 'Registra la medición final y el motivo de retiro.';end if;
   end if;
  elsif c->>'retirementValue' is not null or c->>'retirementReason' is not null then raise exception 'La medición de retiro corresponde a una campaña finalizada.';end if;
 end loop;
 for c in select * from jsonb_array_elements(body->'commitments') loop
  if not exists(select 1 from jsonb_array_elements(body->'campaigns') b where b->>'id'=c->>'campaign') or c->>'key' is null or c->>'key' not in ('limit','stock','window') or length(coalesce(c->>'owner',''))>160 or jsonb_typeof(c->'done') is distinct from 'boolean' or length(coalesce(c->>'notes',''))>4000 then raise exception 'Compromiso no válido.';end if;
  if nullif(c->>'due','') is not null then perform (c->>'due')::date;end if;
 end loop;
 if exists(select 1 from jsonb_array_elements(body->'commitments') a group by a->>'campaign',a->>'key' having count(*)>1) then raise exception 'Compromisos duplicados.';end if;
 insert into public.acr_crusher_workspaces(organization_id,equipment,revision,payload,updated_by) values(oid,eq,expected+1,body,uid)
 on conflict(organization_id,equipment) do update set revision=excluded.revision,payload=excluded.payload,updated_by=uid,updated_at=now();
 select coalesce(jsonb_agg(jsonb_build_object('kind',n.kind,'id',n.key,'before',n.before_value,'after',n.after_value)),'[]') into edits from (
  select 'campaign' as kind,coalesce(a->>'id',b->>'id') as key,a as before_value,b as after_value from jsonb_array_elements(coalesce(old.payload->'campaigns','[]')) a full join jsonb_array_elements(body->'campaigns') b on a->>'id'=b->>'id' where a is distinct from b
  union all
  select 'reading',coalesce(a->>'at',b->>'at'),a,b from jsonb_array_elements(coalesce(old.payload->'readings','[]')) a full join jsonb_array_elements(body->'readings') b on a->>'at'=b->>'at' where a is distinct from b
  union all
  select 'commitment',coalesce(a->>'campaign',b->>'campaign')||':'||coalesce(a->>'key',b->>'key'),a,b from jsonb_array_elements(coalesce(old.payload->'commitments','[]')) a full join jsonb_array_elements(body->'commitments') b on a->>'campaign'=b->>'campaign' and a->>'key'=b->>'key' where a is distinct from b
 ) n;
 select coalesce(nullif(raw_user_meta_data->>'full_name',''),email,'Administrador') into actor_name from auth.users where id=uid;
 insert into public.acr_crusher_audit(organization_id,equipment,revision,actor,operation,changes,actor_label) values(oid,eq,expected+1,uid,operation,jsonb_build_object('reason',reason,'items',edits),actor_name);
 return jsonb_build_object('revision',expected+1,'payload',body);
end $$;

commit;
