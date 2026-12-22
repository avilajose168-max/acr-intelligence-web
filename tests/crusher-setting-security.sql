begin;
do $$
declare u uuid:=gen_random_uuid();org uuid:=gen_random_uuid();body jsonb;out jsonb;denied boolean;
begin
 insert into auth.users(id,email,aud,role) values(u,'qa-'||u||'@example.invalid','authenticated','authenticated');
 insert into public.acr_platform_access(user_id,status) values(u,'approved') on conflict(user_id) do update set status='approved';
 insert into public.acr_organizations(id,name) values(org,'QA Operational Setting');
 insert into public.acr_memberships(organization_id,user_id,email,role,status) values(org,u,'qa-'||u||'@example.invalid','admin','approved');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated')::text,true);set local role authenticated;
 body:='{"campaigns":[{"id":"c1","number":"1","component":"poste","start":"2026-11-01T11:00:00Z","end":null,"initial":25,"limit":93,"initialSetting":150}],"readings":[{"at":"2026-11-02T11:00:00Z","value":null,"setting":147,"tonnes":0,"author":"QA","kind":"measurement","notes":"Solo apertura operacional"}],"commitments":[]}'::jsonb;
 out:=public.acr_save_crusher_workspace(org,'mk2-lomas1',0,body,'Record operating opening');body:=out->'payload';if body#>>'{campaigns,0,initialSetting}'<>'150' or body#>>'{readings,0,setting}'<>'147' or body#>>'{readings,0,value}' is not null or body#>>'{readings,0,tonnes}'<>'0' then raise exception 'Opening lost or contaminated wear/tonnage';end if;
 denied:=false;begin perform public.acr_save_crusher_workspace(org,'mk2-lomas1',1,jsonb_set(body,'{campaigns,0,initialSetting}','-1'),'Invalid opening');exception when others then denied:=true;end;if not denied then raise exception 'Negative opening accepted';end if;
 denied:=false;begin perform public.acr_save_crusher_workspace(org,'mk2-lomas1',1,jsonb_set(body,'{readings,0,setting}','100001'),'Invalid daily opening');exception when others then denied:=true;end;if not denied then raise exception 'Invalid daily opening accepted';end if;
 out:=public.acr_save_crusher_workspace(org,'mk2-lomas1',1,jsonb_set(body,'{campaigns,0,initialSetting}','null'),'Unknown install setting');if out#>>'{payload,campaigns,0,initialSetting}' is not null then raise exception 'Unknown initial setting invented';end if;
 reset role;
end $$;
select 'PASS: initial and daily operational setting, setting-only reading, preserved wear/tonnage, bounds and unknown legacy values.' as result;
rollback;
