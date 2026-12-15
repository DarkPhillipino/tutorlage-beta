-- Before / after proof for PM line 187 (b) and (d): with BOTH switches OFF (safeguarding_enforcement_on and safeguarding_form_open, as shipped),
-- migrations 20261225100000 to 20261225140000 change nothing in the rest of the database. Run it TWICE, each time as one rolled-back statement,
-- and compare the two outputs:
--   BEFORE  node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/safeguarding_phase2_off_equality.sql <18 recruitment files> <5 phase 1 files>
--   AFTER   the same, plus 20261225100000, 110000, 120000, 130000, 140000 at the end (the ten enum files are proved apart: safeguarding_phase2_enum.sql)
-- Part 1 compares the definition and rights of every function except the eight patched on purpose (their behaviour is compared in part 2) and the
-- new ones; every row-access rule, grant, column, trigger and setting outside the new tables, the new columns, the new 'Safeguarding' rules,
-- the new guard trigger and the two switches.
-- Part 2 compares, on made-up tutors and with ids and clock times taken out, what the eight patched functions answer.
-- Everything above the md5 line must be identical in the two outputs. Below it, the differences that are expected are printed apart
-- (the bucket going from 5 MB to 10 MB, the onboarding stamp trigger skipping safeguarding rows, the new rules and constraints).
do $$
declare
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  today date := (now() at time zone 'Africa/Johannesburg')::date;
  v_l uuid := gen_random_uuid();
  v_super uuid := gen_random_uuid();
  ids uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  k int; t text; v_doc uuid;
  r text := '';
  e text := '';
  patched constant text[] := array['admin_dashboard_numbers', 'admin_verification_board', 'admin_verification_queue', 'admin_recruitment_funnel',
                                   'tutor_readiness', 'scan_approval_problems', 'tutor_machine_check_rows', 'admin_review_document'];
  added constant text[] := array['accept_my_safeguarding_authorisation', 'admin_close_safeguarding_correction', 'admin_request_safeguarding_correction',
                                 'my_safeguarding_form', 'request_my_safeguarding_correction', 'respond_my_safeguarding_correction',
                                 'reuse_my_document_for_safeguarding', 'safeguarding_address_complete', 'safeguarding_clean_address', 'safeguarding_clean_names',
                                 'safeguarding_correction_open', 'safeguarding_document_guard', 'safeguarding_document_role', 'safeguarding_ensure_case',
                                 'safeguarding_form_caller', 'safeguarding_form_guard', 'safeguarding_form_open', 'safeguarding_missing_for',
                                 'safeguarding_only_document_types', 'safeguarding_record_upload', 'safeguarding_remove_upload', 'safeguarding_requested_fields',
                                 'safeguarding_type_for_role', 'safeguarding_upload_check', 'save_my_safeguarding_particulars', 'submit_my_safeguarding_information'];
  new_tables constant text[] := array['tutor_safeguarding_particulars', 'safeguarding_form_fields', 'safeguarding_authorisation_texts',
                                      'safeguarding_authorisations', 'safeguarding_correction_requests'];
  new_columns constant text[] := array['case_id', 'application_id', 'original_filename', 'detected_mime_type', 'sha256_checksum', 'security_scan_status',
                                       'uploaded_by', 'superseded_at', 'retention_review_at', 'reused_from_document_id'];
  scrub constant text := '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|[0-9]{4}-[0-9]{2}-[0-9]{2}[ T][0-9]{2}:[0-9]{2}:[0-9]{2}[.0-9]*([+-][0-9:]+)?';
