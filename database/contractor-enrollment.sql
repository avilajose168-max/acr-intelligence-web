begin;
create table public.acr_contractor_requests(
 id uuid primary key default gen_random_uuid(),organization_id uuid not null references public.acr_organizations(id),contractor_id uuid not null,
 user_id uuid not null references auth.users(id),display_name text not null default '',email text not null default '',requested_role text not null default 'member' check(requested_role in ('member','admin')),
 status text not null default 'pending' check(status in ('pending','approved','rejected')),assigned_role text check(assigned_role in ('member','admin')),
 created_at timestamptz not null default now(),decided_at timestamptz,decided_by uuid references auth.users(id),
 unique(organization_id,user_id),foreign key(contractor_id,organization_id) references public.acr_contractors(id,organization_id)
);
create index acr_contractor_pending_requests on public.acr_contractor_requests(organization_id,status,created_at);
alter table public.acr_contractor_requests enable row level security;
revoke all on public.acr_contractor_requests from public,anon,authenticated;
grant select on public.acr_contractor_requests to authenticated;
create policy "General administrator or own enrollment request" on public.acr_contractor_requests for select to authenticated using(
 (user_id=(select auth.uid())) or (acr_private.has_platform_access((select auth.uid())) and acr_private.is_platform_admin((select auth.uid())))
);
-- The public directory stores only the names and identifiers needed at registration.
create table public.acr_signup_contractor_directory(
 contractor_id uuid primary key references public.acr_contractors(id) on delete cascade,
 organization_id uuid not null references public.acr_organizations(id),name text not null,active boolean not null
);
alter table public.acr_signup_contractor_directory enable row level security;
revoke all on public.acr_signup_contractor_directory from public,anon,authenticated;
grant select on public.acr_signup_contractor_directory to anon,authenticated;
create policy "Registration reads active names only" on public.acr_signup_contractor_directory for select to anon,authenticated using(active);
insert into public.acr_signup_contractor_directory(contractor_id,organization_id,name,active)
select c.id,c.organization_id,c.name,c.active and o.active from public.acr_contractors c join public.acr_organizations o on o.id=c.organization_id;
create function acr_private.sync_signup_contractor_directory() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into public.acr_signup_contractor_directory(contractor_id,organization_id,name,active)
 values(new.id,new.organization_id,new.name,new.active and coalesce((select active from public.acr_organizations where id=new.organization_id),false))
 on conflict(contractor_id) do update set organization_id=excluded.organization_id,name=excluded.name,active=excluded.active;
 return new;
end $$;
revoke all on function acr_private.sync_signup_contractor_directory() from public,anon,authenticated,service_role;
create trigger acr_sync_signup_contractor after insert or update on public.acr_contractors for each row execute function acr_private.sync_signup_contractor_directory();
create function acr_private.sync_signup_contractor_company() returns trigger language plpgsql security definer set search_path='' as $$
begin
 update public.acr_signup_contractor_directory d set active=new.active and c.active from public.acr_contractors c where d.contractor_id=c.id and c.organization_id=new.id;
 return new;
end $$;
revoke all on function acr_private.sync_signup_contractor_company() from public,anon,authenticated,service_role;
create trigger acr_sync_signup_contractor_company after update of active on public.acr_organizations for each row execute function acr_private.sync_signup_contractor_company();
create or replace function public.acr_signup_contractors(p_organization uuid) returns table(id uuid,name text) language sql stable security invoker set search_path='' as $$
 select contractor_id as id,name from public.acr_signup_contractor_directory where organization_id=p_organization and active order by name,contractor_id
$$;
revoke all on function public.acr_signup_contractors(uuid) from public,anon,authenticated,service_role;
grant execute on function public.acr_signup_contractors(uuid) to anon,authenticated;
notify pgrst,'reload schema';

