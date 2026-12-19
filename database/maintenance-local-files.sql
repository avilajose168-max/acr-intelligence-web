begin;
alter table acr_connector_private.settings add column maintenance_worker_seen timestamptz;
create table public.acr_maintenance_files(id uuid primary key default gen_random_uuid(),organization_id uuid not null references public.acr_organizations(id),equipment text not null,kind text not null check(kind in ('evidence','report','snapshot')),original_name text not null,mime_type text not null,byte_size integer not null check(byte_size between 1 and 10485760),sha256 text not null check(sha256 ~ '^[a-f0-9]{64}$'),status text not null default 'draft' check(status in ('draft','queued','verified','error','expired')),created_by uuid not null references auth.users(id),created_at timestamptz not null default now(),local_saved_at timestamptz,local_read_at timestamptz,source_revision integer);
alter table public.acr_maintenance_files enable row level security;
revoke all on public.acr_maintenance_files from public,anon,authenticated,service_role;
grant select on public.acr_maintenance_files to authenticated;
create policy maintenance_files_read on public.acr_maintenance_files for select to authenticated using(acr_private.has_platform_access(auth.uid()) and acr_private.is_org_admin(organization_id,auth.uid()));
create index maintenance_files_org on public.acr_maintenance_files(organization_id,created_at desc);
create table acr_connector_private.maintenance_buffers(file_id uuid primary key references public.acr_maintenance_files(id),organization_id uuid not null,relative_path text not null unique,upload_bytes bytea,upload_started_at timestamptz,uploaded_by uuid not null references auth.users(id),check(octet_length(upload_bytes)<=10485760));
create table acr_connector_private.maintenance_jobs(id uuid primary key default gen_random_uuid(),file_id uuid not null references public.acr_maintenance_files(id),organization_id uuid not null,kind text not null check(kind in ('maint_write','maint_read')),state text not null default 'queued' check(state in ('queued','leased','verified','error','expired','consumed')),requested_by uuid not null references auth.users(id),created_at timestamptz not null default now(),lease_id uuid,lease_until timestamptz,attempts integer not null default 0,received bytea not null default ''::bytea,verified_at timestamptz,error_message text,check(octet_length(received)<=10485760));
create index maintenance_job_queue on acr_connector_private.maintenance_jobs(organization_id,state,created_at);
create unique index maintenance_one_write on acr_connector_private.maintenance_jobs(file_id) where kind='maint_write' and state in ('queued','leased');
alter table acr_connector_private.maintenance_buffers enable row level security;
alter table acr_connector_private.maintenance_jobs enable row level security;
revoke all on acr_connector_private.maintenance_buffers,acr_connector_private.maintenance_jobs from public,anon,authenticated,service_role;
create function acr_connector_private.maintenance_gc(oid uuid default null) returns void language plpgsql security definer set search_path='' as $$begin
 update public.acr_maintenance_files f set status='expired' where f.local_saved_at is null and (oid is null or f.organization_id=oid) and f.created_at<now()-interval '24 hours' and f.status in ('draft','queued');
 update acr_connector_private.maintenance_jobs set state='expired',received=''::bytea,error_message='Transferencia vencida; vuelve a enviar el archivo original.' where (oid is null or organization_id=oid) and state in ('queued','leased') and created_at<now()-interval '24 hours';
 update acr_connector_private.maintenance_jobs set state='expired',received=''::bytea where (oid is null or organization_id=oid) and kind='maint_read' and state='verified' and verified_at<now()-interval '15 minutes';
 update acr_connector_private.maintenance_buffers set upload_bytes=null where (oid is null or organization_id=oid) and upload_bytes is not null and upload_started_at<now()-interval '24 hours';
