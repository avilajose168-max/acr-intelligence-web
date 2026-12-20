-- Audit only the last distribution before/after, not the whole historical array on every maintenance write.
do $$
declare source text;
begin
 source:=pg_get_functiondef('acr_private.save_maintenance(uuid,integer,jsonb,text)'::regprocedure);
 source:=replace(source,'''line_before'',old.payload->''lineHistory'',''line_after'',body->''lineHistory''','''line_before'',(old.payload->''lineHistory'')->-1,''line_after'',(body->''lineHistory'')->-1');
 execute source;
end $$;
