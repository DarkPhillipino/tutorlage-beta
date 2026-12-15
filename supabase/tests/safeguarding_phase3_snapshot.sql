-- Before / after snapshot for migration 20261225180100 (PM line 200 (d), safeguarding phase 3): one line for every function, row-access rule,
-- grant, column, setting, trigger, constraint and storage bucket. Run it TWICE, each time as one rolled-back statement, and compare:
--   BEFORE  node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/safeguarding_phase3_snapshot.sql <the migrations before 20261225180100>
--   AFTER   the same, plus 20261225180100 at the end
-- Lines only in BEFORE are things that already existed and were changed or removed; lines only in AFTER are new or the new form of a change.
do $$
declare
  r text := '';
begin
  r := r || coalesce((select string_agg('F ' || p.oid::regprocedure::text || ' ' || md5(pg_get_functiondef(p.oid)) || ' ' || coalesce(array_to_string(p.proacl, ','), 'default'), E'\n' order by p.oid::regprocedure::text)
                        from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind in ('f', 'p')), '') || E'\n';
  r := r || coalesce((select string_agg('P ' || schemaname || '.' || tablename || ' "' || policyname || '" ' || md5(cmd || permissive || array_to_string(roles, ',') || coalesce(qual, '') || coalesce(with_check, '')), E'\n' order by schemaname, tablename, policyname)
                        from pg_policies), '') || E'\n';
  r := r || coalesce((select string_agg('G ' || table_schema || '.' || table_name || ' ' || grantee || ' ' || privs, E'\n' order by table_schema, table_name, grantee)
                        from (select table_schema, table_name, grantee, string_agg(privilege_type, ',' order by privilege_type) as privs from information_schema.role_table_grants
                               where table_schema in ('public', 'storage') group by 1, 2, 3) g), '') || E'\n';
  r := r || coalesce((select string_agg('C ' || table_name || '.' || column_name || ' ' || data_type || ' ' || is_nullable || ' ' || coalesce(column_default, '-'), E'\n' order by table_name, column_name)
                        from information_schema.columns where table_schema = 'public'), '') || E'\n';
  r := r || coalesce((select string_agg('K ' || setting_key || ' ' || md5(setting_value::text), E'\n' order by setting_key) from public.system_settings), '') || E'\n';
  r := r || coalesce((select string_agg('TR ' || c.relname || ' ' || t.tgname || ' ' || md5(pg_get_triggerdef(t.oid)), E'\n' order by c.relname, t.tgname)
                        from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and not t.tgisinternal), '') || E'\n';
  r := r || coalesce((select string_agg('CO ' || c.relname || ' ' || k.conname || ' ' || md5(pg_get_constraintdef(k.oid)), E'\n' order by c.relname, k.conname)
                        from pg_constraint k join pg_class c on c.oid = k.conrelid join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public'), '') || E'\n';
  r := r || coalesce((select string_agg('B ' || id || ' ' || coalesce(file_size_limit::text, '-') || ' ' || public::text, E'\n' order by id) from storage.buckets), '') || E'\n';
  perform set_config('test.report', r, true);
end $$;
