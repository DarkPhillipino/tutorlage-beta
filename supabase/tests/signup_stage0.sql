-- Rolled-back test of 20261130110000_signup_stage0.sql (sign-up automation stage 0: phone, studying to teach, notices; CEO, 28 Nov 2026).
-- Run with the runner after 20261130100000_p4_lockout.sql and everything the database lacks before it. Made-up people (example.invalid).
-- Every line ends "ok" or "FAIL (want ...)".
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  today date := (now() at time zone 'Africa/Johannesburg')::date;
  t1 uuid := gen_random_uuid(); t2 uuid := gen_random_uuid(); t3 uuid := gen_random_uuid(); t4 uuid := gen_random_uuid();
  p uuid := gen_random_uuid(); vo uuid := gen_random_uuid();
  d_id uuid; d_pol uuid; d_res uuid; d_study uuid; d_x uuid;
  v text; nfail int; nlines int; n0 int;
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
  execute $mk$ create function pg_temp.notes(p uuid) returns text language sql as $f$
      select coalesce((select string_agg(type, ',' order by type) from public.notifications where profile_id = p and type like any (array['document_%', 'tutor_%', 'subject_%'])), 'none') $f$ $mk$;
  execute $mk$ create function pg_temp.review(p_by uuid, p_doc uuid, p_decision text, p_reason text) returns text language sql as $f$
      select pg_temp.run_as(p_by, format('select public.admin_review_document(%L, %L, %L) ->> %L', p_doc, p_decision, p_reason, 'status')) $f$ $mk$;

  -- ---- 1. the phone number -----------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('P0', 'no tutor from before is left without the number they typed',
    (select count(*)::text from public.tutor_profiles t join public.profiles pr on pr.id = t.id join auth.users u on u.id = t.id
      where coalesce(btrim(pr.phone_number), '') = '' and nullif(btrim(u.raw_user_meta_data ->> 'phone_number'), '') is not null), '0');
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 's0.' || u || '@example.invalid',
           jsonb_strip_nulls(jsonb_build_object('role', rl, 'first_name', nm, 'surname', 'Test', 'date_of_birth', adult, 'phone_number', ph)), '{}'
      from (values (t1, 'tutor', 'Tia', ' 081 234 5678 '), (t2, 'tutor', 'Tom', null), (t3, 'tutor', 'Tam', '0829999999'), (t4, 'tutor', 'Tess', ''), (p, 'parent', 'Pat', '0830000000')) x(u, rl, nm, ph);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    values (vo, z, 'authenticated', 'authenticated', 's0.' || vo || '@example.invalid', '{}', '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
    (vo, 'Val', 'Officer', 's0.' || vo || '@example.invalid', '', 'verification_officer', true);
  r := r || pg_temp.chk('P1', 'a new tutor''s number is on their profile, trimmed; none typed: none',
    (select string_agg(coalesce(nullif(phone_number, ''), '-'), '|' order by array_position(array[t1, t2, t4], id)) from profiles where id in (t1, t2, t4)), '081 234 5678|-|-');
  r := r || pg_temp.chk('P2', 'a parent''s sign-up is as before (their number stays with the parent record)',
    (select coalesce(nullif(pr.phone_number, ''), '-') || ' ' || pp.phone_number from profiles pr join parent_profiles pp on pp.id = pr.id where pr.id = p), '- 0830000000');

  -- ---- 2. studying to teach ----------------------------------------------------------------------------------------------------------
  update profiles set date_of_birth = adult::date where id in (t1, t2, t3, t4);
  r := r || pg_temp.chk('S1', 'signed out, and a tutor who has not chosen a kind yet, cannot answer',
    (pg_temp.run_as(null, 'select public.set_my_studying_to_teach(true)::text') like 'ERR: permission denied%')::text || ' | ' || pg_temp.run_as(t1, 'select public.set_my_studying_to_teach(true)::text'),
    'true | ERR: Choose your tutor type first');
  perform pg_temp.run_as(u, 'select public.set_my_tutor_track(''beginner'')::text') from unnest(array[t1, t2]) u;
  perform pg_temp.run_as(u, 'select public.record_my_documents_consent(''2026-11-30'')::text') from unnest(array[t1, t2]) u;
  d_id := pg_temp.doc(t1, 'identity_doc', 'pending');
  d_pol := pg_temp.doc(t1, 'police_clearance', 'pending');
  d_res := pg_temp.doc(t1, 'subject_results', 'pending');
  r := r || pg_temp.chk('S2', 'not asked: nothing new is required, and sign-up counts as finished',
    (position('study' in pg_temp.reasons(t1)) = 0)::text || ' ' || public.tutor_onboarding_finished(t1)::text, 'true true');
  perform pg_temp.run_as(t1, 'select public.set_my_studying_to_teach(true)::text');
  r := r || pg_temp.chk('S3', 'yes with no proof: the reason is listed and sign-up is not finished',
    (position('study_proof_missing' in pg_temp.reasons(t1)) > 0)::text || ' ' || public.tutor_onboarding_finished(t1)::text, 'true false');
  d_study := pg_temp.doc(t1, 'teaching_qualification', 'pending');
  r := r || pg_temp.chk('S4', 'proof uploaded: finished; the officer still has to accept it',
    (position('study_proof_not_verified' in pg_temp.reasons(t1)) > 0)::text || ' ' || public.tutor_onboarding_finished(t1)::text, 'true true');
  perform pg_temp.review(vo, d_id, 'verified', null), pg_temp.review(vo, d_pol, 'verified', null), pg_temp.review(vo, d_res, 'verified', null);
  v := pg_temp.run_as(vo, format('select public.admin_approve_tutor(%L)::text', t1));
  r := r || pg_temp.chk('S5', 'approval is refused while the proof of study is not accepted', (v like 'ERR: approval_not_ready:%study_proof_not_verified%')::text, 'true');
  perform pg_temp.review(vo, d_study, 'rejected', 'The year is not shown.');
  r := r || pg_temp.chk('S6', 'a rejected proof does not count', (position('study_proof_missing' in pg_temp.reasons(t1)) > 0)::text, 'true');
  -- the identity answers a later stage asks for (20261130120000), recorded as the officer would
  insert into tutor_identity_checks (tutor_id, number_ok, dob_matches, name_result, source) values (t1, true, true, 'match', 'typed');
  d_study := pg_temp.doc(t1, 'university_transcript', 'pending');
  perform pg_temp.review(vo, d_study, 'verified', null);
  r := r || pg_temp.chk('S7', 'a university record accepted: ready', pg_temp.reasons(t1), 'ready');
  perform pg_temp.run_as(t2, 'select public.set_my_studying_to_teach(false)::text');
  r := r || pg_temp.chk('S8', 'no: nothing new is required', (position('study' in pg_temp.reasons(t2)) = 0)::text, 'true');
  update tutor_onboarding set grandfathered = true, studying_to_teach = true where tutor_id = t3;
  r := r || pg_temp.chk('S9', 'a tutor from before sign-up existed is not held to it', (position('study' in pg_temp.reasons(t3)) = 0)::text, 'true');

  -- ---- 3. notices --------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('N1', 'each decision on a file reached the tutor (four accepted, one not)', pg_temp.notes(t1),
    'document_rejected,document_verified,document_verified,document_verified,document_verified');
  r := r || pg_temp.chk('N2', 'the refusal says which file and why',
    (select body from notifications where profile_id = t1 and type = 'document_rejected'),
    'Your teaching qualification or proof of study was not accepted. Reason: The year is not shown. Add a new one on your Teach screen.');
  v := pg_temp.run_as(vo, format('select public.admin_approve_tutor(%L) ->> %L', t1, 'ready'));
  r := r || pg_temp.chk('N3', 'approval is told once', v || ' ' || (select count(*)::text from notifications where profile_id = t1 and type = 'tutor_approved'), 'true 1');
  update tutor_profiles set headline = 'x' where id = t1;
  update tutor_verification_documents set status = status where tutor_id = t1;
  r := r || pg_temp.chk('N4', 'saving the same state again tells nobody', (select count(*)::text from notifications where profile_id = t1 and type in ('tutor_approved', 'document_verified', 'document_rejected')), '6');
  insert into tutor_subject_competencies (tutor_id, subject_name, min_grade_level, max_grade_level, verification_status)
    values (t1, 'Mathematics', 'Grade 8', 'Grade 10', 'pending'), (t1, 'English', 'Grade 8', 'Grade 10', 'pending'), (t1, 'History', 'Grade 8', 'Grade 10', 'pending');
  perform pg_temp.seed_verified_mark(t1, 'Mathematics');
  perform pg_temp.seed_verified_mark(t1, 'English');
  update tutor_subject_competencies set verification_status = 'verified' where tutor_id = t1 and subject_name in ('Mathematics', 'English');
  r := r || pg_temp.chk('N5', 'two subjects approved together: one notice naming both',
    (select count(*)::text || ' ' || min(body) from notifications where profile_id = t1 and type = 'subject_verified'), '1 You can now be asked to tutor: English, Mathematics.');
  update tutor_subject_competencies set verification_status = 'rejected' where tutor_id = t1 and subject_name = 'History';
  r := r || pg_temp.chk('N6', 'a subject turned down is told', (select count(*)::text from notifications where profile_id = t1 and type = 'subject_rejected'), '1');
  perform pg_temp.run_as(vo, format('select public.admin_reject_tutor(%L, %L)::text', t1, 'A safety matter nobody should read here'));
  r := r || pg_temp.chk('N7', 'taken back: told, without the officer''s reason',
    (select count(*)::text || ' ' || (min(body) not like '%safety matter%')::text from notifications where profile_id = t1 and type = 'tutor_rejected'), '1 true');
  -- a safety hold: nothing is said
  insert into safety_hold_events (profile_id, event, reason, admin_id) values (t2, 'placed', 'test hold', vo);
  d_x := pg_temp.doc(t2, 'identity_doc', 'pending');
  v := pg_temp.review(vo, d_x, 'rejected', 'Blurred picture');
  r := r || pg_temp.chk('N8', 'a person on a safety hold is told nothing, and the decision is still saved',
    pg_temp.notes(t2) || ' ' || (select status::text from tutor_verification_documents where id = d_x), 'none rejected');
  r := r || pg_temp.chk('N9', 'nobody can write these notices by calling the helper',
    (pg_temp.run_as(t2, format('select public.tutor_notice(%L, %L, %L, %L)::text', t1, 'tutor_approved', 'x', 'y')) like 'ERR: permission denied%')::text, 'true');

  exception when others then
    r := r || 'UNEXPECTED ERROR FAIL: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'SIGNUP STAGE 0 TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