end $$;
create function acr_connector_private.maintenance_can_read(fid uuid) returns boolean language sql stable security definer set search_path='' as $$select auth.uid() is not null and acr_private.has_platform_access(auth.uid()) and exists(select 1 from public.acr_maintenance_files f join public.acr_organizations o on o.id=f.organization_id and o.active where f.id=fid and acr_private.is_org_admin(f.organization_id,auth.uid()))$$;
create function acr_connector_private.maintenance_file_api(op text,oid uuid default null,fid uuid default null,jid uuid default null,off integer default 0,block text default null,meta jsonb default '{}') returns jsonb language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid();f public.acr_maintenance_files;b acr_connector_private.maintenance_buffers;j acr_connector_private.maintenance_jobs;s acr_connector_private.settings;raw bytea;k uuid;ext text;size integer;code text;checksum text;
begin
 if uid is null or not acr_private.has_platform_access(uid) then raise exception 'Acceso no autorizado.' using errcode='42501';end if;
 if op in ('status','reserve','list','snapshot') then
  if not acr_private.is_org_admin(oid,uid) or not exists(select 1 from public.acr_organizations where id=oid and active) then raise exception 'Solo administradores de esta compañía.' using errcode='42501';end if;
  perform acr_connector_private.maintenance_gc(oid);
  select * into s from acr_connector_private.settings where organization_id=oid;
  if op='status' then return jsonb_build_object('configured',s.organization_id is not null,'connected',coalesce(s.maintenance_worker_seen>now()-interval '90 seconds' and s.token_hash is not null and s.token_expires_at>now(),false),'last_seen_at',s.maintenance_worker_seen,'version',4,'pending',(select count(*) from public.acr_maintenance_files where organization_id=oid and status='queued'),'verified',(select count(*) from public.acr_maintenance_files where organization_id=oid and status='verified'));end if;
  if op='list' then return coalesce((select jsonb_agg(to_jsonb(x)) from (select id,equipment,kind,original_name,mime_type,byte_size,status,local_saved_at,created_at,source_revision from public.acr_maintenance_files where organization_id=oid order by created_at desc limit 100) x),'[]');end if;
  if op='snapshot' then
   select payload into meta from public.acr_maintenance_workspaces where organization_id=oid;
   if meta is null then raise exception 'No hay registros de mantenciones guardados.';end if;
   -- Updating only the timestamp invokes the snapshot trigger without changing records/revision.
   update public.acr_maintenance_workspaces set updated_at=now(),updated_by=uid where organization_id=oid;
   return jsonb_build_object('queued',true);
  end if;
  if not coalesce(s.maintenance_worker_seen>now()-interval '90 seconds' and s.token_hash is not null and s.token_expires_at>now(),false) then raise exception 'Inicia el conector versión 4 antes de enviar informes o evidencias al disco.';end if;
  code:=meta->>'equipment';if code is null or code not in ('GENERAL','03','04','05','06','07','08','09','10','11','12C','13','14','15','16','17','18','19','20','21','22','23','24','25','26','27','28','29','30','31','32','32A','33','34','35','36','37','38','39','40','41','42','43','44','45','46','47','48','49','50','51','52','53') then raise exception 'Equipo no válido.';end if;
  ext:=lower(meta->>'extension');size:=(meta->>'byte_size')::int;checksum:=meta->>'sha256';
  if meta->>'kind' is null or meta->>'kind' not in ('report','evidence') or size is null or size<1 or size>10485760 or checksum is null or checksum !~ '^[a-f0-9]{64}$' or ext is null or (meta->>'kind'='report' and ext not in ('html','pdf')) or (meta->>'kind'='evidence' and ext not in ('pdf','png','jpg','webp')) or length(coalesce(meta->>'original_name','')) not between 1 and 200 then raise exception 'Formato, nombre, tamaño o huella no válidos.';end if;
  if (select coalesce(sum(octet_length(upload_bytes)),0) from acr_connector_private.maintenance_buffers where organization_id=oid)+size>33554432 then raise exception 'Hay transferencias pendientes. Espera al conector antes de enviar más archivos.';end if;
  insert into public.acr_maintenance_files(organization_id,equipment,kind,original_name,mime_type,byte_size,sha256,created_by) values(oid,code,meta->>'kind',meta->>'original_name',case ext when 'html' then 'text/html' when 'pdf' then 'application/pdf' when 'png' then 'image/png' when 'jpg' then 'image/jpeg' else 'image/webp' end,size,checksum,uid) returning * into f;
  insert into acr_connector_private.maintenance_buffers(file_id,organization_id,relative_path,upload_bytes,upload_started_at,uploaded_by) values(f.id,oid,'ACR_Mantenciones/'||code||'/'||to_char(f.created_at at time zone 'America/Santiago','YYYY/MM')||'/'||f.id||'/'||checksum||'/archivo.'||ext,''::bytea,now(),uid);
  return to_jsonb(f);
 end if;
 select * into f from public.acr_maintenance_files where id=fid;
 if not found or not acr_connector_private.maintenance_can_read(fid) then raise exception 'Archivo no autorizado.' using errcode='42501';end if;
 perform acr_connector_private.maintenance_gc(f.organization_id);
 if op='file_status' then select * into f from public.acr_maintenance_files where id=fid;return to_jsonb(f);end if;
 if op in ('append','queue') then
  select * into b from acr_connector_private.maintenance_buffers where file_id=fid for update;
  if b.uploaded_by<>uid or b.upload_bytes is null or f.status<>'draft' then raise exception 'El envío no está disponible; selecciona nuevamente el archivo original.';end if;
  if op='append' then
   if block is null or length(block)>360000 then raise exception 'Bloque no válido.';end if;raw:=decode(block,'base64');
   if off<0 or octet_length(raw)<1 or octet_length(raw)>262144 or off+octet_length(raw)>f.byte_size then raise exception 'Bloque fuera de rango.';end if;
   if off=octet_length(b.upload_bytes) then update acr_connector_private.maintenance_buffers set upload_bytes=upload_bytes||raw where file_id=fid;
   elsif off<octet_length(b.upload_bytes) and substring(b.upload_bytes from off+1 for octet_length(raw))=raw then null;else raise exception 'Bloque fuera de secuencia.';end if;return jsonb_build_object('received',off+octet_length(raw));
  end if;
  if octet_length(b.upload_bytes)<>f.byte_size or encode(extensions.digest(b.upload_bytes,'sha256'),'hex')<>f.sha256 then raise exception 'Contenido incompleto o diferente del original.';end if;
  if (select count(*) from acr_connector_private.maintenance_jobs where organization_id=f.organization_id and state in ('queued','leased'))>=100 then raise exception 'Cola de transferencias completa.';end if;
  insert into acr_connector_private.maintenance_jobs(file_id,organization_id,kind,requested_by) values(fid,f.organization_id,'maint_write',uid);
  update public.acr_maintenance_files set status='queued' where id=fid;return jsonb_build_object('queued',true);
 end if;
 if op='retrieve' then
  if f.local_saved_at is null then raise exception 'El archivo todavía no está verificado en disco.';end if;
  select * into s from acr_connector_private.settings where organization_id=f.organization_id;
  if s.token_hash is null or s.token_expires_at<now() then raise exception 'Vincula nuevamente el conector de esta compañía.';end if;
  select * into j from acr_connector_private.maintenance_jobs where file_id=fid and kind='maint_read' and requested_by=uid and (state in ('queued','leased') or state='verified' and verified_at>now()-interval '15 minutes') order by created_at desc limit 1;
  if not found then
   if (select count(*) from acr_connector_private.maintenance_jobs where organization_id=f.organization_id and state in ('queued','leased'))>=100 then raise exception 'Hay demasiadas lecturas pendientes.';end if;
   insert into acr_connector_private.maintenance_jobs(file_id,organization_id,kind,requested_by) values(fid,f.organization_id,'maint_read',uid) returning * into j;
  end if;return jsonb_build_object('id',j.id,'state',j.state);
 end if;
 select * into j from acr_connector_private.maintenance_jobs where id=jid and file_id=fid and requested_by=uid and kind='maint_read';
 if not found then raise exception 'Lectura no autorizada.' using errcode='42501';end if;
 if op='read_status' then return jsonb_build_object('state',j.state,'error',j.error_message);end if;
 if op in ('chunk','consume') then
  if j.state<>'verified' or j.verified_at<now()-interval '15 minutes' then raise exception 'Solicita otra lectura desde el disco.';end if;
  if op='consume' then update acr_connector_private.maintenance_jobs set received=''::bytea,state='consumed' where id=j.id;return jsonb_build_object('cleared',true);end if;
  if off<0 or off>=f.byte_size or off%262144<>0 then raise exception 'Bloque no válido.';end if;return jsonb_build_object('data',encode(substring(j.received from off+1 for 262144),'base64'));
 end if;
 raise exception 'Operación no válida.';
