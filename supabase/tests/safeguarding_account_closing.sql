-- Rolled-back proof of SAFEGUARDING: CLOSING AN ACCOUNT (14 Dec 2026, PM line 198 (b)): migration 20261225150000.
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/safeguarding_account_closing.sql <the files in the phase 2 header> 20261225150000_safeguarding_account_closing.sql
-- Made-up people (example.invalid) and made-up file paths, never a real document. Counts are read as
--   particulars / correction requests / authorisations / decisions / cases / case documents
-- Groups: S set-up   N not closed   A closing, at once   H a matter open at closing   U closing undone   F no records   E a failure never stops
--         closing   Y three years after closing   K a category with no approved period, and a hold (PM line 200 (b))
--         O who may hand safeguarding documents over (PM line 200 (c)); add 20261225160000 and 20261225170000 to the files
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  v_super uuid := gen_random_uuid();
  tA uuid := gen_random_uuid();  -- closes; three years later everything goes
  tB uuid := gen_random_uuid();  -- on a safety hold when closed; no documents
  tC uuid := gen_random_uuid();  -- closes and comes back
  tD uuid := gen_random_uuid();  -- never closes
  tE uuid := gen_random_uuid();  -- the clean-up fails while closing
  tF uuid := gen_random_uuid();  -- never filled in the form
  tG uuid := gen_random_uuid();  -- holds a register clearance when the three years are up
  v_sup uuid := gen_random_uuid();
  v_off uuid := gen_random_uuid();
  v_path text; v_sql text;
  v_cl uuid; t text; j jsonb; v_def text;
  nfail int; nlines int;
