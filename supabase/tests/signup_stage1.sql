-- Rolled-back test of 20261130120000_signup_stage1.sql (identity matched, no typed birth date, credentials on the right document, subjects by
-- rule, the officer's queue; CEO, 28 Nov 2026). Run with the runner after every earlier migration the database lacks. Made-up people.
-- Every line ends "ok" or "FAIL (want ...)".
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := '1996-05-10';
  idno text := '9605105009086';   -- made up: 10 May 1996, check digit worked out below
  today date := (now() at time zone 'Africa/Johannesburg')::date;
  t1 uuid := gen_random_uuid(); t2 uuid := gen_random_uuid(); t3 uuid := gen_random_uuid();
  p uuid := gen_random_uuid(); vo uuid := gen_random_uuid(); sa uuid := gen_random_uuid();
  d_id uuid; d_pol uuid; d_res uuid; d_study uuid; d_sace uuid; d_exp uuid; d_id2 uuid;
  v text; w text; nfail int; nlines int; i int; s int; dig int;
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
      select coalesce((select string_agg(x, ',') from jsonb_array_elements_text(public.tutor_readiness(p) -> 'reasons') x), 'ready') $f$ $mk$;
  execute $mk$ create function pg_temp.doc(p_tutor uuid, p_type text, p_status text) returns uuid language sql as $f$
      insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on)
      values (p_tutor, p_type::public.doc_type, p_tutor::text || '/' || gen_random_uuid() || '.pdf', p_status::public.verification_status,
              case when p_type = 'police_clearance' then (now() at time zone 'Africa/Johannesburg')::date end)
      returning id $f$ $mk$;
  execute $mk$ create function pg_temp.cred(p_by uuid, p_tutor uuid, p_code text, p_doc uuid) returns text language sql as $f$
      select pg_temp.run_as(p_by, format('select (public.admin_record_credential(%L, %L, %L, %L, %L) is not null)::text', p_tutor, p_code, current_date, p_doc, 'test')) $f$ $mk$;
  -- the made-up number's check digit (every second digit from the right doubled)
  s := 0;
  for i in 1..12 loop
    dig := substr(idno, i, 1)::int;
    if i % 2 = 0 then dig := dig * 2; if dig > 9 then dig := dig - 9; end if; end if;
    s := s + dig;
  end loop;
  idno := substr(idno, 1, 12) || ((10 - s % 10) % 10)::text;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 's1.' || u || '@example.invalid', jsonb_build_object('role', rl, 'first_name', nm, 'surname', 'Molefe', 'date_of_birth', adult), '{}'
      from (values (t1, 'tutor', 'Naledi'), (t2, 'tutor', 'Boitumelo'), (t3, 'tutor', 'Karabo'), (p, 'parent', 'Pat')) x(u, rl, nm);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 's1.' || u || '@example.invalid', '{}', '{}' from unnest(array[vo, sa]) u;
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
    (vo, 'Val', 'Officer', 's1.' || vo || '@example.invalid', '', 'verification_officer', true),
    (sa, 'Sue', 'Admin', 's1.' || sa || '@example.invalid', '', 'super_admin', true);
  update profiles set date_of_birth = adult::date where id in (t1, t2, t3, p);
  insert into tutor_onboarding (tutor_id, track, consented_at, completed_at, consent_version) values (t1, 'beginner', now(), now(), '2026-11-30'), (t2, 'beginner', now(), now(), '2026-11-30'), (t3, 'experienced', now(), null, '2026-11-30')
    on conflict (tutor_id) do update set track = excluded.track, consented_at = excluded.consented_at, completed_at = excluded.completed_at, consent_version = excluded.consent_version, grandfathered = false;
  d_id := pg_temp.doc(t1, 'identity_doc', 'pending');
  d_pol := pg_temp.doc(t1, 'police_clearance', 'verified');
  d_res := pg_temp.doc(t1, 'subject_results', 'verified');

  -- ---- 1. identity -------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('I1', 'before the ID file is accepted only the file is reported', pg_temp.reasons(t1), 'identity_not_verified');
  update tutor_verification_documents set status = 'verified' where id = d_id;
  r := r || pg_temp.chk('I2', 'accepted but not matched: not ready', pg_temp.reasons(t1), 'identity_not_matched');
  v := pg_temp.run_as(vo, format('select public.admin_approve_tutor(%L)::text', t1));
  r := r || pg_temp.chk('I3', 'approval is refused', v, 'ERR: approval_not_ready:identity_not_matched');
  perform pg_temp.run_as(vo, format('select public.admin_record_identity_check(%L, %L, null)::text', t1, idno));
  r := r || pg_temp.chk('I4', 'the number alone is not enough', pg_temp.reasons(t1), 'identity_not_matched');
  perform pg_temp.run_as(vo, format('select public.admin_record_identity_check(%L, null, %L)::text', t1, 'Somebody Else'));
  r := r || pg_temp.chk('I5', 'a different name does not match', pg_temp.reasons(t1), 'identity_not_matched');
  perform pg_temp.run_as(vo, format('select public.admin_record_identity_check(%L, null, %L)::text', t1, 'NALEDI MOLEFE'));
  r := r || pg_temp.chk('I6', 'number, birth date and name: ready', pg_temp.reasons(t1), 'ready');
  d_id2 := pg_temp.doc(t1, 'identity_doc', 'verified');
  update tutor_verification_documents set uploaded_at = clock_timestamp() + interval '1 minute' where id = d_id2;
  r := r || pg_temp.chk('I7', 'a newer ID file accepted: the old match no longer counts', pg_temp.reasons(t1), 'identity_not_matched');
  delete from tutor_verification_documents where id = d_id2;
  r := r || pg_temp.chk('I8', 'back to the checked file: ready', pg_temp.reasons(t1), 'ready');
  -- by hand (a passport, a changed name)
  perform pg_temp.doc(t2, 'identity_doc', 'verified'); perform pg_temp.doc(t2, 'police_clearance', 'verified'); perform pg_temp.doc(t2, 'subject_results', 'verified');
  r := r || pg_temp.chk('I9', 'an officer cannot confirm by hand; a super admin needs a reason',
    pg_temp.run_as(vo, format('select public.admin_confirm_identity(%L, %L)::text', t2, 'Passport checked by eye')) || ' | ' || pg_temp.run_as(sa, format('select public.admin_confirm_identity(%L, %L)::text', t2, 'ok')),
    'ERR: Only a super admin can confirm an identity by hand | ERR: Say why (10 to 500 characters), for example a passport you checked, or a marriage certificate for the new name');
  perform pg_temp.run_as(sa, format('select public.admin_confirm_identity(%L, %L)::text', t2, 'Passport checked by eye, name and date agree'));
  r := r || pg_temp.chk('I10', 'confirmed with a reason: ready', pg_temp.reasons(t2), 'ready');
  perform pg_temp.doc(t3, 'police_clearance', 'verified');
  r := r || pg_temp.chk('I11', 'nothing to confirm without an accepted ID file', pg_temp.run_as(sa, format('select public.admin_confirm_identity(%L, %L)::text', t3, 'Passport checked by eye')), 'ERR: Accept the ID or passport file first');
  r := r || pg_temp.chk('I12', 'a tutor from before sign-up, or already approved, is not held to it',
    (position('identity' in pg_temp.reasons((select id from tutor_profiles where is_verified limit 1))) = 0)::text, 'true');

  -- ---- 2. the birth date -------------------------------------------------------------------------------------------------------------
  v := pg_temp.run_as(vo, format('select public.admin_set_date_of_birth(%L, %L)::text', t1, '1996-05-11'));
  w := pg_temp.run_as(vo, format('select public.admin_set_date_of_birth_from_id(%L, %L, %L) ->> %L', t1, idno, adult, 'adult'));
  r := r || pg_temp.chk('D1', 'an officer cannot type a tutor''s birth date; the ID number route works', v || ' | ' || w,
    'ERR: A tutor''s date of birth is recorded from the ID number. For a passport, ask a super admin. | true');
  r := r || pg_temp.chk('D2', 'a super admin still can, and an officer still can for a parent',
    pg_temp.run_as(sa, format('select public.admin_set_date_of_birth(%L, %L)::text', t2, adult)) || '|' || pg_temp.run_as(vo, format('select public.admin_set_date_of_birth(%L, %L)::text', p, adult)), '|');

  -- ---- 3. credentials ----------------------------------------------------------------------------------------------------------------
  d_study := pg_temp.doc(t3, 'teaching_qualification', 'verified');
  d_sace := pg_temp.doc(t3, 'sace_certificate', 'verified');
  r := r || pg_temp.chk('C1', 'a SACE level on the degree is refused', pg_temp.cred(vo, t3, 'sace_registered_teacher', d_study), 'ERR: credential_wrong_document: a SACE level is recorded on the SACE certificate itself');
  r := r || pg_temp.chk('C2', 'a subject-teacher SACE level needs the employer''s letter too', pg_temp.cred(vo, t3, 'sace_fet_subject_teacher', d_sace), 'ERR: credential_needs_experience: check and accept the employer''s letter (proof of experience) first');
  r := r || pg_temp.chk('C3', 'a level for years needs the letter too', pg_temp.cred(vo, t3, 'teaching_degree_2y', d_study), 'ERR: credential_needs_experience: check and accept the employer''s letter (proof of experience) first');
  d_exp := pg_temp.doc(t3, 'proof_of_experience', 'verified');
  r := r || pg_temp.chk('C4', 'a level for years on the letter itself is refused', pg_temp.cred(vo, t3, 'teaching_degree_3y', d_exp), 'ERR: credential_wrong_document: a level for years of experience is recorded on the degree');
  r := r || pg_temp.chk('C5', 'the right documents: recorded',
    pg_temp.cred(vo, t3, 'sace_registered_teacher', d_sace) || ' ' || pg_temp.cred(vo, t3, 'teaching_degree_2y', d_study), 'true true');
  d_study := pg_temp.doc(t1, 'university_transcript', 'verified');
  r := r || pg_temp.chk('C6', 'a student is recorded on the proof of study as before', pg_temp.cred(vo, t1, 'student_teacher_enrolled', d_study), 'true');

  -- ---- 4. subjects by rule -----------------------------------------------------------------------------------------------------------
  insert into tutor_subject_competencies (tutor_id, subject_name, min_grade_level, max_grade_level, verification_status)
    values (t1, 'Mathematics', 'Grade 8', 'Grade 10', 'pending'), (t1, 'English', 'Grade 8', 'Grade 10', 'pending');
  insert into tier1_training (tutor_id, module, result, method, conduct_accepted_at) values (t1, 7, 'pass', 'scenario_check', now());
  r := r || pg_temp.chk('R1', 'switched off: nothing approves itself', (select string_agg(verification_status::text, ',') from tutor_subject_competencies where tutor_id = t1), 'pending,pending');
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'subjects_by_rule_enabled';
  update tier1_training set conduct_accepted_at = now() where tutor_id = t1 and module = 7;
  r := r || pg_temp.chk('R2', 'switched on, module and the student-teacher credential in: the rule approves nothing, because that credential no longer proves competence (stage 1, PM line 169 (d)); the student''s subjects follow the 70 percent route or an exception',
    (select string_agg(c.verification_status::text, ',') || ' ' || (select count(*)::text from tutor_subject_reviews rv2 where rv2.competency_id in (select id from tutor_subject_competencies where tutor_id = t1))
       from tutor_subject_competencies c where c.tutor_id = t1), 'pending,pending 0');
  r := r || pg_temp.chk('R3', 'and the tutor is told nothing (no subject was approved)', (select count(*)::text from notifications where profile_id = t1 and type = 'subject_verified'), '0');
  insert into tutor_subject_competencies (tutor_id, subject_name, min_grade_level, max_grade_level, verification_status) values (t1, 'History', 'Grade 8', 'Grade 9', 'pending');
  r := r || pg_temp.chk('R4', 'a subject claimed afterwards waits too (stage 1, PM line 169 (d))', (select verification_status::text from tutor_subject_competencies where tutor_id = t1 and subject_name = 'History'), 'pending');
  -- PM line 172 (d): the by-rule POSITIVE path, on a credential that still proves competence (a registered teacher on the SACE certificate, recorded in C5).
  -- Since stage 1 the rule can only approve what the approval gate itself allows (a verified mark, a verified qualification with the declaration, or an exception), so the one
  -- way a claim is still waiting with its evidence in is a safety hold that was released (the hold stops every approval): the claim and the mark arrive during the hold, the hold is
  -- released, and the rule approves the waiting claim and writes the rule down.
  insert into safety_hold_events (profile_id, event, reason, admin_id) values (t3, 'placed', 'rule path hold', sa);
  insert into tier1_training (tutor_id, module, result, method, conduct_accepted_at) values (t3, 7, 'pass', 'scenario_check', now());
  insert into tutor_subject_competencies (tutor_id, subject_name, min_grade_level, max_grade_level, verification_status) values (t3, 'Geography', 'Grade 8', 'Grade 9', 'pending');
  perform pg_temp.seed_verified_mark(t3, 'Geography');
  r := r || pg_temp.chk('R4a', 'during the hold the claim waits even with the mark in', (select verification_status::text from tutor_subject_competencies where tutor_id = t3 and subject_name = 'Geography'), 'pending');
  insert into safety_hold_events (profile_id, event, reason, admin_id) values (t3, 'released', 'rule path hold over', sa);
  v := (select public.approve_subjects_by_rule(t3)::text);
  r := r || pg_temp.chk('R4b', 'a registered teacher on a verified SACE certificate, hold released: the rule approves the waiting subject and writes the rule down',
    v || ' ' || (select c.verification_status::text || ' ' || (select count(*)::text from tutor_subject_reviews rv where rv.competency_id = c.id and rv.reviewed_by is null and rv.review_note like 'Approved by rule on a verified credential:%')
       from tutor_subject_competencies c where c.tutor_id = t3 and c.subject_name = 'Geography'), '1 verified 1');
  insert into tutor_subject_competencies (tutor_id, subject_name, min_grade_level, max_grade_level, verification_status) values (t2, 'History', 'Grade 8', 'Grade 9', 'pending');
  insert into tier1_training (tutor_id, module, result, method, conduct_accepted_at) values (t2, 7, 'pass', 'scenario_check', now());
  r := r || pg_temp.chk('R5', 'no credential: nothing', (select verification_status::text from tutor_subject_competencies where tutor_id = t2), 'pending');
  insert into safety_hold_events (profile_id, event, reason, admin_id) values (t3, 'placed', 'test hold', sa);
  insert into tutor_subject_competencies (tutor_id, subject_name, min_grade_level, max_grade_level, verification_status) values (t3, 'History', 'Grade 8', 'Grade 9', 'pending');
  r := r || pg_temp.chk('R6', 'a safety hold: nothing', (select verification_status::text from tutor_subject_competencies where tutor_id = t3 and subject_name = 'History'), 'pending');
  r := r || pg_temp.chk('R7', 'nobody can call the rule', (pg_temp.run_as(vo, format('select public.approve_subjects_by_rule(%L)::text', t2)) like 'ERR: permission denied%')::text, 'true');

  -- ---- 5. the queue ------------------------------------------------------------------------------------------------------------------
  v := pg_temp.run_as(vo, format('select string_agg((tutor_id = %L)::int::text || (tutor_id = %L)::int::text || (tutor_id = %L)::int::text || %L || bucket, %L order by bucket, tutor_id = %L desc) from public.admin_verification_queue() where tutor_id in (%L, %L, %L)', t1, t2, t3, ':', ' ', t1, t1, t2, t3));
  r := r || pg_temp.chk('Q1', 'two applicants ready to approve first, the unfinished one last', v, '100:1 010:1 001:3');
  perform pg_temp.run_as(vo, format('select public.admin_approve_tutor(%L)::text', t1));
  r := r || pg_temp.chk('Q2', 'an approved tutor leaves the queue', pg_temp.run_as(vo, format('select count(*)::text from public.admin_verification_queue() where tutor_id = %L', t1)), '0');
  r := r || pg_temp.chk('Q3', 'officers only', (pg_temp.run_as(p, 'select count(*)::text from public.admin_verification_queue()') like 'ERR:%')::text, 'true');

  exception when others then
    r := r || 'UNEXPECTED ERROR FAIL: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'SIGNUP STAGE 1 TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