create function acr_private.queue_contractor_request(uid uuid,oid uuid,cid uuid,requested text) returns jsonb language plpgsql security definer set search_path='' as $$
declare u auth.users;prior public.acr_contractor_requests;r public.acr_contractor_requests;
begin
 if not exists(select 1 from public.acr_contractors c join public.acr_organizations o on o.id=c.organization_id where c.id=cid and c.organization_id=oid and c.active and o.active) then raise exception 'La subcontratista no pertenece a esa compañía o no está activa.';end if;
 select * into u from auth.users where id=uid;
 if not found then raise exception 'Usuario no disponible.';end if;
 perform pg_advisory_xact_lock(hashtextextended(oid::text||uid::text,0));
 select * into prior from public.acr_contractor_requests where organization_id=oid and user_id=uid for update;
 if prior.status in ('pending','approved') and prior.contractor_id=cid then return jsonb_build_object('id',prior.id,'status',prior.status);end if;
 if exists(select 1 from public.acr_contractor_memberships where organization_id=oid and user_id=uid) then return jsonb_build_object('status','assigned');end if;
 insert into public.acr_memberships(organization_id,user_id,email,display_name,role,status,requested_role)
 values(oid,uid,coalesce(u.email,''),left(coalesce(u.raw_user_meta_data->>'display_name',''),120),'member','pending','member') on conflict(organization_id,user_id) do nothing;
 insert into public.acr_contractor_requests(organization_id,contractor_id,user_id,email,display_name,requested_role)
 values(oid,cid,uid,coalesce(u.email,''),left(coalesce(u.raw_user_meta_data->>'display_name',''),120),case when requested='admin' then 'admin' else 'member' end)
 on conflict(organization_id,user_id) do update set contractor_id=excluded.contractor_id,requested_role=excluded.requested_role,status='pending',assigned_role=null,created_at=now(),decided_at=null,decided_by=null returning * into r;
 return jsonb_build_object('id',r.id,'status',r.status);
end $$;
revoke all on function acr_private.queue_contractor_request(uuid,uuid,uuid,text) from public,anon,authenticated,service_role;
create function acr_private.request_contractor(oid uuid,cid uuid,requested text) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Inicia sesión para solicitar afiliación.' using errcode='42501';end if;
 return acr_private.queue_contractor_request(auth.uid(),oid,cid,requested);
