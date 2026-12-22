-- Operational opening is independent from mantle height/percentage.
do $migration$
declare source text;
begin
 source:=pg_get_functiondef('acr_private.save_crusher_workspace(uuid,text,integer,jsonb,text)'::regprocedure);
 if position('Setting operacional de entrada no válido' in source)=0 then
  if position('if length(coalesce(c->>''provider'',''''))>120' in source)=0 then raise exception 'Campaign source changed; inspect before applying.';end if;
  source:=replace(source,'if length(coalesce(c->>''provider'',''''))>120',
   'if c->>''initialSetting'' is not null and (jsonb_typeof(c->''initialSetting'')<>''number'' or (c->>''initialSetting'')::numeric<0 or (c->>''initialSetting'')::numeric>100000) then raise exception ''Setting operacional de entrada no válido (mm).'';end if;'||chr(10)||'  if length(coalesce(c->>''provider'',''''))>120');
  execute source;
 end if;
end $migration$;