begin
  begin
    -- ---- part 1: the database itself ----
    r := r || 'F ' || (select count(*) || ' functions, md5 ' || md5(string_agg(p.oid::regprocedure::text || ':' || md5(pg_get_functiondef(p.oid)) || ':' || coalesce(array_to_string(p.proacl, ','), 'default'), '|' order by p.oid::regprocedure::text))
                         from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                        where n.nspname = 'public' and p.prokind in ('f', 'p') and not (p.proname = any (patched)) and not (p.proname = any (added))) || E'\n';
    r := r || 'FP ' || (select string_agg(p.oid::regprocedure::text || ':' || coalesce(array_to_string(p.proacl, ','), 'default') || ':' || p.prosecdef::text || ':' || p.provolatile::text, ' | ' order by p.oid::regprocedure::text)
                         from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = any (patched)) || E'\n';
    r := r || 'P ' || (select count(*) || ' rules, md5 ' || md5(string_agg(schemaname || '.' || tablename || ':' || policyname || ':' || cmd || ':' || permissive || ':' || array_to_string(roles, ',') || ':' || coalesce(qual, '') || ':' || coalesce(with_check, ''), '|' order by schemaname, tablename, policyname))
                         from pg_policies where not (tablename = any (new_tables)) and policyname not like 'Safeguarding%') || E'\n';
    r := r || 'G ' || (select count(*) || ' grants, md5 ' || md5(string_agg(table_schema || '.' || table_name || ':' || grantee || ':' || privilege_type, '|' order by table_schema, table_name, grantee, privilege_type))
                         from information_schema.role_table_grants where table_schema in ('public', 'storage') and not (table_name = any (new_tables))) || E'\n';
    r := r || 'T ' || (select count(*) || ' columns, md5 ' || md5(string_agg(table_name || '.' || column_name || ':' || data_type || ':' || coalesce(column_default, '') || ':' || is_nullable, '|' order by table_name, ordinal_position))
                         from information_schema.columns where table_schema = 'public' and not (table_name = any (new_tables))
                          and not (table_name = 'tutor_verification_documents' and column_name = any (new_columns))) || E'\n';
    r := r || 'K ' || (select count(*) || ' settings, md5 ' || md5(string_agg(setting_key || '=' || setting_value::text, '|' order by setting_key))
                         from public.system_settings where setting_key not in ('safeguarding_enforcement_on', 'safeguarding_form_open')) || E'\n';
    r := r || 'TR ' || (select count(*) || ' triggers, md5 ' || md5(string_agg(c.relname || ':' || t.tgname || ':' || t.tgfoid::regproc::text || ':' || t.tgtype::text, '|' order by c.relname, t.tgname))
                         from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
                        where n.nspname = 'public' and not t.tgisinternal and not (c.relname = any (new_tables)) and t.tgname <> 'safeguarding_document_guard') || E'\n';
    r := r || 'TA ' || (select count(*) || ' tables with row security, md5 ' || md5(string_agg(c.relname || ':' || c.relrowsecurity::text || ':' || c.relforcerowsecurity::text, '|' order by c.relname))
                         from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r' and not (c.relname = any (new_tables))) || E'\n';
    r := r || 'SW enforcement ' || public.setting_is_on('safeguarding_enforcement_on')::text || ', form ' || public.setting_is_on('safeguarding_form_open')::text || E'\n';
    -- what is expected to differ (not in the md5)
    e := e || 'form switch row: ' || coalesce((select setting_value::text from public.system_settings where setting_key = 'safeguarding_form_open'), 'absent') || E'\n';
    e := e || 'bucket: ' || (select coalesce(string_agg(id || '=' || coalesce(file_size_limit::text, 'none'), ' ' order by id), 'none') from storage.buckets) || E'\n';
    e := e || 'stamp trigger: ' || (select pg_get_triggerdef(t.oid) from pg_trigger t where t.tgname = 'tutor_onboarding_stamp_on_document') || E'\n';
    e := e || 'new Safeguarding rules on old tables: ' || (select coalesce(string_agg(tablename || ':' || policyname, ' | ' order by tablename, policyname), 'none') from pg_policies
                                                         where policyname like 'Safeguarding%' and not (tablename = any (new_tables)) and tablename not like 'safeguarding\_%') || E'\n';
    e := e || 'constraints on tutor_verification_documents: ' || (select string_agg(conname, ',' order by conname) from pg_constraint where conrelid = 'public.tutor_verification_documents'::regclass) || E'\n';

    -- ---- part 2: the eight patched functions on real data (admin answers, read before any made-up row) and on made-up tutors ----
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    values (v_super, z, 'authenticated', 'authenticated', 'sg2eq.su.' || uid || '@example.invalid',
            jsonb_build_object('role', 'student', 'first_name', 'Sue', 'surname', 'Eq', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}');
    insert into public.admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active)
    values (v_super, 'Sue', 'Eq', 'sg2eq.su.' || uid || '@example.invalid', '', 'super_admin', true);
    perform set_config('request.jwt.claims', json_build_object('sub', v_super, 'role', 'authenticated')::text, true);
    r := r || 'A real data: dashboard ' || md5(public.admin_dashboard_numbers()::text) || ' board ' || md5(public.admin_verification_board()::text)
           || ' queue ' || (select md5(coalesce(string_agg(q::text, '|' order by q.tutor_id), '')) from public.admin_verification_queue() q)
           || ' funnel ' || md5(public.admin_recruitment_funnel(null, null, null, null, null)::text) || E'\n';
    perform set_config('request.jwt.claims', '', true);

    --  1 nothing  2 ID only  3 ID + police verified 3 months  4 ID + police pending 11 months  5 ID + police rejected  6 approved, police 2 years old
    --  7 approved, no police  8 onboarding finished except a pending ID and experience letter (the admin review below approves them)
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'sg2eq.' || x.n || '.' || uid || '@example.invalid',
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
                   (ids[7], 'identity_doc', 'verified', null), (ids[7], 'nrso_clearance', 'pending', null),
                   (ids[8], 'identity_doc', 'pending', null), (ids[8], 'proof_of_experience', 'pending', null)) x(t, d, s, i);
    update public.tutor_profiles set is_verified = true where id in (ids[6], ids[7]);
    for k in 1 .. 8 loop
      r := r || 'X' || k || ' ready=' || regexp_replace(coalesce(public.tutor_readiness(ids[k])::text, 'null'), scrub, '~', 'g')
                 || ' scan=' || coalesce(array_to_string(public.scan_approval_problems(ids[k]), ','), 'null')
                 || ' machine=' || (select coalesce(string_agg(x, '|' order by x), 'none') from (select regexp_replace(m::text, scrub, '~', 'g') as x from public.tutor_machine_check_rows(ids[k]) m) y) || E'\n';
    end loop;
    -- the admin review of an ordinary document, and of one that does not exist
    perform set_config('request.jwt.claims', json_build_object('sub', v_super, 'role', 'authenticated')::text, true);
    for v_doc in select id from public.tutor_verification_documents where tutor_id = ids[8] order by document_type::text loop
      begin t := regexp_replace(coalesce(public.admin_review_document(v_doc, 'verified', null, null)::text, 'null'), scrub, '~', 'g'); exception when others then t := 'ERR: ' || sqlerrm; end;
      r := r || 'R review ' || (select document_type::text || ' -> ' || status::text from public.tutor_verification_documents where id = v_doc) || ' ' || t || E'\n';
    end loop;
    begin t := public.admin_review_document(gen_random_uuid(), 'verified', null, null)::text; exception when others then t := 'ERR: ' || sqlerrm; end;
    r := r || 'R missing ' || t || E'\n';
    r := r || 'R8 after review: completed=' || ((select completed_at from public.tutor_onboarding where tutor_id = ids[8]) is not null)::text
           || ' ready=' || regexp_replace(coalesce(public.tutor_readiness(ids[8])::text, 'null'), scrub, '~', 'g') || E'\n';
    -- the admin numbers with the made-up tutors added (counts only: their ids and names differ between the two runs)
    r := r || 'A with made-up tutors: dashboard ' || md5(public.admin_dashboard_numbers()::text)
           || ' queue rows ' || (select count(*)::text from public.admin_verification_queue()) || E'\n';
    perform set_config('request.jwt.claims', '', true);
  exception when others then
    r := r || E'ABORT: ' || sqlerrm || E'\n';
  end;
  perform set_config('test.report', r || 'md5 ' || md5(r) || E'\n---- expected to differ (not in the md5) ----\n' || e, true);
end $$;
