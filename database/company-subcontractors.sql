begin;
create table public.acr_contractors(
 id uuid primary key default gen_random_uuid(),organization_id uuid not null references public.acr_organizations(id),
 name text not null check(length(btrim(name)) between 3 and 120),logo_data text not null default '' check(length(logo_data)<=300000 and (logo_data='' or logo_data ~ '^data:image/(png|jpeg|webp);base64,[A-Za-z0-9+/=]+$')),
 active boolean not null default true,created_by uuid not null references auth.users(id),created_at timestamptz not null default now(),unique(id,organization_id),unique(organization_id,name)
);
create table public.acr_contractor_memberships(
 contractor_id uuid not null,organization_id uuid not null,user_id uuid not null references auth.users(id),role text not null check(role in ('admin','member')),
 created_at timestamptz not null default now(),primary key(organization_id,user_id),foreign key(contractor_id,organization_id) references public.acr_contractors(id,organization_id)
);
create index acr_contractor_membership_lookup on public.acr_contractor_memberships(contractor_id,role);
alter table public.acr_contractors enable row level security;
alter table public.acr_contractor_memberships enable row level security;
revoke all on public.acr_contractors,public.acr_contractor_memberships from public,anon,authenticated;
grant select on public.acr_contractors,public.acr_contractor_memberships to authenticated;
create function acr_private.is_contractor_admin(cid uuid,uid uuid) returns boolean language sql stable security definer set search_path='' as $$
 select uid is not null and acr_private.has_platform_access(uid) and exists(select 1 from public.acr_contractors c join public.acr_contractor_memberships m on m.contractor_id=c.id and m.organization_id=c.organization_id where c.id=cid and c.active and m.user_id=uid and m.role='admin' and acr_private.is_approved_member(c.organization_id,uid))
