-- Rolled-back proof of 20261223100500_retention_guard_stage1_keys.sql (PM line 171). Run it with the runner after every older migration the database lacks
-- and the stage 1 migrations (20261223100000 to 100400) AND 100500:
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/retention_stage1_keys.sql <older migrations> <stage 1 files> supabase/migrations/20261223100500_retention_guard_stage1_keys.sql
-- A: with stage 1 applied the tutor_documents category runs and none of the categories fails.  B: the guard still refuses another new key.
do $$
declare
  r text := '';
  j jsonb;
  n int; n2 int;
  t text;
  nfail int; nlines int;
begin
  begin
    update system_settings set setting_value = 'true'::jsonb where setting_key = 'retention_jobs_enabled';
    j := public.run_retention_jobs();
    select count(*) filter (where category = 'tutor_documents'), count(*) filter (where error is not null) into n, n2
      from retention_deletion_records where run_id = (j ->> 'run_id')::uuid;
    r := r || 'A1 the tutor_documents category ran: ' || n || (case when n >= 1 then ' ok' else ' FAIL (want at least 1)' end) || E'\n';
    r := r || 'A2 no category failed with stage 1 applied: ' || n2 || (case when n2 = 0 then ' ok' else ' FAIL (want 0)' end) || E'\n';
    select coalesce(string_agg(category || ': ' || left(error, 160), ' | '), 'none') into t from retention_deletion_records where run_id = (j ->> 'run_id')::uuid and error is not null;
    r := r || 'A3 errors listed: ' || t || (case when t = 'none' then ' ok' else ' FAIL (want none)' end) || E'\n';
    -- B: a probe table that CASCADES from a document must still be refused
    create table public.zz_retention_probe (d uuid references public.tutor_verification_documents (id) on delete cascade);
    j := public.run_retention_jobs();
    select coalesce(string_agg(left(error, 200), ' | '), 'none') into t from retention_deletion_records where run_id = (j ->> 'run_id')::uuid and category = 'tutor_documents' and error is not null;
    r := r || 'B1 another new cascading key is still refused: ' || t || (case when t like '%zz_retention_probe.d:c%' then ' ok' else ' FAIL (want a refusal naming zz_retention_probe.d:c)' end) || E'\n';
  exception when others then
    r := r || E'ABORT before the end: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%' or l like 'ABORT%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  perform set_config('test.report', format(E'RETENTION STAGE 1 KEYS PROOF (rolled back): %s lines, %s FAIL/ABORT\n%s', nlines, nfail, r), true);
end $$;
