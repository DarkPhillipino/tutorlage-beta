-- Before / after proof for PM line 181 (l): with safeguarding_enforcement_on OFF (as shipped), migrations 20261224100000 to 20261224140000 change
-- nothing in the rest of the database. Run it TWICE, each time as one rolled-back statement, and compare the two outputs:
--   BEFORE  node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/safeguarding_phase1_off_equality.sql <the 18 recruitment files>
--   AFTER   the same, plus the 5 safeguarding files at the end of the list
-- It compares the definition and rights of every function except the seven patched on purpose (their behaviour OFF is compared by running every
-- suite that calls them, before and after) and the new ones; every row-access rule, grant, column, trigger and setting outside the new tables and
-- the one new switch; and the behaviour OFF of the seven patched functions on made-up tutors in every police state.
-- The printed text has no ids and no clock times, so the two outputs must be identical (the md5 of the text is on the last line).
do $$
declare
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  today date := (now() at time zone 'Africa/Johannesburg')::date;
  v_l uuid := gen_random_uuid();
  ids uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  k int; v_q uuid; v_enr uuid; t text;
  r text := '';
  patched constant text[] := array['police_clearance_problem', 'claim_session_request', 'accept_session_request', 'promo_first_offer_ready',
                                   'tutor_readiness', 'tutor_onboarding_finished', 'scan_approval_problems'];
  added constant text[] := array['safeguarding_enforcement_on', 'safeguarding_policy_log', 'safeguarding_policy_events_append_only', 'safeguarding_current_policy',
                                 'safeguarding_pathway_status', 'safeguarding_decision_guard', 'safeguarding_case_guard', 'safeguarding_capabilities_for',
                                 'my_safeguarding_capabilities', 'admin_safeguarding_capabilities', 'safeguarding_booking_problem'];