$$;
revoke all on function acr_private.is_contractor_admin(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function acr_private.is_contractor_admin(uuid,uuid) to authenticated;
create policy "Approved company users consult contractor directory" on public.acr_contractors for select to authenticated using(
 acr_private.has_platform_access((select auth.uid())) and (acr_private.is_org_admin(organization_id,(select auth.uid())) or acr_private.is_approved_member(organization_id,(select auth.uid())))
);
create policy "Scoped contractor memberships" on public.acr_contractor_memberships for select to authenticated using(
 acr_private.has_platform_access((select auth.uid())) and (acr_private.is_org_admin(organization_id,(select auth.uid())) or user_id=(select auth.uid()) and acr_private.is_approved_member(organization_id,(select auth.uid())) or acr_private.is_contractor_admin(contractor_id,(select auth.uid())))
);
create function acr_private.manage_contractor(op text,oid uuid,cid uuid,input jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid();c public.acr_contractors;m public.acr_memberships;oldm public.acr_contractor_memberships;target uuid;requested text;result jsonb;
begin
 if uid is null or not acr_private.has_platform_access(uid) then raise exception 'Acceso no autorizado.' using errcode='42501';end if;
 if not exists(select 1 from public.acr_organizations where id=oid and active) then raise exception 'Selecciona una compañía activa.';end if;
 if op='create' then
  if not acr_private.is_platform_admin(uid) then raise exception 'Solo el administrador general puede crear subcontratistas.' using errcode='42501';end if;
  insert into public.acr_contractors(organization_id,name,logo_data,created_by) values(oid,btrim(input->>'name'),coalesce(input->>'logo_data',''),uid) returning * into c;
  return to_jsonb(c);
 end if;
 select * into c from public.acr_contractors where id=cid and organization_id=oid for update;
 if not found then raise exception 'Subcontratista no disponible para esta compañía.';end if;
 if op='update' then
  if not acr_private.is_platform_admin(uid) then raise exception 'Solo el administrador general puede editar subcontratistas.' using errcode='42501';end if;
  update public.acr_contractors set name=coalesce(nullif(btrim(input->>'name'),''),name),logo_data=coalesce(input->>'logo_data',logo_data),active=coalesce((input->>'active')::boolean,active) where id=cid returning * into c;
  return to_jsonb(c);
 end if;
 if not c.active or not (acr_private.is_org_admin(oid,uid) or acr_private.is_contractor_admin(cid,uid)) then raise exception 'No puedes administrar esta subcontratista.' using errcode='42501';end if;
 if op='roster' then
  select coalesce(jsonb_agg(jsonb_build_object('user_id',cm.user_id,'role',cm.role,'name',pm.display_name,'email',pm.email,'status',pm.status) order by pm.display_name),'[]'::jsonb) into result from public.acr_contractor_memberships cm join public.acr_memberships pm on pm.organization_id=cm.organization_id and pm.user_id=cm.user_id where cm.contractor_id=cid;
  return result;
 elsif op='reports' then
  select coalesce(jsonb_agg(to_jsonb(r)),'[]'::jsonb) into result from (select id,title,equipment,payload,updated_at from public.acr_corporate_investigations where organization_id=oid and payload->>'contractorId'=cid::text order by updated_at desc,id limit 100 offset greatest(0,least(coalesce((input->>'offset')::integer,0),100000))) r;
  return result;
 elsif op in ('assign','remove_member') then
  select * into m from public.acr_memberships where organization_id=oid and (case when input->>'user_id' is not null then user_id=(input->>'user_id')::uuid else lower(email)=lower(btrim(input->>'email')) end);
  if not found then raise exception 'El usuario debe estar registrado y afiliado a esta compañía.';end if;
  target:=m.user_id;
  perform pg_advisory_xact_lock(hashtextextended(oid::text||target::text,0));
  select * into oldm from public.acr_contractor_memberships where organization_id=oid and user_id=target for update;
  requested:=coalesce(input->>'role','member');
  if not acr_private.is_platform_admin(uid) and (requested<>'member' or oldm.role='admin' or oldm.contractor_id is not null and oldm.contractor_id<>cid) then raise exception 'Solo el administrador general puede asignar administradores o cambiar de subcontratista.' using errcode='42501';end if;
  if op='remove_member' then
   delete from public.acr_contractor_memberships where organization_id=oid and contractor_id=cid and user_id=target;
   return jsonb_build_object('removed',true);
  end if;
  if m.status<>'approved' then raise exception 'Aprueba primero la afiliación del usuario a la compañía mandante.';end if;
  if requested not in ('admin','member') then raise exception 'Rol no válido.';end if;
  insert into public.acr_contractor_memberships(contractor_id,organization_id,user_id,role) values(cid,oid,target,requested) on conflict(organization_id,user_id) do update set contractor_id=excluded.contractor_id,role=excluded.role;
  return jsonb_build_object('assigned',true);
 end if;
 raise exception 'Operación no admitida.';
end $$;
revoke all on function acr_private.manage_contractor(text,uuid,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function acr_private.manage_contractor(text,uuid,uuid,jsonb) to authenticated;
create function public.acr_manage_contractor(p_op text,p_organization uuid,p_id uuid default null,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select acr_private.manage_contractor($1,$2,$3,$4)$$;
revoke all on function public.acr_manage_contractor(text,uuid,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.acr_manage_contractor(text,uuid,uuid,jsonb) to authenticated;
-- Resolve attribution on the server; never trust a submitted logo or contractor name.
create function acr_private.validate_report_contractor() returns trigger language plpgsql security definer set search_path='' as $$
declare c public.acr_contractors;cid uuid;
begin
 if nullif(new.payload->>'contractorId','') is null then new.payload:=new.payload-'contractorBrand';return new;end if;
 cid:=(new.payload->>'contractorId')::uuid;
 select * into c from public.acr_contractors where id=cid and organization_id=new.organization_id;
 if not found then raise exception 'La subcontratista no pertenece a la compañía del informe.';end if;
 if not c.active then
  if tg_op='UPDATE' and old.payload->>'contractorId'=cid::text then new.payload:=jsonb_set(new.payload,'{contractorBrand}',old.payload->'contractorBrand');return new;end if;
  raise exception 'La subcontratista no está activa.';
 end if;
 if not acr_private.is_org_admin(new.organization_id,auth.uid()) and not exists(select 1 from public.acr_contractor_memberships where organization_id=new.organization_id and contractor_id=cid and user_id=auth.uid()) then raise exception 'No puedes atribuir informes a esta subcontratista.' using errcode='42501';end if;
 new.payload:=jsonb_set(new.payload,'{contractorBrand}',jsonb_build_object('id',c.id,'organizationId',c.organization_id,'name',c.name,'logo',c.logo_data));
 return new;
end $$;
revoke all on function acr_private.validate_report_contractor() from public,anon,authenticated,service_role;
create trigger acr_report_contractor_check before insert or update on public.acr_corporate_investigations for each row execute function acr_private.validate_report_contractor();
-- Save handovers with an automatically captured event log and optional extra notes.
alter table public.acr_shift_handover_notes drop constraint acr_shift_handover_notes_data_check;
alter table public.acr_shift_handover_notes add constraint acr_shift_handover_notes_data_check check(
 jsonb_typeof(data)='object' and octet_length(data::text)<=120000 and jsonb_typeof(data->'notes')='string' and length(data->>'notes')<=30000
 and (length(btrim(data->>'notes'))>0 or case when jsonb_typeof(data->'events')='array' then jsonb_array_length(data->'events')>0 else false end)
 and data->>'period' in ('daily','weekly','custom') and data->>'shift' in ('A','B','all')
);
alter table public.acr_shift_handover_notes drop constraint acr_shift_handover_required_fields;
alter table public.acr_shift_handover_notes add constraint acr_shift_handover_required_fields check(
 data ?& array['notes','period','shift','from','to','start','end','reporter'] and length(data->>'reporter') between 1 and 180
 and data->>'from' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and data->>'to' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and data->>'start'<=data->>'end'
);
notify pgrst,'reload schema';
commit;