end $$;

create function acr_connector_private.maintenance_file_worker(cid uuid,secret text,op text,jid uuid default null,lease uuid default null,off integer default 0,block text default null,checksum text default null) returns jsonb language plpgsql security definer set search_path='' as $$
declare oid uuid;j acr_connector_private.maintenance_jobs;d public.acr_maintenance_files;f acr_connector_private.maintenance_buffers;raw bytea;newlease uuid;
begin
 oid:=acr_connector_private.worker(cid,secret);
 update acr_connector_private.settings set last_seen_at=now(),maintenance_worker_seen=now() where organization_id=oid;
 perform acr_connector_private.maintenance_gc(oid);
 if op='poll' then
  update acr_connector_private.maintenance_jobs set state='error',received=''::bytea,error_message='Reintentos agotados.' where organization_id=oid and state='leased' and attempts>=5 and lease_until<now();
  select * into j from acr_connector_private.maintenance_jobs where organization_id=oid and attempts<5 and (state='queued' or state='leased' and lease_until<now()) order by created_at,id for update skip locked limit 1;
  if not found then return jsonb_build_object('job',null);end if;
  newlease:=gen_random_uuid();update acr_connector_private.maintenance_jobs set state='leased',lease_id=newlease,lease_until=now()+interval '10 minutes',attempts=attempts+1,received=''::bytea where id=j.id;
  select * into d from public.acr_maintenance_files where id=j.file_id;select * into f from acr_connector_private.maintenance_buffers where file_id=j.file_id;
  return jsonb_build_object('job',jsonb_build_object('id',j.id,'lease_id',newlease,'file_id',d.id,'kind',j.kind,'relative_path',f.relative_path,'size',d.byte_size,'checksum',d.sha256));
 end if;
 select * into j from acr_connector_private.maintenance_jobs where id=jid and organization_id=oid for update;
 if not found or j.state<>'leased' or j.lease_id is distinct from lease or j.lease_until<now() then raise exception 'La transferencia ya no está vigente.';end if;
 select * into d from public.acr_maintenance_files where id=j.file_id;select * into f from acr_connector_private.maintenance_buffers where file_id=j.file_id;
 if j.kind='maint_write' and (not acr_private.is_org_admin(oid,j.requested_by) or not acr_private.has_platform_access(j.requested_by)) then raise exception 'El envío ya no está autorizado.' using errcode='42501';end if;
 if j.kind='maint_read' and (not acr_private.has_platform_access(j.requested_by) or not acr_private.is_org_admin(oid,j.requested_by)) then raise exception 'La lectura ya no está autorizada.' using errcode='42501';end if;
 update acr_connector_private.maintenance_jobs set lease_until=now()+interval '10 minutes' where id=j.id;
 if op='download' and j.kind='maint_write' then
  if f.upload_bytes is null then raise exception 'El envío temporal venció; solicita nuevamente el archivo original al administrador.';end if;
  if off<0 or off>=d.byte_size or off%262144<>0 then raise exception 'Bloque no válido.';end if;
  return jsonb_build_object('data',encode(substring(f.upload_bytes from off+1 for 262144),'base64'));
 elsif op='upload' then
  if block is null or length(block)>360000 then raise exception 'Bloque no válido.';end if;raw:=decode(block,'base64');
  if octet_length(raw)<1 or octet_length(raw)>262144 or off<0 or off+octet_length(raw)>d.byte_size then raise exception 'Bloque no válido.';end if;
  if off=octet_length(j.received) then update acr_connector_private.maintenance_jobs set received=received||raw where id=j.id;
  elsif off<octet_length(j.received) and substring(j.received from off+1 for octet_length(raw))=raw then null;
  else raise exception 'Bloque fuera de secuencia.';end if;
  return jsonb_build_object('received',off+octet_length(raw));
 elsif op='complete' then
  if octet_length(j.received)<>d.byte_size or checksum is distinct from d.sha256 or encode(extensions.digest(j.received,'sha256'),'hex')<>d.sha256 then raise exception 'La lectura del disco no coincide con el documento. No se confirmó la operación.';end if;
  update acr_connector_private.maintenance_jobs set state='verified',verified_at=now(),received=case when kind='maint_write' then ''::bytea else received end where id=j.id;
  if j.kind='maint_write' then
   update public.acr_maintenance_files set local_saved_at=now(),status='verified' where id=d.id;
   update acr_connector_private.maintenance_buffers set upload_bytes=null where file_id=d.id;

  else update public.acr_maintenance_files set local_read_at=now() where id=d.id;end if;
  return jsonb_build_object('verified',true);
 elsif op='fail' then update public.acr_maintenance_files set status=case when local_saved_at is null then 'error' else status end where id=d.id;update acr_connector_private.maintenance_jobs set state='error',received=''::bytea,error_message=left(coalesce(block,'No se pudo acceder al archivo del servidor.'),300) where id=j.id;return jsonb_build_object('reported',true);
 end if;
 raise exception 'Operación no permitida.';
