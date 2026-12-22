-- Reuse the existing company connector and verified disk relay; no second binding.
create or replace function acr_private.validate_crusher_evidence(oid uuid,eq text,body jsonb,previous jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare c jsonb;e jsonb;old_c jsonb;files jsonb;result jsonb:='[]'::jsonb;f public.acr_maintenance_files;actor_name text;file_key text;
begin
 if exists(select 1 from jsonb_array_elements(body->'commitments') as cr(value) cross join lateral jsonb_array_elements(coalesce(cr.value->'evidence','[]'::jsonb)) as er(value) group by er.value->>'file_id' having count(*)>1) then raise exception 'No se repite el mismo archivo en distintos compromisos. Carga cada evidencia una sola vez.';end if;
 for old_c in select * from jsonb_array_elements(coalesce(previous->'commitments','[]'::jsonb)) loop
  for e in select * from jsonb_array_elements(coalesce(old_c->'evidence','[]'::jsonb)) loop
   if not exists(select 1 from jsonb_array_elements(body->'commitments') n cross join lateral jsonb_array_elements(coalesce(n->'evidence','[]'::jsonb)) ne where n->>'campaign'=old_c->>'campaign' and n->>'key'=old_c->>'key' and ne=e) then raise exception 'Las evidencias registradas se conservan en su campaña y compromiso.';end if;
  end loop;
 end loop;
 for file_key in select distinct er.value->>'file_id' from jsonb_array_elements(body->'commitments') as cr(value) cross join lateral jsonb_array_elements(coalesce(cr.value->'evidence','[]'::jsonb)) as er(value) order by 1 loop perform pg_advisory_xact_lock(hashtextextended('crusher-evidence:'||coalesce(file_key,''),0));end loop;
 for c in select * from jsonb_array_elements(body->'commitments') loop
  if not c ? 'evidence' then result:=result||jsonb_build_array(c);continue;end if;
  if jsonb_typeof(c->'evidence') is distinct from 'array' or jsonb_array_length(c->'evidence')>5 then raise exception 'Máximo cinco evidencias por compromiso.';end if;
  if c->>'key'<>'protocols' and jsonb_array_length(c->'evidence')>0 then raise exception 'Los documentos corresponden al cuarto compromiso de protocolos o metrología.';end if;
  files:='[]'::jsonb;
  for e in select * from jsonb_array_elements(c->'evidence') loop
   if jsonb_typeof(e) is distinct from 'object' or e->>'category' is null or e->>'category' not in ('Protocolo de asentamiento','Metrología') or length(coalesce(e->>'notes',''))>2000 then raise exception 'Tipo u observaciones de evidencia no válidos.';end if;
   select * into f from public.acr_maintenance_files where id=(e->>'file_id')::uuid and organization_id=oid and equipment='GENERAL' and kind='evidence' and status='verified' and local_saved_at is not null;
   if f.id is null then raise exception 'La evidencia no está guardada y verificada en el disco de esta compañía.';end if;
   if exists(select 1 from public.acr_crusher_workspaces w cross join lateral jsonb_array_elements(w.payload->'commitments') wc cross join lateral jsonb_array_elements(coalesce(wc->'evidence','[]'::jsonb)) we where w.organization_id=oid and we->>'file_id'=f.id::text and (w.equipment<>eq or wc->>'campaign'<>c->>'campaign' or wc->>'key'<>c->>'key')) then raise exception 'El archivo ya pertenece a otro equipo, campaña o compromiso.';end if;
   select coalesce(nullif(raw_user_meta_data->>'full_name',''),email,'Administrador') into actor_name from auth.users where id=f.created_by;
   files:=files||jsonb_build_array(jsonb_build_object('file_id',f.id,'name',f.original_name,'type',f.mime_type,'category',e->>'category','notes',coalesce(e->>'notes',''),'storage_backend','local','created_at',f.created_at,'author',actor_name));
  end loop;
  result:=result||jsonb_build_array(jsonb_set(c,'{evidence}',files));
 end loop;
 return jsonb_set(body,'{commitments}',result);
end $$;
revoke all on function acr_private.validate_crusher_evidence(uuid,text,jsonb,jsonb) from public,anon,authenticated;

do $migration$
declare source text;
begin
 source:=pg_get_functiondef('acr_private.save_crusher_workspace(uuid,text,integer,jsonb,text)'::regprocedure);
 if position('validate_crusher_evidence' in source)=0 then
  if position('insert into public.acr_crusher_workspaces' in source)=0 then raise exception 'Save source changed; inspect before applying.';end if;
  source:=replace(source,'insert into public.acr_crusher_workspaces','body:=acr_private.validate_crusher_evidence(oid,eq,body,old.payload);'||chr(10)||' insert into public.acr_crusher_workspaces');
  execute source;
 end if;
 source:=pg_get_functiondef('acr_private.save_crusher_workspace(uuid,text,integer,jsonb,text)'::regprocedure);
 if position('''limit'',''stock'',''window'',''protocols''' in source)=0 then
  if position('''limit'',''stock'',''window''' in source)=0 then raise exception 'Commitment catalog changed; inspect before applying.';end if;
  execute replace(source,'''limit'',''stock'',''window''','''limit'',''stock'',''window'',''protocols''');
 end if;
end $migration$;
