-- Rolled-back test of 20261208100000_student_one_upload.sql (PM line 125, plan item D3). Run with the runner after everything the database lacks before it.
-- Made-up people (example.invalid). Every line ends "ok" or "FAIL (want ...)".
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  t1 uuid := gen_random_uuid(); t2 uuid := gen_random_uuid(); t3 uuid := gen_random_uuid(); t4 uuid := gen_random_uuid(); vo uuid := gen_random_uuid();
  d_id uuid; d_pol uuid; d_study uuid; d_x uuid;
  v text; nfail int; nlines int;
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
  execute $mk$ create function pg_temp.reasons(p uuid) returns text language sql as $f$
      select coalesce((select string_agg(x, ',' order by x) from jsonb_array_elements_text(public.tutor_readiness(p) -> 'reasons') x), 'ready') $f$ $mk$;
  execute $mk$ create function pg_temp.has(p uuid, p_reason text) returns text language sql as $f$
      select (p_reason = any (string_to_array(pg_temp.reasons(p), ',')))::text $f$ $mk$;
  execute $mk$ create function pg_temp.doc(p_tutor uuid, p_type text, p_status text) returns uuid language sql as $f$
      insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on)
      values (p_tutor, p_type::public.doc_type, p_tutor::text || '/' || gen_random_uuid() || '.pdf', p_status::public.verification_status,
              case when p_type = 'police_clearance' then (now() at time zone 'Africa/Johannesburg')::date end)
      returning id $f$ $mk$;
  execute $mk$ create function pg_temp.review(p_by uuid, p_doc uuid, p_decision text, p_reason text) returns text language sql as $f$
      select pg_temp.run_as(p_by, format('select public.admin_review_document(%L, %L, %L) ->> %L', p_doc, p_decision, p_reason, 'status')) $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 'one.' || u || '@example.invalid',
           jsonb_build_object('role', 'tutor', 'first_name', nm, 'surname', 'Test', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (t1, 'Tia'), (t2, 'Tom'), (t3, 'Tam'), (t4, 'Tess')) x(u, nm);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    values (vo, z, 'authenticated', 'authenticated', 'one.' || vo || '@example.invalid', '{}', '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values (vo, 'Val', 'Officer', 'one.' || vo || '@example.invalid', '', 'verification_officer', true);
  update profiles set date_of_birth = adult::date where id in (t1, t2, t3, t4);
  perform pg_temp.run_as(u, 'select public.set_my_tutor_track(''beginner'')::text') from unnest(array[t1, t2, t3]) u;
  perform pg_temp.run_as(t4, 'select public.set_my_tutor_track(''experienced'')::text');
  perform pg_temp.run_as(u, 'select public.record_my_documents_consent(''2026-10-17'')::text') from unnest(array[t1, t2, t3, t4]) u;
  perform pg_temp.run_as(t1, 'select public.set_my_studying_to_teach(true)::text'), pg_temp.run_as(t2, 'select public.set_my_studying_to_teach(true)::text'),
          pg_temp.run_as(t3, 'select public.set_my_studying_to_teach(false)::text'), pg_temp.run_as(t4, 'select public.set_my_studying_to_teach(true)::text');
  d_id := pg_temp.doc(t1, 'identity_doc', 'pending');
  d_pol := pg_temp.doc(t1, 'police_clearance', 'pending');
  d_study := pg_temp.doc(t1, 'teaching_qualification', 'pending');
  perform pg_temp.doc(u, 'identity_doc', 'pending'), pg_temp.doc(u, 'police_clearance', 'pending') from unnest(array[t2, t3, t4]) u;

  -- switched off (as delivered): as today
  r := r || pg_temp.chk('U1', 'off as delivered, and the site is told so', public.signup_one_upload_open()::text || ' ' || pg_temp.run_as(t1, 'select public.signup_one_upload_open()::text'), 'false false');
  r := r || pg_temp.chk('U2', 'off: a student is still asked for results, and sign-up is not finished', pg_temp.has(t1, 'third_doc_missing') || ' ' || public.tutor_onboarding_finished(t1)::text, 'true false');

  update system_settings set setting_value = 'true'::jsonb where setting_key = 'signup_study_proof_counts_as_results';
  r := r || pg_temp.chk('U3', 'on: the same student is finished with ID, police and proof of study',
    pg_temp.has(t1, 'third_doc_missing') || ' ' || pg_temp.has(t1, 'study_proof_not_verified') || ' ' || public.tutor_onboarding_finished(t1)::text, 'false true true');
  r := r || pg_temp.chk('U4', 'a student with no proof yet: the proof is asked for, not results',
    pg_temp.has(t2, 'study_proof_missing') || ' ' || pg_temp.has(t2, 'third_doc_missing') || ' ' || public.tutor_onboarding_finished(t2)::text, 'true false false');
  r := r || pg_temp.chk('U5', 'a beginner who is not studying: results still asked', pg_temp.has(t3, 'third_doc_missing') || ' ' || public.tutor_onboarding_finished(t3)::text, 'true false');
  perform pg_temp.doc(t4, 'teaching_qualification', 'pending');
  r := r || pg_temp.chk('U6', 'an experienced tutor who is studying: experience still asked', pg_temp.has(t4, 'third_doc_missing') || ' ' || public.tutor_onboarding_finished(t4)::text, 'true false');
  d_x := pg_temp.doc(t2, 'subject_results', 'pending');
  r := r || pg_temp.chk('U7', 'results a student adds anyway still wait for a decision', pg_temp.has(t2, 'document_pending:subject_results'), 'true');
  perform pg_temp.review(vo, d_id, 'verified', null), pg_temp.review(vo, d_pol, 'verified', null);
  v := pg_temp.run_as(vo, format('select public.admin_approve_tutor(%L)::text', t1));
  r := r || pg_temp.chk('U8', 'approval still waits for the proof of study to be accepted', (v like 'ERR: approval_not_ready:%study_proof_not_verified%')::text, 'true');
  perform pg_temp.review(vo, d_study, 'rejected', 'Last year''s proof, after 31 March.');
  r := r || pg_temp.chk('U9', 'a rejected proof: asked again, sign-up open again', pg_temp.has(t1, 'study_proof_missing') || ' ' || public.tutor_onboarding_finished(t1)::text, 'true false');
  insert into tutor_identity_checks (tutor_id, number_ok, dob_matches, name_result, source) values (t1, true, true, 'match', 'typed');
  d_study := pg_temp.doc(t1, 'university_transcript', 'pending');
  perform pg_temp.review(vo, d_study, 'verified', null);
  r := r || pg_temp.chk('U10', 'accepted: ready with one study document and no results', pg_temp.reasons(t1), 'ready');
  r := r || pg_temp.chk('U11', 'the automatic approval does not take a student without a results file', (('missing:subject_results' = any (public.scan_approval_problems(t1))) and not public.scan_approve_tutor(t1))::text, 'true');
  v := pg_temp.run_as(vo, format('select public.admin_approve_tutor(%L) ->> %L', t1, 'ready'));
  r := r || pg_temp.chk('U12', 'a person approves', v || ' ' || (select is_verified::text from tutor_profiles where id = t1), 'true true');

  update system_settings set setting_value = 'false'::jsonb where setting_key = 'signup_study_proof_counts_as_results';
  r := r || pg_temp.chk('U13', 'switched off again: results asked as before; an approved tutor stays approved', pg_temp.has(t2, 'third_doc_missing') || ' ' || (select is_verified::text from tutor_profiles where id = t1), 'false true');
  r := r || pg_temp.chk('U14', 'rights', concat_ws('/', has_function_privilege('anon', 'public.signup_one_upload_open()', 'execute'), has_function_privilege('authenticated', 'public.signup_one_upload_open()', 'execute'),
      has_function_privilege('authenticated', 'public.tutor_study_proof_is_results(uuid)', 'execute'), to_regprocedure('public.one_upload_patch(regprocedure,text,text)') is null), 'f/t/f/t');

  exception when others then
    r := r || 'UNEXPECTED ERROR FAIL: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'STUDENT ONE UPLOAD TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