end $$;
revoke all on function acr_private.request_contractor(uuid,uuid,text) from public,anon,authenticated,service_role;
grant execute on function acr_private.request_contractor(uuid,uuid,text) to authenticated;
create function public.acr_request_contractor_membership(p_organization uuid,p_contractor uuid,p_requested_role text default 'member') returns jsonb language sql security invoker set search_path='' as $$select acr_private.request_contractor($1,$2,$3)$$;
revoke all on function public.acr_request_contractor_membership(uuid,uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.acr_request_contractor_membership(uuid,uuid,text) to authenticated;

create or replace function acr_private.enroll_from_signup() returns trigger language plpgsql security definer set search_path='' as $$
declare requested_org uuid;requested text;requested_contractor uuid;
begin
 begin requested_org:=nullif(new.raw_user_meta_data->>'acr_organization_id','')::uuid;exception when invalid_text_representation then requested_org:=null;end;
 begin requested_contractor:=nullif(new.raw_user_meta_data->>'acr_contractor_id','')::uuid;exception when invalid_text_representation then requested_contractor:=null;end;
 if requested_org is not null and exists(select 1 from public.acr_organizations where id=requested_org and active) then
  if requested_contractor is not null then
   -- Metadata is only a request. Neither company nor contractor permissions are granted.
   if exists(select 1 from public.acr_contractors where id=requested_contractor and organization_id=requested_org and active) then
    perform acr_private.queue_contractor_request(new.id,requested_org,requested_contractor,new.raw_user_meta_data->>'acr_contractor_requested_role');
   else
    insert into public.acr_memberships(organization_id,user_id,display_name,email,role,status,requested_role) values(requested_org,new.id,left(coalesce(new.raw_user_meta_data->>'display_name',''),120),coalesce(new.email,''),'member','pending','member') on conflict(organization_id,user_id) do nothing;
   end if;
  else
   requested:=case when new.raw_user_meta_data->>'acr_requested_role'='admin' then 'admin' else 'member' end;
   insert into public.acr_memberships(organization_id,user_id,display_name,email,role,status,requested_role) values(requested_org,new.id,left(coalesce(new.raw_user_meta_data->>'display_name',''),120),coalesce(new.email,''),'member','pending',requested) on conflict(organization_id,user_id) do nothing;
  end if;
 end if;
 return new;
end $$;
-- General administrators already have UPDATE permission; allow their intended ordinary-member approvals too.
create or replace function acr_private.enforce_membership_role_separation() returns trigger language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid();platform boolean;is_same_company_admin boolean;
begin
 if actor is null then return new;end if;
 platform:=acr_private.is_platform_admin(actor);
 is_same_company_admin:=exists(select 1 from public.acr_memberships where organization_id=old.organization_id and user_id=actor and role='admin' and status='approved');
 if new.organization_id is distinct from old.organization_id or new.user_id is distinct from old.user_id or new.requested_role is distinct from old.requested_role or new.email is distinct from old.email or new.display_name is distinct from old.display_name or new.created_at is distinct from old.created_at then raise exception 'No puedes cambiar identidad, empresa o solicitud del usuario' using errcode='42501';end if;
 if old.user_id=actor and (new.role is distinct from old.role or new.status is distinct from old.status) then raise exception 'No puedes modificar tus propios permisos corporativos' using errcode='42501';end if;
 if not platform and new.status='approved' and old.status<>'approved' and exists(select 1 from public.acr_contractor_requests where organization_id=old.organization_id and user_id=old.user_id and status='pending') then raise exception 'Las solicitudes de subcontratistas requieren aprobación del administrador general.' using errcode='42501';end if;
 if old.role='admin' or new.role='admin' or old.requested_role='admin' then
  if not platform then raise exception 'Solo el administrador general puede autorizar administradores de empresas' using errcode='42501';end if;
 elsif not platform and not is_same_company_admin then raise exception 'Solo un administrador aprobado de esta compañía puede aprobar usuarios' using errcode='42501';end if;
 if new.role='admin' and new.status<>'approved' then raise exception 'Un administrador debe estar aprobado' using errcode='23514';end if;
 return new;
end $$;
create function acr_private.review_contractor_request(rid uuid,decision text,chosen_role text) returns jsonb language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid();r public.acr_contractor_requests;
begin
 if uid is null or not acr_private.has_platform_access(uid) or not acr_private.is_platform_admin(uid) then raise exception 'Solo el administrador general puede aprobar solicitudes de subcontratistas.' using errcode='42501';end if;
 if decision not in ('approved','rejected') or decision is null or chosen_role not in ('member','admin') or chosen_role is null then raise exception 'Decisión o rol no válido.';end if;
 select * into r from public.acr_contractor_requests where id=rid;
 if not found then raise exception 'La solicitud no está disponible.';end if;
 perform pg_advisory_xact_lock(hashtextextended(r.organization_id::text||r.user_id::text,0));
 select * into r from public.acr_contractor_requests where id=rid for update;
 if r.status<>'pending' then raise exception 'La solicitud ya fue resuelta.';end if;
 if r.user_id=uid then raise exception 'No puedes aprobar tu propia solicitud.' using errcode='42501';end if;
 if decision='approved' then
  if not exists(select 1 from public.acr_contractors c join public.acr_organizations o on o.id=c.organization_id and o.active where c.id=r.contractor_id and c.organization_id=r.organization_id and c.active) then raise exception 'La compañía o subcontratista ya no está activa.';end if;
  update public.acr_platform_access set status='approved' where user_id=r.user_id;
  update public.acr_memberships set status='approved',approved_at=now() where organization_id=r.organization_id and user_id=r.user_id;
  if not found then raise exception 'La afiliación a la compañía no está disponible.';end if;
  perform pg_advisory_xact_lock(hashtextextended(r.organization_id::text||r.user_id::text,0));
  insert into public.acr_contractor_memberships(contractor_id,organization_id,user_id,role) values(r.contractor_id,r.organization_id,r.user_id,chosen_role) on conflict(organization_id,user_id) do update set contractor_id=excluded.contractor_id,role=excluded.role;
 end if;
 update public.acr_contractor_requests set status=decision,assigned_role=case when decision='approved' then chosen_role else null end,decided_at=now(),decided_by=uid where id=rid returning * into r;
 return jsonb_build_object('id',r.id,'status',r.status,'role',r.assigned_role);
end $$;
revoke all on function acr_private.review_contractor_request(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function acr_private.review_contractor_request(uuid,text,text) to authenticated;
create function public.acr_review_contractor_request(p_id uuid,p_decision text,p_role text default 'member') returns jsonb language sql security invoker set search_path='' as $$select acr_private.review_contractor_request($1,$2,$3)$$;
revoke all on function public.acr_review_contractor_request(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.acr_review_contractor_request(uuid,text,text) to authenticated;
create or replace function acr_private.manage_contractor(op text,oid uuid,cid uuid,input jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
  if not acr_private.is_platform_admin(uid) and exists(select 1 from public.acr_contractor_requests where organization_id=oid and user_id=target and status in ('pending','rejected')) then raise exception 'La solicitud de esta persona debe ser resuelta por el administrador general.' using errcode='42501';end if;
  if m.status<>'approved' then raise exception 'Aprueba primero la afiliación del usuario a la compañía mandante.';end if;
  if requested not in ('admin','member') then raise exception 'Rol no válido.';end if;
  insert into public.acr_contractor_memberships(contractor_id,organization_id,user_id,role) values(cid,oid,target,requested) on conflict(organization_id,user_id) do update set contractor_id=excluded.contractor_id,role=excluded.role;
  return jsonb_build_object('assigned',true);
 end if;
 raise exception 'Operación no admitida.';
end $$;
notify pgrst,'reload schema';
commit;
