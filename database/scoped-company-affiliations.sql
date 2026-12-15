begin;
create function acr_private.set_company_affiliation(mid uuid,kind text,cid uuid,chosen_role text,chosen_status text) returns jsonb language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid();m public.acr_memberships;cm public.acr_contractor_memberships;c public.acr_contractors;old_state jsonb;new_state jsonb;company_name text;
begin
 if uid is null or not acr_private.has_platform_access(uid) or not acr_private.is_platform_admin(uid) then raise exception 'Solo el administrador general puede cambiar la vinculación y el rol.' using errcode='42501';end if;
 if kind is null or kind not in ('direct','contractor') or chosen_role is null or chosen_role not in ('member','admin') or chosen_status is null or chosen_status not in ('pending','approved','rejected') then raise exception 'Selecciona una vinculación, un rol y un estado válidos.';end if;
 select * into m from public.acr_memberships where id=mid;
 if not found then raise exception 'Afiliación no disponible.';end if;
 if m.user_id=uid then raise exception 'No puedes modificar tu propio acceso desde este panel.' using errcode='42501';end if;
 select name into company_name from public.acr_organizations where id=m.organization_id and active;
 if not found then raise exception 'La compañía mandante no está activa.';end if;
 perform pg_advisory_xact_lock(hashtextextended(m.organization_id::text||m.user_id::text,0));
 select * into m from public.acr_memberships where id=mid for update;
 select * into cm from public.acr_contractor_memberships where organization_id=m.organization_id and user_id=m.user_id for update;
 old_state:=jsonb_build_object('role',m.role,'status',m.status,'affiliation_type',case when cm.contractor_id is null then 'direct' else 'contractor' end,'contractor_id',cm.contractor_id,'contractor',coalesce((select name from public.acr_contractors where id=cm.contractor_id),''),'contractor_role',cm.role);
 if kind='contractor' then
  select * into c from public.acr_contractors where id=cid and organization_id=m.organization_id and active;
  if not found then raise exception 'Selecciona una subcontratista activa de esta compañía.';end if;
 elsif cid is not null then raise exception 'El personal directo no lleva una subcontratista.';end if;
 update public.acr_memberships set role=case when kind='direct' and chosen_status='approved' and chosen_role='admin' then 'admin' else 'member' end,status=chosen_status,approved_at=case when chosen_status='approved' then now() else null end where id=mid returning * into m;
 if chosen_status='approved' then update public.acr_platform_access set status='approved' where user_id=m.user_id;end if;
 if kind='contractor' and chosen_status='approved' then
  insert into public.acr_contractor_memberships(contractor_id,organization_id,user_id,role) values(cid,m.organization_id,m.user_id,chosen_role) on conflict(organization_id,user_id) do update set contractor_id=excluded.contractor_id,role=excluded.role;
 else delete from public.acr_contractor_memberships where organization_id=m.organization_id and user_id=m.user_id;end if;
 if kind='contractor' then
  insert into public.acr_contractor_requests(organization_id,contractor_id,user_id,display_name,email,requested_role,status,assigned_role,decided_at,decided_by)
  values(m.organization_id,cid,m.user_id,m.display_name,m.email,chosen_role,chosen_status,case when chosen_status='approved' then chosen_role else null end,case when chosen_status<>'pending' then now() else null end,case when chosen_status<>'pending' then uid else null end)
  on conflict(organization_id,user_id) do update set contractor_id=excluded.contractor_id,requested_role=excluded.requested_role,status=excluded.status,assigned_role=excluded.assigned_role,decided_at=excluded.decided_at,decided_by=excluded.decided_by;
 else
  update public.acr_contractor_requests set status='rejected',assigned_role=null,decided_at=now(),decided_by=uid where organization_id=m.organization_id and user_id=m.user_id and status<>'rejected';
 end if;
 new_state:=jsonb_build_object('role',m.role,'status',m.status,'affiliation_type',kind,'contractor_id',case when kind='contractor' then cid else null end,'contractor',case when kind='contractor' then c.name else '' end,'contractor_role',case when kind='contractor' then chosen_role else null end);
 insert into public.acr_access_audit(event_type,organization_id,organization_name,target_user_id,target_email,actor_user_id,actor_label,old_state,new_state) values('membership_updated',m.organization_id,company_name,m.user_id,m.email,uid,coalesce((select email from auth.users where id=uid),'Administrador general'),old_state,new_state);
 return new_state;
