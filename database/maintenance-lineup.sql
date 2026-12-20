-- Lineup is append-only in the existing scoped, revision-checked workspace.
create or replace function acr_private.validate_maintenance_line(oid uuid, body jsonb, previous jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare history jsonb:=coalesce(body->'lineHistory','[]'::jsonb);old_history jsonb:=coalesce(previous->'lineHistory','[]'::jsonb);entry jsonb;code text;n integer;old_n integer;actor_name text;terminal text;terminal_codes text[];
begin
 if jsonb_typeof(history) is distinct from 'array' or jsonb_typeof(old_history) is distinct from 'array' then raise exception 'Historial de distribuciones no válido.';end if;
 n:=jsonb_array_length(history);old_n:=jsonb_array_length(old_history);
 if n<old_n or n>old_n+1 or n>10000 then raise exception 'Guarda una distribución nueva sin eliminar el historial.';end if;
 if exists(select 1 from jsonb_array_elements(old_history) with ordinality as x(value,idx) where history->(idx::integer-1) is distinct from value) then raise exception 'Las distribuciones anteriores no se modifican. Guarda una nueva.';end if;
 if n=old_n then return body;end if;
 entry:=history->(n-1);
 if jsonb_typeof(entry) is distinct from 'object' or length(coalesce(entry->>'id','')) not between 1 and 100 or exists(select 1 from jsonb_array_elements(old_history) e where e->>'id'=entry->>'id') then raise exception 'Identificador de distribución no válido.';end if;
 if jsonb_typeof(entry->'codes') is distinct from 'array' or jsonb_array_length(entry->'codes')>46 then raise exception 'Posiciones no válidas.';end if;
 if exists(select 1 from jsonb_array_elements(entry->'codes') e where jsonb_typeof(e)<>'string') or exists(select 1 from jsonb_array_elements_text(entry->'codes') e group by e having count(*)>1) then raise exception 'No repitas un equipo en las posiciones.';end if;
 for code in select jsonb_array_elements_text(entry->'codes') loop
  if code not in ('03','04','05','06','07','08','09','10','11','13','14','15','16','17','18','19','20','21','22','23','24','25','26','27','28','29','33','34','35','36','37','38','39','40','41','42','43','44','45','46','50','51','52','53','54','55') then raise exception 'Solo portátiles en las posiciones.';end if;
  if (select s->>'state' from jsonb_array_elements(coalesce(body->'assets'->code->'states','[]'::jsonb)) s where (s->>'at')::timestamptz<=now() order by (s->>'at')::timestamptz desc limit 1) is distinct from 'operating' then raise exception 'La portable % debe estar operativa antes de asignarla.',code;end if;
 end loop;
 terminal:=entry->>'terminal';if terminal is null or terminal not in ('none','old','new') or length(coalesce(entry->>'notes',''))>2000 then raise exception 'Conjunto u observación no válidos.';end if;
 terminal_codes:=case terminal when 'old' then array['30','31','32'] when 'new' then array['47','48','49'] else array[]::text[] end;
 foreach code in array terminal_codes loop
  if (select s->>'state' from jsonb_array_elements(coalesce(body->'assets'->code->'states','[]'::jsonb)) s where (s->>'at')::timestamptz<=now() order by (s->>'at')::timestamptz desc limit 1) is distinct from 'operating' then raise exception 'El conjunto final debe estar operativo.';end if;
 end loop;
 select coalesce(nullif(raw_user_meta_data->>'full_name',''),email,'Administrador') into actor_name from auth.users where id=auth.uid();
 -- Display label only; permission checks remain in save_maintenance.
 entry:=jsonb_build_object('id',entry->>'id','codes',entry->'codes','terminal',terminal,'notes',coalesce(entry->>'notes',''),'at',now(),'author',actor_name,'created_by',auth.uid());
 return jsonb_set(body,array['lineHistory',(n-1)::text],entry);
end $$;
revoke all on function acr_private.validate_maintenance_line(uuid,jsonb,jsonb) from public,anon,authenticated;

do $migration$
declare source text;
begin
 source:=pg_get_functiondef('acr_private.save_maintenance(uuid,integer,jsonb,text)'::regprocedure);
 if position('validate_maintenance_line' in source)=0 then
  if position('-- Preserve every asset' in source)=0 then raise exception 'Save source changed; inspect before patching.';end if;
  source:=replace(source,'-- Preserve every asset','body:=acr_private.validate_maintenance_line(oid,body,old.payload);'||chr(10)||' -- Preserve every asset');
  source:=replace(source,'jsonb_build_object(''reason'',reason,''items'',delta)','jsonb_build_object(''reason'',reason,''items'',delta,''line_before'',old.payload->''lineHistory'',''line_after'',body->''lineHistory'')');
  execute source;
 end if;
end $migration$;