end $$;

create function acr_connector_private.maintenance_snapshot_trigger() returns trigger language plpgsql security definer set search_path='' as $$
declare data bytea;checksum text;f public.acr_maintenance_files;uid uuid:=coalesce(new.updated_by,auth.uid());
begin
 if uid is null or not exists(select 1 from acr_connector_private.settings where organization_id=new.organization_id) then return new;end if;
 perform acr_connector_private.maintenance_gc(new.organization_id);
 data:=convert_to(jsonb_build_object('schema','acr-maintenance/1','organization_id',new.organization_id,'revision',new.revision,'recorded_at',now(),'payload',new.payload)::text,'UTF8');checksum:=encode(extensions.digest(data,'sha256'),'hex');
 insert into public.acr_maintenance_files(organization_id,equipment,kind,original_name,mime_type,byte_size,sha256,created_by,source_revision,status) values(new.organization_id,'GENERAL','snapshot','Mantenciones_revision_'||new.revision||'.json','application/json',octet_length(data),checksum,uid,new.revision,'queued') returning * into f;
 if (select count(*) from acr_connector_private.maintenance_jobs where organization_id=new.organization_id and state in ('queued','leased'))>=100 or (select coalesce(sum(octet_length(upload_bytes)),0) from acr_connector_private.maintenance_buffers where organization_id=new.organization_id)+octet_length(data)>33554432 then update public.acr_maintenance_files set status='error' where id=f.id;return new;end if;
 insert into acr_connector_private.maintenance_buffers(file_id,organization_id,relative_path,upload_bytes,upload_started_at,uploaded_by) values(f.id,new.organization_id,'ACR_Mantenciones/GENERAL/'||to_char(now() at time zone 'America/Santiago','YYYY/MM')||'/'||f.id||'/'||checksum||'/archivo.json',data,now(),uid);
 insert into acr_connector_private.maintenance_jobs(file_id,organization_id,kind,requested_by) values(f.id,new.organization_id,'maint_write',uid);return new;