end $$;
revoke all on function acr_private.set_company_affiliation(uuid,text,uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function acr_private.set_company_affiliation(uuid,text,uuid,text,text) to authenticated;
create function public.acr_set_company_affiliation(p_membership uuid,p_type text,p_contractor uuid default null,p_role text default 'member',p_status text default 'pending') returns jsonb language sql security invoker set search_path='' as $$select acr_private.set_company_affiliation($1,$2,$3,$4,$5)$$;
revoke all on function public.acr_set_company_affiliation(uuid,text,uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.acr_set_company_affiliation(uuid,text,uuid,text,text) to authenticated;
create or replace function acr_private.read_access_console(p_kind text,p_org uuid default null,p_search text default '',
 p_event text default '',p_from date default null,p_to date default null,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); platform boolean; result jsonb; start_offset integer:=greatest(coalesce(p_offset,0),0);
begin
 if actor is null then raise exception 'Debes iniciar sesión' using errcode='42501'; end if;
 platform:=acr_private.is_platform_admin(actor);
 if not platform and (p_org is null or not acr_private.is_org_admin(p_org,actor)) then
  raise exception 'No tienes permisos para consultar este ámbito' using errcode='42501'; end if;
 if p_kind='users' then
  with visible as (
   select u.id,u.email,coalesce(nullif(p.display_name,''),nullif(u.raw_user_meta_data->>'display_name',''),u.email) as name,
    u.created_at as registered_at,u.last_sign_in_at,u.email_confirmed_at is not null as confirmed,
    exists(select 1 from public.acr_platform_admins a where a.user_id=u.id) as platform_admin,
    coalesce((select jsonb_agg(jsonb_build_object('organization_id',m.organization_id,'company',o.name,'role',m.role,'status',m.status,'affiliated_at',m.created_at,'approved_at',m.approved_at,'contractor_id',cm.contractor_id,'contractor',ct.name,'contractor_role',cm.role,'contractor_active',ct.active,'contractor_request',case when rq.id is null then null else jsonb_build_object('id',rq.id,'status',rq.status,'contractor_id',rq.contractor_id,'contractor',rc.name,'requested_role',rq.requested_role) end) order by o.name)
     from public.acr_memberships m join public.acr_organizations o on o.id=m.organization_id
     left join public.acr_contractor_memberships cm on cm.organization_id=m.organization_id and cm.user_id=m.user_id
     left join public.acr_contractors ct on ct.id=cm.contractor_id
     left join public.acr_contractor_requests rq on rq.organization_id=m.organization_id and rq.user_id=m.user_id
     left join public.acr_contractors rc on rc.id=rq.contractor_id
     where m.user_id=u.id and (p_org is null or m.organization_id=p_org)), '[]'::jsonb) as memberships
   from auth.users u left join public.acr_profiles p on p.user_id=u.id
   where (p_org is null or exists(select 1 from public.acr_memberships m where m.user_id=u.id and m.organization_id=p_org))
    and (coalesce(p_search,'')='' or coalesce(u.email,'') ilike '%'||left(p_search,150)||'%' or coalesce(p.display_name,'') ilike '%'||left(p_search,150)||'%')
  ) select jsonb_build_object('total',(select count(*) from visible),'rows',coalesce((select jsonb_agg(to_jsonb(v)) from
   (select * from visible order by registered_at desc,id limit 50 offset start_offset)v),'[]'::jsonb)) into result;
 elsif p_kind='events' then
  with visible as (
   select a.* from public.acr_access_audit a where
    (platform or (a.organization_id=p_org and acr_private.is_org_admin(a.organization_id,actor)))
    and (p_org is null or a.organization_id=p_org)
    and (coalesce(p_event,'')='' or a.event_type=p_event)
    and (p_from is null or a.occurred_at >= p_from::timestamp at time zone 'America/Santiago')
    and (p_to is null or a.occurred_at < (p_to+1)::timestamp at time zone 'America/Santiago')
    and (coalesce(p_search,'')='' or a.target_email ilike '%'||left(p_search,150)||'%' or a.actor_label ilike '%'||left(p_search,150)||'%' or a.organization_name ilike '%'||left(p_search,150)||'%')
  ) select jsonb_build_object('total',(select count(*) from visible),'rows',coalesce((select jsonb_agg(to_jsonb(v)) from
   (select * from visible order by occurred_at desc,id desc limit 50 offset start_offset)v),'[]'::jsonb)) into result;
 else raise exception 'Consulta no válida'; end if;
 return result;
end $$;

notify pgrst,'reload schema';
commit;
