begin;
do $$
declare a uuid:=gen_random_uuid();u uuid:=gen_random_uuid();x uuid:=gen_random_uuid();p uuid:=gen_random_uuid();o uuid:=gen_random_uuid();other uuid:=gen_random_uuid();body jsonb;v jsonb;bad jsonb;denied boolean;n integer;rev integer:=0;changes jsonb;
begin
 insert into auth.users(id,email,aud,role) values(a,'qa-'||a||'@example.invalid','authenticated','authenticated'),(u,'qa-'||u||'@example.invalid','authenticated','authenticated'),(x,'qa-'||x||'@example.invalid','authenticated','authenticated'),(p,'qa-'||p||'@example.invalid','authenticated','authenticated');
 insert into public.acr_platform_admins(user_id) values(p);
 insert into public.acr_platform_access(user_id,status) values(a,'approved'),(u,'approved'),(x,'approved') on conflict(user_id) do update set status='approved';
 insert into public.acr_organizations(id,name) values(o,'QA Crushers'),(other,'QA Other');
 insert into public.acr_memberships(organization_id,user_id,email,role,status) values(o,a,'qa-'||a||'@example.invalid','admin','approved'),(o,u,'qa-'||u||'@example.invalid','member','approved'),(other,x,'qa-'||x||'@example.invalid','admin','approved');
 body:='{"campaigns":[{"id":"post1","number":"82","component":"poste","start":"2026-11-05T11:00:00.000Z","end":null,"initial":25,"limit":93,"provider":"Metso","profile":"XT710"},{"id":"conc1","number":"41","component":"concavas","start":"2026-11-01T11:00:00.000Z","end":null,"provider":"Metso","profile":"XT710"}],"readings":[{"at":"2026-11-06T11:00:00.000Z","tonnes":42000,"value":27,"author":"QA","setting":null,"notes":"","kind":"measurement"}],"commitments":[]}';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);set local role authenticated;
 v:=public.acr_save_crusher_workspace(o,'mk2-lomas1',rev,body,'QA initial');rev:=(v->>'revision')::int;
 select count(*) into n from public.acr_crusher_workspaces where organization_id=o;if n<>1 then raise exception 'Admin cannot read';end if;
 denied:=false;begin perform public.acr_save_crusher_workspace(o,'mk2-lomas1',0,body,'QA stale');exception when serialization_failure then denied:=true;end;if not denied then raise exception 'Stale revision accepted';end if;
 bad:=jsonb_set(body,'{readings}',(body->'readings')||(body->'readings'));denied:=false;begin perform public.acr_save_crusher_workspace(o,'mk2-lomas1',rev,bad,'QA duplicate');exception when others then denied:=true;end;if not denied then raise exception 'Duplicate accepted';end if;
 bad:=jsonb_set(body,'{readings,0,value}','101');denied:=false;begin perform public.acr_save_crusher_workspace(o,'mk2-lomas1',rev,bad,'QA bad range');exception when others then denied:=true;end;if not denied then raise exception 'Invalid range accepted';end if;
 -- Editing a daily entry replaces its tonnage; audit retains both values.
 body:=jsonb_set(body,'{readings,0,tonnes}','40000');v:=public.acr_save_crusher_workspace(o,'mk2-lomas1',rev,body,'QA correct daily');rev:=(v->>'revision')::int;
 select a1.changes into changes from public.acr_crusher_audit a1 where organization_id=o and revision=rev;
 if changes->'items'->0->'before'->>'tonnes'<>'42000' or changes->'items'->0->'after'->>'tonnes'<>'40000' then raise exception 'Audit did not preserve daily correction';end if;
 -- Active campaign configuration remains editable with readings.
 body:=jsonb_set(body,'{campaigns,0,initial}','24');v:=public.acr_save_crusher_workspace(o,'mk2-lomas1',rev,body,'QA correct campaign');rev:=(v->>'revision')::int;
 bad:=jsonb_set(body,'{campaigns,0,start}','"2026-11-07T11:00:00.000Z"');denied:=false;begin perform public.acr_save_crusher_workspace(o,'mk2-lomas1',rev,bad,'QA orphan date');exception when others then denied:=true;end;if not denied then raise exception 'Orphan reading accepted';end if;
 body:=jsonb_set(body,'{commitments}','[{"campaign":"post1","key":"stock","owner":"Bodega","due":"2026-11-10","done":false,"notes":"Despacho confirmado; recepción pendiente."}]');v:=public.acr_save_crusher_workspace(o,'mk2-lomas1',rev,body,'QA commitment observations');rev:=(v->>'revision')::int;
 if v->'payload'->'commitments'->0->>'notes' not like 'Despacho%' then raise exception 'Notes not persisted';end if;
 -- Closing requires a real final reading, and can happen early due to failure.
 bad:=jsonb_set(body,'{campaigns,0,end}','"2026-11-07T11:00:00.000Z"');denied:=false;begin perform public.acr_save_crusher_workspace(o,'mk2-lomas1',rev,bad,'QA no retirement');exception when others then denied:=true;end;if not denied then raise exception 'Close without retirement measurement accepted';end if;
 body:=jsonb_set(bad,'{campaigns,0}',(bad->'campaigns'->0)||'{"retirementValue":29,"retirementReason":"Falla","retirementNotes":"Retiro anticipado por falla."}');v:=public.acr_save_crusher_workspace(o,'mk2-lomas1',rev,body,'QA close due to failure');rev:=(v->>'revision')::int;
 if v->'payload'->'campaigns'->0->>'retirementValue'<>'29' or v->'payload'->'campaigns'->1->>'end' is not null then raise exception 'Final measurement or independent concaves wrong';end if;
 bad:=jsonb_set(body,'{readings,0,tonnes}','38000');denied:=false;begin perform public.acr_save_crusher_workspace(o,'mk2-lomas1',rev,bad,'QA no reason');exception when others then denied:=true;end;if not denied then raise exception 'Historical edit accepted without reason';end if;
 bad:=bad||'{"correctionReason":"Se corrigió el tonelaje por error de digitación."}';v:=public.acr_save_crusher_workspace(o,'mk2-lomas1',rev,bad,'QA historical correction');rev:=(v->>'revision')::int;body:=v->'payload';if body ? 'correctionReason' then raise exception 'Correction reason leaked into canonical state';end if;
 select a1.changes into changes from public.acr_crusher_audit a1 where organization_id=o and revision=rev;if length(changes->>'reason')<10 then raise exception 'Reason not audited';end if;
 body:=jsonb_set(body,'{campaigns}',(body->'campaigns')||'{"id":"post2","number":"83","component":"poste","start":"2026-11-07T11:00:00.000Z","end":null,"initial":25,"limit":93,"provider":"Metso","profile":"XT710"}');
 body:=jsonb_set(body,'{readings}',(body->'readings')||'{"at":"2026-11-08T11:00:00.000Z","tonnes":42000,"value":27,"author":"QA","setting":null,"notes":"","kind":"measurement"}');v:=public.acr_save_crusher_workspace(o,'mk2-lomas1',rev,body,'QA new poste');rev:=(v->>'revision')::int;
 if body->'campaigns'->1->>'end' is not null then raise exception 'Concaves closed with poste';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated')::text,true);
 select count(*) into n from public.acr_crusher_workspaces where organization_id=o;if n<>0 then raise exception 'Member read leaked';end if;
 denied:=false;begin perform public.acr_save_crusher_workspace(o,'mk2-lomas1',rev,body,'QA member');exception when insufficient_privilege then denied:=true;end;if not denied then raise exception 'Member wrote';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',x,'role','authenticated')::text,true);
 select count(*) into n from public.acr_crusher_workspaces where organization_id=o;if n<>0 then raise exception 'Cross company read leaked';end if;
 denied:=false;begin perform public.acr_save_crusher_workspace(o,'mk2-lomas1',rev,body,'QA cross');exception when insufficient_privilege then denied:=true;end;if not denied then raise exception 'Cross company wrote';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',p,'role','authenticated')::text,true);perform public.acr_save_crusher_workspace(o,'mk2-lomas1',rev,body,'QA platform admin');
 select count(*) into n from public.acr_crusher_audit where organization_id=o;if n<>rev+1 then raise exception 'Missing audit revisions';end if;
 reset role;
end $$;
rollback;
select 'PASS: editing, retirement due to failure, notes, before/after audit, reasoned historical correction, independent concaves, revision conflicts and RLS. All fixtures rolled back.' result;
