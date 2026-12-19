begin;
create table public.acr_maintenance_workspaces(organization_id uuid primary key references public.acr_organizations(id),revision integer not null default 0,payload jsonb not null default '{"assets":{}}',updated_at timestamptz not null default now(),updated_by uuid references auth.users(id));
alter table public.acr_maintenance_workspaces enable row level security;
revoke all on public.acr_maintenance_workspaces from anon,authenticated;
grant select on public.acr_maintenance_workspaces to authenticated;
create policy maintenance_admin_read on public.acr_maintenance_workspaces for select to authenticated using(acr_private.has_platform_access((select auth.uid())) and acr_private.is_org_admin(organization_id,(select auth.uid())));
create table public.acr_maintenance_audit(id bigint generated always as identity primary key,organization_id uuid not null references public.acr_organizations(id),revision integer not null,actor uuid not null references auth.users(id),actor_label text not null,operation text not null,changes jsonb not null,created_at timestamptz not null default now());
alter table public.acr_maintenance_audit enable row level security;
revoke all on public.acr_maintenance_audit from anon,authenticated;
grant select on public.acr_maintenance_audit to authenticated;
create policy maintenance_audit_read on public.acr_maintenance_audit for select to authenticated using(acr_private.has_platform_access((select auth.uid())) and acr_private.is_org_admin(organization_id,(select auth.uid())));
create index maintenance_audit_org on public.acr_maintenance_audit(organization_id,revision desc);
create function acr_private.save_maintenance(oid uuid,expected integer,body jsonb,operation text) returns jsonb language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid();old public.acr_maintenance_workspaces;code text;a jsonb;e jsonb;p record;o jsonb;delta jsonb;actor_name text;reason text;when_at timestamptz;v numeric;tasks text[]:=array['electrical','drive','mechanical','pulleys','tension','bearings'];
begin
 if uid is null or not acr_private.has_platform_access(uid) or not acr_private.is_org_admin(oid,uid) or not exists(select 1 from public.acr_organizations where id=oid and active) then raise exception 'Solo administradores de esta compañía.' using errcode='42501';end if;
 if body is null or jsonb_typeof(body->'assets') is distinct from 'object' or octet_length(body::text)>4000000 or operation is null or length(operation)>120 then raise exception 'Datos de mantenimiento no válidos o demasiado grandes.';end if;
 reason:=btrim(coalesce(body->>'reason',''));if length(reason)>2000 then raise exception 'Motivo demasiado largo.';end if;body:=body-'reason';
 perform pg_advisory_xact_lock(hashtextextended(oid::text||'maintenance',0));
 select * into old from public.acr_maintenance_workspaces where organization_id=oid for update;
 if coalesce(old.revision,0) is distinct from expected then raise exception 'Otra persona actualizó las mantenciones. Actualiza antes de guardar.' using errcode='40001';end if;
 for code,a in select * from jsonb_each(body->'assets') loop
  if code not in ('03','04','05','06','07','08','09','10','11','12C','13','14','15','16','17','18','19','20','21','22','23','24','25','26','27','28','29','30','31','32','32A','33','34','35','36','37','38','39','40','41','42','43','44','45','46','47','48','49','50','51','52','53') or jsonb_typeof(a->'plan') is distinct from 'object' or jsonb_typeof(a->'states') is distinct from 'array' or jsonb_typeof(a->'interventions') is distinct from 'array' then raise exception 'Equipo o estructura de datos no válidos.';end if;
  for p in select * from jsonb_each(a->'plan') loop
   if not p.key=any(tasks) then raise exception 'Actividad no válida.';end if;
   if p.value<>'null'::jsonb then v:=(p.value::text)::numeric;if v::text='NaN' or v<=0 or v>3650 then raise exception 'Frecuencia fuera de rango.';end if;end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(a->'states') x group by x->>'id' having count(*)>1) or exists(select 1 from jsonb_array_elements(a->'states') x group by (x->>'at')::timestamptz having count(*)>1) or exists(select 1 from jsonb_array_elements(a->'interventions') x group by x->>'id' having count(*)>1) then raise exception 'Identificadores o estados duplicados.';end if;
  if exists(select 1 from jsonb_array_elements(a->'interventions') x group by x->>'activity',x->>'type',(x->>'at')::timestamptz having count(*)>1) then raise exception 'Intervención duplicada para actividad, tipo y fecha.';end if;
  for e in select * from jsonb_array_elements((a->'states')||(a->'interventions')) loop
   when_at:=(e->>'at')::timestamptz;if coalesce(e->>'id','')='' or when_at is null or not isfinite(when_at) or when_at>now()+interval '5 minutes' or length(coalesce(e->>'author','')) not between 1 and 160 or length(coalesce(e->>'notes',''))>4000 then raise exception 'Fecha, responsable u observación no válidos.';end if;
  end loop;
  for e in select * from jsonb_array_elements(a->'states') loop
   if e->>'state' is null or e->>'state' not in ('operating','stopped') then raise exception 'Estado operativo no válido.';end if;
  end loop;
  for e in select * from jsonb_array_elements(a->'interventions') loop
   if e->>'activity' is null or not (e->>'activity'=any(tasks)) or e->>'type' is null or e->>'type' not in ('initial','full','inspection','repair') then raise exception 'Intervención no válida.';end if;
   if e->'evidence' is not null and (jsonb_typeof(e->'evidence')<>'array' or jsonb_array_length(e->'evidence')>3) then raise exception 'Máximo tres evidencias.';end if;
   for o in select * from jsonb_array_elements(coalesce(e->'evidence','[]')) loop
    if coalesce(o->>'path','') not like oid::text||'/'||code||'/%' or position('..' in o->>'path')>0 or length(coalesce(o->>'name',''))>200 then raise exception 'Evidencia fuera del equipo autorizado.';end if;
   end loop;
  end loop;
  if exists(select 1 from jsonb_array_elements(a->'interventions') x where x->>'type'='initial' group by x->>'activity' having count(*)>1) then raise exception 'Una fecha inicial por actividad.';end if;
  if exists(select 1 from jsonb_array_elements(a->'interventions') i join jsonb_array_elements(a->'interventions') f on i->>'activity'=f->>'activity' where i->>'type'='initial' and f->>'type'='full' and (i->>'at')::timestamptz>=(f->>'at')::timestamptz) then raise exception 'La fecha inicial debe preceder las mantenciones completas posteriores.';end if;
 end loop;
 -- Preserve every asset and event identity. Corrections require a reason and are audited.
 for code,a in select * from jsonb_each(coalesce(old.payload->'assets','{}')) loop
  if not (body->'assets') ? code then raise exception 'No se eliminan equipos con historial.';end if;
  for p in select 'states' as kind union all select 'interventions' loop
   for e in select * from jsonb_array_elements(a->p.kind) loop
    select x into o from jsonb_array_elements(body->'assets'->code->p.kind) x where x->>'id'=e->>'id';
    if o is null then raise exception 'No se eliminan eventos del historial.';end if;
    if o is distinct from e and length(reason)<10 then raise exception 'Explica la corrección del historial (mínimo 10 caracteres).';end if;
   end loop;
  end loop;
 end loop;
 -- The old and new primary trains cannot overlap in operating time, including backdated changes.
 if exists(
  with timeline as(select x.key as code,(ev.value->>'at')::timestamptz as start_at,lead((ev.value->>'at')::timestamptz,1,'infinity') over(partition by x.key order by (ev.value->>'at')::timestamptz) as end_at,ev.value->>'state' as state from jsonb_each(body->'assets') x cross join lateral jsonb_array_elements(x.value->'states') ev(value) where x.key in ('30','31','32','47','48','49'))
  select 1 from timeline a join timeline b on a.code in ('30','31','32') and b.code in ('47','48','49') and a.state='operating' and b.state='operating' and a.start_at<b.end_at and b.start_at<a.end_at
 ) then raise exception 'Los conjuntos antiguo y nuevo no pueden estar operativos simultáneamente. Usa Cambiar conjunto en servicio.';end if;
 select coalesce(jsonb_agg(jsonb_build_object('equipment',coalesce(a.key,b.key),'before',a.value,'after',b.value)),'[]') into delta from jsonb_each(coalesce(old.payload->'assets','{}')) a full join jsonb_each(body->'assets') b on a.key=b.key where a.value is distinct from b.value;
 select coalesce(nullif(raw_user_meta_data->>'full_name',''),email,'Administrador') into actor_name from auth.users where id=uid;
 insert into public.acr_maintenance_workspaces(organization_id,revision,payload,updated_by) values(oid,expected+1,body,uid) on conflict(organization_id) do update set revision=excluded.revision,payload=excluded.payload,updated_by=uid,updated_at=now();
 insert into public.acr_maintenance_audit(organization_id,revision,actor,actor_label,operation,changes) values(oid,expected+1,uid,actor_name,operation,jsonb_build_object('reason',reason,'items',delta));
 return jsonb_build_object('revision',expected+1,'payload',body);