begin
  begin
    execute $mk$
      create function pg_temp.chk(p_id text, p_label text, p_got text, p_want text) returns text language sql as $f$
        select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null')
               || case when p_got is not distinct from p_want then ' ok' else ' FAIL (want ' || coalesce(p_want, 'null') || ')' end || E'\n'
      $f$ $mk$;
    execute $mk$
      create function pg_temp.has(p_id text, p_label text, p_got text, p_pat text) returns text language sql as $f$
        select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null')
               || case when p_got like p_pat then ' ok' else ' FAIL (want like ' || p_pat || ')' end || E'\n'
      $f$ $mk$;
    execute $mk$
      create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
      declare v text;
      begin
        perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true);
        set local role authenticated;
        begin
          execute p_sql into v;
          reset role;
          perform set_config('request.jwt.claims', '', true);
          return coalesce(v, 'null');
        exception when others then
          reset role;
          perform set_config('request.jwt.claims', '', true);
          return 'ERR: ' || sqlerrm;
        end;
      end $f$ $mk$;
    -- a statement run by the owner (the only one who could delete at all): what happened
    execute $mk$
      create function pg_temp.own(p_sql text) returns text language plpgsql as $f$
      declare n int;
      begin
        execute p_sql;
        get diagnostics n = row_count;
        return 'rows ' || n;
      exception when others then
        return 'ERR: ' || sqlerrm;
      end $f$ $mk$;
    execute $mk$
      create function pg_temp.n(p uuid) returns text language sql as $f$
        select concat_ws('/',
          (select count(*) from public.tutor_safeguarding_particulars where tutor_id = p),
          (select count(*) from public.safeguarding_correction_requests where tutor_id = p),
          (select count(*) from public.safeguarding_authorisations where tutor_id = p),
          (select count(*) from public.safeguarding_verification_decisions where tutor_id = p),
          (select count(*) from public.safeguarding_cases where tutor_id = p),
          (select count(*) from public.tutor_verification_documents where tutor_id = p and case_id is not null))
      $f$ $mk$;
    -- what a tutor who has filled in the form has on file
    execute $mk$
      create function pg_temp.seed(p uuid, p_officer uuid, p_with_document boolean) returns void language plpgsql as $f$
      declare v_case uuid; v_first uuid;
      begin
        insert into public.safeguarding_cases (tutor_id, current_status, applicable_policy_version) values (p, 'INFORMATION_RECEIVED', 1) returning id into v_case;
        insert into public.tutor_safeguarding_particulars (tutor_id, case_id, title, occupation, has_other_names, other_surnames, no_drivers_licence, cell_number, residential_address, submitted_at)
          values (p, v_case, 'Ms', 'Teacher', true, array['Oldname'], true, '081 234 5678', '{"street": "1 Made-up Road"}', now());
        insert into public.safeguarding_authorisations (tutor_id, case_id, authorisation_version, applicable_purposes, applicable_pathways, accepted_by, typed_full_name,
            typed_name_matches_account, signature_evidence_reference, confirmed_read, confirmed_authorise, policy_version)
          values (p, v_case, 1, array['screening'], array['NRSO_FORM_8'], p, 'Made Up', true, 'fixture', true, true, 1);
        insert into public.safeguarding_correction_requests (tutor_id, case_id, direction, section, message, requested_by)
          values (p, v_case, 'officer_to_tutor', 'particulars', 'Please check the address', p_officer);
        insert into public.safeguarding_verification_decisions (tutor_id, case_id, check_type, decision, applicable_policy_version)
          values (p, v_case, 'CRIMINAL_BACKGROUND', 'DOCUMENT_SUBMITTED', 1) returning id into v_first;
        insert into public.safeguarding_verification_decisions (tutor_id, case_id, check_type, decision, applicable_policy_version, supersedes_id)
          values (p, v_case, 'CRIMINAL_BACKGROUND', 'UNDER_REVIEW', 1, v_first);
        if p_with_document then
          insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status, case_id, original_filename, detected_mime_type, sha256_checksum, security_scan_status)
            values (p, 'police_clearance', p::text || '/safeguarding/' || gen_random_uuid()::text || '.pdf', 'pending', v_case, 'made-up.pdf', 'application/pdf',
                    encode(sha256(convert_to(p::text, 'UTF8')), 'hex'), 'not_scanned');
        end if;
      end $f$ $mk$;
    execute $mk$
      create function pg_temp.close(p_admin uuid, p uuid) returns text language sql as $f$
        select pg_temp.run_as(p_admin, format('select public.admin_close_account(%L, ''person_request'', ''Made Up'', now() - interval ''1 day'', ''called back'', ''REF-1'')::text', p))
      $f$ $mk$;

    -- ---- people -------------------------------------------------------------------------------------------------------------------------
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'sgc.' || x.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', x.role, 'first_name', x.f, 'surname', 'Madeup', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (v_super, 'super', 'student', 'Sue'), (tA, 'ta', 'tutor', 'Ann'), (tB, 'tb', 'tutor', 'Ben'), (tC, 'tc', 'tutor', 'Cam'),
                   (tD, 'td', 'tutor', 'Dee'), (tE, 'te', 'tutor', 'Eve'), (tF, 'tf', 'tutor', 'Fin'), (tG, 'tg', 'tutor', 'Gia'),
                   (v_sup, 'sup', 'student', 'Sam'), (v_off, 'off', 'student', 'Vic')) x(id, k, role, f);
    insert into public.admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
      (v_super, 'Sue', 'Super', 'sgc.su.' || uid || '@example.invalid', '', 'super_admin', true),
      (v_sup, 'Sam', 'Support', 'sgc.sp.' || uid || '@example.invalid', '', 'support_agent', true),
      (v_off, 'Vic', 'Officer', 'sgc.of.' || uid || '@example.invalid', '', 'verification_officer', true);
    perform pg_temp.seed(tA, v_super, true);
    perform pg_temp.seed(tB, v_super, false);
    perform pg_temp.seed(tC, v_super, true);
    perform pg_temp.seed(tD, v_super, true);
    perform pg_temp.seed(tE, v_super, true);

    -- ============================== S. set-up ==============================
    r := r || pg_temp.chk('S1', 'the daily job is scheduled', (select schedule || ' ' || command from cron.job where jobname = 'safeguarding-closed-accounts'),
      '20 3 * * * select public.safeguarding_clear_closed_accounts();');
    r := r || pg_temp.chk('S2', 'no API role may call any new function',
      (select count(*)::text from unnest(array['public.safeguarding_account_closed(uuid)', 'public.safeguarding_records_due(uuid)', 'public.safeguarding_clear_closed_tutor(uuid)',
                                               'public.safeguarding_on_account_closure()', 'public.safeguarding_clear_closed_accounts()', 'public.safeguarding_delete_records_if_due(uuid)']) f
        cross join unnest(array['anon', 'authenticated', 'service_role']) x where has_function_privilege(x, f, 'execute')), '0');

    -- ============================== N. not closed ==============================
    r := r || pg_temp.chk('N1', 'the fixture', pg_temp.n(tD), '1/1/1/2/1/1');
    r := r || pg_temp.has('N2', 'a correction request cannot be deleted', pg_temp.own(format('delete from public.safeguarding_correction_requests where tutor_id = %L', tD)), 'ERR: %never deleted%');
    r := r || pg_temp.has('N3', 'nor an authorisation', pg_temp.own(format('delete from public.safeguarding_authorisations where tutor_id = %L', tD)), 'ERR: %never deleted%');
    r := r || pg_temp.has('N4', 'nor a decision', pg_temp.own(format('delete from public.safeguarding_verification_decisions where tutor_id = %L', tD)), 'ERR: %append-only%');
    r := r || pg_temp.has('N5', 'nor a case', pg_temp.own(format('delete from public.safeguarding_cases where tutor_id = %L', tD)), 'ERR: %never deleted%');
    r := r || pg_temp.has('N6', 'nor the wording or the field list', pg_temp.own('delete from public.safeguarding_authorisation_texts') || ' | ' || pg_temp.own('delete from public.safeguarding_form_fields'),
      'ERR: %never deleted% | ERR: %never deleted%');
    t := public.safeguarding_clear_closed_tutor(tD)::text || '/' || public.safeguarding_delete_records_if_due(tD)::text;
    r := r || pg_temp.chk('N7', 'the clean-up does nothing for an open account', t || ' ' || pg_temp.n(tD), '0/0 1/1/1/2/1/1');

    -- ============================== A. closing ==============================
    t := pg_temp.close(v_super, tA);
    r := r || pg_temp.chk('A1', 'an admin closes the account', (t not like 'ERR:%')::text || case when t like 'ERR:%' then ' ' || t else '' end, 'true');
    r := r || pg_temp.chk('A2', 'at once: particulars and correction requests gone; authorisation, case, decisions and file kept', pg_temp.n(tA), '0/0/1/2/1/1');
    r := r || pg_temp.chk('A3', 'the outcome is not touched', (select current_status from public.safeguarding_cases where tutor_id = tA), 'INFORMATION_RECEIVED');
    r := r || pg_temp.has('A4', 'the authorisation cannot be deleted yet', pg_temp.own(format('delete from public.safeguarding_authorisations where tutor_id = %L', tA)), 'ERR: %never deleted%');
    r := r || pg_temp.chk('A5', 'the closing date is kept for the count', public.retention_has_kept_records(tA)::text, 'true');

    -- ============================== H. a matter open at closing ==============================
    insert into public.safety_hold_events (profile_id, event, reason, admin_id, admin_label) values (tB, 'placed', 'test only', v_super, 'Sue Super');
    insert into public.account_closures (profile_id, role, started_by, started_how, was_adult, due_at, outer_limit_at, undo_until)
      values (tB, 'tutor', v_super, 'admin_request', true, now() + interval '30 days', now() + interval '90 days', now() + interval '30 days');
    r := r || pg_temp.chk('H1', 'on a safety hold: everything stays at closing', pg_temp.n(tB), '1/1/1/2/1/0');
    j := public.safeguarding_clear_closed_accounts();
    r := r || pg_temp.chk('H2', '... and the daily job leaves it', pg_temp.n(tB) || ' errors ' || (j ->> 'errors'), '1/1/1/2/1/0 errors 0');
    insert into public.safety_hold_events (profile_id, event, reason, admin_id, admin_label) values (tB, 'released', 'test only', v_super, 'Sue Super');
    j := public.safeguarding_clear_closed_accounts();
    r := r || pg_temp.chk('H3', 'hold released: the next daily job deletes them', pg_temp.n(tB) || ' tutors ' || (j ->> 'tutors') || ' rows ' || (j ->> 'rows'), '0/0/1/2/1/0 tutors 1 rows 2');

    -- ============================== U. closing undone ==============================
    t := pg_temp.close(v_super, tC);
    select id into v_cl from public.account_closures where profile_id = tC and status = 'closed';
    t := pg_temp.run_as(v_super, format('select public.undo_account_closure(%L, ''Cam Madeup'', ''phoned on the number on file'', ''asked back the next day'')::text', v_cl));
    r := r || pg_temp.chk('U1', 'undone', (select status from public.account_closures where id = v_cl), 'undone');
    r := r || pg_temp.chk('U2', 'the particulars do not come back; authorisation, decisions and file are there', pg_temp.n(tC), '0/0/1/2/1/1');
    r := r || pg_temp.chk('U3', 'the case asks for the information again', (select current_status from public.safeguarding_cases where tutor_id = tC), 'AWAITING_TUTOR_INFORMATION');
    r := r || pg_temp.has('U4', 'and nothing can be deleted', pg_temp.own(format('delete from public.safeguarding_authorisations where tutor_id = %L', tC)), 'ERR: %never deleted%');

    -- ============================== F. no records ==============================
    t := pg_temp.close(v_super, tF);
    r := r || pg_temp.chk('F1', 'a tutor who never filled in the form closes as before', (t not like 'ERR:%')::text || ' ' || pg_temp.n(tF), 'true 0/0/0/0/0/0');

    -- ============================== E. a failure never stops closing ==============================
    v_def := pg_get_functiondef('public.safeguarding_clear_closed_tutor(uuid)'::regprocedure);
    execute $sw$
      create or replace function public.safeguarding_clear_closed_tutor(p_tutor uuid) returns integer language plpgsql volatile security definer set search_path = public as $f$
      begin raise exception 'made to fail'; end $f$ $sw$;
    t := pg_temp.close(v_super, tE);
    r := r || pg_temp.chk('E1', 'the account is closed although the clean-up failed', (t not like 'ERR:%')::text || ' '
      || (select status from public.account_closures where profile_id = tE) || ' ' || pg_temp.n(tE), 'true closed 1/1/1/2/1/1');
    execute v_def;
    j := public.safeguarding_clear_closed_accounts();
    r := r || pg_temp.chk('E2', 'the daily job then deletes them', pg_temp.n(tE) || ' ' || (j ->> 'errors'), '0/0/1/2/1/1 0');

    -- ============================== Y. three years ==============================
    update public.account_closures set status = 'done', closed_at = now() - interval '2 years' where profile_id in (tA, tB);
    insert into public.account_tombstones (profile_id, closure_id, role, closed_at)
      select c.profile_id, c.id, 'tutor', c.closed_at from public.account_closures c where c.profile_id in (tA, tB)
      on conflict (profile_id) do update set closed_at = excluded.closed_at;
    j := public.retention_run_tutor_documents(gen_random_uuid());
    r := r || pg_temp.chk('Y1', 'two years after closing: kept', pg_temp.n(tA) || ' ' || pg_temp.n(tB), '0/0/1/2/1/1 0/0/1/2/1/0');
    update public.account_tombstones set closed_at = now() - interval '3 years 1 day' where profile_id in (tA, tB);
    insert into public.safety_hold_events (profile_id, event, reason, admin_id, admin_label) values (tA, 'placed', 'test only', v_super, 'Sue Super');
    j := public.retention_run_tutor_documents(gen_random_uuid());
    r := r || pg_temp.chk('Y2', 'three years, but on a safety hold: everything kept, the file too', pg_temp.n(tA), '0/0/1/2/1/1');
    r := r || pg_temp.chk('Y3', '... while a tutor with no documents at all is cleared', pg_temp.n(tB), '0/0/0/0/0/0');
    r := r || pg_temp.chk('Y4', '... and counted in the journal', (j #>> '{deleted,safeguarding_records}'), '4');
    insert into public.safety_hold_events (profile_id, event, reason, admin_id, admin_label) values (tA, 'released', 'test only', v_super, 'Sue Super');
    j := public.retention_run_tutor_documents(gen_random_uuid());
    r := r || pg_temp.chk('Y5', 'hold released: file, then authorisation, decisions and case', pg_temp.n(tA) || ' ' || (j #>> '{deleted,safeguarding_records}') || ' ' || ((j #>> '{deleted,tutor_verification_documents}')::int >= 1)::text,
      '0/0/0/0/0/0 4 true');
    j := public.retention_run_tutor_documents(gen_random_uuid());
    r := r || pg_temp.chk('Y6', 'nothing left: the journal is as it was before this migration', ((j -> 'deleted') ? 'safeguarding_records')::text, 'false');
    r := r || pg_temp.chk('Y7', 'the others are untouched', pg_temp.n(tC) || ' ' || pg_temp.n(tD) || ' ' || pg_temp.n(tE), '0/0/1/2/1/1 1/1/1/2/1/1 0/0/1/2/1/1');

    -- ============================== O. handing documents over ==============================
    v_sql := 'select public.record_hand_over(%L, ''warrant'', ''CAS 1/1'', ''Made Up'', ''Sergeant'', ''Made-up station'', ''012 000 0000'', ''made@example.invalid'', ''called the station'', ''warrant served'', ''Sue Super'', ''not told: test'', array[%L]::text[])::text';
    r := r || pg_temp.has('O1', 'a support agent may not list safeguarding documents', pg_temp.run_as(v_sup, format(v_sql, tD, 'other_documents')), 'ERR: These include safeguarding documents.%');
    r := r || pg_temp.chk('O2', '... and nothing was done: no hand-over line, no hold', (select count(*)::text from public.hand_over_events where subject_id = tD) || ' ' || public.profile_is_on_safety_hold(tD)::text, '0 false');
    r := r || pg_temp.chk('O3', 'a support agent may still prepare one that names none', (pg_temp.run_as(v_sup, format(v_sql, tF, 'profile')) not like 'ERR:%')::text, 'true');
    r := r || pg_temp.chk('O4', 'a verification officer may, and the document is in it', (select jsonb_array_length(pg_temp.run_as(v_off, format(v_sql, tD, 'other_documents'))::jsonb -> 'documents')::text), '1');

    -- ============================== K. a category with no approved period ==============================
    perform pg_temp.seed(tG, v_super, true);
    v_path := tG::text || '/safeguarding/register.pdf';
    insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status, case_id, original_filename, detected_mime_type, sha256_checksum, security_scan_status)
      values (tG, 'nrso_clearance', v_path, 'pending', (select id from public.safeguarding_cases where tutor_id = tG), 'register.pdf', 'application/pdf', encode(sha256(convert_to('k', 'UTF8')), 'hex'), 'not_scanned');
    insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status) values (tG, 'nrso_clearance', tG::text || '/old-clearance.pdf', 'pending');
    t := pg_temp.close(v_super, tG);
    update public.account_closures set status = 'done', closed_at = now() - interval '4 years' where profile_id = tG;
    insert into public.account_tombstones (profile_id, closure_id, role, closed_at)
      select c.profile_id, c.id, 'tutor', c.closed_at from public.account_closures c where c.profile_id = tG
      on conflict (profile_id) do update set closed_at = excluded.closed_at;
    j := public.retention_run_tutor_documents(gen_random_uuid());
    r := r || pg_temp.chk('K1', 'the police report, authorisation and decisions go; the register clearance and its case stay', pg_temp.n(tG), '0/0/0/0/1/1');
    r := r || pg_temp.chk('K2', 'what stays is the safeguarding register clearance; the older one, without a case, went as published',
      (select string_agg(document_url, ',') from public.tutor_verification_documents where tutor_id = tG), v_path);
    r := r || pg_temp.chk('K3', 'its file is not queued for removal; the police report''s is', (select count(*) filter (where p = v_path)::text || ' ' || (count(*) filter (where p <> v_path) >= 1)::text
        from public.account_closure_tasks k, lateral jsonb_array_elements_text(k.payload -> 'paths') p where k.profile_id = tG and k.kind = 'storage_remove'), '0 true');
    r := r || pg_temp.chk('K4', 'the values say so', public.safeguarding_dimensions(tG) ->> 'retention_permission', 'PERIOD_NOT_APPROVED');
    r := r || pg_temp.chk('K5', 'six categories; only identity and police reports have a period (3 years); every rule has a review date and a basis',
      (select count(*)::text || ' ' || string_agg(category || '=' || keep_years_after_closing, ',' order by category) filter (where keep_years_after_closing is not null) || ' ' || bool_and(review_on is not null and basis_reference <> '')::text
         from public.safeguarding_retention_rules), '6 IDENTITY_DOCUMENT=3,POLICE_REPORT=3 true');
    -- a hold on a category keeps even one that has a period
    update public.safeguarding_retention_rules set on_hold = true, hold_reason = 'proof only' where category = 'POLICE_REPORT';
    r := r || pg_temp.chk('K6', 'on hold: the police report is one the daily step leaves', (select public.safeguarding_document_kept(id)::text from public.tutor_verification_documents where tutor_id = tD and case_id is not null), 'true');
    update public.safeguarding_retention_rules set on_hold = false, hold_reason = null where category = 'POLICE_REPORT';
    -- a made-up period, inside this proof only: once approved, the file and the case go at the next run
    update public.safeguarding_retention_rules set keep_years_after_closing = 3 where category = 'REGISTER_RESPONSE';
    j := public.retention_run_tutor_documents(gen_random_uuid());
    r := r || pg_temp.chk('K7', 'once a period is approved, the file, then the case, go', pg_temp.n(tG), '0/0/0/0/0/0');
    r := r || pg_temp.chk('K8', 'no API role reads or changes the rules', (select count(*)::text from unnest(array['anon', 'authenticated', 'service_role']) x cross join unnest(array['select', 'insert', 'update', 'delete']) as q(priv)
        where has_table_privilege(x, 'public.safeguarding_retention_rules', q.priv)), '0');
  exception when others then
    r := r || E'ABORT before the end: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%' or l like 'ABORT%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  perform set_config('test.report', format(E'SAFEGUARDING ACCOUNT CLOSING PROOF (rolled back): %s lines, %s FAIL/ABORT\n%s', nlines, nfail, r), true);
end $$;
