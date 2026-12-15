-- Rolled-back proof of SAFEGUARDING PHASE 2 (11 Dec 2026, PM line 187 (d)): migrations 20261225100000, 20261225110000 to 20261225140000.
-- They sit on the recruitment migrations (20261223*) and phase 1 (20261224*), so run all of them in ONE rolled-back statement:
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/safeguarding_phase2.sql <18 recruitment files> <5 phase 1 files> <the 5 files above>
-- The ten enum migrations (20261225100100 to 20261225101000) are proved apart by safeguarding_phase2_enum.sql: Postgres cannot use an enum
-- value in the transaction that added it. So, after T1 to T4 have checked the real names, this test points the four form roles at stand-in
-- types that already exist (proof_of_address = certified ID copy, marking_appointment_letter = SAPS 69(i)); NRSO and NCPR keep their real types.
-- Fixtures are made-up people (example.invalid); files are made-up paths and hashes, never a real document. Groups:
--   T types       F the form switch (OFF refuses everything)     O the form ON (particulars, autosave, no ID number)
--   D documents   A authorisation   S submission   G gates unchanged with only the form switch ON   C corrections
--   ST storage paths (two users)    R row access on every new table and who may call what   B both switches ON   H safety hold   Z OFF again
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  v_super uuid := gen_random_uuid();
  v_off uuid := gen_random_uuid();
  v_sup uuid := gen_random_uuid();
  v_l uuid := gen_random_uuid();
  tA uuid := gen_random_uuid();      -- registered, not approved: ID verified, an NRSO clearance and a police certificate from sign-up
  tB uuid := gen_random_uuid();      -- approved: the second user, and the both-ON run
  v_idA uuid; v_nrsoA uuid; v_polA uuid; v_idB uuid;
  v_doc uuid; v_doc2 uuid; v_reuse uuid; v_corr uuid; v_corr2 uuid;
  g0a text; g0b text; a0 text; g text; ga text;
  v_stamp timestamptz;
  v_path text; v_pathA text; v_pathB text; v_oldA text;
  n int; t text; t2 text; j jsonb;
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
          return coalesce(v, 'null');
        exception when others then
          reset role;
          return 'ERR: ' || sqlerrm;
        end;
      end $f$ $mk$;
    execute $mk$
      create function pg_temp.run_anon(p_sql text) returns text language plpgsql as $f$
      declare v text;
      begin
        perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
        set local role anon;
        begin
          execute p_sql into v;
          reset role;
          return coalesce(v, 'null');
        exception when others then
          reset role;
          return 'ERR: ' || sqlerrm;
        end;
      end $f$ $mk$;
    -- the server: the service role, no signed-in user
    execute $mk$
      create function pg_temp.svc(p_sql text) returns text language plpgsql as $f$
      declare v text;
      begin
        perform set_config('request.jwt.claims', json_build_object('role', 'service_role')::text, true);
        set local role service_role;
        begin
          execute p_sql into v;
          reset role;
          return coalesce(v, 'null');
        exception when others then
          reset role;
          return 'ERR: ' || sqlerrm;
        end;
      end $f$ $mk$;
    -- a function's jsonb answer, or {"err": ...} when it refused (so a refusal shows in the report instead of aborting it)
    execute $mk$
      create function pg_temp.js(p text) returns jsonb language sql as $f$
        select case when p like 'ERR:%' or p is null then jsonb_build_object('err', p) else p::jsonb end
      $f$ $mk$;
    -- what the upload route does after it has checked the file: record it (a made-up path and hash)
    execute $mk$
      create function pg_temp.up(p_tutor uuid, p_type text, p_ext text default 'pdf', p_mime text default 'application/pdf', p_bytes bigint default 2048,
                                  p_sha text default null, p_path text default null) returns text language sql as $f$
        select pg_temp.svc(format('select public.safeguarding_record_upload(%L, %L, %L, %L, %L, %s, %L)::text', p_tutor, p_type,
                 coalesce(p_path, p_tutor::text || '/safeguarding/' || gen_random_uuid()::text || '.' || p_ext), 'made-up file.' || p_ext, p_mime, p_bytes,
                 coalesce(p_sha, encode(sha256(convert_to(gen_random_uuid()::text, 'UTF8')), 'hex'))))
      $f$ $mk$;
    -- everything a gate, an approval or a list says about one tutor (no ids, no clock times)
    execute $mk$
      create function pg_temp.gates(p uuid) returns text language sql as $f$
        select md5(concat_ws(' | ',
          public.tutor_readiness(p)::text,
          array_to_string(public.scan_approval_problems(p), ','),
          (select string_agg(m.code || ':' || m.result || ':' || coalesce(m.document_type, '') || ':' || coalesce(m.detail, ''), ';' order by m.code, m.document_type, m.detail) from public.tutor_machine_check_rows(p) m),
          coalesce(public.police_clearance_problem(p), 'none'),
          coalesce(public.safeguarding_booking_problem(p), 'none'),
          (public.safeguarding_capabilities_for(p) - 'consent')::text,   -- the consent status is new (PM line 199) and changes when a tutor accepts
          coalesce(public.tutor_onboarding_finished(p)::text, 'null'),
          (select coalesce(o.completed_at::text, 'not completed') from public.tutor_onboarding o where o.tutor_id = p),
          (select tp.is_verified::text || '/' || tp.onboarding_status::text from public.tutor_profiles tp where tp.id = p),
          (select count(*)::text from public.safeguarding_verification_decisions d where d.tutor_id = p)))
      $f$ $mk$;
    -- the admin counts and queues, as a super admin sees them
    execute $mk$
      create function pg_temp.adm(p_admin uuid) returns text language plpgsql as $f$
      declare v text;
      begin
        perform set_config('request.jwt.claims', json_build_object('sub', p_admin, 'role', 'authenticated')::text, true);
        v := md5(public.admin_dashboard_numbers()::text) || ' ' || md5(public.admin_verification_board()::text) || ' '
             || (select md5(coalesce(string_agg(q::text, '|' order by q.tutor_id), '')) from public.admin_verification_queue() q) || ' '
             || md5(public.admin_recruitment_funnel(null, null, null, null, null)::text);
        perform set_config('request.jwt.claims', '', true);
        return v;
      end $f$ $mk$;

    -- ---- people -------------------------------------------------------------------------------------------------------------------------
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'sg2.' || x.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', x.role, 'first_name', x.f, 'surname', 'Madeup', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (v_super, 'super', 'student', 'Sue'), (v_off, 'officer', 'student', 'Vic'), (v_sup, 'support', 'student', 'Sam'),
                   (v_l, 'learner', 'student', 'Lee'), (tA, 'ta', 'tutor', 'Tessa'), (tB, 'tb', 'tutor', 'Tom')) x(id, k, role, f);
    update public.profiles set date_of_birth = adult::date where id in (v_l, tA, tB);
    insert into public.admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
      (v_super, 'Sue', 'Super', 'sg2.su.' || uid || '@example.invalid', '', 'super_admin', true),
      (v_off, 'Vic', 'Officer', 'sg2.o.' || uid || '@example.invalid', '', 'verification_officer', true),
      (v_sup, 'Sam', 'Support', 'sg2.s.' || uid || '@example.invalid', '', 'support_agent', true);
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C' where id in (tA, tB);
    update public.tutor_profiles set is_verified = true where id = tB;
    insert into public.tutor_onboarding (tutor_id, track, consented_at, consent_version) values (tA, 'experienced', now(), 'fixture'), (tB, 'experienced', now(), 'fixture')
      on conflict (tutor_id) do update set track = excluded.track, consented_at = excluded.consented_at, consent_version = excluded.consent_version;
    v_oldA := tA::text || '/' || gen_random_uuid()::text || '.pdf';
    insert into storage.objects (bucket_id, name, owner, metadata)
    values ('tutor-documents', v_oldA, tA, jsonb_build_object('eTag', '"sg2-' || uid || '"', 'size', 4096, 'mimetype', 'application/pdf'));
    insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status) values (tA, 'identity_doc', v_oldA, 'verified') returning id into v_idA;
    insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status) values (tA, 'nrso_clearance', tA::text || '/' || gen_random_uuid()::text || '.pdf', 'pending') returning id into v_nrsoA;
    insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on)
      values (tA, 'police_clearance', tA::text || '/' || gen_random_uuid()::text || '.pdf', 'verified', ((now() at time zone 'Africa/Johannesburg')::date - 30)) returning id into v_polA;
    insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status) values (tA, 'proof_of_experience', tA::text || '/' || gen_random_uuid()::text || '.pdf', 'pending');
    insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status) values (tB, 'identity_doc', tB::text || '/' || gen_random_uuid()::text || '.pdf', 'verified') returning id into v_idB;

    -- ============================== T. the document types ==============================
    r := r || pg_temp.chk('T1', 'the four form roles and their real types',
      concat_ws(' ', public.safeguarding_document_role('certified_identity_document'), public.safeguarding_document_role('saps_69i_report'),
                public.safeguarding_document_role('nrso_clearance'), public.safeguarding_document_role('child_protection_register_clearance')),
      'CERTIFIED_IDENTITY_DOCUMENT SAPS_69I_REPORT NRSO_CLEARANCE NCPR_CLEARANCE');
    r := r || pg_temp.chk('T2', 'a SAPS 365, a Huru report, an old identity copy and proof of address are not form uploads (line 186 (a), (b))',
      concat_ws(' ', coalesce(public.safeguarding_document_role('saps_365_certificate'), 'none'), coalesce(public.safeguarding_document_role('huru_criminal_report'), 'none'),
                coalesce(public.safeguarding_document_role('identity_doc'), 'none'), coalesce(public.safeguarding_document_role('proof_of_address'), 'none')), 'none none none none');
    r := r || pg_temp.chk('T3', 'and back again', concat_ws(' ', public.safeguarding_type_for_role('CERTIFIED_IDENTITY_DOCUMENT'), public.safeguarding_type_for_role('SAPS_69I_REPORT'),
      public.safeguarding_type_for_role('NRSO_CLEARANCE'), public.safeguarding_type_for_role('NCPR_CLEARANCE'), coalesce(public.safeguarding_type_for_role('HURU_CRIMINAL_REPORT'), 'none')),
      'certified_identity_document saps_69i_report nrso_clearance child_protection_register_clearance none');
    r := r || pg_temp.chk('T4', 'the ten safeguarding-only types', array_to_string(public.safeguarding_only_document_types(), ','),
      'certified_identity_document,saps_69i_report,saps_365_certificate,huru_criminal_report,government_application,signed_application,submission_evidence,authority_response,organisation_letterhead,representative_certified_id');
    -- the stand-ins (see the header)
    execute $sw$
      create or replace function public.safeguarding_document_role(p_type text) returns text language sql stable set search_path = public as $f$
        select case p_type when 'proof_of_address' then 'CERTIFIED_IDENTITY_DOCUMENT' when 'marking_appointment_letter' then 'SAPS_69I_REPORT'
                           when 'nrso_clearance' then 'NRSO_CLEARANCE' when 'child_protection_register_clearance' then 'NCPR_CLEARANCE' end $f$ $sw$;
    execute $sw$
      create or replace function public.safeguarding_type_for_role(p_role text) returns text language sql stable set search_path = public as $f$
        select case p_role when 'CERTIFIED_IDENTITY_DOCUMENT' then 'proof_of_address' when 'SAPS_69I_REPORT' then 'marking_appointment_letter'
                           when 'NRSO_CLEARANCE' then 'nrso_clearance' when 'NCPR_CLEARANCE' then 'child_protection_register_clearance' end $f$ $sw$;

    -- ============================== F. the form switch, OFF ==============================
    r := r || pg_temp.chk('F1', 'the setting exists and is OFF', (select setting_value::text from public.system_settings where setting_key = 'safeguarding_form_open'), 'false');
    r := r || pg_temp.chk('F2', 'safeguarding_form_open() answers false; enforcement is OFF too', public.safeguarding_form_open()::text || '/' || public.safeguarding_enforcement_on()::text, 'false/false');
    r := r || pg_temp.chk('F3', 'signed-in and signed-out pages may read it', has_function_privilege('anon', 'public.safeguarding_form_open()', 'execute')::text || '/' || has_function_privilege('authenticated', 'public.safeguarding_form_open()', 'execute')::text, 'true/true');
    t := pg_temp.run_as(tA, 'update public.system_settings set setting_value = ''true''::jsonb where setting_key = ''safeguarding_form_open'' returning 1::text');
    r := r || pg_temp.chk('F4', 'a tutor cannot open it', public.safeguarding_form_open()::text, 'false');
    t := pg_temp.run_as(v_off, 'update public.system_settings set setting_value = ''true''::jsonb where setting_key = ''safeguarding_form_open'' returning 1::text');
    r := r || pg_temp.chk('F5', 'a verification officer cannot open it', public.safeguarding_form_open()::text, 'false');
    t := pg_temp.run_as(v_sup, 'update public.system_settings set setting_value = ''true''::jsonb where setting_key = ''safeguarding_form_open'' returning 1::text');
    r := r || pg_temp.chk('F6', 'a support agent cannot open it', public.safeguarding_form_open()::text, 'false');
    r := r || pg_temp.chk('F7', 'OFF: the form says only that it is closed', pg_temp.run_as(tA, 'select public.my_safeguarding_form()::text'), '{"open": false}');
    r := r || pg_temp.has('F8', 'OFF: autosave is refused', pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"title": "Ms"}'::jsonb, 2)::text$q$), 'ERR: safeguarding_form_closed%');
    r := r || pg_temp.has('F9', 'OFF: reuse, authorisation, submission and a correction request are refused',
      pg_temp.run_as(tA, format('select public.reuse_my_document_for_safeguarding(%L, ''CERTIFIED_IDENTITY_DOCUMENT'')::text', v_idA)) || ' / '
      || pg_temp.run_as(tA, 'select public.accept_my_safeguarding_authorisation(1, ''Tessa Madeup'', true, true)::text') || ' / '
      || pg_temp.run_as(tA, 'select public.submit_my_safeguarding_information()::text') || ' / '
      || pg_temp.run_as(tA, 'select public.request_my_safeguarding_correction(''particulars'', ''Please fix my name'')::text'),
      'ERR: safeguarding_form_closed% / ERR: safeguarding_form_closed% / ERR: safeguarding_form_closed% / ERR: safeguarding_form_closed%');
    r := r || pg_temp.has('F10', 'OFF: the upload route is refused', pg_temp.up(tA, 'nrso_clearance'), 'ERR: safeguarding_form_closed%');
    r := r || pg_temp.has('F11', 'OFF: an officer cannot ask for a correction', pg_temp.run_as(v_off, format('select public.admin_request_safeguarding_correction(%L, ''particulars'', ''Check the address'')::text', tA)), 'ERR: safeguarding_form_closed%');
    r := r || pg_temp.chk('F12', 'OFF: nothing was stored (no case, particulars, file, authorisation or request for tA)',
      (select count(*) from public.safeguarding_cases where tutor_id = tA) || '/' || (select count(*) from public.tutor_safeguarding_particulars where tutor_id = tA) || '/'
      || (select count(*) from public.tutor_verification_documents where tutor_id = tA and case_id is not null) || '/' || (select count(*) from public.safeguarding_authorisations where tutor_id = tA) || '/'
      || (select count(*) from public.safeguarding_correction_requests where tutor_id = tA), '0/0/0/0/0');
    g0a := pg_temp.gates(tA); g0b := pg_temp.gates(tB); a0 := pg_temp.adm(v_super);
    v_stamp := (select completed_at from public.tutor_onboarding where tutor_id = tA);

    -- ============================== O. the form, ON (only the form switch) ==============================
    t := pg_temp.run_as(v_super, 'update public.system_settings set setting_value = ''true''::jsonb where setting_key = ''safeguarding_form_open'' returning 1::text');
    r := r || pg_temp.chk('F13', 'a super admin opens the form through the API', t || ' ' || public.safeguarding_form_open()::text || ' ' || public.safeguarding_enforcement_on()::text, '1 true false');
    r := r || pg_temp.chk('G1', 'opening the form changes no gate, approval check or capability (tA, tB) and no admin count or queue',
      (pg_temp.gates(tA) = g0a)::text || '/' || (pg_temp.gates(tB) = g0b)::text || '/' || (pg_temp.adm(v_super) = a0)::text, 'true/true/true');
    j := pg_temp.js(pg_temp.run_as(tA, 'select public.my_safeguarding_form()::text'));
    r := r || pg_temp.chk('O1', 'the form opens with no case yet; ID checked; date of birth and age from the account',
      concat_ws(' ', j ->> 'open', coalesce(j ->> 'case', 'nocase'), j #>> '{account,identity_verified}', (j #>> '{account,date_of_birth}' = adult)::text, j #>> '{account,age}'), 'true nocase true true 30');
    r := r || pg_temp.chk('O2', 'the 13 J739 fields are asked (NRSO Form 8 is approved); version 1 is approved',
      jsonb_array_length(j -> 'fields')::text || ' ' || (j #>> '{authorisation_text,approved}') || ' ' || (j #>> '{authorisation_text,version}'), '13 true 1');
    r := r || pg_temp.chk('O3', 'the account never offers an identity number (the field is a document Tutorlage reads)',
      ((j -> 'account') ? 'identity_number')::text || ' ' || (select f ->> 'source' from jsonb_array_elements(j -> 'fields') f where f ->> 'key' = 'identity_number'), 'false document');
    r := r || pg_temp.chk('O4', 'files from sign-up it can offer: ID, NRSO and the police certificate (shown for information)',
      (select string_agg(f ->> 'type', ',' order by f ->> 'type') from jsonb_array_elements(j -> 'on_file') f), 'identity_doc,nrso_clearance,police_clearance');
    r := r || pg_temp.chk('O5', 'the limits are 10 MB and 5 files', (j -> 'limits')::text, '{"max_bytes": 10485760, "max_files": 5}');
    r := r || pg_temp.has('O6', 'a learner is not a tutor', pg_temp.run_as(v_l, 'select public.my_safeguarding_form()::text'), 'ERR: not_a_tutor%');
    r := r || pg_temp.has('O7', 'an identity number is refused, never stored', pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"identity_number": "8001015009087"}'::jsonb, 2)::text$q$), 'ERR: unknown_field: identity_number%');
    r := r || pg_temp.has('O7b', '... under any name', pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"id_number": "8001015009087", "title": "Ms"}'::jsonb, 2)::text$q$), 'ERR: unknown_field: id_number%');
    r := r || pg_temp.chk('O8', 'so nothing was saved and no case was opened', (select count(*) from public.tutor_safeguarding_particulars where tutor_id = tA) || '/' || (select count(*) from public.safeguarding_cases where tutor_id = tA), '0/0');
    t := pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"title": "Ms", "occupation": "Student teacher"}'::jsonb, 2)::text$q$);
    r := r || pg_temp.has('O9', 'the first autosave stores the draft', t, '{"saved_at": %, "last_step": 2}');
    r := r || pg_temp.chk('O10', '... and opens the case: tutor_started, policy 1, awaiting the tutor''s information',
      (select created_by_process || ' ' || applicable_policy_version || ' ' || current_status || ' ' || (internal_case_reference ~ '^TL-SG-[0-9]{6}$')::text from public.safeguarding_cases where tutor_id = tA),
      'tutor_started 1 AWAITING_TUTOR_INFORMATION true');
    r := r || pg_temp.chk('O11', 'the cell number started from the account; the rest is what was typed',
      (select concat_ws(' ', title, occupation, cell_number, coalesce(has_other_names::text, 'unanswered')) from public.tutor_safeguarding_particulars where tutor_id = tA), 'Ms Student teacher 081 234 5678 unanswered');
    t := pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"occupation": "Teacher", "has_other_names": true, "other_surnames": ["Oldname", " Oldname ", ""], "aliases": ["Tess"]}'::jsonb, 2)::text$q$);
    r := r || pg_temp.chk('O12', 'a later save changes only what it sends; names are trimmed, blanks and repeats dropped',
      (select concat_ws(' ', title, occupation, array_to_string(other_surnames, ','), array_to_string(aliases, ',')) from public.tutor_safeguarding_particulars where tutor_id = tA), 'Ms Teacher Oldname Tess');
    t := pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"residential_address": {"street": "12 Example Road", "suburb": "Madeupville", "city": "Pretoria", "province": "Gauteng", "postal_code": "0001", "country": "South Africa"}, "postal_same_as_residential": false, "postal_address": {"street": "PO Box 1"}}'::jsonb, 2)::text$q$);
    r := r || pg_temp.chk('O13', 'addresses are stored as the seven s21 parts', (select residential_address ->> 'city' || ' / ' || (postal_address ->> 'street') from public.tutor_safeguarding_particulars where tutor_id = tA), 'Pretoria / PO Box 1');
    t := pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"postal_same_as_residential": true}'::jsonb, 3)::text$q$);
    r := r || pg_temp.chk('O14', '"same as residential" clears the typed postal address (never typed twice)', (select postal_same_as_residential::text || ' ' || coalesce(postal_address::text, 'none') || ' ' || last_step from public.tutor_safeguarding_particulars where tutor_id = tA), 'true none 3');
    r := r || pg_temp.has('O15', 'an unknown address part is refused', pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"residential_address": {"gps": "-25.7,28.2"}}'::jsonb, 2)::text$q$), 'ERR: unknown_field: address.gps%');
    r := r || pg_temp.has('O16', 'a bad postal code, title, licence or phone is refused',
      pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"residential_address": {"postal_code": "!!"}}'::jsonb, 2)::text$q$) || ' / '
      || pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"title": "King"}'::jsonb, 2)::text$q$) || ' / '
      || pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"drivers_licence_number": "<b>"}'::jsonb, 2)::text$q$) || ' / '
      || pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"cell_number": "call me"}'::jsonb, 2)::text$q$),
      'ERR: invalid_field: address.postal_code% / ERR: invalid_field: title% / ERR: invalid_field: drivers_licence_number% / ERR: invalid_field: cell_number%');
    r := r || pg_temp.has('O17', 'a step outside 1 to 5 is refused', pg_temp.run_as(tA, 'select public.save_my_safeguarding_particulars(null, 6)::text'), 'ERR: invalid_field: step%');
    t := pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"no_drivers_licence": true, "drivers_licence_number": "ABC 123"}'::jsonb, 2)::text$q$);
    r := r || pg_temp.chk('O18', '"I do not have a driver''s licence" clears a typed number', (select no_drivers_licence::text || ' ' || coalesce(drivers_licence_number, 'none') from public.tutor_safeguarding_particulars where tutor_id = tA), 'true none');
    r := r || pg_temp.has('O19', 'the tutor cannot write the table directly', pg_temp.run_as(tA, 'update public.tutor_safeguarding_particulars set title = ''Dr'' returning 1::text'), 'ERR:%permission denied%');
    r := r || pg_temp.chk('O20', 'no column of the new tables can hold an identity number or a picture',
      (select count(*)::text from information_schema.columns where table_schema = 'public'
          and (table_name like 'safeguarding\_%' or table_name = 'tutor_safeguarding_particulars')
          and (column_name ~ '(^|_)(id_number|identity_number|passport|image|picture|drawing)' or data_type = 'bytea')), '0');

    -- ============================== D. documents ==============================
    t := pg_temp.up(tA, 'proof_of_address');
    v_doc := (pg_temp.js(t) ->> 'id')::uuid;
    r := r || pg_temp.chk('D1', 'the server records a checked file: pending, not scanned, on the case, uploaded by the tutor',
      (select concat_ws(' ', public.safeguarding_document_role(document_type::text), status::text, security_scan_status, (case_id is not null)::text, (uploaded_by = tA)::text, detected_mime_type, original_filename)
         from public.tutor_verification_documents where id = v_doc), 'CERTIFIED_IDENTITY_DOCUMENT pending not_scanned true true application/pdf made-up file.pdf');
    r := r || pg_temp.has('D2', 'a path in another tutor''s folder is refused', pg_temp.up(tA, 'proof_of_address', p_path => tB::text || '/safeguarding/' || gen_random_uuid()::text || '.pdf'), 'ERR: invalid_field: path%');
    r := r || pg_temp.has('D3', 'a path outside the safeguarding folder is refused', pg_temp.up(tA, 'proof_of_address', p_path => tA::text || '/' || gen_random_uuid()::text || '.pdf'), 'ERR: invalid_field: path%');
    r := r || pg_temp.has('D4', 'an extension that is not the detected type is refused', pg_temp.up(tA, 'proof_of_address', 'pdf', 'image/png'), 'ERR: invalid_field: path%');
    r := r || pg_temp.has('D5', 'a file over 10 MB is refused', pg_temp.up(tA, 'proof_of_address', p_bytes => 10485761), 'ERR: too_large%');
    r := r || pg_temp.has('D6', 'a type that is not PDF, JPEG or PNG is refused', pg_temp.up(tA, 'proof_of_address', 'gif', 'image/gif'), 'ERR: type_not_allowed%');
    r := r || pg_temp.has('D7', 'a bad checksum is refused', pg_temp.up(tA, 'proof_of_address', p_sha => 'not-a-hash'), 'ERR: invalid_field: sha256%');
    r := r || pg_temp.has('D8', 'the same file twice is refused', pg_temp.up(tA, 'nrso_clearance', p_sha => (select sha256_checksum from public.tutor_verification_documents where id = v_doc)), 'ERR: duplicate_file%');
    r := r || pg_temp.has('D9', 'a SAPS 365 or Huru report is not a form upload', pg_temp.up(tA, 'saps_365_certificate') || ' / ' || pg_temp.up(tA, 'huru_criminal_report') || ' / ' || pg_temp.up(tA, 'police_clearance'),
      'ERR: type_not_allowed% / ERR: type_not_allowed% / ERR: type_not_allowed%');
    r := r || pg_temp.has('D10', 'a learner cannot get an upload', pg_temp.up(v_l, 'nrso_clearance'), 'ERR: not_a_tutor%');
    for n in 1 .. 5 loop
      t := pg_temp.up(tA, 'child_protection_register_clearance', 'png', 'image/png');
    end loop;
    r := r || pg_temp.chk('D11', 'five files for one document are allowed', (select count(*)::text from public.tutor_verification_documents where tutor_id = tA and case_id is not null and document_type::text = 'child_protection_register_clearance'), '5');
    r := r || pg_temp.has('D12', 'a sixth is refused', pg_temp.up(tA, 'child_protection_register_clearance', 'jpg', 'image/jpeg'), 'ERR: too_many_files%');
    select id, document_url into v_doc2, v_path from public.tutor_verification_documents where tutor_id = tA and case_id is not null and document_type::text = 'child_protection_register_clearance' order by uploaded_at, id limit 1;
    t := pg_temp.svc(format('select public.safeguarding_remove_upload(%L, %L)::text', tA, v_doc2));
    r := r || pg_temp.chk('D13', 'before submission a file is removed and the server is told which stored file to delete', (pg_temp.js(t) ->> 'delete_path' = v_path)::text || ' ' || (select count(*)::text from public.tutor_verification_documents where id = v_doc2), 'true 0');
    r := r || pg_temp.has('D14', 'another tutor''s file cannot be removed through tB', pg_temp.svc(format('select public.safeguarding_remove_upload(%L, %L)::text', tB, v_doc)), 'ERR: not_found%');
    r := r || pg_temp.has('D15', 'the record and remove functions are the server''s alone', pg_temp.run_as(tA, format('select public.safeguarding_remove_upload(%L, %L)::text', tA, v_doc)), 'ERR:%permission denied%');
    -- reuse (s24)
    t := pg_temp.run_as(tA, format('select public.reuse_my_document_for_safeguarding(%L, ''NRSO_CLEARANCE'')::text', v_nrsoA));
    v_reuse := (pg_temp.js(t) ->> 'id')::uuid;
    r := r || pg_temp.chk('D16', 'the NRSO clearance from sign-up is used again: same file, its own row on the case',
      (select concat_ws(' ', (r2.document_url = o.document_url)::text, (r2.reused_from_document_id = o.id)::text, (r2.case_id is not null)::text, r2.status::text)
         from public.tutor_verification_documents r2, public.tutor_verification_documents o where r2.id = v_reuse and o.id = v_nrsoA), 'true true true pending');
    r := r || pg_temp.has('D17', 'not twice', pg_temp.run_as(tA, format('select public.reuse_my_document_for_safeguarding(%L, ''NRSO_CLEARANCE'')::text', v_nrsoA)), 'ERR: duplicate_file%');
    r := r || pg_temp.has('D18', 'a police certificate cannot become a certified ID or an NRSO clearance',
      pg_temp.run_as(tA, format('select public.reuse_my_document_for_safeguarding(%L, ''CERTIFIED_IDENTITY_DOCUMENT'')::text', v_polA)) || ' / ' || pg_temp.run_as(tA, format('select public.reuse_my_document_for_safeguarding(%L, ''NRSO_CLEARANCE'')::text', v_polA)),
      'ERR: type_not_allowed% / ERR: type_not_allowed%');
    r := r || pg_temp.has('D19', 'another tutor''s document cannot be used', pg_temp.run_as(tA, format('select public.reuse_my_document_for_safeguarding(%L, ''CERTIFIED_IDENTITY_DOCUMENT'')::text', v_idB)), 'ERR: not_found%');
    t := pg_temp.svc(format('select public.safeguarding_remove_upload(%L, %L)::text', tA, v_reuse));
    r := r || pg_temp.chk('D20', 'removing a reused file deletes no stored file (it stays with its first document)', (pg_temp.js(t) -> 'delete_path')::text || ' ' || (select count(*)::text from public.tutor_verification_documents where id = v_nrsoA), 'null 1');
    t := pg_temp.run_as(tA, format('select public.reuse_my_document_for_safeguarding(%L, ''CERTIFIED_IDENTITY_DOCUMENT'')::text', v_idA));
    r := r || pg_temp.has('D21', 'the verified ID copy is offered again as the certified copy', t, '%"reused": true%');
    -- out of sight of every API read and write
    r := r || pg_temp.chk('D22', 'through the API tA sees none of their safeguarding files and all of their old ones',
      pg_temp.run_as(tA, 'select count(*) filter (where case_id is not null)::text || ''/'' || count(*)::text from public.tutor_verification_documents'), '0/4');
    r := r || pg_temp.chk('D23', 'nor does an officer, a support agent or tB (phase 4 gives officers their own screens)',
      pg_temp.run_as(v_off, 'select count(*) filter (where case_id is not null)::text from public.tutor_verification_documents') || '/'
      || pg_temp.run_as(v_sup, 'select count(*) filter (where case_id is not null)::text from public.tutor_verification_documents') || '/'
      || pg_temp.run_as(tB, 'select count(*) filter (where case_id is not null)::text from public.tutor_verification_documents'), '0/0/0');
    r := r || pg_temp.has('D24', 'the tutor cannot add a row on a case through the API',
      pg_temp.run_as(tA, format('insert into public.tutor_verification_documents (tutor_id, document_type, document_url, case_id) values (%L, ''nrso_clearance'', %L, (select id from public.safeguarding_cases where tutor_id = %L)) returning 1::text', tA, tA::text || '/x.pdf', tA)), 'ERR:%');
    r := r || pg_temp.chk('D25', 'nor change or delete one (it is invisible: 0 rows)',
      pg_temp.run_as(tA, format('with u as (update public.tutor_verification_documents set issued_on = current_date where id = %L returning 1) select count(*)::text from u', v_doc)) || '/'
      || pg_temp.run_as(tA, format('with d as (delete from public.tutor_verification_documents where id = %L returning 1) select count(*)::text from d', v_doc)), '0/0');
    r := r || pg_temp.has('D26', 'the server key cannot write one directly either (only through the functions)',
      pg_temp.svc(format('update public.tutor_verification_documents set status = ''verified'' where id = %L returning 1::text', v_doc)) || ' / '
      || pg_temp.svc(format('insert into public.tutor_verification_documents (tutor_id, document_type, document_url, case_id) values (%L, ''nrso_clearance'', %L, %L) returning 1::text', tA, tA::text || '/y.pdf', (select id from public.safeguarding_cases where tutor_id = tA))),
      'ERR: safeguarding documents are changed only% / ERR: safeguarding documents are added only%');
    r := r || pg_temp.has('D27', 'the old review screen cannot accept a safeguarding file', pg_temp.run_as(v_off, format('select public.admin_review_document(%L, ''verified'')::text', v_doc)), 'ERR: No such document%');
    r := r || pg_temp.chk('D28', 'the onboarding stamp did not run for them, and the old upload path is unchanged (a plain row still inserts)',
      ((select completed_at from public.tutor_onboarding where tutor_id = tA) is not distinct from v_stamp)::text || ' / '
      || pg_temp.run_as(tA, format('insert into public.tutor_verification_documents (tutor_id, document_type, document_url) values (%L, ''sace_certificate'', %L) returning status::text', tA, tA::text || '/' || gen_random_uuid()::text || '.pdf')),
      'true / pending');
    delete from public.tutor_verification_documents where tutor_id = tA and document_type::text = 'sace_certificate';

    -- ============================== A. authorisation ==============================
    -- PM line 199: version 1 is now the revised wording, approved by the CEO. A made-up unapproved version 9 keeps the gate under test.
    begin   -- rolled back again, so the draft is not counted later
      insert into public.safeguarding_authorisation_texts (version, title, body, purposes, authorities, pathways, status)
        values (9, 'Draft', 'Draft wording', array['TUTORING_ELIGIBILITY'], array['None'], array['NRSO_FORM_8_ORGANISATION'], 'NEEDS_REVIEW');
      r := r || pg_temp.has('A1', 'wording that is not approved cannot be accepted', pg_temp.run_as(tA, 'select public.accept_my_safeguarding_authorisation(9, ''Tessa Madeup'', true, true)::text'), 'ERR: wording_not_approved%');
      raise exception 'undo';
    exception when others then
      if sqlerrm <> 'undo' then r := r || 'A1 FAIL ' || sqlerrm || E'\n'; end if;
    end;
    r := r || pg_temp.chk('A2', 'version 1 is the revised wording (first and last sentence), approved',
      (select (body like 'Tutorlage is committed to maintaining a responsible and trusted learning environment%')::text || ' '
              || (body like '%By accepting this authorisation, I confirm that I have read and understood its contents.')::text || ' ' || title || ' ' || status
         from public.safeguarding_authorisation_texts where version = 1), 'true true Tutorlage Safeguarding Screening Authorisation APPROVED');
    begin
      update public.safeguarding_authorisation_texts set body = body || ' Edited.' where version = 1;
      r := r || 'A3 FAIL the wording was edited' || E'\n';
    exception when others then
      r := r || pg_temp.has('A3', 'the wording is never edited, not even by the owner', sqlerrm, '%never edited%');
    end;
    r := r || pg_temp.has('A4', 'both ticks are needed', pg_temp.run_as(tA, 'select public.accept_my_safeguarding_authorisation(1, ''Tessa Madeup'', true, false)::text') || ' / ' || pg_temp.run_as(tA, 'select public.accept_my_safeguarding_authorisation(1, ''Tessa Madeup'', null, true)::text'),
      'ERR: ticks_missing% / ERR: ticks_missing%');
    r := r || pg_temp.has('A5', 'the full name must be typed', pg_temp.run_as(tA, 'select public.accept_my_safeguarding_authorisation(1, '' T '', true, true)::text'), 'ERR: name_missing%');
    r := r || pg_temp.has('A6', 'a version that does not exist is refused', pg_temp.run_as(tA, 'select public.accept_my_safeguarding_authorisation(2, ''Tessa Madeup'', true, true)::text'), 'ERR: wording_not_approved%');
    t := pg_temp.run_as(tA, 'select public.accept_my_safeguarding_authorisation(1, ''  tessa   madeup '', true, true)::text');
    r := r || pg_temp.has('A7', 'accepted: the typed name is kept as typed (spaces tidied) and matches the account', t, '%"matches_account": true%"typed_full_name": "tessa madeup"%');
    r := r || pg_temp.chk('A8', 'what is stored: version, time, account, ticks, method, evidence reference, policy, purposes and pathways',
      (select concat_ws(' ', authorisation_version, (accepted_at is not null)::text, (accepted_by = tA)::text, confirmed_read::text, confirmed_authorise::text, signature_method,
                        (signature_evidence_reference like 'TICKBOX_AND_TYPED_NAME:v1:%')::text, policy_version, array_to_string(applicable_purposes, ','), array_to_string(applicable_pathways, ','))
         from public.safeguarding_authorisations where tutor_id = tA),
      '1 true true true true TICKBOX_AND_TYPED_NAME true 1 NRSO_ENQUIRY,NCPR_ENQUIRY,TUTORING_ELIGIBILITY,CRIMINAL_BACKGROUND_VERIFICATION NRSO_FORM_8_ORGANISATION,NCPR_FORM_29_ORGANISATION');
    r := r || pg_temp.has('A9', 'not twice', pg_temp.run_as(tA, 'select public.accept_my_safeguarding_authorisation(1, ''Tessa Madeup'', true, true)::text'), 'ERR: already_accepted%');
    t := pg_temp.run_as(tB, 'select public.accept_my_safeguarding_authorisation(1, ''Somebody Else'', true, true)::text');
    r := r || pg_temp.has('A10', 'a name that differs from the account is stored with the flag, not refused', t, '%"matches_account": false%');
    begin
      update public.safeguarding_authorisations set typed_full_name = 'Changed' where tutor_id = tA;
      r := r || 'A11 FAIL an acceptance was changed' || E'\n';
    exception when others then
      r := r || pg_temp.has('A11', 'an acceptance is never changed, not even by the owner', sqlerrm, '%never changed%');
    end;
    begin
      delete from public.safeguarding_authorisations where tutor_id = tA;
      r := r || 'A12 FAIL an acceptance was deleted' || E'\n';
    exception when others then
      r := r || pg_temp.has('A12', 'nor deleted', sqlerrm, '%never deleted%');
    end;

    -- ============================== S. submission ==============================
    t := pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"has_other_names": true, "other_surnames": [], "aliases": []}'::jsonb, 5)::text$q$);
    j := pg_temp.js(pg_temp.run_as(tA, 'select public.submit_my_safeguarding_information()::text'));
    r := r || pg_temp.chk('S1', 'a missing answer stops the submission and is listed ("yes, other names" with none given)', (j ->> 'submitted') || ' ' || (j -> 'missing')::text, 'false ["other_names"]');
    t := pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"has_other_names": false}'::jsonb, 5)::text$q$);
    r := r || pg_temp.chk('S2', 'answering "no other names" clears the names', (select coalesce(has_other_names::text, 'null') || ' ' || cardinality(other_surnames) || ' ' || cardinality(aliases) from public.tutor_safeguarding_particulars where tutor_id = tA), 'false 0 0');
    r := r || pg_temp.chk('S3', 'nothing is missing now', (pg_temp.js(pg_temp.run_as(tA, 'select public.my_safeguarding_form()::text')) -> 'missing')::text, '[]');
    j := pg_temp.js(pg_temp.run_as(tA, 'select public.submit_my_safeguarding_information()::text'));
    r := r || pg_temp.chk('S4', 'submitted: received, waiting for the fingerprint report', (j ->> 'submitted') || ' ' || (j ->> 'status') || ' ' || ((j ->> 'reference') ~ '^TL-SG-')::text, 'true AWAITING_FINGERPRINT_REPORT true');
    r := r || pg_temp.chk('S5', 'no decision is written and no one is marked screened; the case is not "submitted to an authority"',
      (select count(*) from public.safeguarding_verification_decisions where tutor_id = tA) || ' ' || (select coalesce(submitted_at::text, 'null') from public.safeguarding_cases where tutor_id = tA)
      || ' ' || (select is_verified::text from public.tutor_profiles where id = tA), '0 null false');
    r := r || pg_temp.has('S6', 'after submission the particulars are locked', pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"title": "Dr"}'::jsonb, 2)::text$q$), 'ERR: submitted_locked%');
    r := r || pg_temp.has('S7', '... but the step can still be saved', pg_temp.run_as(tA, 'select public.save_my_safeguarding_particulars(null, 5)::text'), '{"saved_at": %');
    r := r || pg_temp.has('S8', 'and a file on the case cannot be removed', pg_temp.svc(format('select public.safeguarding_remove_upload(%L, %L)::text', tA, v_doc)), 'ERR: submitted_locked%');
    r := r || pg_temp.has('S9', 'another certified copy cannot be added (one is there)', pg_temp.up(tA, 'proof_of_address'), 'ERR: submitted_locked%');
    t := pg_temp.up(tA, 'marking_appointment_letter', 'jpg', 'image/jpeg');
    r := r || pg_temp.chk('S10', 'the SAPS 69(i) report may still come; it completes the information',
      (pg_temp.js(t) ->> 'role') || ' ' || (select current_status from public.safeguarding_cases where tutor_id = tA), 'SAPS_69I_REPORT INFORMATION_RECEIVED');
    r := r || pg_temp.has('S11', 'a second SAPS 69(i) file after submission is refused', pg_temp.up(tA, 'marking_appointment_letter'), 'ERR: submitted_locked%');

    -- ============================== G. with only the form switch ON, every gate is unchanged ==============================
    r := r || pg_temp.chk('G2', 'after the form, five files, a reused ID, an authorisation and a submission: tA''s gates, approval checks, machine checks, onboarding stamp and capabilities are as before',
      (pg_temp.gates(tA) = g0a)::text, 'true');
    r := r || pg_temp.chk('G3', '... tB''s too (an authorisation only)', (pg_temp.gates(tB) = g0b)::text, 'true');
    r := r || pg_temp.chk('G4', '... and the admin dashboard numbers, verification board and queue, and recruitment funnel', (pg_temp.adm(v_super) = a0)::text, 'true');
    r := r || pg_temp.chk('G5', 'the reused ID raises no "same file given as two documents" flag on the old ID',
      (select string_agg(m.result, ',') from public.tutor_machine_check_rows(tA) m where m.code = 'file_unique' and m.document_type = 'identity_doc'), 'pass');
    r := r || pg_temp.chk('G6', 'pending safeguarding files are not "another document waits" (only the NRSO file from sign-up is, as before)',
      (select string_agg(x, ',') from jsonb_array_elements_text(public.tutor_readiness(tA) -> 'reasons') x where x like 'document_pending:%'), 'document_pending:nrso_clearance');

    -- ============================== C. corrections ==============================
    r := r || pg_temp.has('C1', 'a support agent cannot ask for a correction', pg_temp.run_as(v_sup, format('select public.admin_request_safeguarding_correction(%L, ''documents'', ''Clearer copy please'', ''marking_appointment_letter'')::text', tA)), 'ERR:%verification officer%');
    r := r || pg_temp.has('C2', 'nor a tutor', pg_temp.run_as(tB, format('select public.admin_request_safeguarding_correction(%L, ''documents'', ''Clearer copy please'')::text', tA)), 'ERR:%verification officer%');
    r := r || pg_temp.has('C3', 'a document type that is not a form document is refused', pg_temp.run_as(v_off, format('select public.admin_request_safeguarding_correction(%L, ''documents'', ''Clearer copy please'', ''police_clearance'')::text', tA)), 'ERR: invalid_field: document_type%');
    t := pg_temp.run_as(v_off, format('select public.admin_request_safeguarding_correction(%L, ''documents'', ''The SAPS 69(i) photo is blurred; please add a clearer one.'', ''marking_appointment_letter'')::text', tA));
    v_corr := t::uuid;
    r := r || pg_temp.chk('C4', 'an officer asks: the request is open, the case waits for the tutor, and a bell notice is sent',
      (select status || ' ' || direction from public.safeguarding_correction_requests where id = v_corr) || ' ' || (select current_status from public.safeguarding_cases where tutor_id = tA) || ' '
      || (select count(*)::text from public.notifications where profile_id = tA and type = 'safeguarding_correction'),
      'OPEN officer_to_tutor AWAITING_TUTOR_INFORMATION 1');
    r := r || pg_temp.chk('C5', 'the notice names no fee, no time and no Huru', (select (body !~* '(huru|R ?[0-9]|fee|days|weeks)')::text from public.notifications where profile_id = tA and type = 'safeguarding_correction'), 'true');
    t := pg_temp.up(tA, 'marking_appointment_letter', 'png', 'image/png');
    r := r || pg_temp.has('C6', 'the open request lets the tutor add another SAPS 69(i) file', t, '%"role": "SAPS_69I_REPORT"%');
    select id into v_doc2 from public.tutor_verification_documents where tutor_id = tA and case_id is not null and document_type::text = 'marking_appointment_letter' order by uploaded_at, id limit 1;
    t := pg_temp.svc(format('select public.safeguarding_remove_upload(%L, %L)::text', tA, v_doc2));
    r := r || pg_temp.chk('C7', 'and replace the old one: after submission it is kept, marked superseded, and no stored file is deleted',
      (pg_temp.js(t) -> 'delete_path')::text || ' ' || (select (superseded_at is not null)::text from public.tutor_verification_documents where id = v_doc2), 'null true');
    r := r || pg_temp.has('C8', 'the particulars stay locked (the request was about a document)', pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"title": "Dr"}'::jsonb, 2)::text$q$), 'ERR: submitted_locked%');
    t := pg_temp.run_as(tA, format('select public.respond_my_safeguarding_correction(%L, ''Added a clearer photo.'')::text', v_corr));
    r := r || pg_temp.chk('C9', 'the tutor answers', coalesce(nullif(t, ''), 'done') || ' ' || (select status || ' ' || tutor_response from public.safeguarding_correction_requests where id = v_corr), 'done ANSWERED Added a clearer photo.');
    r := r || pg_temp.has('C10', 'tB cannot answer tA''s request', pg_temp.run_as(tB, format('select public.respond_my_safeguarding_correction(%L, ''Mine now'')::text', v_corr)), 'ERR: not_found%');
    t := pg_temp.run_as(tA, 'select public.request_my_safeguarding_correction(''personal_information'', ''My surname changed when I married.'')::text');
    v_corr2 := t::uuid;
    r := r || pg_temp.chk('C11', 'the tutor asks Tutorlage to correct verified information (s19)', (select direction || ' ' || section || ' ' || status from public.safeguarding_correction_requests where id = v_corr2), 'tutor_to_officer personal_information OPEN');
    t := pg_temp.run_as(tA, 'select public.request_my_safeguarding_correction(''particulars'', ''Second request'')::text');
    t := pg_temp.run_as(tA, 'select public.request_my_safeguarding_correction(''particulars'', ''Third request'')::text');
    r := r || pg_temp.has('C12', 'at most three open requests', pg_temp.run_as(tA, 'select public.request_my_safeguarding_correction(''particulars'', ''Fourth request'')::text'), 'ERR: too_many_requests%');
    t := pg_temp.run_as(v_off, format('select public.admin_close_safeguarding_correction(%L, ''Surname updated'')::text', v_corr2));
    r := r || pg_temp.chk('C13', 'the officer closes a request', coalesce(nullif(t, ''), 'done') || ' ' || (select status || ' ' || (closed_by = v_off)::text || ' ' || close_note from public.safeguarding_correction_requests where id = v_corr2), 'done CLOSED true Surname updated');
    begin
      update public.safeguarding_correction_requests set message = 'Rewritten' where id = v_corr;
      r := r || 'C14 FAIL a request was rewritten' || E'\n';
    exception when others then
      r := r || pg_temp.has('C14', 'a request keeps what was asked, by whom and when', sqlerrm, '%keeps what was asked%');
    end;
    begin
      delete from public.safeguarding_correction_requests where id = v_corr;
      r := r || 'C15 FAIL a request was deleted' || E'\n';
    exception when others then
      r := r || pg_temp.has('C15', 'and is never deleted', sqlerrm, '%never deleted%');
    end;
    t := pg_temp.run_as(v_off, format('select public.admin_request_safeguarding_correction(%L, ''particulars'', ''Please add your postal code.'')::text', tA));
    r := r || pg_temp.has('C16', 'a request about the particulars unlocks them', pg_temp.run_as(tA, $q$select public.save_my_safeguarding_particulars('{"title": "Dr"}'::jsonb, 2)::text$q$), '{"saved_at": %');
    j := pg_temp.js(pg_temp.run_as(tA, 'select public.submit_my_safeguarding_information()::text'));
    r := r || pg_temp.chk('C17', 'submitting again answers the open requests and the case is complete again',
      (j ->> 'status') || ' ' || (select count(*)::text from public.safeguarding_correction_requests where tutor_id = tA and direction = 'officer_to_tutor' and status = 'OPEN'), 'INFORMATION_RECEIVED 0');
    r := r || pg_temp.chk('C18', 'the form shows the tutor their requests and the active files only',
      (select string_agg(d ->> 'role' || ':' || (d ->> 'reused'), ',' order by d ->> 'role', d ->> 'reused') from jsonb_array_elements(pg_temp.js(pg_temp.run_as(tA, 'select public.my_safeguarding_form()::text')) -> 'documents') d),
      'CERTIFIED_IDENTITY_DOCUMENT:false,CERTIFIED_IDENTITY_DOCUMENT:true,NCPR_CLEARANCE:false,NCPR_CLEARANCE:false,NCPR_CLEARANCE:false,NCPR_CLEARANCE:false,SAPS_69I_REPORT:false');

    -- ============================== ST. storage paths (two users) ==============================
    v_pathA := (select document_url from public.tutor_verification_documents where id = v_doc);
    insert into storage.objects (bucket_id, name, owner, metadata) values ('tutor-documents', v_pathA, tA, '{"size": 2048, "mimetype": "application/pdf"}');
    v_pathB := tB::text || '/safeguarding/' || gen_random_uuid()::text || '.pdf';
    insert into storage.objects (bucket_id, name, owner, metadata) values ('tutor-documents', v_pathB, tB, '{"size": 2048, "mimetype": "application/pdf"}');
    r := r || pg_temp.chk('ST1', 'tA reads their own safeguarding file and not tB''s', pg_temp.run_as(tA, format('select count(*) filter (where name = %L)::text || ''/'' || count(*) filter (where name = %L)::text from storage.objects', v_pathA, v_pathB)), '1/0');
    r := r || pg_temp.chk('ST2', 'tB reads their own and not tA''s', pg_temp.run_as(tB, format('select count(*) filter (where name = %L)::text || ''/'' || count(*) filter (where name = %L)::text from storage.objects', v_pathB, v_pathA)), '1/0');
    t := pg_temp.run_as(v_sup, format('select public.log_document_access(''tutor-documents'', %L)::text', v_pathA));
    t := pg_temp.run_as(v_sup, format('select public.log_document_access(''tutor-documents'', %L)::text', v_oldA));
    r := r || pg_temp.chk('ST3', 'a support agent who logs an opening reads tA''s old ID file but never the safeguarding file',
      pg_temp.run_as(v_sup, format('select count(*) filter (where name = %L)::text || ''/'' || count(*) filter (where name = %L)::text from storage.objects', v_oldA, v_pathA)), '1/0');
    t := pg_temp.run_as(v_off, format('select public.log_document_access(''tutor-documents'', %L)::text', v_pathA));
    r := r || pg_temp.chk('ST4', 'a verification officer who logs an opening reads it', pg_temp.run_as(v_off, format('select count(*)::text from storage.objects where name = %L', v_pathA)), '1');
    r := r || pg_temp.chk('ST5', 'a signed-out visitor reads neither', pg_temp.run_anon(format('select count(*)::text from storage.objects where name in (%L, %L)', v_pathA, v_pathB)), '0');
    r := r || pg_temp.has('ST6', 'the tutor cannot put a file in their own safeguarding folder (only the server can)',
      pg_temp.run_as(tA, format('insert into storage.objects (bucket_id, name, owner) values (''tutor-documents'', %L, %L) returning 1::text', tA::text || '/safeguarding/' || gen_random_uuid()::text || '.pdf', tA)), 'ERR:%');
    t := pg_temp.run_as(tA, format('with d as (delete from storage.objects where name = %L returning 1) select count(*)::text from d', v_pathA));
    r := r || pg_temp.chk('ST7', 'nor delete their safeguarding file', ((t = '0' or t like 'ERR:%') and exists (select 1 from storage.objects where name = v_pathA))::text, 'true');
    t := pg_temp.run_as(tA, format('with u as (update storage.objects set metadata = ''{}''::jsonb where name = %L returning 1) select count(*)::text from u', v_pathA));
    r := r || pg_temp.chk('ST8', 'nor change it', (t = '0' or t like 'ERR:%')::text, 'true');
    r := r || pg_temp.chk('ST9', 'the bucket takes 10 MB a file', (select file_size_limit::text from storage.buckets where id = 'tutor-documents'), '10485760');

    -- ============================== R. row access and rights ==============================
    r := r || pg_temp.chk('R1', 'tA reads their own particulars, authorisation and requests', pg_temp.run_as(tA, 'select (select count(*) from public.tutor_safeguarding_particulars) || ''/'' || (select count(*) from public.safeguarding_authorisations) || ''/'' || (select count(*) from public.safeguarding_correction_requests)'), '1/1/' || (select count(*)::text from public.safeguarding_correction_requests where tutor_id = tA));
    r := r || pg_temp.chk('R2', 'tB reads only their own (no particulars, one authorisation, no requests)', pg_temp.run_as(tB, 'select (select count(*) from public.tutor_safeguarding_particulars) || ''/'' || (select count(*) from public.safeguarding_authorisations where tutor_id = auth.uid()) || ''/'' || (select count(*) from public.safeguarding_authorisations) || ''/'' || (select count(*) from public.safeguarding_correction_requests)'), '0/1/1/0');
    r := r || pg_temp.chk('R3', 'an officer reads tA''s', pg_temp.run_as(v_off, format('select (select count(*) from public.tutor_safeguarding_particulars where tutor_id = %1$L) || ''/'' || (select count(*) from public.safeguarding_authorisations where tutor_id = %1$L) || ''/'' || (select count(*) from public.safeguarding_correction_requests where tutor_id = %1$L)', tA)), '1/1/' || (select count(*)::text from public.safeguarding_correction_requests where tutor_id = tA));
    r := r || pg_temp.chk('R4', 'a support agent and a learner read none', pg_temp.run_as(v_sup, 'select (select count(*) from public.tutor_safeguarding_particulars) || ''/'' || (select count(*) from public.safeguarding_authorisations) || ''/'' || (select count(*) from public.safeguarding_correction_requests)') || ' '
      || pg_temp.run_as(v_l, 'select (select count(*) from public.tutor_safeguarding_particulars) || ''/'' || (select count(*) from public.safeguarding_authorisations) || ''/'' || (select count(*) from public.safeguarding_correction_requests)'), '0/0/0 0/0/0');
    r := r || pg_temp.chk('R5', 'any signed-in account reads the field list and the wording', pg_temp.run_as(tB, 'select (select count(*) from public.safeguarding_form_fields) || ''/'' || (select count(*) from public.safeguarding_authorisation_texts)'), '13/1');
    r := r || pg_temp.has('R6', 'a signed-out visitor reads none of the five tables',
      pg_temp.run_anon('select count(*)::text from public.tutor_safeguarding_particulars') || ' / ' || pg_temp.run_anon('select count(*)::text from public.safeguarding_authorisations') || ' / '
      || pg_temp.run_anon('select count(*)::text from public.safeguarding_correction_requests') || ' / ' || pg_temp.run_anon('select count(*)::text from public.safeguarding_form_fields') || ' / '
      || pg_temp.run_anon('select count(*)::text from public.safeguarding_authorisation_texts'),
      'ERR:%permission denied% / ERR:%permission denied% / ERR:%permission denied% / ERR:%permission denied% / ERR:%permission denied%');
    r := r || pg_temp.has('R7', 'no signed-in account writes any of them',
      pg_temp.run_as(tA, format('insert into public.safeguarding_correction_requests (tutor_id, case_id, direction, section, message, requested_by) select %1$L, id, ''tutor_to_officer'', ''particulars'', ''hello'', %1$L from public.safeguarding_cases where tutor_id = %1$L returning 1::text', tA)) || ' / '
      || pg_temp.run_as(v_super, 'update public.safeguarding_authorisation_texts set status = ''RETIRED'' returning 1::text') || ' / '
      || pg_temp.run_as(v_super, 'delete from public.safeguarding_form_fields returning 1::text') || ' / '
      || pg_temp.run_as(tA, 'delete from public.safeguarding_authorisations returning 1::text'),
      'ERR:%permission denied% / ERR:%permission denied% / ERR:%permission denied% / ERR:%permission denied%');
    r := r || pg_temp.chk('R8', 'no API role (the server key included) holds a write right on them',
      (select count(*)::text from information_schema.role_table_grants where table_schema = 'public' and (table_name like 'safeguarding\_%' or table_name = 'tutor_safeguarding_particulars')
          and grantee in ('authenticated', 'anon', 'service_role') and privilege_type in ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE')), '0');
    r := r || pg_temp.chk('R9', 'row security is on for the five new tables',
      (select string_agg(c.relname || '=' || c.relrowsecurity::text, ' ' order by c.relname) from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
          and c.relname in ('tutor_safeguarding_particulars', 'safeguarding_form_fields', 'safeguarding_authorisation_texts', 'safeguarding_authorisations', 'safeguarding_correction_requests')),
      'safeguarding_authorisation_texts=true safeguarding_authorisations=true safeguarding_correction_requests=true safeguarding_form_fields=true tutor_safeguarding_particulars=true');
    r := r || pg_temp.chk('R10', 'tutor functions: signed in only; server functions: the server only; helpers: nobody',
      (select string_agg(p.proname || '=' || has_function_privilege('anon', p.oid, 'execute')::text || '/' || has_function_privilege('authenticated', p.oid, 'execute')::text || '/' || has_function_privilege('service_role', p.oid, 'execute')::text, ' ' order by p.proname)
         from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('my_safeguarding_form', 'save_my_safeguarding_particulars', 'reuse_my_document_for_safeguarding',
           'accept_my_safeguarding_authorisation', 'submit_my_safeguarding_information', 'request_my_safeguarding_correction', 'respond_my_safeguarding_correction',
           'admin_request_safeguarding_correction', 'admin_close_safeguarding_correction', 'safeguarding_upload_check', 'safeguarding_record_upload', 'safeguarding_remove_upload',
           'safeguarding_ensure_case', 'safeguarding_missing_for', 'safeguarding_form_caller', 'safeguarding_requested_fields', 'safeguarding_correction_open')),
      'accept_my_safeguarding_authorisation=false/true/false admin_close_safeguarding_correction=false/true/false admin_request_safeguarding_correction=false/true/false my_safeguarding_form=false/true/false request_my_safeguarding_correction=false/true/false respond_my_safeguarding_correction=false/true/false reuse_my_document_for_safeguarding=false/true/false safeguarding_correction_open=false/false/false safeguarding_ensure_case=false/false/false safeguarding_form_caller=false/false/false safeguarding_missing_for=false/false/false safeguarding_record_upload=false/false/true safeguarding_remove_upload=false/false/true safeguarding_requested_fields=false/false/false safeguarding_upload_check=false/false/true save_my_safeguarding_particulars=false/true/false submit_my_safeguarding_information=false/true/false');
    r := r || pg_temp.chk('R11', 'every new function that runs as the owner fixes its search path',
      (select count(*)::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and (p.proname like '%safeguarding%') and not exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%')), '0');

    -- ============================== B. both switches ON ==============================
    g0b := pg_temp.gates(tB);
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'safeguarding_enforcement_on';
    g := pg_temp.gates(tB); ga := pg_temp.adm(v_super);
    t := pg_temp.run_as(tB, $q$select public.save_my_safeguarding_particulars('{"title": "Mr", "occupation": "Tutor", "has_other_names": false, "no_drivers_licence": true, "residential_address": {"street": "3 Sample Street", "suburb": "Testdale", "city": "Durban", "province": "KwaZulu-Natal", "postal_code": "4001", "country": "South Africa"}, "postal_same_as_residential": true}'::jsonb, 2)::text$q$);
    t2 := pg_temp.up(tB, 'proof_of_address', 'png', 'image/png');
    t2 := pg_temp.up(tB, 'marking_appointment_letter');
    j := pg_temp.js(pg_temp.run_as(tB, 'select public.submit_my_safeguarding_information()::text'));
    r := r || pg_temp.chk('B1', 'both ON: the form still works end to end for tB', (j ->> 'submitted') || ' ' || (j ->> 'status'), 'true INFORMATION_RECEIVED');
    r := r || pg_temp.chk('B2', 'both ON: tB''s gates, booking check and capabilities are what enforcement alone makes them (the form adds nothing)', (pg_temp.gates(tB) = g)::text, 'true');
    r := r || pg_temp.chk('B3', 'both ON: the admin counts and queues are unchanged by tB''s files', (pg_temp.adm(v_super) = ga)::text, 'true');
    r := r || pg_temp.chk('B4', 'both ON: a submitted tutor is still not screened (the capability is not granted by the form)',
      ((public.safeguarding_capabilities_for(tB) ->> 'state') <> 'D')::text || ' ' || (public.safeguarding_capabilities_for(tB) #>> '{capabilities,can_teach_minor}') || ' '
      || (select count(*)::text from public.safeguarding_verification_decisions where tutor_id in (tA, tB)), 'true false 0');
    update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'safeguarding_enforcement_on';
    r := r || pg_temp.chk('B5', 'enforcement OFF again: tB is as before it was turned on', (pg_temp.gates(tB) = g0b)::text, 'true');

    -- ============================== H. safety hold ==============================
    insert into public.safety_hold_events (profile_id, event, reason, admin_id, admin_label) values (tB, 'placed', 'test only', v_super, 'Sue Super');
    r := r || pg_temp.has('H1', 'a tutor on a safety hold cannot add or remove files', pg_temp.up(tB, 'nrso_clearance') || ' / '
      || pg_temp.svc(format('select public.safeguarding_remove_upload(%L, (select id from public.tutor_verification_documents where tutor_id = %L and case_id is not null limit 1))::text', tB, tB)),
      'ERR: documents_kept% / ERR: documents_kept%');

    -- ============================== Z. OFF again ==============================
    t := pg_temp.run_as(v_super, 'update public.system_settings set setting_value = ''false''::jsonb where setting_key = ''safeguarding_form_open'' returning 1::text');
    r := r || pg_temp.chk('Z1', 'closed again: the form says only that it is closed; saving is refused; what was stored stays',
      pg_temp.run_as(tA, 'select public.my_safeguarding_form()::text') || ' ' || left(pg_temp.run_as(tA, 'select public.save_my_safeguarding_particulars(null, 2)::text'), 30) || ' '
      || (select count(*)::text from public.tutor_safeguarding_particulars where tutor_id in (tA, tB)),
      '{"open": false} ERR: safeguarding_form_closed: 2');
  exception when others then
    r := r || E'ABORT before the end: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%' or l like 'ABORT%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  perform set_config('test.report', format(E'SAFEGUARDING PHASE 2 PROOF (rolled back): %s lines, %s FAIL/ABORT\n%s', nlines, nfail, r), true);
end $$;