end $$;
create trigger acr_maintenance_to_local after insert or update on public.acr_maintenance_workspaces for each row execute function acr_connector_private.maintenance_snapshot_trigger();
revoke all on function acr_connector_private.maintenance_gc(uuid),acr_connector_private.maintenance_can_read(uuid),acr_connector_private.maintenance_snapshot_trigger(),acr_connector_private.maintenance_file_api(text,uuid,uuid,uuid,integer,text,jsonb),acr_connector_private.maintenance_file_worker(uuid,text,text,uuid,uuid,integer,text,text) from public,anon,authenticated,service_role;
grant execute on function acr_connector_private.maintenance_file_api(text,uuid,uuid,uuid,integer,text,jsonb) to authenticated;
grant execute on function acr_connector_private.maintenance_file_worker(uuid,text,text,uuid,uuid,integer,text,text) to anon,authenticated;
create function public.acr_maintenance_file(p_op text,p_organization uuid default null,p_file uuid default null,p_job uuid default null,p_offset integer default 0,p_data text default null,p_meta jsonb default '{}') returns jsonb language sql security invoker set search_path='' as $$select acr_connector_private.maintenance_file_api($1,$2,$3,$4,$5,$6,$7)$$;
revoke all on function public.acr_maintenance_file(text,uuid,uuid,uuid,integer,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.acr_maintenance_file(text,uuid,uuid,uuid,integer,text,jsonb) to authenticated;
create function public.acr_maintenance_file_worker(p_connector uuid,p_token text,p_op text,p_job uuid default null,p_lease uuid default null,p_offset integer default 0,p_data text default null,p_checksum text default null) returns jsonb language sql security invoker set search_path='' as $$select acr_connector_private.maintenance_file_worker($1,$2,$3,$4,$5,$6,$7,$8)$$;
revoke all on function public.acr_maintenance_file_worker(uuid,text,text,uuid,uuid,integer,text,text) from public,anon,authenticated,service_role;
grant execute on function public.acr_maintenance_file_worker(uuid,text,text,uuid,uuid,integer,text,text) to anon,authenticated;
-- New evidence travels through the local connector, no new Storage objects.
drop policy if exists maintenance_file_insert on storage.objects;
select cron.schedule('acr-maintenance-transfer-gc','*/5 * * * *',$job$select acr_connector_private.maintenance_gc(null); delete from cron.job_run_details where jobid=(select jobid from cron.job where jobname='acr-maintenance-transfer-gc') and end_time<now()-interval '7 days';$job$);
notify pgrst,'reload schema';
commit;