end $$;
revoke all on function acr_private.save_maintenance(uuid,integer,jsonb,text) from public,anon,authenticated,service_role;
grant execute on function acr_private.save_maintenance(uuid,integer,jsonb,text) to authenticated;
create function public.acr_save_maintenance(p_organization uuid,p_revision integer,p_payload jsonb,p_operation text) returns jsonb language sql security invoker set search_path='' as $$select acr_private.save_maintenance($1,$2,$3,$4)$$;
revoke all on function public.acr_save_maintenance(uuid,integer,jsonb,text) from public,anon,authenticated,service_role;
grant execute on function public.acr_save_maintenance(uuid,integer,jsonb,text) to authenticated;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('acr-maintenance-evidence','acr-maintenance-evidence',false,5242880,array['image/png','image/jpeg','image/webp','application/pdf']);
create function acr_private.maintenance_file_allowed(path text) returns boolean language sql stable security invoker set search_path='' as $$select case when split_part(path,'/',1) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then acr_private.has_platform_access(auth.uid()) and acr_private.is_org_admin(split_part(path,'/',1)::uuid,auth.uid()) and exists(select 1 from public.acr_organizations where id=split_part(path,'/',1)::uuid and active) else false end$$;
revoke all on function acr_private.maintenance_file_allowed(text) from public,anon,authenticated;
grant execute on function acr_private.maintenance_file_allowed(text) to authenticated;
create policy maintenance_file_read on storage.objects for select to authenticated using(bucket_id='acr-maintenance-evidence' and acr_private.maintenance_file_allowed(name));
create policy maintenance_file_insert on storage.objects for insert to authenticated with check(bucket_id='acr-maintenance-evidence' and acr_private.maintenance_file_allowed(name));
commit;
