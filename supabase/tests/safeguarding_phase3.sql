-- Rolled-back proof of SAFEGUARDING PHASE 3, organisation applications (14 Dec 2026, PM line 200 (d)): migration 20261225180100.
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/safeguarding_phase3.sql <18 recruitment> <5 phase 1> <5 phase 2> <closing> <consent> <retention> <applications>
-- Two things the database cannot do inside one rolled-back statement are STOOD IN, and said so here:
--   * the new document types are not in dev's enum, so the form's document types are pointed at existing ones (as in safeguarding_phase2.sql);
--   * the three new staff roles are not in dev's enum, so safeguarding_staff_role() answers them for three fixture people.
-- Fixtures are made-up people (example.invalid); files are made-up paths. Nothing is sent anywhere.
-- Groups: A who sees what   T tables are closed   O the organisation   S starting   P preparing and signing   M sending   F files
--         R replies and decisions   C confidential review   W consent withdrawn   G follow-ups   X account closed and deletion   V storage
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  today text := ((now() at time zone 'Africa/Johannesburg')::date)::text;
  tomorrow text := ((now() at time zone 'Africa/Johannesburg')::date + 1)::text;
  v_super uuid := gen_random_uuid(); v_off uuid := gen_random_uuid(); v_sup uuid := gen_random_uuid(); v_fin uuid := gen_random_uuid();
  v_rev uuid := gen_random_uuid(); v_rep uuid := gen_random_uuid(); v_cmp uuid := gen_random_uuid();
  tA uuid := gen_random_uuid();   -- complete: the whole NRSO journey
  tB uuid := gen_random_uuid();   -- no SAPS report at first; later a confidential review
  tC uuid := gen_random_uuid();   -- never accepted
  tE uuid := gen_random_uuid();   -- withdraws before anything is sent
  tF uuid := gen_random_uuid();   -- withdraws after sending
  tH uuid := gen_random_uuid();   -- closes the account
  aA uuid; aAn uuid; aB uuid; aE uuid; aF uuid; aH uuid; aHn uuid;
  f1 uuid; f2 uuid; f3 uuid; fB uuid; fF uuid;
  t text; t2 text; j jsonb; n int; x uuid; p text;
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
    execute $mk$
      create function pg_temp.js(p text) returns jsonb language sql as $f$
        select case when p like 'ERR:%' or p is null then jsonb_build_object('err', p) else p::jsonb end
      $f$ $mk$;
    execute $mk$
      create function pg_temp.step(p_u uuid, p_app uuid, p_step text, p_data jsonb default '{}') returns text language sql as $f$
        select pg_temp.run_as(p_u, format('select public.admin_safeguarding_application_step(%L, %L, %L)', p_app, p_step, p_data))
      $f$ $mk$;
    execute $mk$
      create function pg_temp.start(p_u uuid, p_tutor uuid, p_path text) returns text language sql as $f$
        select pg_temp.run_as(p_u, format('select public.admin_start_safeguarding_application(%L, %L)::text', p_tutor, p_path))
      $f$ $mk$;
    execute $mk$
      create function pg_temp.st(p uuid) returns text language sql as $f$ select public.safeguarding_application_status(p) $f$ $mk$;
    execute $mk$
      create function pg_temp.cs(p uuid) returns text language sql as $f$ select current_status from public.safeguarding_cases where tutor_id = p $f$ $mk$;
    -- a file put in storage (as the owner), then recorded on the application by a staff member
    execute $mk$
      create function pg_temp.addfile(p_u uuid, p_app uuid, p_tutor uuid, p_type text) returns text language plpgsql as $f$
      declare v_path text := p_tutor::text || '/safeguarding/official/' || gen_random_uuid()::text || '.pdf';
      begin
        insert into storage.objects (bucket_id, name, metadata) values ('tutor-documents', v_path, '{"mimetype":"application/pdf","size":1234,"eTag":"\"same\""}'::jsonb);
        return pg_temp.run_as(p_u, format('select public.admin_record_safeguarding_file(%L, %L, %L, %L, %L)::text', p_app, p_type, v_path, 'made-up.pdf', repeat('a', 64)));
      end $f$ $mk$;
    -- a tutor who accepted, filled everything in and submitted, with the documents asked for
    execute $mk$
      create function pg_temp.ready(p_tutor uuid, p_saps boolean) returns void language plpgsql as $f$
      declare v_case uuid; k text;
      begin
        update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'safeguarding_form_open';
        perform pg_temp.run_as(p_tutor, 'select public.accept_my_safeguarding_authorisation(1, ''Made Up'', true, true)::text');
        update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'safeguarding_form_open';
        select id into v_case from public.safeguarding_cases where tutor_id = p_tutor;
        insert into public.tutor_safeguarding_particulars (tutor_id, case_id, title, occupation, has_other_names, no_drivers_licence, cell_number, residential_address, postal_same_as_residential, submitted_at)
          values (p_tutor, v_case, 'Ms', 'Tutor', false, true, '081 234 5678',
                  '{"street":"1 Made Up Street","suburb":"Nowhere","city":"Testville","province":"Gauteng","postal_code":"0001","country":"South Africa"}', true, now());
        update public.safeguarding_cases set submitted_at = now(), current_status = 'INFORMATION_RECEIVED' where id = v_case;
        foreach k in array case when p_saps then array['proof_of_address', 'marking_appointment_letter'] else array['proof_of_address'] end loop
          insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status, case_id, original_filename, detected_mime_type, sha256_checksum, security_scan_status)
            values (p_tutor, k::public.doc_type, p_tutor::text || '/safeguarding/' || gen_random_uuid()::text || '.pdf', 'pending', v_case, 'made-up.pdf', 'application/pdf', repeat('b', 64), 'not_scanned');
        end loop;
      end $f$ $mk$;

    -- ---- the stand-ins (see the header) -------------------------------------------------------------------------------------------------
    execute $sw$
      create or replace function public.safeguarding_document_role(p_type text) returns text language sql stable set search_path = public as $f$
        select case p_type when 'proof_of_address' then 'CERTIFIED_IDENTITY_DOCUMENT' when 'marking_appointment_letter' then 'SAPS_69I_REPORT'
                           when 'nrso_clearance' then 'NRSO_CLEARANCE' when 'child_protection_register_clearance' then 'NCPR_CLEARANCE' end $f$ $sw$;
    foreach p in array array['public.safeguarding_application_status(uuid)', 'public.admin_safeguarding_application_step(uuid,text,jsonb)', 'public.admin_record_safeguarding_file(uuid,text,text,text,text)'] loop
      t := pg_get_functiondef(p::regprocedure);
      t := replace(t, '''saps_69i_report''', '''marking_appointment_letter''');
      t := replace(t, '''government_application''', '''teaching_qualification''');
      t := replace(t, '''signed_application''', '''sace_certificate''');
      t := replace(t, '''submission_evidence''', '''practicum_letter''');
      t := replace(t, '''authority_response''', '''subject_results''');
      t := replace(t, '''organisation_letterhead''', '''proof_of_experience''');
      execute t;
    end loop;
    execute format($sw$
      create or replace function public.safeguarding_staff_role() returns text language sql stable security definer set search_path = public as $f$
        select case when auth.uid() = %L then 'safeguarding_reviewer' when auth.uid() = %L then 'screening_representative' when auth.uid() = %L then 'compliance_administrator'
                    else (select a.admin_role::text from public.admin_profiles a where a.id = auth.uid() and a.is_active) end $f$ $sw$, v_rev, v_rep, v_cmp);

    -- ---- people ------------------------------------------------------------------------------------------------------------------------
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select q.id, z, 'authenticated', 'authenticated', 'sg3.' || q.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', q.role, 'first_name', q.f, 'surname', 'Madeup', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (v_super, 'su', 'student', 'Sue'), (v_off, 'of', 'student', 'Vic'), (v_sup, 'sp', 'student', 'Sam'), (v_fin, 'fi', 'student', 'Fin'),
                   (v_rev, 'rv', 'student', 'Ray'), (v_rep, 'rp', 'student', 'Rue'), (v_cmp, 'cm', 'student', 'Coe'),
                   (tA, 'ta', 'tutor', 'Ann'), (tB, 'tb', 'tutor', 'Ben'), (tC, 'tc', 'tutor', 'Cam'), (tE, 'te', 'tutor', 'Eve'), (tF, 'tf', 'tutor', 'Flo'), (tH, 'th', 'tutor', 'Hal')) q(id, k, role, f);
    update public.profiles set date_of_birth = adult::date where id in (tA, tB, tC, tE, tF, tH);
    insert into public.admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active)
    select q.id, q.f, 'Staff', 'sg3s.' || q.f || '.' || uid || '@example.invalid', '', q.role::public.admin_role, true
      from (values (v_super, 'Sue', 'super_admin'), (v_off, 'Vic', 'verification_officer'), (v_sup, 'Sam', 'support_agent'), (v_fin, 'Fin', 'finance_manager'),
                   (v_rev, 'Ray', 'verification_officer'), (v_rep, 'Rue', 'support_agent'), (v_cmp, 'Coe', 'support_agent')) q(id, f, role);
    perform pg_temp.ready(tA, true);
    perform pg_temp.ready(tB, false);
    perform pg_temp.ready(tE, true);
    perform pg_temp.ready(tF, true);
    perform pg_temp.ready(tH, true);
    r := r || pg_temp.chk('S0', 'set-up: five tutors with a submitted case, one without', (select count(*)::text from public.safeguarding_cases where tutor_id in (tA, tB, tC, tE, tF, tH) and submitted_at is not null), '5');

    -- ============================== A. who sees what ==============================
    select string_agg(k || '=' || case when pg_temp.js(pg_temp.run_as(u, 'select public.admin_safeguarding_applications()::text')) ? 'err' then 'no' else 'yes' end, ' ' order by o) into t
      from (values (1, 'super', v_super), (2, 'officer', v_off), (3, 'reviewer', v_rev), (4, 'rep', v_rep), (5, 'compliance', v_cmp), (6, 'support', v_sup), (7, 'finance', v_fin), (8, 'tutor', tA)) q(o, k, u);
    r := r || pg_temp.chk('A1', 'who reads the applications', t, 'super=yes officer=yes reviewer=yes rep=yes compliance=no support=no finance=no tutor=no');
    select string_agg(k || '=' || case when y ? 'err' then 'no' else concat_ws('/', y ->> 'can_edit', case when jsonb_typeof(y -> 'representative') = 'object' then 'rep' else 'norep' end) end, ' ' order by o) into t
      from (select o, k, pg_temp.js(pg_temp.run_as(u, 'select public.admin_safeguarding_organisation()::text')) as y
              from (values (1, 'super', v_super), (2, 'officer', v_off), (3, 'rep', v_rep), (4, 'compliance', v_cmp), (5, 'support', v_sup), (6, 'tutor', tA)) q(o, k, u)) w;
    r := r || pg_temp.chk('A2', 'the business profile for staff; the representative record for the restricted roles only', t,
      'super=true/rep officer=false/norep rep=true/rep compliance=true/rep support=false/norep tutor=no');
    r := r || pg_temp.has('A3', 'a tutor cannot run a step', pg_temp.step(tA, gen_random_uuid(), 'prepare'), 'ERR: not_allowed%');
    r := r || pg_temp.chk('A4', 'the decision guard names the safeguarding reviewer (the role itself cannot be stood in there)',
      (position('safeguarding_reviewer' in pg_get_functiondef('public.safeguarding_decision_guard()'::regprocedure)) > 0)::text, 'true');

    -- ============================== T. closed tables ==============================
    select string_agg(case when pg_temp.run_as(v_super, 'select count(*)::text from public.' || q) like 'ERR: permission denied%' then 'closed' else 'OPEN ' || q end, ',') into t
      from unnest(array['safeguarding_resources', 'safeguarding_organisation', 'safeguarding_organisation_compliance', 'safeguarding_applications', 'safeguarding_application_events', 'safeguarding_followups']) q;
    r := r || pg_temp.chk('T1', 'no signed-in account reads the six tables directly', t, 'closed,closed,closed,closed,closed,closed');
    r := r || pg_temp.chk('T2', 'row security is on for all six', (select count(*)::text from pg_class c join pg_namespace s on s.oid = c.relnamespace
      where s.nspname = 'public' and c.relrowsecurity and c.relname in ('safeguarding_resources', 'safeguarding_organisation', 'safeguarding_organisation_compliance', 'safeguarding_applications', 'safeguarding_application_events', 'safeguarding_followups')), '6');
    r := r || pg_temp.chk('T3', 'Form 29 is not obtained; Form 8 is', (select string_agg(code || '=' || status, ' ' order by code) from public.safeguarding_resources where code in ('NCPR_FORM_29', 'NRSO_FORM_8_J739')), 'NCPR_FORM_29=NOT_OBTAINED NRSO_FORM_8_J739=OBTAINED');

    -- ============================== S. starting ==============================
    r := r || pg_temp.has('S1', 'no case, no application', pg_temp.start(v_off, tC, 'NRSO_FORM_8_ORGANISATION'), 'ERR: no_case%');
    r := r || pg_temp.has('S2', 'the individual pathway has no screen', pg_temp.start(v_off, tA, 'NRSO_FORM_7_INDIVIDUAL'), 'ERR: no_screen%');
    r := r || pg_temp.has('S3', 'support cannot start one', pg_temp.start(v_sup, tA, 'NRSO_FORM_8_ORGANISATION'), 'ERR: not_allowed%');
    r := r || pg_temp.has('S4', 'the reviewer cannot start one', pg_temp.start(v_rev, tA, 'NRSO_FORM_8_ORGANISATION'), 'ERR: not_allowed%');
    aA := pg_temp.start(v_off, tA, 'NRSO_FORM_8_ORGANISATION')::uuid;
    aAn := pg_temp.start(v_rep, tA, 'NCPR_FORM_29_ORGANISATION')::uuid;
    aB := pg_temp.start(v_off, tB, 'NRSO_FORM_8_ORGANISATION')::uuid;
    r := r || pg_temp.chk('S5', 'NRSO and NCPR started separately, both ready to prepare', pg_temp.st(aA) || ' ' || pg_temp.st(aAn), 'READY_FOR_PREPARATION READY_FOR_PREPARATION');
    r := r || pg_temp.chk('S6', 'without the SAPS report NRSO waits for documents', pg_temp.st(aB), 'AWAITING_DOCUMENTS');
    r := r || pg_temp.has('S7', 'one in hand per register', pg_temp.start(v_off, tA, 'NRSO_FORM_8_ORGANISATION'), 'ERR: already_open%');

    -- ============================== O. the organisation, and preparing ==============================
    r := r || pg_temp.has('P1', 'nothing is prepared while our details are missing', pg_temp.step(v_off, aA, 'prepare'), 'ERR: organisation_incomplete: legal_name, physical_address, postal_address, telephone, correspondence_email, representative_name, representative_designation');
    r := r || pg_temp.has('O1', 'an officer cannot save them', pg_temp.run_as(v_off, 'select public.admin_save_safeguarding_organisation(''{}'', ''{}'')::text'), 'ERR: not_allowed%');
    t := pg_temp.run_as(v_cmp, format('select public.admin_save_safeguarding_organisation(%L, %L)::text',
      '{"legal_name":"Made Up (Pty) Ltd","physical_address":"1 Made Up Road","postal_address":"PO Box 1","telephone":"012 000 0000","correspondence_email":"made.up@example.invalid","screening_mailbox":"screening@example.invalid"}',
      '{"representative_title":"Mr","representative_name":"Rep Madeup","representative_designation":"Director","representative_identity_type":"SA_ID"}'));
    r := r || pg_temp.chk('O2', 'compliance saves them', t, '');
    r := r || pg_temp.has('O3', 'a kind of ID outside the two is refused', pg_temp.run_as(v_cmp, 'select public.admin_save_safeguarding_organisation(''{}'', ''{"representative_identity_type":"OTHER"}'')::text'), 'ERR:%violates check constraint%');
    r := r || pg_temp.chk('O4', 'the refused save changed nothing', (select legal_name from public.safeguarding_organisation), 'Made Up (Pty) Ltd');
    r := r || pg_temp.chk('O5', 'NCPR also needs the letterhead and the certified ID', array_to_string(public.safeguarding_organisation_missing('NCPR'), ','), 'letterhead,certified_id');
    r := r || pg_temp.has('P2', 'the reviewer does not prepare', pg_temp.step(v_rev, aA, 'prepare'), 'ERR: not_allowed%');
    r := r || pg_temp.chk('P3', 'NRSO is prepared', pg_temp.step(v_off, aA, 'prepare'), 'PREPARED');
    r := r || pg_temp.chk('P4', 'the representative is kept on it, and the case says preparing', (select representative_name || '/' || representative_designation from public.safeguarding_applications where id = aA) || ' ' || pg_temp.cs(tA), 'Rep Madeup/Director PREPARING_APPLICATIONS');
    r := r || pg_temp.has('P5', 'Form 29 is not held: NCPR cannot be prepared', pg_temp.step(v_off, aAn, 'prepare'), 'ERR: form_not_obtained%');
    update public.safeguarding_organisation_compliance set letterhead_path = 'x.pdf', certified_id_path = 'y.pdf';
    r := r || pg_temp.has('P6', 'and with our papers in, it is the form that stops it', pg_temp.step(v_off, aAn, 'prepare'), 'ERR: form_not_obtained%');
    r := r || pg_temp.has('P7', 'a step out of order is refused', pg_temp.step(v_off, aA, 'record_submission'), 'ERR: wrong_order%');
    r := r || pg_temp.chk('P8', 'sent for signature', pg_temp.step(v_off, aA, 'send_for_signature'), 'AWAITING_SIGNATURE');
    r := r || pg_temp.has('P9', 'a signature dated tomorrow is refused', pg_temp.step(v_off, aA, 'record_signature', jsonb_build_object('signed_by_name', 'Rep Madeup', 'signed_on', tomorrow)), 'ERR: invalid_field: signed_on is in the future');
    r := r || pg_temp.has('P10', 'an impossible date is refused', pg_temp.step(v_off, aA, 'record_signature', '{"signed_by_name":"Rep Madeup","signed_on":"2026-02-31"}'), 'ERR: invalid_field: signed_on');
    r := r || pg_temp.chk('P11', 'signature recorded', pg_temp.step(v_off, aA, 'record_signature', jsonb_build_object('signed_by_name', 'Rep Madeup', 'signed_on', today)), 'READY_FOR_SUBMISSION');

    -- ============================== M. sending (by hand; only the record) ==============================
    r := r || pg_temp.has('M1', 'no proof, no submission', pg_temp.step(v_off, aA, 'record_submission', jsonb_build_object('submitted_on', today, 'channel', 'Courier', 'destination', 'DoJ')), 'ERR: invalid_field: evidence%');
    r := r || pg_temp.chk('M2', 'recorded as submitted, without an external reference', pg_temp.step(v_off, aA, 'record_submission', jsonb_build_object('submitted_on', today, 'channel', 'Courier', 'destination', 'DoJ Pretoria', 'evidence', 'Waybill MADEUP1')), 'SUBMITTED');
    r := r || pg_temp.chk('M3', 'the case follows; who and when are kept', pg_temp.cs(tA) || ' ' || (select (submitted_by = v_off and submitted_on = today::date and authority_reference is null)::text from public.safeguarding_applications where id = aA), 'SUBMITTED true');
    r := r || pg_temp.chk('M4', 'the authority acknowledges', pg_temp.step(v_rep, aA, 'record_acknowledgement', '{"authority_reference":"REF-MADEUP-1"}'), 'AWAITING_AUTHORITY');
    r := r || pg_temp.chk('M5', 'it asks for more', pg_temp.step(v_off, aA, 'record_information_request', '{"note":"They asked for a clearer copy"}'), 'ADDITIONAL_INFORMATION_REQUIRED');
    r := r || pg_temp.chk('M6', 'sent again', pg_temp.step(v_off, aA, 'record_submission', jsonb_build_object('submitted_on', today, 'channel', 'By hand', 'destination', 'DoJ Pretoria', 'evidence', 'Stamped copy kept')), 'SUBMITTED');
    r := r || pg_temp.chk('M7', 'the trail still holds the first sending', (select count(*)::text from public.safeguarding_application_events where application_id = aA and action = 'RECORD_SUBMISSION' and note like 'Sent %'), '2');
    r := r || pg_temp.has('M8', '... with its channel and proof', (select note from public.safeguarding_application_events where application_id = aA and action = 'RECORD_SUBMISSION' order by id limit 1), '%by Courier to DoJ Pretoria%Waybill MADEUP1');

    -- ============================== F. files ==============================
    r := r || pg_temp.has('F1', 'support cannot add one', pg_temp.addfile(v_sup, aA, tA, 'subject_results'), 'ERR: not_allowed%');
    r := r || pg_temp.has('F2', 'a path outside the tutor''s official folder is refused', pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_file(%L, %L, %L, %L, %L)::text', aA, 'subject_results', tB::text || '/safeguarding/official/' || gen_random_uuid() || '.pdf', 'x.pdf', repeat('a', 64))), 'ERR: invalid_field: path');
    r := r || pg_temp.has('F3', 'a file that was never uploaded is refused', pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_file(%L, %L, %L, %L, %L)::text', aA, 'subject_results', tA::text || '/safeguarding/official/' || gen_random_uuid() || '.pdf', 'x.pdf', repeat('a', 64))), 'ERR: invalid_field: the file was not uploaded');
    f1 := pg_temp.addfile(v_off, aA, tA, 'subject_results')::uuid;
    r := r || pg_temp.chk('F4', 'the reply is added to the case and the application', (select (application_id = aA and case_id is not null)::text || ' ' || security_scan_status from public.tutor_verification_documents where id = f1), 'true not_scanned');
    fB := pg_temp.addfile(v_off, aB, tB, 'subject_results')::uuid;
    r := r || pg_temp.chk('F5', 'the same official paper on two cases raises no duplicate alert',
      (select count(*)::text from public.notifications where type = 'tutor_duplicate_file' and profile_id in (v_super, v_off)), '0');
    r := r || pg_temp.chk('F6', 'a tutor does not see it through the table', pg_temp.run_as(tA, format('select count(*)::text from public.tutor_verification_documents where id = %L', f1)), '0');

    -- ============================== R. replies and decisions ==============================
    r := r || pg_temp.has('R1', 'a reply needs its file', pg_temp.step(v_off, aA, 'record_response', jsonb_build_object('received_on', today, 'authority', 'DoJ', 'channel', 'Post')), 'ERR: invalid_field: document_id (add the file)');
    r := r || pg_temp.has('R2', 'another application''s file is refused', pg_temp.step(v_off, aA, 'record_response', jsonb_build_object('received_on', today, 'authority', 'DoJ', 'channel', 'Post', 'document_id', fB)), 'ERR: invalid_field: document_id is not a file of this application');
    r := r || pg_temp.chk('R3', 'the reply is recorded', pg_temp.step(v_rep, aA, 'record_response', jsonb_build_object('received_on', today, 'authority', 'DoJ', 'channel', 'Post', 'document_id', f1)), 'RESPONSE_RECEIVED');
    r := r || pg_temp.chk('R4', 'uploading it approves nothing', (select count(*)::text from public.safeguarding_verification_decisions where tutor_id = tA), '0');
    r := r || pg_temp.has('R5', 'no decision before the reply is being checked', pg_temp.step(v_rev, aA, 'decide', '{"outcome":"VERIFIED","authenticity_check":"Phoned the office","reason_code":"ok"}'), 'ERR: wrong_order%');
    r := r || pg_temp.has('R6', 'the representative who sends cannot decide', pg_temp.step(v_rep, aA, 'start_verification'), 'ERR: not_allowed%');
    r := r || pg_temp.chk('R7', 'the reviewer starts the check', pg_temp.step(v_rev, aA, 'start_verification'), 'UNDER_VERIFICATION');
    r := r || pg_temp.has('R8', 'it must say how the reply was shown to be genuine', pg_temp.step(v_rev, aA, 'decide', '{"outcome":"VERIFIED","authenticity_check":"ok","reason_code":"clear"}'), 'ERR: invalid_field: authenticity_check%');
    r := r || pg_temp.chk('R9', 'verified', pg_temp.step(v_rev, aA, 'decide', '{"outcome":"VERIFIED","authenticity_check":"Phoned the issuing office on the number in the registry","reason_code":"no_entry"}'), 'VERIFIED');
    r := r || pg_temp.chk('R10', 'one decision, NRSO only, with its pathway, evidence and reply',
      (select concat_ws(' ', count(*) over ()::text, check_type, decision, pathway_type, evidence_kind, issuer, (supporting_evidence_reference = f1::text)::text) from public.safeguarding_verification_decisions where tutor_id = tA), '1 NRSO VERIFIED NRSO_FORM_8_ORGANISATION NRSO_CLEARANCE DoJ true');
    r := r || pg_temp.chk('R11', 'NCPR stays where it was; the case is not complete', pg_temp.st(aAn) || ' ' || pg_temp.cs(tA), 'READY_FOR_PREPARATION INFORMATION_RECEIVED');

    -- ============================== C. confidential review ==============================
    insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status, case_id, original_filename, detected_mime_type, sha256_checksum, security_scan_status)
      select tB, 'marking_appointment_letter', tB::text || '/safeguarding/' || gen_random_uuid()::text || '.pdf', 'pending', id, 'made-up.pdf', 'application/pdf', repeat('c', 64), 'not_scanned' from public.safeguarding_cases where tutor_id = tB;
    t := pg_temp.step(v_off, aB, 'prepare') || ' ' || pg_temp.step(v_off, aB, 'record_signature', jsonb_build_object('signed_by_name', 'Rep Madeup', 'signed_on', today))
      || ' ' || pg_temp.step(v_off, aB, 'record_submission', jsonb_build_object('submitted_on', today, 'channel', 'Courier', 'destination', 'DoJ', 'evidence', 'Waybill MADEUP2'))
      || ' ' || pg_temp.step(v_off, aB, 'record_response', jsonb_build_object('received_on', today, 'authority', 'DoJ', 'channel', 'Post', 'document_id', fB))
      || ' ' || pg_temp.step(v_off, aB, 'start_verification');
    r := r || pg_temp.chk('C1', 'tB goes the same way', t, 'PREPARED READY_FOR_SUBMISSION SUBMITTED RESPONSE_RECEIVED UNDER_VERIFICATION');
    r := r || pg_temp.chk('C2', 'the reply needs a confidential look', pg_temp.step(v_rev, aB, 'decide', '{"outcome":"CONFIDENTIAL_REVIEW","authenticity_check":"Seal and reference checked","reason_code":"review"}'), 'CONFIDENTIAL_REVIEW');
    r := r || pg_temp.chk('C3', 'a restriction is recorded and the case says so', (select decision from public.safeguarding_verification_decisions where tutor_id = tB order by seq desc limit 1) || ' ' || pg_temp.cs(tB), 'RESTRICTED CONFIDENTIAL_REVIEW');
    r := r || pg_temp.chk('C4', 'the finding', pg_temp.step(v_super, aB, 'decide', '{"outcome":"INELIGIBLE","authenticity_check":"Confirmed with the registrar","reason_code":"listed"}'), 'REJECTED');
    r := r || pg_temp.chk('C5', 'it supersedes the restriction, and the case stays confidential',
      (select decision || ' ' || (supersedes_id is not null)::text from public.safeguarding_verification_decisions where tutor_id = tB order by seq desc limit 1) || ' ' || pg_temp.cs(tB), 'INELIGIBLE true CONFIDENTIAL_REVIEW');

    -- ============================== W. consent withdrawn ==============================
    aE := pg_temp.start(v_off, tE, 'NRSO_FORM_8_ORGANISATION')::uuid;
    t := pg_temp.step(v_off, aE, 'prepare');
    aF := pg_temp.start(v_off, tF, 'NRSO_FORM_8_ORGANISATION')::uuid;
    t := t || ' ' || pg_temp.step(v_off, aF, 'prepare') || ' ' || pg_temp.step(v_off, aF, 'record_signature', jsonb_build_object('signed_by_name', 'Rep Madeup', 'signed_on', today))
      || ' ' || pg_temp.step(v_off, aF, 'record_submission', jsonb_build_object('submitted_on', today, 'channel', 'Courier', 'destination', 'DoJ', 'evidence', 'Waybill MADEUP3', 'authority_reference', 'REF-MADEUP-3'));
    r := r || pg_temp.chk('W0', 'tE prepared, tF sent', t, 'PREPARED PREPARED READY_FOR_SUBMISSION SUBMITTED');
    perform pg_temp.run_as(tE, 'select public.withdraw_my_safeguarding_consent()::text');
    perform pg_temp.run_as(tF, 'select public.withdraw_my_safeguarding_consent()::text');
    r := r || pg_temp.chk('W1', 'the unsent one is stopped', pg_temp.st(aE) || ' ' || (select stopped_reason from public.safeguarding_applications where id = aE), 'WITHDRAWN CONSENT_WITHDRAWN');
    r := r || pg_temp.chk('W2', 'the sent one keeps its status: nothing claims it was cancelled', pg_temp.st(aF) || ' ' || (select after_withdrawal::text from public.safeguarding_applications where id = aF), 'SUBMITTED true');
    r := r || pg_temp.chk('W3', 'a follow-up is opened for it only', (select string_agg((application_id = aF)::text || ' ' || reason, ',') from public.safeguarding_followups where application_id in (aE, aF)), 'true CONSENT_WITHDRAWN');
    r := r || pg_temp.has('W4', 'no new application', pg_temp.start(v_off, tE, 'NRSO_FORM_8_ORGANISATION'), 'ERR: consent_withdrawn%');
    r := r || pg_temp.has('W5', 'no application file is added', pg_temp.addfile(v_off, aF, tF, 'sace_certificate'), 'ERR: consent_withdrawn%');
    fF := pg_temp.addfile(v_off, aF, tF, 'subject_results')::uuid;
    r := r || pg_temp.chk('W6', 'the authority still answers: it is recorded', pg_temp.step(v_off, aF, 'record_response', jsonb_build_object('received_on', today, 'authority', 'DoJ', 'channel', 'Post', 'document_id', fF)), 'RESPONSE_RECEIVED');
    t := pg_temp.step(v_rev, aF, 'start_verification');
    r := r || pg_temp.has('W7', 'but cannot be used to approve', t || ' / ' || pg_temp.step(v_rev, aF, 'decide', '{"outcome":"VERIFIED","authenticity_check":"Phoned the issuing office","reason_code":"no_entry"}'), 'UNDER_VERIFICATION / ERR: consent_withdrawn%');
    r := r || pg_temp.chk('W8', 'no decision was recorded', (select count(*)::text from public.safeguarding_verification_decisions where tutor_id = tF), '0');

    -- ============================== G. follow-ups ==============================
    r := r || pg_temp.has('G1', 'the reviewer does not write to the authority', pg_temp.run_as(v_rev, format('select public.admin_safeguarding_followup(%L, ''we_wrote'', %L)::text', aF, jsonb_build_object('on', today, 'channel', 'Email', 'what', 'x'))), 'ERR: not_allowed%');
    t := pg_temp.run_as(v_rep, format('select public.admin_safeguarding_followup(%L, ''we_wrote'', %L)::text', aF, jsonb_build_object('on', today, 'channel', 'Email', 'what', 'Told them consent was withdrawn')))
      || pg_temp.run_as(v_rep, format('select public.admin_safeguarding_followup(%L, ''authority_wrote'', %L)::text', aF, jsonb_build_object('on', today, 'channel', 'Post', 'what', 'They will not process further')));
    r := r || pg_temp.chk('G2', 'what we wrote and what they answered are kept', (select count(*)::text from public.safeguarding_application_events where application_id = aF and action in ('FOLLOW_UP_WE_WROTE', 'FOLLOW_UP_AUTHORITY_WROTE')), '2');
    r := r || pg_temp.has('G3', 'closing needs a note', pg_temp.run_as(v_off, format('select public.admin_safeguarding_followup(%L, ''close'', ''{"note":"done"}'')::text', aF)), 'ERR: invalid_field: note%');
    t := pg_temp.run_as(v_off, format('select public.admin_safeguarding_followup(%L, ''close'', ''{"note":"The authority confirmed in writing"}'')::text', aF));
    r := r || pg_temp.chk('G4', 'closed; a second follow-up entry is refused', (select (closed_at is not null and closed_by = v_off)::text from public.safeguarding_followups where application_id = aF)
      || ' ' || split_part(pg_temp.run_as(v_off, format('select public.admin_safeguarding_followup(%L, ''close'', ''{"note":"The authority confirmed in writing"}'')::text', aF)), ':', 2), 'true  no_follow_up');
    r := r || pg_temp.has('G5', 'cancelled only with the authority''s words', pg_temp.step(v_off, aF, 'record_authority_cancelled', '{}'), 'ERR: invalid_field: confirmation');
    r := r || pg_temp.chk('G6', 'with them, it is', pg_temp.step(v_off, aF, 'record_authority_cancelled', '{"confirmation":"Letter of today, reference REF-MADEUP-3: application cancelled"}'), 'WITHDRAWN');

    -- ============================== X. account closed, then deletion ==============================
    aH := pg_temp.start(v_off, tH, 'NRSO_FORM_8_ORGANISATION')::uuid;
    aHn := pg_temp.start(v_off, tH, 'NCPR_FORM_29_ORGANISATION')::uuid;
    t := pg_temp.step(v_off, aH, 'prepare') || ' ' || pg_temp.step(v_off, aH, 'record_signature', jsonb_build_object('signed_by_name', 'Rep Madeup', 'signed_on', today))
      || ' ' || pg_temp.step(v_off, aH, 'record_submission', jsonb_build_object('submitted_on', today, 'channel', 'Courier', 'destination', 'DoJ', 'evidence', 'Waybill MADEUP4'));
    execute format($sw$ create or replace function public.safeguarding_account_closed(p_tutor uuid) returns boolean language sql stable security definer set search_path = public as $f$ select p_tutor = %L $f$ $sw$, tH);
    n := public.safeguarding_clear_closed_tutor(tH);
    r := r || pg_temp.chk('X1', 'closing: the unsent one stops, the sent one keeps its status with a follow-up', t || ' | ' || pg_temp.st(aHn) || ' ' || pg_temp.st(aH) || ' '
      || (select reason from public.safeguarding_followups where application_id = aH), 'PREPARED READY_FOR_SUBMISSION SUBMITTED | WITHDRAWN SUBMITTED ACCOUNT_CLOSED');
    execute format($sw$ create or replace function public.safeguarding_records_due(p_tutor uuid) returns boolean language sql stable security definer set search_path = public as $f$ select p_tutor = %L $f$ $sw$, tH);
    delete from public.tutor_verification_documents where tutor_id = tH;   -- the files have gone first, as the daily job does it
    n := public.safeguarding_delete_records_if_due(tH);
    r := r || pg_temp.chk('X2', 'the unsent application goes; the sent one and its case stay (no period is approved for them)',
      (select string_agg(register, ',') from public.safeguarding_applications where tutor_id = tH) || ' ' || (select count(*)::text from public.safeguarding_cases where tutor_id = tH), 'NRSO 1');

    -- ============================== V. storage ==============================
    select string_agg(k || '=' || case when pg_temp.run_as(u, format('insert into storage.objects (bucket_id, name, owner) values (''tutor-documents'', %L, %L) returning ''yes''', tA::text || '/safeguarding/official/' || gen_random_uuid() || '.pdf', u)) = 'yes' then 'yes' else 'no' end, ' ' order by o) into t
      from (values (1, 'officer', v_off), (2, 'rep', v_rep), (3, 'reviewer', v_rev), (4, 'support', v_sup), (5, 'compliance', v_cmp), (6, 'tutor', tA)) q(o, k, u);
    r := r || pg_temp.chk('V1', 'who may put an official file on a tutor''s case', t, 'officer=yes rep=yes reviewer=yes support=no compliance=no tutor=no');
    r := r || pg_temp.has('V2', 'staff cannot write elsewhere in the tutor''s safeguarding folder', pg_temp.run_as(v_off, format('insert into storage.objects (bucket_id, name) values (''tutor-documents'', %L) returning ''yes''', tA::text || '/safeguarding/' || gen_random_uuid() || '.pdf')), 'ERR:%row-level security%');
    select d.document_url into p from public.tutor_verification_documents d where d.id = f1;
    t2 := '';
    foreach x in array array[v_off, v_rep, v_sup] loop
      t := pg_temp.run_as(x, format('select public.log_document_access(''tutor-documents'', %L)::text', p));
      t2 := t2 || case when t like 'ERR:%' then 'unlogged:' else 'logged:' end
               || pg_temp.run_as(x, format('select count(*)::text from storage.objects where bucket_id = ''tutor-documents'' and name = %L', p)) || ' ';
    end loop;
    r := r || pg_temp.chk('V3', 'after logging: the officer and representative can open it, support cannot', btrim(t2), 'logged:1 logged:1 logged:0');
    select string_agg(k || '=' || case when pg_temp.run_as(u, format('insert into storage.objects (bucket_id, name, owner) values (''safeguarding-organisation'', %L, %L) returning ''yes''', gen_random_uuid() || '.pdf', u)) = 'yes' then 'yes' else 'no' end, ' ' order by o) into t
      from (values (1, 'compliance', v_cmp), (2, 'super', v_super), (3, 'officer', v_off), (4, 'tutor', tA)) q(o, k, u);
    r := r || pg_temp.chk('V4', 'our own papers: restricted roles only', t, 'compliance=yes super=yes officer=no tutor=no');
    r := r || pg_temp.chk('V5', '... to read too', pg_temp.run_as(v_cmp, 'select count(*)::text from storage.objects where bucket_id = ''safeguarding-organisation''') || ' ' || pg_temp.run_as(v_off, 'select count(*)::text from storage.objects where bucket_id = ''safeguarding-organisation'''), '2 0');
    r := r || pg_temp.chk('V6', 'a visitor may ask the question and is told no', has_function_privilege('anon', 'public.safeguarding_staff_can(text)', 'execute')::text || ' ' || public.safeguarding_staff_can('read')::text, 'true false');

    -- an unrecorded upload can be removed by whoever may add one; a recorded file cannot, and neither can a tutor's own upload
    p := tA::text || '/safeguarding/official/' || gen_random_uuid() || '.pdf';
    insert into storage.objects (bucket_id, name) values ('tutor-documents', p);
    -- storage refuses deletions typed as SQL; its own service sets this before it deletes, and row security still applies
    perform set_config('storage.allow_delete_query', 'true', true);
    r := r || pg_temp.chk('V7', 'support and the tutor cannot see or remove an unrecorded upload', pg_temp.run_as(v_sup, format('select count(*)::text from storage.objects where name = %L', p))
      || ' ' || pg_temp.run_as(tA, format('with d as (delete from storage.objects where name = %L returning 1) select count(*)::text from d', p)), '0 0');
    r := r || pg_temp.chk('V8', 'the officer can', pg_temp.run_as(v_off, format('with d as (delete from storage.objects where name = %L returning 1) select count(*)::text from d', p)), '1');
    select d.document_url into p from public.tutor_verification_documents d where d.id = f1;
    r := r || pg_temp.chk('V9', '... but not a file that is on the case', pg_temp.run_as(v_off, format('with d as (delete from storage.objects where name = %L returning 1) select count(*)::text from d', p)), '0');
    p := tA::text || '/safeguarding/official/' || gen_random_uuid() || '.pdf';
    r := r || pg_temp.chk('V10', 'nobody but staff learns whether a path is on file', public.safeguarding_file_unrecorded(p)::text || ' ' || pg_temp.run_as(tA, format('select public.safeguarding_file_unrecorded(%L)::text', p)) || ' ' || pg_temp.run_as(v_off, format('select public.safeguarding_file_unrecorded(%L)::text', p)), 'false false true');


    -- ============================== L. the screening roles are not general administrators ==============================
    select string_agg(k || '=' || pg_temp.run_as(u, 'select public.is_active_admin()::text'), ' ' order by o) into t
      from (values (1, 'super', v_super), (2, 'officer', v_off), (3, 'support', v_sup), (4, 'finance', v_fin), (5, 'reviewer', v_rev), (6, 'rep', v_rep), (7, 'compliance', v_cmp), (8, 'tutor', tA)) q(o, k, u);
    r := r || pg_temp.chk('L1', 'who counts as a general admin', t, 'super=true officer=true support=true finance=true reviewer=false rep=false compliance=false tutor=false');
    r := r || pg_temp.chk('L2', 'each screening role sees its own admin row only', pg_temp.run_as(v_rev, 'select count(*)::text from public.admin_profiles') || ' ' || pg_temp.run_as(v_rep, 'select count(*)::text from public.admin_profiles')
      || ' ' || pg_temp.run_as(v_cmp, 'select count(*)::text from public.admin_profiles') || ' ' || pg_temp.run_as(tA, 'select count(*)::text from public.admin_profiles')
      || ' ' || (pg_temp.run_as(v_off, 'select count(*)::text from public.admin_profiles')::int >= 7)::text, '1 1 1 0 true');
    -- an ordinary tutor document, not part of any case
    p := tA::text || '/id_document_' || replace(gen_random_uuid()::text, '-', '') || '.pdf';
    insert into storage.objects (bucket_id, name) values ('tutor-documents', p);
    insert into public.tutor_verification_documents (tutor_id, document_type, document_url) values (tA, 'proof_of_address', p);
    r := r || pg_temp.chk('L3', '... and none of the document list or the access log', pg_temp.run_as(v_rep, 'select count(*)::text from public.tutor_verification_documents') || ' ' || pg_temp.run_as(v_rep, 'select count(*)::text from public.document_access_log')
      || ' ' || (pg_temp.run_as(v_off, 'select count(*)::text from public.tutor_verification_documents')::int > 0)::text, '0 0 true');
    t2 := '';
    foreach x in array array[v_off, v_rep, v_rev, v_cmp] loop
      t := pg_temp.run_as(x, format('select public.log_document_access(''tutor-documents'', %L)::text', p));
      t2 := t2 || case when t like 'ERR:%' then 'refused:' else 'logged:' end
               || pg_temp.run_as(x, format('select count(*)::text from storage.objects where bucket_id = ''tutor-documents'' and name = %L', p)) || ' ';
    end loop;
    r := r || pg_temp.chk('L4', 'an ordinary tutor document: the officer as before, no screening role', btrim(t2), 'logged:1 refused:0 refused:0 refused:0');
    select d.document_url into p from public.tutor_verification_documents d where d.id = f1;
    t2 := '';
    foreach x in array array[v_rev, v_cmp] loop
      t := pg_temp.run_as(x, format('select public.log_document_access(''tutor-documents'', %L)::text', p));
      t2 := t2 || case when t like 'ERR:%' then 'refused:' else 'logged:' end
               || pg_temp.run_as(x, format('select count(*)::text from storage.objects where bucket_id = ''tutor-documents'' and name = %L', p)) || ' ';
    end loop;
    r := r || pg_temp.chk('L5', 'a file on a case: the reviewer yes, compliance no', btrim(t2), 'logged:1 refused:0');
    r := r || pg_temp.chk('L6', 'a screening role cannot run a general admin action', pg_temp.run_as(v_rep, format('with u as (update public.tutor_profiles set updated_at = updated_at where id = %L returning 1) select count(*)::text from u', tA)), '0');
    perform public.notify_active_admins('closure_overdue', 'L7 ' || uid, 'made-up');
    r := r || pg_temp.chk('L7', 'general staff notices: sent to the officer, and filtered by role for the new ones',
      (select count(*)::text from public.notifications n where n.profile_id = v_off and n.title = 'L7 ' || uid) || ' ' || (position('compliance_administrator' in pg_get_functiondef('public.notify_active_admins(text,text,text,uuid)'::regprocedure)) > 0)::text, '1 true');
    r := r || pg_temp.chk('L8', 'the founding-place rule lets a screening role add a case file; the app update reaches them',
      (select count(*)::text from pg_policies where schemaname = 'storage' and policyname = 'Founding gate: tutor files once a place has opened' and with_check like '%official%') || ' ' ||
      (select count(*)::text from pg_policies where schemaname = 'storage' and policyname = 'Active admins read admin updates' and qual like '%safeguarding_staff_can%'), '1 1');
  exception when others then
    r := r || 'ABORT: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%' or l like 'ABORT%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'SAFEGUARDING PHASE 3 PROOF (rolled back): % lines, % FAIL/ABORT\n%', nlines, nfail, r;
end $$;
