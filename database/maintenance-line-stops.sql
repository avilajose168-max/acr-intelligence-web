-- Canonical shutdown intervals; asset state history is preserved separately.
create or replace function acr_private.validate_maintenance_stops(oid uuid,body jsonb,previous jsonb,correction text)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare stops jsonb:=coalesce(body->'lineStops','[]'::jsonb);old_stops jsonb:=coalesce(previous->'lineStops','[]'::jsonb);p jsonb;prior jsonb;result jsonb:='[]';code text;start_at timestamptz;end_at timestamptz;expected_at timestamptz;actor_name text;creation boolean;only_close boolean;
begin
 if jsonb_typeof(stops) is distinct from 'array' or jsonb_array_length(stops)>5000 then raise exception 'Detenciones no válidas.';end if;
 if exists(select 1 from jsonb_array_elements(stops) x group by x->>'id' having count(*)>1) then raise exception 'Detenciones duplicadas.';end if;
 if exists(select 1 from jsonb_array_elements(old_stops) o where not exists(select 1 from jsonb_array_elements(stops) n where n->>'id'=o->>'id')) then raise exception 'No se eliminan detenciones; corrige con motivo.';end if;
 select coalesce(nullif(raw_user_meta_data->>'full_name',''),email,'Administrador') into actor_name from auth.users where id=auth.uid();
 for p in select * from jsonb_array_elements(stops) loop
  select x into prior from jsonb_array_elements(old_stops) x where x->>'id'=p->>'id';creation:=prior is null;
  if p is not distinct from prior then result:=result||jsonb_build_array(p);continue;end if;
  if jsonb_typeof(p) is distinct from 'object' or length(coalesce(p->>'id','')) not between 1 and 100 or jsonb_typeof(p->'codes') is distinct from 'array' or jsonb_array_length(p->'codes') not between 1 and 54 or length(btrim(coalesce(p->>'reason',''))) not between 1 and 2000 then raise exception 'Identificador, equipos o motivo de parada no válidos.';end if;
  if exists(select 1 from jsonb_array_elements(p->'codes') x where jsonb_typeof(x)<>'string') or exists(select 1 from jsonb_array_elements_text(p->'codes') x group by x having count(*)>1) then raise exception 'Equipos duplicados o no válidos.';end if;
  for code in select jsonb_array_elements_text(p->'codes') loop
   if code not in ('03','04','05','06','07','08','09','10','11','12C','13','14','15','16','17','18','19','20','21','22','23','24','25','26','27','28','29','30','31','32','32A','33','34','35','36','37','38','39','40','41','42','43','44','45','46','47','48','49','50','51','52','53','54','55') then raise exception 'Equipo no válido.';end if;
  end loop;
  start_at:=(p->>'start')::timestamptz;end_at:=(p->>'end')::timestamptz;expected_at:=(p->>'expectedEnd')::timestamptz;
  if start_at is null or not isfinite(start_at) or start_at>now()+interval '5 minutes' or (end_at is not null and (not isfinite(end_at) or end_at<=start_at or end_at>now()+interval '5 minutes')) or (expected_at is not null and (not isfinite(expected_at) or expected_at<=start_at)) then raise exception 'Fechas reales o previstas no válidas.';end if;
  only_close:=not creation and prior->>'end' is null and end_at is not null and (p-'end'-'author'-'updated_at'-'updated_by') is not distinct from (prior-'end'-'author'-'updated_at'-'updated_by');
  if not creation and not only_close and length(btrim(coalesce(correction,'')))<10 then raise exception 'Explica la corrección de la parada (mínimo 10 caracteres).';end if;
  p:=jsonb_build_object('id',p->>'id','start',to_char(start_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),'end',case when end_at is null then null else to_char(end_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') end,'expectedEnd',case when expected_at is null then null else to_char(expected_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') end,'codes',p->'codes','reason',btrim(p->>'reason'),'author',case when creation then actor_name else prior->>'author' end,'created_at',case when creation then to_jsonb(now()) else prior->'created_at' end,'created_by',case when creation then to_jsonb(auth.uid()) else prior->'created_by' end,'updated_at',now(),'updated_by',auth.uid());
  result:=result||jsonb_build_array(p);
 end loop;
 if body ? 'lineStops' then body:=jsonb_set(body,'{lineStops}',result);end if;
 return body;
end $$;
revoke all on function acr_private.validate_maintenance_stops(uuid,jsonb,jsonb,text) from public,anon,authenticated;

do $migration$
declare source text;
begin
 source:=pg_get_functiondef('acr_private.save_maintenance(uuid,integer,jsonb,text)'::regprocedure);
 if position('validate_maintenance_stops' in source)=0 then
  if position('body:=acr_private.validate_maintenance_line' in source)=0 then raise exception 'Save source changed; inspect before applying.';end if;
  source:=replace(source,'body:=acr_private.validate_maintenance_line','body:=acr_private.validate_maintenance_stops(oid,body,old.payload,reason);'||chr(10)||' body:=acr_private.validate_maintenance_line');
  source:=replace(source,'''items'',delta,','''items'',delta,''stops'',(select coalesce(jsonb_agg(jsonb_build_object(''id'',coalesce(a.value->>''id'',b.value->>''id''),''before'',a.value,''after'',b.value)),''[]''::jsonb) from jsonb_array_elements(coalesce(old.payload->''lineStops'',''[]''::jsonb)) a full join jsonb_array_elements(coalesce(body->''lineStops'',''[]''::jsonb)) b on a.value->>''id''=b.value->>''id'' where a.value is distinct from b.value),');
  execute source;
 end if;
 -- A new distribution cannot assign equipment currently paused by a line shutdown.
 source:=pg_get_functiondef('acr_private.validate_maintenance_line(uuid,jsonb,jsonb)'::regprocedure);
 if position('Equipo afectado por detención de línea' in source)=0 then
  if position('terminal_codes:=case terminal' in source)=0 then raise exception 'Line source changed; inspect before applying.';end if;
  source:=replace(source,'terminal_codes:=case terminal',
   'if exists(select 1 from jsonb_array_elements(coalesce(body->''lineStops'',''[]''::jsonb)) p where (p->>''start'')::timestamptz<=now() and (p->>''end'' is null or (p->>''end'')::timestamptz>now()) and exists(select 1 from jsonb_array_elements_text(p->''codes'') c where (entry->''codes'') ? c or (terminal=''old'' and c in (''30'',''31'',''32'')) or (terminal=''new'' and c in (''47'',''48'',''49'')))) then raise exception ''Equipo afectado por detención de línea; confirma su reanudación antes de asignarlo.'';end if;'||chr(10)||' terminal_codes:=case terminal');
  execute source;
 end if;
end $migration$;
