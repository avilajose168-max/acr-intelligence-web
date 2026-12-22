begin;
do $$
declare u uuid:=gen_random_uuid();m uuid:=gen_random_uuid();org uuid:=gen_random_uuid();body jsonb;out jsonb;next_body jsonb;p jsonb;denied boolean;n integer;
begin
 insert into auth.users(id,email,aud,role) values(u,'qa-'||u||'@example.invalid','authenticated','authenticated'),(m,'qa-'||m||'@example.invalid','authenticated','authenticated');
 insert into public.acr_platform_access(user_id,status) values(u,'approved'),(m,'approved') on conflict(user_id) do update set status='approved';
 insert into public.acr_organizations(id,name) values(org,'QA Shutdown');
 insert into public.acr_memberships(organization_id,user_id,email,role,status) values(org,u,'qa-'||u||'@example.invalid','admin','approved'),(org,m,'qa-'||m||'@example.invalid','member','approved');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated')::text,true);set local role authenticated;
 body:='{"assets":{"03":{"plan":{"electrical":84},"states":[{"id":"on","at":"2026-11-01T11:00:00Z","state":"operating","author":"QA","notes":""}],"interventions":[]}},"lineStops":[{"id":"pause1","start":"2026-11-03T11:00:00.000Z","end":null,"expectedEnd":"2026-11-05T11:00:00.000Z","codes":["03"],"reason":"Mantención programada","author":"Forged"}]}'::jsonb;
 out:=public.acr_save_maintenance(org,0,body,'Start line stop');body:=out->'payload';p:=body#>'{lineStops,0}';if p->>'author'='Forged' or (p->>'created_by')::uuid<>u then raise exception 'Missing server attribution';end if;
 denied:=false;begin perform public.acr_save_maintenance(org,1,body-'lineStops','Delete interval');exception when others then denied:=true;end;if not denied then raise exception 'Shutdown deletion accepted';end if;
 denied:=false;begin perform public.acr_save_maintenance(org,1,jsonb_set(body,'{lineStops,0,start}','"2026-11-02T11:00:00Z"'),'Correct without reason');exception when others then denied:=true;end;if not denied then raise exception 'Correction lacked reason';end if;
 next_body:=jsonb_set(body,'{lineHistory}','[{"id":"line1","codes":["03"],"terminal":"none","notes":""}]');denied:=false;begin perform public.acr_save_maintenance(org,1,next_body,'Assign paused');exception when others then denied:=true;end;if not denied then raise exception 'Paused asset assigned';end if;
 next_body:=jsonb_set(body,'{lineStops,0,end}',to_jsonb((now()+interval '1 day')::text));denied:=false;begin perform public.acr_save_maintenance(org,1,next_body,'Future return');exception when others then denied:=true;end;if not denied then raise exception 'Future actual return accepted';end if;
 next_body:=jsonb_set(body,'{lineStops,0,end}','"2026-11-05T11:00:00.000Z"');out:=public.acr_save_maintenance(org,1,next_body,'Actual return');body:=out->'payload';if body#>>'{assets,03,states,0,state}'<>'operating' or jsonb_array_length(body#>'{assets,03,states}')<>1 then raise exception 'Baseline states mutated';end if;
 next_body:=jsonb_set(body,'{lineStops,0,start}','"2026-11-02T11:00:00.000Z"')||'{"reason":"Corrección del parte de detención"}';out:=public.acr_save_maintenance(org,2,next_body,'Correct historical pause');body:=out->'payload';
 select count(*) into n from public.acr_maintenance_audit where organization_id=org and revision=3 and jsonb_array_length(changes->'stops')=1;if n<>1 then raise exception 'Missing stop audit';end if;
 next_body:=jsonb_set(body,'{lineStops,0,codes}','["unknown"]')||'{"reason":"Corrección del parte de detención"}';denied:=false;begin perform public.acr_save_maintenance(org,3,next_body,'Invalid code');exception when others then denied:=true;end;if not denied then raise exception 'Invalid equipment accepted';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',m,'role','authenticated')::text,true);denied:=false;begin perform public.acr_save_maintenance(org,3,body,'Member writes');exception when insufficient_privilege then denied:=true;end;if not denied then raise exception 'Member edited shutdowns';end if;
 reset role;
end $$;
select 'PASS: shutdown lifecycle, attribution, immutable identities, corrections/audit, stopped assignment guard, dates, baseline preservation and roles.' as result;
rollback;
