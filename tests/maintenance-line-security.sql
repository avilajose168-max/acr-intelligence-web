begin;
do $$
declare u uuid:=gen_random_uuid();m uuid:=gen_random_uuid();org uuid:=gen_random_uuid();body jsonb;out jsonb;next_body jsonb;denied boolean;code text;
begin
 insert into auth.users(id,email,aud,role) values(u,'qa-'||u||'@example.invalid','authenticated','authenticated'),(m,'qa-'||m||'@example.invalid','authenticated','authenticated');
 insert into public.acr_platform_access(user_id,status) values(u,'approved'),(m,'approved') on conflict(user_id) do update set status='approved';
 insert into public.acr_organizations(id,name) values(org,'QA Line');
 insert into public.acr_memberships(organization_id,user_id,email,role,status) values(org,u,'qa-'||u||'@example.invalid','admin','approved'),(org,m,'qa-'||m||'@example.invalid','member','approved');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated')::text,true);set local role authenticated;
 body:=jsonb_build_object('assets','{}'::jsonb);
 foreach code in array array['03','04','30','31','32'] loop
  body:=jsonb_set(body,array['assets',code],jsonb_build_object('plan','{}'::jsonb,'interventions','[]'::jsonb,'states',jsonb_build_array(jsonb_build_object('id','start-'||code,'at','2026-11-01T11:00:00Z','state','operating','author','QA','notes',''))));
 end loop;
 body:=jsonb_set(body,'{lineHistory}','[{"id":"line1","codes":["04","03"],"terminal":"old","notes":"Turno","author":"forged","at":"2000-01-01"}]');
 out:=public.acr_save_maintenance(org,0,body,'Line test');body:=out->'payload';
 if body#>>'{lineHistory,0,author}'='forged' or (body#>>'{lineHistory,0,created_by}')::uuid<>u or (body#>>'{lineHistory,0,at}')::timestamptz<now()-interval '1 minute' then raise exception 'Missing server attribution';end if;
 denied:=false;begin perform public.acr_save_maintenance(org,1,jsonb_set(body,'{lineHistory,0,notes}','"changed"'),'Tamper');exception when others then denied:=true;end;if not denied then raise exception 'History mutable';end if;
 denied:=false;begin perform public.acr_save_maintenance(org,1,body-'lineHistory','Delete history');exception when others then denied:=true;end;if not denied then raise exception 'History deletable';end if;
 next_body:=jsonb_set(body,'{lineHistory}',(body->'lineHistory')||'[{"id":"line2","codes":["03","03"],"terminal":"none"}]');denied:=false;begin perform public.acr_save_maintenance(org,1,next_body,'Duplicates');exception when others then denied:=true;end;if not denied then raise exception 'Duplicates accepted';end if;
 next_body:=jsonb_set(body,'{lineHistory}',(body->'lineHistory')||'[{"id":"line2","codes":["55"],"terminal":"none"}]');denied:=false;begin perform public.acr_save_maintenance(org,1,next_body,'Unknown state');exception when others then denied:=true;end;if not denied then raise exception 'Non operating accepted';end if;
 next_body:=jsonb_set(body,'{lineHistory}',(body->'lineHistory')||'[{"id":"line2","codes":["03"],"terminal":"new"}]');denied:=false;begin perform public.acr_save_maintenance(org,1,next_body,'Invalid final');exception when others then denied:=true;end;if not denied then raise exception 'Inactive final accepted';end if;
 -- A later stop preserves the saved physical position.
 body:=jsonb_set(body,'{assets,04,states}',(body#>'{assets,04,states}')||'[{"id":"stop04","at":"2026-11-02T11:00:00Z","state":"stopped","author":"QA","notes":""}]');out:=public.acr_save_maintenance(org,1,body,'Stop assigned portable');body:=out->'payload';if body#>>'{lineHistory,0,codes,0}'<>'04' then raise exception 'Stop silently removed equipment';end if;
 denied:=false;begin perform public.acr_save_maintenance(org,2,jsonb_set(body,'{lineHistory}',(body->'lineHistory')||'[{"id":"line2","codes":["04"],"terminal":"none"}]'),'Assign stopped');exception when others then denied:=true;end;if not denied then raise exception 'Stopped equipment assigned';end if;
 next_body:=jsonb_set(body,'{lineHistory}',(body->'lineHistory')||'[{"id":"line2","codes":["03"],"terminal":"none","notes":"Replacement"}]');out:=public.acr_save_maintenance(org,2,next_body,'Replace line');body:=out->'payload';if jsonb_array_length(body->'lineHistory')<>2 then raise exception 'Missing history';end if;
 denied:=false;begin perform public.acr_save_maintenance(org,2,body,'Stale revision');exception when serialization_failure then denied:=true;end;if not denied then raise exception 'Lost update accepted';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',m,'role','authenticated')::text,true);denied:=false;begin perform public.acr_save_maintenance(org,3,body,'Member save');exception when insufficient_privilege then denied:=true;end;if not denied then raise exception 'Member edited line';end if;
 reset role;
end $$;
select 'PASS: append-only line history, server attribution, roles, revision conflicts, operational eligibility and retained stopped assignments.' as result;
rollback;