begin
  begin
    -- ---- part 1: the database itself ----
    r := r || 'F ' || (select count(*) || ' functions, md5 ' || md5(string_agg(p.oid::regprocedure::text || ':' || md5(pg_get_functiondef(p.oid)) || ':' || coalesce(array_to_string(p.proacl, ','), 'default'), '|' order by p.oid::regprocedure::text))
                         from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                        where n.nspname = 'public' and p.prokind in ('f', 'p') and not (p.proname = any (patched)) and not (p.proname = any (added))) || E'\n';
    r := r || 'FP ' || (select string_agg(p.oid::regprocedure::text || ':' || coalesce(array_to_string(p.proacl, ','), 'default') || ':' || p.prosecdef::text || ':' || p.provolatile::text, ' | ' order by p.oid::regprocedure::text)
                         from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = any (patched)) || E'\n';
    r := r || 'P ' || (select count(*) || ' rules, md5 ' || md5(string_agg(schemaname || '.' || tablename || ':' || policyname || ':' || cmd || ':' || array_to_string(roles, ',') || ':' || coalesce(qual, '') || ':' || coalesce(with_check, ''), '|' order by schemaname, tablename, policyname))
                         from pg_policies where tablename not like 'safeguarding\_%') || E'\n';
    r := r || 'G ' || (select count(*) || ' grants, md5 ' || md5(string_agg(table_schema || '.' || table_name || ':' || grantee || ':' || privilege_type, '|' order by table_schema, table_name, grantee, privilege_type))
                         from information_schema.role_table_grants where table_schema in ('public', 'storage') and table_name not like 'safeguarding\_%') || E'\n';
    r := r || 'T ' || (select count(*) || ' columns, md5 ' || md5(string_agg(table_name || '.' || column_name || ':' || data_type || ':' || coalesce(column_default, ''), '|' order by table_name, ordinal_position))
                         from information_schema.columns where table_schema = 'public' and table_name not like 'safeguarding\_%') || E'\n';
    r := r || 'K ' || (select count(*) || ' settings, md5 ' || md5(string_agg(setting_key || '=' || setting_value::text, '|' order by setting_key)) from public.system_settings where setting_key <> 'safeguarding_enforcement_on') || E'\n';
    r := r || 'TR ' || (select count(*) || ' triggers, md5 ' || md5(string_agg(c.relname || ':' || t.tgname || ':' || t.tgfoid::regproc::text, '|' order by c.relname, t.tgname))
                         from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and not t.tgisinternal and c.relname not like 'safeguarding\_%') || E'\n';
    r := r || 'ST ' || (select coalesce(string_agg(id || ':' || coalesce(file_size_limit::text, 'none'), ' ' order by id), 'none') from storage.buckets) || E'\n';

    -- ---- part 2: the seven patched functions, OFF, on eight made-up tutors ----
    --  1 nothing  2 ID only  3 ID + police verified 3 months  4 ID + police pending 11 months  5 ID + police rejected  6 approved, police 2 years old
    --  7 approved, no police  8 onboarding finished except police (experienced, consent, ID, experience)
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'sgeq.' || x.n || '.' || uid || '@example.invalid',
           jsonb_build_object('role', case when x.n = 0 then 'student' else 'tutor' end, 'first_name', 'T' || x.n, 'surname', 'Eq', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (select v_l as id, 0 as n union all select ids[i], i from generate_subscripts(ids, 1) i) x;
    update public.profiles set date_of_birth = adult::date where id = any (ids || v_l);
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C' where id = any (ids);
    for k in 1 .. 8 loop
      insert into public.tutor_onboarding (tutor_id, track, consented_at, consent_version) values (ids[k], 'experienced', now(), 'fixture') on conflict (tutor_id) do nothing;
    end loop;
    insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on)
    select x.t, x.d::public.doc_type, 'fixture/' || gen_random_uuid(), x.s::public.verification_status, x.i
      from (values (ids[2], 'identity_doc', 'verified', null::date), (ids[3], 'identity_doc', 'verified', null), (ids[3], 'police_clearance', 'verified', today - 90),
                   (ids[4], 'identity_doc', 'verified', null), (ids[4], 'police_clearance', 'pending', (today - interval '11 months')::date),
                   (ids[5], 'identity_doc', 'verified', null), (ids[5], 'police_clearance', 'rejected', today - 10),
                   (ids[6], 'identity_doc', 'verified', null), (ids[6], 'police_clearance', 'verified', today - 730),
                   (ids[7], 'identity_doc', 'verified', null),
                   (ids[8], 'identity_doc', 'pending', null), (ids[8], 'proof_of_experience', 'pending', null)) x(t, d, s, i);
    update public.tutor_profiles set is_verified = true where id in (ids[6], ids[7]);
    insert into public.student_subject_enrollments (student_id, subject_name, grade_level) values (v_l, 'Zorology', 'Grade 10') returning id into v_enr;
    for k in 1 .. 8 loop
      r := r || 'X' || k || ' pcp=' || coalesce(public.police_clearance_problem(ids[k]), 'null')
                 || ' fin=' || coalesce(public.tutor_onboarding_finished(ids[k])::text, 'null')
                 || ' ready=' || coalesce((public.tutor_readiness(ids[k]) -> 'reasons')::text, 'null')
                 || ' scan=' || coalesce(array_to_string(public.scan_approval_problems(ids[k]), ','), 'null') || E'\n';
      set local role service_role;
      begin perform public.claim_session_request(gen_random_uuid(), ids[k]); t := 'passed'; exception when others then t := sqlerrm; end;
      reset role;
      r := r || 'X' || k || ' claim=' || t;
      perform set_config('request.jwt.claims', json_build_object('sub', ids[k], 'role', 'authenticated')::text, true);
      begin perform public.accept_session_request(gen_random_uuid()); t := 'passed'; exception when others then t := sqlerrm; end;
      r := r || ' accept=' || t || ' promo=' || coalesce(public.promo_first_offer_ready(ids[k], gen_random_uuid())::text, 'null') || E'\n';
    end loop;
  exception when others then
    r := r || E'ABORT: ' || sqlerrm || E'\n';
  end;
  perform set_config('test.report', r || 'md5 ' || md5(r), true);
end $$;
