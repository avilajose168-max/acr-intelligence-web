-- Extend the existing validated catalog without changing permissions or history.
do $migration$
declare f record; definition text;
begin
 for f in select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where (n.nspname='acr_private' and p.proname='save_maintenance')
    or (n.nspname='acr_connector_private' and p.proname='maintenance_file_api') loop
  definition:=pg_get_functiondef(f.oid);
  if position('''52'',''53'',''54'',''55''' in definition)>0 then continue;end if;
  if position('''52'',''53''' in definition)=0 then raise exception 'Catalog source changed; inspect before applying.';end if;
  execute replace(definition,'''52'',''53''','''52'',''53'',''54'',''55''');
 end loop;
end $migration$;
