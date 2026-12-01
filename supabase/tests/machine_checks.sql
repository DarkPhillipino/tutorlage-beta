-- Rolled-back test of 20261129110000_machine_checks.sql (the checks a machine can prove, and approval "by scan" behind a switch that is off).
-- Run with the runner after 20261129100000 and every earlier migration the database lacks. Made-up people (example.invalid), made-up files and numbers.
-- Every line ends "ok" or "FAIL (want ...)".
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  dob date := (current_date - interval '24 years')::date;
  t1 uuid := gen_random_uuid(); t2 uuid := gen_random_uuid(); t3 uuid := gen_random_uuid();
  sa uuid := gen_random_uuid(); vo uuid := gen_random_uuid(); spt uuid := gen_random_uuid();
  num text; num2 text; v text; j jsonb; d_id uuid; d_pol uuid; d_res uuid; nfail int; nlines int;
begin
  begin
  execute $mk$
    create function pg_temp.chk(p_id text, p_label text, p_got text, p_want text) returns text language sql as $f$
      select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null')
             || case when p_got is not distinct from p_want then ' ok' else ' FAIL (want ' || coalesce(p_want, 'null') || ')' end || E'\n'
    $f$ $mk$;
  execute $mk$
    create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
    declare v text;
    begin
      if p_u is null then
        perform set_config('request.jwt.claims', '', true);
        set local role anon;
      else
        perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true);
        set local role authenticated;
      end if;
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
  -- a South African ID number with a right check digit, born on p_dob (made up)
  execute $mk$
    create function pg_temp.said(p_dob date, p_seq text default '5001') returns text language plpgsql as $f$
    declare s text := to_char(p_dob, 'YYMMDD') || p_seq || '08'; c int; i int; d int; tot int;
    begin
      for c in 0..9 loop
        tot := 0;
        for i in 1..13 loop
          d := substr(s || c::text, 14 - i, 1)::int;
          if i % 2 = 0 then d := d * 2; if d > 9 then d := d - 9; end if; end if;
          tot := tot + d;
        end loop;
        if tot % 10 = 0 then return s || c::text; end if;
      end loop;
      return null;
    end $f$ $mk$;
  execute $mk$
    create function pg_temp.mkdoc(p_tutor uuid, p_type text, p_etag text, p_size int default 90000, p_mime text default 'image/jpeg', p_issued date default null) returns uuid language plpgsql as $f$
    declare v uuid; v_path text := p_tutor || '/' || gen_random_uuid() || '.jpg';
    begin
      insert into storage.objects (bucket_id, name, metadata) values ('tutor-documents', v_path, jsonb_build_object('eTag', p_etag, 'size', p_size, 'mimetype', p_mime));
      insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on)
      values (p_tutor, p_type::public.doc_type, v_path, 'pending', p_issued) returning id into v;
      return v;
    end $f$ $mk$;
  -- one check's answer
  execute $mk$ create function pg_temp.c(p_tutor uuid, p_code text, p_type text default null) returns text language sql as $f$
      select coalesce(string_agg(result, ',' order by result), 'none') from public.tutor_machine_check_rows(p_tutor) where code = p_code and (p_type is null or document_type = p_type) $f$ $mk$;
  execute $mk$ create function pg_temp.probs(p uuid) returns text language sql as $f$ select array_to_string(public.scan_approval_problems(p), ' ') $f$ $mk$;
  execute $mk$ create function pg_temp.ident(p_by uuid, p_tutor uuid, p_num text, p_name text) returns text language sql as $f$
      select pg_temp.run_as(p_by, format('select concat_ws(%L, x->>%L, x->>%L, x->>%L, x->>%L, x->>%L) from (select public.admin_record_identity_check(%L, %L, %L) as x) s',
             '/', 'number_ok', 'problem', 'dob_matches', 'name_result', 'duplicate_checked', p_tutor, p_num, p_name)) $f$ $mk$;
  execute $mk$ create function pg_temp.facts(p_by uuid, p_doc uuid, p_facts jsonb) returns text language sql as $f$
      select pg_temp.run_as(p_by, format('select (select 1 from (select public.admin_record_document_facts(%L, %L::jsonb)) x)::text', p_doc, p_facts)) $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 'mc.' || u || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', nm, 'surname', sn, 'full_name', nm || ' ' || sn, 'date_of_birth', dob::text), '{}'
      from (values (t1, 'Lerato', 'Madeupson'), (t2, 'Thabo', 'Madeupson'), (t3, 'Anele', 'Pretendi')) x(u, nm, sn);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 'mc.' || u || '@example.invalid', '{}', '{}' from unnest(array[sa, vo, spt]) u;
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
    (sa, 'Sue', 'Admin', 'mc.' || sa || '@example.invalid', '', 'super_admin', true),
    (vo, 'Val', 'Officer', 'mc.' || vo || '@example.invalid', '', 'verification_officer', true),
    (spt, 'Sid', 'Support', 'mc.' || spt || '@example.invalid', '', 'support_agent', true);
  update profiles set date_of_birth = dob, full_name = 'Lerato Madeupson' where id = t1;
  update profiles set date_of_birth = dob, full_name = 'Thabo Madeupson' where id = t2;
  update profiles set date_of_birth = dob, full_name = 'Anele Pretendi' where id = t3;
  insert into tutor_onboarding (tutor_id, track, grandfathered, consent_version, consented_at, completed_at)
    select u, 'beginner', false, '2026-11-30', now(), now() from unnest(array[t1, t2, t3]) u
    on conflict (tutor_id) do update set track = 'beginner', grandfathered = false, consent_version = '2026-11-30', consented_at = now(), completed_at = now();
  num := pg_temp.said(dob); num2 := pg_temp.said((dob - 400)::date, '5002');

  -- 1. nothing read yet
  d_id := pg_temp.mkdoc(t1, 'identity_doc', '"aa1"');
  d_pol := pg_temp.mkdoc(t1, 'police_clearance', '"aa2"', 90000, 'application/pdf', current_date - 30);
  d_res := pg_temp.mkdoc(t1, 'subject_results', '"aa3"');
  r := r || pg_temp.chk('M1', 'before anything is read: number, name, face and picture are "unknown"; files and police date pass',
    concat_ws(' ', pg_temp.c(t1, 'id_number'), pg_temp.c(t1, 'name_id'), pg_temp.c(t1, 'face'), pg_temp.c(t1, 'file_quality'), pg_temp.c(t1, 'file_type'), pg_temp.c(t1, 'police_date')),
    'unknown unknown unknown unknown,unknown pass,pass,pass pass');
  r := r || pg_temp.chk('M2', 'switched off: scan approval says so, and the job does nothing', (pg_temp.probs(t1) like '%switched_off%')::text || ' ' || public.run_scan_approvals(), 'true 0');

  -- 2. the ID number
  r := r || pg_temp.chk('I1', 'only an officer or super admin records it', pg_temp.ident(spt, t1, num, 'Lerato Madeupson') || ' | ' || (pg_temp.ident(t1, t1, num, 'x') like 'ERR: Only a verification officer%')::text,
    'ERR: Only a verification officer or a super admin can do this | true');
  v := pg_temp.ident(vo, t1, null, 'Lerato Madeupson');
  r := r || pg_temp.chk('I1b', 'a name alone is recorded and leaves the number unchecked', v || ' ' || pg_temp.c(t1, 'id_number') || ' ' || pg_temp.c(t1, 'name_id'), 'match/false unknown pass');
  r := r || pg_temp.chk('I1c', 'nothing at all is refused', pg_temp.ident(vo, t1, null, null), 'ERR: Give the ID number, the name as printed, or both');
  r := r || pg_temp.chk('I2', 'a wrong check digit fails', pg_temp.ident(vo, t1, left(num, 12) || ((right(num, 1)::int + 1) % 10)::text, null) || ' ' || pg_temp.c(t1, 'id_number'), 'false/bad_check_digit/false fail');
  r := r || pg_temp.chk('I3', 'a right number with another birth date and another name is flagged', pg_temp.ident(vo, t1, num2, 'Somebody Else') || ' ' || pg_temp.c(t1, 'id_birth_date') || ' ' || pg_temp.c(t1, 'name_id'), 'true/false/ask/false flag flag');
  r := r || pg_temp.chk('I4', 'the right number and name pass (middle name and order ignored)', pg_temp.ident(vo, t1, num, 'MADEUPSON Lerato Grace') || ' ' || concat_ws(' ', pg_temp.c(t1, 'id_number'), pg_temp.c(t1, 'id_birth_date'), pg_temp.c(t1, 'name_id'), pg_temp.c(t1, 'id_number_unique')), 'true/true/match/false pass pass pass unknown');
  r := r || pg_temp.chk('I5', 'neither the number nor the name is kept anywhere', (select count(*)::text from tutor_identity_checks c where to_jsonb(c)::text like '%' || num || '%' or to_jsonb(c)::text ilike '%madeupson%') || ' ' || (select count(*)::text from admin_audit_logs where metadata::text like '%' || num || '%'), '0 0');
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'id_number_fingerprint_enabled';
  perform pg_temp.ident(vo, t1, num, 'Lerato Madeupson');
  r := r || pg_temp.chk('I6', 'with the fingerprint switched on: unique', pg_temp.c(t1, 'id_number_unique') || ' ' || (select (octet_length(number_fingerprint) = 32)::text from tutor_identity_checks where tutor_id = t1), 'pass true');
  perform pg_temp.ident(vo, t2, num, 'Thabo Madeupson');
  r := r || pg_temp.chk('I7', 'the same number on a second account is flagged on both', pg_temp.c(t1, 'id_number_unique') || ' ' || pg_temp.c(t2, 'id_number_unique'), 'flag flag');
  perform pg_temp.ident(vo, t2, pg_temp.said(dob, '6003'), 'Thabo Madeupson');
  r := r || pg_temp.chk('I8', 'a different number clears it', pg_temp.c(t1, 'id_number_unique'), 'pass');

  -- 3. files
  r := r || pg_temp.chk('F1', 'facts are recorded by an officer only', (pg_temp.facts(spt, d_id, '{"width_px": 1600}') like 'ERR: Only a verification officer%')::text || ' ' || pg_temp.facts(vo, d_id, jsonb_build_object('width_px', 640, 'height_px', 400, 'sharpness', 120, 'sha256', repeat('a', 64), 'source', 'admin_app')), 'true 1');
  r := r || pg_temp.chk('F2', 'a small picture is flagged', pg_temp.c(t1, 'file_quality', 'identity_doc'), 'flag');
  perform pg_temp.facts(vo, d_id, '{"width_px": 1600, "height_px": 1000, "sharpness": 3, "source": "admin_app"}');
  r := r || pg_temp.chk('F3', 'a blurred or blank one is flagged', pg_temp.c(t1, 'file_quality', 'identity_doc'), 'flag');
  perform pg_temp.facts(vo, d_id, '{"width_px": 1600, "height_px": 1000, "sharpness": 240, "source": "admin_app"}');
  perform pg_temp.facts(vo, d_res, jsonb_build_object('width_px', 1700, 'height_px', 2200, 'sharpness', 90, 'printed_name', 'L Someone', 'source', 'officer'));
  r := r || pg_temp.chk('F4', 'a clear large picture passes; a different name on a document is flagged', pg_temp.c(t1, 'file_quality', 'identity_doc') || ' ' || pg_temp.c(t1, 'name_document', 'subject_results'), 'pass flag');
  perform pg_temp.facts(vo, d_res, '{"printed_name": "Lerato Madeupson", "source": "officer"}');
  perform pg_temp.facts(vo, d_pol, jsonb_build_object('printed_name', 'Lerato Madeupson', 'police_date_read', current_date - 31, 'source', 'officer'));
  r := r || pg_temp.chk('F5', 'the police date read from the page must be the date typed', pg_temp.c(t1, 'name_document', 'subject_results') || ' ' || pg_temp.c(t1, 'police_date_read'), 'pass flag');
  perform pg_temp.facts(vo, d_pol, jsonb_build_object('police_date_read', current_date - 30, 'source', 'officer'));
  r := r || pg_temp.chk('F6', 'and passes when it is', pg_temp.c(t1, 'police_date_read'), 'pass');
  r := r || pg_temp.chk('F7', 'each file seen nowhere else', pg_temp.c(t1, 'file_unique'), 'pass,pass,pass');
  d_res := pg_temp.mkdoc(t3, 'identity_doc', '"aa1"');     -- tutor 3 uploads tutor 1's ID file
  r := r || pg_temp.chk('F8', 'the same file on another account is flagged on both', pg_temp.c(t1, 'file_unique', 'identity_doc') || ' ' || pg_temp.c(t3, 'file_unique', 'identity_doc'), 'flag flag');
  delete from tutor_verification_documents where id = d_res;
  d_res := pg_temp.mkdoc(t3, 'identity_doc', '"cc1"'); perform pg_temp.mkdoc(t3, 'subject_results', '"cc1"');
  r := r || pg_temp.chk('F9', 'one file given as two documents is flagged', pg_temp.c(t3, 'file_unique'), 'flag,flag');
  perform pg_temp.mkdoc(t2, 'identity_doc', '"bb1"', 7000000);
  perform pg_temp.mkdoc(t2, 'police_clearance', '"bb2"', 90000, 'application/pdf', (current_date - interval '11 months')::date);
  r := r || pg_temp.chk('F10', 'too large a file and a police certificate older than 10 months fail', pg_temp.c(t2, 'file_type', 'identity_doc') || ' ' || pg_temp.c(t2, 'police_date'), 'fail fail');
  update storage.objects set metadata = jsonb_set(metadata, '{eTag}', '"aa1-new"') where bucket_id = 'tutor-documents' and name = (select document_url from tutor_verification_documents where id = d_id);
  r := r || pg_temp.chk('F11', 'a file replaced under the same row: the old facts no longer count', pg_temp.c(t1, 'file_quality', 'identity_doc'), 'unknown');
  -- the file as it was added is back (since sign-up stage 2 a changed file cannot be accepted; signup_stage2.sql proves that)
  update storage.objects set metadata = jsonb_set(metadata, '{eTag}', '"\"aa1\""') where bucket_id = 'tutor-documents' and name = (select document_url from tutor_verification_documents where id = d_id);
  perform pg_temp.facts(vo, d_id, '{"width_px": 1600, "height_px": 1000, "sharpness": 240, "source": "admin_app"}');

  -- 4. approval by scan
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'scan_approval_enabled';
  r := r || pg_temp.chk('S1', 'switched on, it still waits: a person has not read the police certificate, and the face is not compared', pg_temp.probs(t1),
    'check:face:unknown police_result_not_read_by_a_person');
  v := (pg_temp.run_as(vo, format('select public.admin_review_document(%L, %L)::text', d_pol, 'verified')) like 'ERR%')::text;
  r := r || pg_temp.chk('S2', 'the officer reads and accepts the police certificate', v || ' ' || pg_temp.probs(t1), 'false check:face:unknown');
  r := r || pg_temp.chk('S3', 'the job approves nobody while a check is unknown', public.run_scan_approvals()::text || ' ' || (select is_verified::text from tutor_profiles where id = t1), '0 false');
  execute $mk$ create or replace function public.tutor_face_result(p_tutor uuid) returns text language sql stable security definer set search_path = public as $f$ select 'pass'::text $f$ $mk$;
  d_res := pg_temp.mkdoc(t1, 'teaching_qualification', '"aa9"');
  r := r || pg_temp.chk('S4', 'an optional document waiting for a person stops it', pg_temp.probs(t1), 'another_document_waits');
  delete from tutor_verification_documents where id = d_res;
  r := r || pg_temp.chk('S5', 'with every check passing nothing stops it', pg_temp.probs(t1), '');
  r := r || pg_temp.chk('S6', 'the job approves exactly that tutor', public.run_scan_approvals()::text, '1');
  r := r || pg_temp.chk('S7', 'verified, by scan: online only; the documents are marked and audited with no reviewer',
    (select is_verified::text || ' ' || onboarding_status::text from tutor_profiles where id = t1) || ' ' || public.tutor_verified_kind(t1) || ' ' || public.tutor_contact_allowed(t1)::text
    || ' ' || (select count(*)::text from tutor_verification_documents where tutor_id = t1 and status::text = 'verified')
    || ' ' || (select count(*)::text from tutor_verification_audits where tutor_id = t1 and reviewer_id is null),
    'true verified scan false 3 2');
  r := r || pg_temp.chk('S8', 'the officers are told', (select (count(*) >= 1)::text from notifications where type = 'tutor_verified_by_scan' and profile_id = vo), 'true');
  r := r || pg_temp.chk('S9', 'it never rejects: the others are untouched', (select string_agg(onboarding_status::text || '/' || is_verified, ' ' order by id = t3) from tutor_profiles where id in (t2, t3)), 'pending_academic/false pending_academic/false');
  update tutor_profiles set onboarding_status = 'rejected' where id = t3;
  r := r || pg_temp.chk('S10', 'a tutor a person turned down is never approved by scan', (pg_temp.probs(t3) like '%rejected_by_a_person%')::text, 'true');
  r := r || pg_temp.chk('S11', 'the admin sees the checks and what stops the scan; others do not',
    (pg_temp.run_as(vo, format('select (jsonb_array_length(x->%L) > 5)::text || %L || (x->>%L) from (select public.admin_machine_checks(%L) as x) s', 'checks', ' ', 'scan_enabled', t2)))
    || ' | ' || pg_temp.run_as(spt, format('select public.admin_machine_checks(%L)::text', t2)),
    'true true | ERR: Only a verification officer or a super admin can do this');
  r := r || pg_temp.chk('S12', 'the tables and the approval functions are closed to the app',
    concat_ws(' ', (pg_temp.run_as(vo, 'select count(*)::text from public.tutor_identity_checks') like 'ERR: permission denied%')::text,
      (pg_temp.run_as(vo, 'select count(*)::text from public.tutor_document_facts') like 'ERR: permission denied%')::text,
      (pg_temp.run_as(vo, 'select public.run_scan_approvals()::text') like 'ERR: permission denied%')::text,
      (pg_temp.run_as(vo, format('select public.scan_approve_tutor(%L)::text', t2)) like 'ERR: permission denied%')::text), 'true true true true');

  exception when others then
    r := r || 'UNEXPECTED ERROR FAIL: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'MACHINE CHECKS TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
