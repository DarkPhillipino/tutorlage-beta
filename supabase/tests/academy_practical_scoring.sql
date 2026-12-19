-- Rolled-back test of 20261228180000_academy_practical_scoring.sql (Tutorlage Academy, phase 1C). Made-up people, made-up course content, made-up ratings.
-- Chain: the level/assessment migrations a database lacks, then 20261228100000 to 20261228170000, then 180000, then this file.
-- With 20261229100000 a practical is passed only when both parts are: tutors ta and tb are given a passed demonstration up front, so the live-scenario checks still show the pass.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  ad uuid := gen_random_uuid(); vo uuid := gen_random_uuid(); sa2 uuid := gen_random_uuid(); xo uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid(); r2 uuid := gen_random_uuid(); r3 uuid := gen_random_uuid(); r4 uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); tc uuid := gen_random_uuid(); td uuid := gen_random_uuid(); te uuid := gen_random_uuid(); tf uuid := gen_random_uuid();
  s1 uuid; s2 uuid; s3 uuid; s4 uuid; s5 uuid; s6 uuid; s7 uuid; s8 uuid; s9 uuid; s10 uuid; ap1 uuid; ap2 uuid; au uuid;
  j jsonb; q text; v text; nfail int; nlines int;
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
      perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true);
      set local role authenticated;
      begin
        execute p_sql into v;
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return coalesce(v, '');
      exception when others then
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return 'ERR: ' || split_part(sqlerrm, ':', 1);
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
        perform set_config('request.jwt.claims', '', true);
        return coalesce(v, '');
      exception when others then
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return 'ERR: ' || split_part(sqlerrm, ':', 1);
      end;
    end $f$ $mk$;
  execute $mk$
    create function pg_temp.payload(p_code text, p_ver int) returns jsonb language sql as $f$
      select jsonb_build_object('course_code', p_code, 'version', p_ver, 'title', 'Test course ' || p_code, 'minutes', 60, 'can_test_out', false, 'requires_safeguarding', false,
        'units', jsonb_build_array(jsonb_build_object('sequence', 1, 'title', 'Unit 1', 'content', 'content 1', 'minutes', 10),
                                   jsonb_build_object('sequence', 2, 'title', 'Unit 2', 'content', 'content 2', 'minutes', 10)),
        'items',
          (select jsonb_agg(jsonb_build_object('code', p_code || '-' || f || '-' || lpad(n::text, 2, '0'), 'form', f, 'objective', 'o' || ((n + 1) / 2),
                  'competency', 'diagnostic_judgement', 'critical', n = 1, 'question', 'Q ' || f || n, 'options', jsonb_build_array('right', 'wrong1', 'wrong2'), 'explanation', 'Because.'))
             from unnest(array['A', 'B']) f, generate_series(1, 10) n)
          || (select jsonb_agg(jsonb_build_object('code', p_code || '-D-' || lpad(n::text, 2, '0'), 'form', 'D', 'objective', 'o1',
                  'competency', 'assessment_literacy', 'critical', false, 'question', 'QD' || n, 'options', jsonb_build_array('right', 'wrong1', 'wrong2'), 'explanation', 'Because.'))
             from generate_series(1, 3) n)
          || (select jsonb_agg(jsonb_build_object('code', p_code || '-R-' || lpad(n::text, 2, '0'), 'form', 'R', 'objective', 'o' || ((n + 1) / 2),
                  'competency', 'assessment_literacy', 'critical', false, 'question', 'QR' || n, 'options', jsonb_build_array('right', 'wrong1', 'wrong2'), 'explanation', 'Because.'))
             from generate_series(1, 10) n),
        'remediation', (select jsonb_agg(jsonb_build_object('objective', 'o' || n, 'title', 'Card o' || n, 'content', 'Do this.')) from generate_series(1, 5) n))
    $f$ $mk$;
  execute $mk$
    create function pg_temp.complete(p_tutor uuid, p_code text, p_ver int) returns void language plpgsql as $f$
    declare v_att uuid;
    begin
      insert into public.academy_course_attempts (tutor_id, course_code, version, route, form, items, submitted_at, score, total, critical_passed, passed)
      values (p_tutor, p_code, p_ver, 'course', 'A', '[]'::jsonb, now(), 10, 10, true, true) returning id into v_att;
      insert into public.academy_course_completions (tutor_id, course_code, version, attempt_id, route) values (p_tutor, p_code, p_ver, v_att, 'course');
    end $f$ $mk$;
  -- the tutor finishes every unit of the current approved version, as the tutor
  execute $mk$
    create function pg_temp.units_done(p_tutor uuid, p_code text) returns void language plpgsql as $f$
    declare u record;
    begin
      for u in select x.id from public.academy_course_units x join public.academy_course_versions v on v.course_code = x.course_code and v.version = x.version and v.status = 'APPROVED'
                where x.course_code = p_code loop
        perform pg_temp.run_as(p_tutor, format('select public.complete_my_academy_unit(%L)::text', u.id));
      end loop;
    end $f$ $mk$;
  -- the answers that are all right for an attempt (the first option is the right one; the shown order is shuffled)
  execute $mk$
    create function pg_temp.right_answers(p_attempt uuid) returns text language sql as $f$
      select '{' || string_agg((select (o.i - 1)::text from jsonb_array_elements_text(t.e -> 'order') with ordinality o(v, i) where o.v = '1'), ',' order by t.n) || '}'
        from public.academy_course_attempts a, jsonb_array_elements(a.items) with ordinality t(e, n) where a.id = p_attempt
    $f$ $mk$;


  -- helpers for this test ---------------------------------------------------------------------------------------------------------------------------
  execute $mk$
    create function pg_temp.rate(p_vals int[]) returns jsonb language sql as $f$
      select jsonb_agg(jsonb_build_object('competency', c, 'rating', p_vals[i], 'note', 'Evidence for this competency.') order by i)
        from unnest(array['subject_accuracy', 'explanation', 'diagnostic_judgement', 'questioning', 'lesson_design', 'scaffolding', 'feedback', 'adaptive_teaching',
                          'assessment_literacy', 'inclusive_communication', 'ethics_safeguarding']) with ordinality t(c, i)
    $f$ $mk$;
  execute $mk$
    create function pg_temp.rate_all(p_v int) returns jsonb language sql as $f$ select pg_temp.rate(array_fill(p_v, array[11])) $f$ $mk$;
  execute $mk$
    create function pg_temp.score(p_admin uuid, p_sub uuid, p_ratings jsonb) returns text language sql as $f$
      select pg_temp.run_as(p_admin, format('select public.admin_academy_submit_practical_scores(%L, %L::jsonb)::text', p_sub, p_ratings::text))
    $f$ $mk$;
  execute $mk$
    create function pg_temp.decide(p_admin uuid, p_sub uuid, p_note text) returns text language sql as $f$
      select pg_temp.run_as(p_admin, format('select public.admin_academy_decide_practical(%L, %L)::text', p_sub, p_note))
    $f$ $mk$;
  execute $mk$
    create function pg_temp.book(p_tutor uuid, p_course text, p_kind text, p_grade text, p_when timestamptz) returns text language sql as $f$
      select pg_temp.run_as(p_tutor, format('select public.book_my_academy_practical(%L, %L, ''mathematics'', ''caps'', %L, %L)::text', p_course, p_kind, p_grade, p_when))
    $f$ $mk$;
  execute $mk$
    create function pg_temp.st(p_sub uuid) returns text language sql as $f$ select status from public.academy_practical_submissions where id = p_sub $f$ $mk$;
  execute $mk$
    create function pg_temp.past(p_sub uuid) returns void language sql as $f$
      update public.academy_practical_submissions set booked_for = now() - interval '1 hour' where id = p_sub and kind = 'live_scenario' $f$ $mk$;
  execute $mk$
    create function pg_temp.try(p_sql text) returns text language plpgsql as $f$
    begin execute p_sql; return 'ok'; exception when others then return split_part(sqlerrm, ':', 1); end $f$ $mk$;
  execute $mk$
    create function pg_temp.grant_reviewer(p_admin uuid, p_type text, p_min text, p_max text) returns void language sql as $f$
      insert into public.academy_reviewer_authorisations (admin_id, reviewer_type, subject_key, curriculum, min_grade, max_grade, competencies, evidence_note, benchmark_passed_at)
      values (p_admin, p_type, 'mathematics', 'caps', p_min, p_max, '{}', 'Made-up authorisation for the test', now())
    $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select u.id, z, 'authenticated', 'authenticated', 'acad.d24.' || u.n || '.' || u.id || '@example.invalid',
         case when u.tutor then jsonb_build_object('role', 'tutor', 'first_name', u.n, 'date_of_birth', adult) else jsonb_build_object('first_name', u.n, 'date_of_birth', adult) end, '{}'::jsonb
    from (values (ad, 'ad', false), (vo, 'vo', false), (sa2, 'sa2', false), (xo, 'xo', false), (r1, 'r1', false), (r2, 'r2', false), (r3, 'r3', false), (r4, 'r4', false),
                 (du, 'du', true), (ta, 'ta', true), (tb, 'tb', true), (tc, 'tc', true), (td, 'td', true), (te, 'te', true), (tf, 'tf', true)) u(id, n, tutor);
  insert into public.admin_profiles (id, first_name, surname, email, admin_role) values
    (ad, 'Ada', 'Admin', 'acad.d24.ad.' || ad || '@example.invalid', 'super_admin'),
    (vo, 'Vic', 'Officer', 'acad.d24.vo.' || vo || '@example.invalid', 'verification_officer'),
    (sa2, 'Sam', 'Second', 'acad.d24.sa2.' || sa2 || '@example.invalid', 'super_admin'),
    (xo, 'Xia', 'Outsider', 'acad.d24.xo.' || xo || '@example.invalid', 'support_agent'),
    (r1, 'Rae', 'One', 'acad.d24.r1.' || r1 || '@example.invalid', 'support_agent'),
    (r2, 'Rob', 'Two', 'acad.d24.r2.' || r2 || '@example.invalid', 'support_agent'),
    (r3, 'Ria', 'Three', 'acad.d24.r3.' || r3 || '@example.invalid', 'support_agent'),
    (r4, 'Ray', 'Four', 'acad.d24.r4.' || r4 || '@example.invalid', 'support_agent'),
    (du, 'Dee', 'Dual', 'acad.d24.du.' || du || '@example.invalid', 'support_agent');
  update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A', is_verified = true where id in (du, ta, tb, tc, td, te, tf);
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('f01', 1)::text));
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('f02', 1)::text));
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''f01'', 1, ''Test Reviewer'', ''test review'')::text');
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''f02'', 1, ''Test Reviewer'', ''test review'')::text');

  -- 0. everything is off, and nothing works while it is off --------------------------------------------------------------------------------------
  r := r || pg_temp.chk('Z0', 'the 1C migration switched nothing on (D30: only the CEO''s two recorded approvals are true)', (select count(*)::text from public.system_settings where setting_key like 'academy\_%' and setting_value = 'true'::jsonb and setting_key not in ('academy_consent_text_approved', 'academy_retention_schedule_approved')), '0');
  r := r || pg_temp.chk('Z1', 'a tutor cannot book while the Academy is off', pg_temp.book(ta, 'f01', 'live_scenario', 'Grade 9', now() + interval '1 day'), 'ERR: academy_not_available');
  r := r || pg_temp.chk('Z2', 'an administrator without a reviewer authorisation is refused the queue', pg_temp.run_as(r1, 'select public.admin_academy_practical_queue()::text'), 'ERR: not allowed');
  r := r || pg_temp.chk('Z3', 'scores are refused without an authorisation', pg_temp.score(r1, gen_random_uuid(), pg_temp.rate_all(4)), 'ERR: not allowed');
  r := r || pg_temp.chk('Z4', 'the tutor list is empty while the Academy is off', pg_temp.run_as(ta, 'select public.my_academy_practicals()::text'), '[]');

  -- 1. the switch cannot go live without three authorised, benchmark-passed reviewers --------------------------------------------------------------
  perform pg_temp.grant_reviewer(r1, 'pedagogical', 'Grade 8', 'Grade 12');
  perform pg_temp.grant_reviewer(r2, 'pedagogical', 'Grade 8', 'Grade 12');
  r := r || pg_temp.chk('G1', 'two reviewers are not enough', pg_temp.try('update public.system_settings set setting_value = ''true''::jsonb where setting_key = ''academy_practical_scoring_live'''), 'academy_practical_scoring_not_ready');
  perform pg_temp.grant_reviewer(r3, 'pedagogical', 'Grade 8', 'Grade 12');
  r := r || pg_temp.chk('Z2b', 'an authorised reviewer sees an empty queue while scoring is off', pg_temp.run_as(r1, 'select public.admin_academy_practical_queue()::text'), '[]');
  r := r || pg_temp.chk('Z3b', 'and scores are refused while scoring is off', pg_temp.score(r1, gen_random_uuid(), pg_temp.rate_all(4)), 'ERR: scoring_not_live');
  r := r || pg_temp.chk('G2', 'three reviewers: ready', public.academy_practical_scoring_readiness() ->> 'ready', 'true');
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_practical_scoring_live';
  r := r || pg_temp.chk('G3', 'the switch is now on', public.academy_switch('academy_practical_scoring_live')::text, 'true');
  perform pg_temp.grant_reviewer(r4, 'academic', 'Grade 8', 'Grade 10');
  perform pg_temp.grant_reviewer(sa2, 'pedagogical', 'Grade 8', 'Grade 12');
  perform pg_temp.grant_reviewer(du, 'pedagogical', 'Grade 8', 'Grade 12');
  update public.academy_standard_values set value = '100' where version = 1 and key = 'practical_double_score_pct';
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_enabled';
  r := r || pg_temp.chk('Z5', 'the standard carries the four new settings', (select count(*)::text from public.academy_standard_values where version = 1 and key in
    ('practical_double_score_pct', 'practical_double_score_first_n', 'practical_disagreement_diff', 'practical_appeal_days')), '4');

  -- 2. booking ----------------------------------------------------------------------------------------------------------------------------------
  perform pg_temp.complete(du, 'f01', 1); perform pg_temp.complete(ta, 'f01', 1); perform pg_temp.complete(tb, 'f01', 1); perform pg_temp.complete(tc, 'f01', 1);
  perform pg_temp.complete(te, 'f01', 1); perform pg_temp.complete(tf, 'f01', 1);
  r := r || pg_temp.chk('B1', 'a tutor who has not completed the course cannot book', pg_temp.book(td, 'f01', 'live_scenario', 'Grade 9', now() + interval '1 day'), 'ERR: course_not_completed');
  perform pg_temp.complete(td, 'f01', 1); perform pg_temp.complete(td, 'f02', 1);
  -- D30 (20261228250000): the CEO's two approvals are now recorded TRUE by the migration, so this test starts from the state it was written for; B2 needs them off
  update public.system_settings set setting_value = 'false'::jsonb where setting_key in ('academy_consent_text_approved', 'academy_retention_schedule_approved');
  r := r || pg_temp.chk('B2', 'a recorded demonstration is refused until both approvals are in', pg_temp.book(ta, 'f01', 'demonstration', 'Grade 9', null), 'ERR: upload_not_open');
  r := r || pg_temp.chk('B3', 'a live scenario needs a future time', pg_temp.book(ta, 'f01', 'live_scenario', 'Grade 9', null), 'ERR: booking_needs_a_future_time');
  r := r || pg_temp.chk('B4', 'only the two kinds exist', pg_temp.book(ta, 'f01', 'exam', 'Grade 9', now() + interval '1 day'), 'ERR: bad_kind');
  s1 := pg_temp.book(ta, 'f01', 'live_scenario', 'Grade 9', now() + interval '1 day');
  r := r || pg_temp.chk('B5', 'a live scenario books: status booked, double scored (sample 100 percent)', pg_temp.st(s1) || ' ' || (select double_scored::text from public.academy_practical_submissions where id = s1), 'booked true');
  r := r || pg_temp.chk('B6', 'one open practical per completion', pg_temp.book(ta, 'f01', 'live_scenario', 'Grade 9', now() + interval '2 day'), 'ERR: practical_already_open');
  update public.academy_standard_values set value = '1' where version = 1 and key = 'reassess_max_booked_per_week';
  s7 := pg_temp.book(td, 'f01', 'live_scenario', 'Grade 9', now() + interval '1 day');
  r := r || pg_temp.chk('B7', 'the weekly booking limit holds (an operational limit only)', pg_temp.book(td, 'f02', 'live_scenario', 'Grade 9', now() + interval '1 day'), 'ERR: weekly_booking_limit');
  update public.academy_standard_values set value = '3' where version = 1 and key = 'reassess_max_booked_per_week';
  r := r || pg_temp.chk('B8', 'someone else cannot withdraw a booking', pg_temp.run_as(tb, format('select public.cancel_my_academy_practical(%L)::text', s1)), 'ERR: cannot_withdraw');
  r := r || pg_temp.chk('B9', 'the tutor withdraws their own booking', pg_temp.run_as(td, format('select public.cancel_my_academy_practical(%L)::text', s7)) || ' ' || pg_temp.st(s7), ' withdrawn');
  s2 := pg_temp.book(tb, 'f01', 'live_scenario', 'Grade 9', now() + interval '1 day');
  s3 := pg_temp.book(te, 'f01', 'live_scenario', 'Grade 9', now() + interval '1 day');
  s4 := pg_temp.book(du, 'f01', 'live_scenario', 'Grade 9', now() + interval '1 day');
  s6 := pg_temp.book(tf, 'f01', 'live_scenario', 'Grade 12', now() + interval '1 day');
  r := r || pg_temp.chk('B10', 'a future live scenario is not yet reviewable', pg_temp.score(r1, s1, pg_temp.rate_all(4)), 'ERR: not_reviewable');

  insert into public.academy_practical_submissions (tutor_id, completion_id, course_code, kind, status, outcome, decided_at, created_at)
  select c.tutor_id, c.id, c.course_code, 'demonstration', 'decided', 'passed', now(), now() - interval '1 day'
    from public.academy_course_completions c where c.tutor_id in (ta, tb) and c.course_code = 'f01';

  -- 3. the recorded demonstration (upload stays off until BOTH approvals) -------------------------------------------------------------------------------
  update public.system_settings set setting_value = 'true'::jsonb where setting_key in ('academy_consent_text_approved', 'academy_retention_schedule_approved');
  s5 := pg_temp.book(tc, 'f01', 'demonstration', 'Grade 9', null);
  r := r || pg_temp.chk('U1', 'with both approvals a demonstration books and waits for its upload', pg_temp.st(s5), 'awaiting_upload');
  r := r || pg_temp.chk('U2', 'a path outside the tutors own folder is refused', pg_temp.run_as(tc, format('select public.register_my_academy_demonstration(%L, %L, ''v1'')::text', s5, ta::text || '/clip.mp4')), 'ERR: bad_path');
  r := r || pg_temp.chk('U3', 'the consent version is required', pg_temp.run_as(tc, format('select public.register_my_academy_demonstration(%L, %L, '' '')::text', s5, tc::text || '/' || s5::text || '-abcd1234.mp4')), 'ERR: consent_needed');
  r := r || pg_temp.chk('U3b', 'a file that is not in the bucket cannot be registered', pg_temp.run_as(tc, format('select public.register_my_academy_demonstration(%L, %L, ''v1'')::text', s5, tc::text || '/' || s5::text || '-abcd1234.mp4')), 'ERR: file_not_uploaded');
  insert into storage.objects (bucket_id, name, metadata) values ('academy-demonstrations', tc::text || '/' || s5::text || '-abcd1234.mp4', '{"size": 1000}'::jsonb);
  r := r || pg_temp.chk('U4', 'another tutor cannot register it', pg_temp.run_as(ta, format('select public.register_my_academy_demonstration(%L, %L, ''v1'')::text', s5, ta::text || '/clip.mp4')), 'ERR: not_found');
  perform pg_temp.run_as(tc, format('select public.register_my_academy_demonstration(%L, %L, ''v1'')::text', s5, tc::text || '/' || s5::text || '-abcd1234.mp4'));
  r := r || pg_temp.chk('U5', 'the tutor registers it: status ready, consent version kept', pg_temp.st(s5) || ' ' || (select consent_version from public.academy_practical_submissions where id = s5), 'ready v1');
  update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'academy_retention_schedule_approved';
  r := r || pg_temp.chk('U6', 'with one approval withdrawn, registering is refused again', pg_temp.run_as(tc, format('select public.register_my_academy_demonstration(%L, %L, ''v1'')::text', s5, tc::text || '/clip2.mp4')), 'ERR: upload_not_open');
  update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'academy_consent_text_approved';

  -- 4. who may score: only inside the scope of the authorisation ---------------------------------------------------------------------------------------
  perform pg_temp.past(s1); perform pg_temp.past(s2); perform pg_temp.past(s3); perform pg_temp.past(s4); perform pg_temp.past(s6);
  q := pg_temp.run_as(r1, 'select public.admin_academy_practical_queue()::text');
  r := r || pg_temp.chk('S1', 'the reviewer queue lists the practicals in scope, as a first review, with no tutor identity',
    (select count(*)::text from jsonb_array_elements(q::jsonb) e where e ->> 'role' = 'first') || ' ' || (position(ta::text in q) = 0)::text, '6 true');
  q := pg_temp.run_as(r4, 'select public.admin_academy_practical_queue()::text');
  r := r || pg_temp.chk('S2', 'the Grade 8 to 10 reviewer does not see the Grade 12 practical', (select count(*)::text from jsonb_array_elements(q::jsonb) e where e ->> 'id' = s6::text), '0');
  r := r || pg_temp.chk('S3', 'a review outside the authorisation is refused (Grade 12)', pg_temp.score(r4, s6, pg_temp.rate_all(4)), 'ERR: outside_authorisation');
  r := r || pg_temp.chk('S4', 'an admin with no authorisation is refused', pg_temp.score(xo, s1, pg_temp.rate_all(4)), 'ERR: not allowed');
  r := r || pg_temp.chk('S5', 'the super administrator without an authorisation is refused too', pg_temp.score(ad, s1, pg_temp.rate_all(4)), 'ERR: not allowed');
  r := r || pg_temp.chk('S6', 'nobody scores their own practical', pg_temp.score(du, s4, pg_temp.rate_all(4)), 'ERR: conflict_of_interest');
  r := r || pg_temp.chk('S7', 'ten ratings are refused', pg_temp.score(r1, s1, pg_temp.rate_all(4) - 0), 'ERR: need_eleven_ratings');
  r := r || pg_temp.chk('S8', 'a rating of 5 is refused', pg_temp.score(r1, s1, pg_temp.rate(array[5, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4])), 'ERR: rating_must_be_0_to_4');
  r := r || pg_temp.chk('S9', 'a half mark is refused', pg_temp.score(r1, s1, jsonb_set(pg_temp.rate_all(4), '{0,rating}', '3.5')), 'ERR: rating_must_be_0_to_4');
  r := r || pg_temp.chk('S10', 'an evidence note is required on every competency', pg_temp.score(r1, s1, jsonb_set(pg_temp.rate_all(4), '{0,note}', '"short"')), 'ERR: evidence_note_needed');
  r := r || pg_temp.chk('S11', 'the same competency twice is refused', pg_temp.score(r1, s1, jsonb_set(pg_temp.rate_all(4), '{1,competency}', '"subject_accuracy"')), 'ERR: bad_competency');
  r := r || pg_temp.chk('S12', 'nothing was stored by the refused attempts', (select count(*)::text from public.academy_practical_reviews where submission_id = s1), '0');

  -- 5. the minimum is 3 in EACH competency, never an average; blind double scoring; the disagreement queue -------------------------------------------------------
  r := r || pg_temp.chk('M1', 'first review: ten 4s and one 2 is stored, and the answer only names the role', pg_temp.score(r1, s1, pg_temp.rate(array[2, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4])), '{"role": "first"}');
  r := r || pg_temp.chk('M2', 'the first review did not meet the minimum although the average is 3.8', (select all_met::text from public.academy_practical_reviews where submission_id = s1 and role = 'first'), 'false');
  r := r || pg_temp.chk('M3', 'the same reviewer cannot score twice', pg_temp.score(r1, s1, pg_temp.rate_all(4)), 'ERR: already_scored');
  q := pg_temp.run_as(r2, 'select public.admin_academy_practical_queue()::text');
  r := r || pg_temp.chk('M4', 'the next reviewer is offered it as the second, blind', (select e ->> 'role' from jsonb_array_elements(q::jsonb) e where e ->> 'id' = s1::text), 'second');
  q := pg_temp.run_as(r1, 'select public.admin_academy_practical_queue()::text');
  r := r || pg_temp.chk('M5', 'the first reviewer is not offered it again', (select count(*)::text from jsonb_array_elements(q::jsonb) e where e ->> 'id' = s1::text), '0');
  r := r || pg_temp.chk('M6', 'a decision cannot be made on one failing review', pg_temp.decide(r3, s1, 'Trying to decide early on one score'), 'ERR: second_review_needed');
  r := r || pg_temp.chk('M7', 'second review, all 4s: stored, the answer says nothing about the first', pg_temp.score(r2, s1, pg_temp.rate_all(4)), '{"role": "second"}');
  r := r || pg_temp.chk('M8', 'the two disagree: the practical goes to the disagreement queue', pg_temp.st(s1), 'disagreement');
  r := r || pg_temp.chk('M9', 'it cannot be decided while the disagreement is open', pg_temp.decide(r3, s1, 'Trying to decide with an open disagreement'), 'ERR: disagreement_open');
  r := r || pg_temp.chk('M10', 'only the super administrator reads both scores', pg_temp.run_as(vo, 'select public.admin_academy_practical_disagreements()::text'), 'ERR: not allowed');
  j := (pg_temp.run_as(sa2, 'select public.admin_academy_practical_disagreements()::text'))::jsonb;
  r := r || pg_temp.chk('M11', 'the super administrator sees both reviews in the disagreement queue', (jsonb_array_length(j) = 1)::text || ' ' || jsonb_array_length(j -> 0 -> 'reviews'), 'true 2');
  r := r || pg_temp.chk('M12', 'whoever read both scores can never score that practical', pg_temp.score(sa2, s1, pg_temp.rate_all(3)), 'ERR: saw_scores');
  q := pg_temp.run_as(sa2, 'select public.admin_academy_practical_queue()::text');
  r := r || pg_temp.chk('M13', 'and it is not in their queue', (select count(*)::text from jsonb_array_elements(q::jsonb) e where e ->> 'id' = s1::text), '0');
  q := pg_temp.run_as(r3, 'select public.admin_academy_practical_queue()::text');
  r := r || pg_temp.chk('M14', 'a reviewer who read nothing is offered the tie-break', (select e ->> 'role' from jsonb_array_elements(q::jsonb) e where e ->> 'id' = s1::text), 'tiebreak');
  r := r || pg_temp.chk('M15', 'the tie-break is stored', pg_temp.score(r3, s1, pg_temp.rate_all(3)), '{"role": "tiebreak"}');
  r := r || pg_temp.chk('M16', 'a fourth review is refused', pg_temp.score(r4, s1, pg_temp.rate_all(4)), 'ERR: review_complete');
  q := pg_temp.run_as(r2, 'select public.admin_academy_practical_to_decide()::text');
  r := r || pg_temp.chk('Q1', 'the practical with all its reviews is offered for a decision, showing no scores', (select count(*)::text from jsonb_array_elements(q::jsonb) e where e ->> 'id' = s1::text and e ->> 'reviews' = '3') || ' ' || (position('rating' in q) = 0)::text, '1 true');
  r := r || pg_temp.chk('M17', 'a note on the decision is required', pg_temp.decide(r2, s1, 'short'), 'ERR: note_needed');
  r := r || pg_temp.chk('M18', 'an unauthorised admin cannot decide', pg_temp.decide(xo, s1, 'Trying to decide without an authorisation'), 'ERR: not allowed');
  r := r || pg_temp.chk('M19', 'the decision follows the tie-break, no average', pg_temp.decide(r2, s1, 'Tie-break reviewed, decision recorded'), '{"basis": "tiebreak", "outcome": "passed", "weak_competencies": []}');
  r := r || pg_temp.chk('M20', 'the ratings of record are the tie-breakers (all 3)', (select count(*)::text from public.academy_practical_decisions d, jsonb_each_text(d.ratings) t(k, val) where d.submission_id = s1 and val = '3'), '11');
  r := r || pg_temp.chk('M21', 'practical_passed_at is set on the completion by the decision', (select (practical_passed_at is not null)::text from public.academy_course_completions where tutor_id = ta and course_code = 'f01'), 'true');
  r := r || pg_temp.chk('M22', 'the event list carries the booking and the pass', (select count(*)::text from public.academy_events where tutor_id = ta and event in ('assessment_booked', 'assessment_passed')), '2');
  r := r || pg_temp.chk('M23', 'a decided practical cannot be decided again', pg_temp.decide(r2, s1, 'Trying to decide a second time over'), 'ERR: not_ready_to_decide');
  r := r || pg_temp.chk('M24', 'a recorded score cannot be changed', pg_temp.try('update public.academy_practical_scores set rating = 0'), 'append_only');

  -- two reviewers who agree on a fail: not yet, naming the competency; never an average ------------------------------------------------------------------
  perform pg_temp.score(r1, s2, pg_temp.rate(array[2, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4]));
  perform pg_temp.score(r2, s2, pg_temp.rate(array[2, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4]));
  r := r || pg_temp.chk('N1', 'both failed the same competency: no disagreement', pg_temp.st(s2), 'in_review');
  r := r || pg_temp.chk('N2', 'not yet, with the weak competency named', pg_temp.decide(r3, s2, 'Two reviews agree on the weak competency'), '{"basis": "two_reviews_agree", "outcome": "not_yet", "weak_competencies": ["subject_accuracy"]}');
  r := r || pg_temp.chk('N3', 'the completion has no practical pass', (select (practical_passed_at is null)::text from public.academy_course_completions where tutor_id = tb and course_code = 'f01'), 'true');
  r := r || pg_temp.chk('N4', 'the event list carries the fail', (select count(*)::text from public.academy_events where tutor_id = tb and event = 'assessment_failed'), '1');
  -- two reviewers who agree (4 and 3 differ by one): the lower is the rating of record
  perform pg_temp.score(r1, s3, pg_temp.rate_all(4));
  perform pg_temp.score(r2, s3, pg_temp.rate_all(3));
  r := r || pg_temp.chk('N5', 'a gap of one point is not a disagreement; the lower rating stands', pg_temp.decide(r3, s3, 'Two reviews agree, lower rating of record'), '{"basis": "two_reviews_agree", "outcome": "passed", "weak_competencies": []}');
  r := r || pg_temp.chk('N5b', 'a live scenario alone does not pass the practical: the recorded demonstration is required', (select (practical_passed_at is null)::text from public.academy_course_completions where tutor_id = te and course_code = 'f01'), 'true');
  r := r || pg_temp.chk('N6', 'ratings of record are all 3', (select count(*)::text from public.academy_practical_decisions d, jsonb_each_text(d.ratings) t(k, val) where d.submission_id = s3 and val = '3'), '11');
  -- the demonstration (tc): both fail on explanation
  perform pg_temp.score(r1, s5, pg_temp.rate(array[4, 2, 4, 4, 4, 4, 4, 4, 4, 4, 4]));
  perform pg_temp.score(r2, s5, pg_temp.rate(array[4, 2, 4, 4, 4, 4, 4, 4, 4, 4, 4]));
  r := r || pg_temp.chk('N7', 'a recorded demonstration scores the same way', pg_temp.decide(r2, s5, 'Two reviews agree on the weak competency'), '{"basis": "two_reviews_agree", "outcome": "not_yet", "weak_competencies": ["explanation"]}');

  -- 6. the tutor sees outcome and weak competencies, never a reviewer or a note ---------------------------------------------------------------------------
  q := pg_temp.run_as(tb, 'select public.my_academy_practicals()::text');
  r := r || pg_temp.chk('T1', 'the tutor sees not yet, the weak competency, and that an appeal is open to them', (q::jsonb -> 0 ->> 'outcome') || ' ' || (q::jsonb -> 0 -> 'weak_competencies' ->> 0) || ' ' || (q::jsonb -> 0 ->> 'can_appeal'), 'not_yet subject_accuracy true');
  r := r || pg_temp.chk('T2', 'no reviewer, note or other tutor appears in what the tutor sees', (position('Evidence for this' in q) = 0 and position(r1::text in q) = 0 and position(r2::text in q) = 0 and position(ta::text in q) = 0)::text, 'true');
  r := r || pg_temp.chk('T3', 'a tutor sees only their own practicals', (select count(*)::text from jsonb_array_elements(pg_temp.run_as(ta, 'select public.my_academy_practicals()::text')::jsonb) e where e ->> 'id' = s2::text), '0');

  -- 7. appeals: to a reviewer who took no part ---------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('A1', 'a passed practical cannot be appealed', pg_temp.run_as(ta, format('select public.appeal_my_academy_practical(%L, %L)::text', s1, 'I would like this looked at again, please.')), 'ERR: nothing_to_appeal');
  r := r || pg_temp.chk('A2', 'a reason of at least twenty characters is needed', pg_temp.run_as(tb, format('select public.appeal_my_academy_practical(%L, ''too short'')::text', s2)), 'ERR: reason_needed');
  r := r || pg_temp.chk('A3', 'another tutor cannot appeal it', pg_temp.run_as(ta, format('select public.appeal_my_academy_practical(%L, %L)::text', s2, 'I would like this looked at again, please.')), 'ERR: not_found');
  update public.academy_practical_submissions set decided_at = now() - interval '40 days' where id = s5;
  r := r || pg_temp.chk('A4', 'the appeal window closes', pg_temp.run_as(tc, format('select public.appeal_my_academy_practical(%L, %L)::text', s5, 'I would like this looked at again, please.')), 'ERR: appeal_window_closed');
  update public.academy_practical_submissions set decided_at = now() where id = s5;
  ap1 := (pg_temp.run_as(tb, format('select public.appeal_my_academy_practical(%L, %L)::text', s2, 'I believe the subject accuracy mark does not reflect my answer.')))::uuid;
  ap2 := (pg_temp.run_as(tc, format('select public.appeal_my_academy_practical(%L, %L)::text', s5, 'I believe the explanation mark does not reflect my answer.')))::uuid;
  r := r || pg_temp.chk('A5', 'one appeal each', pg_temp.run_as(tb, format('select public.appeal_my_academy_practical(%L, %L)::text', s2, 'I would like this looked at again, please.')), 'ERR: already_appealed');
  q := pg_temp.run_as(r1, 'select public.admin_academy_appeal_queue()::text');
  r := r || pg_temp.chk('A6', 'a reviewer who scored does not see the appeal', (select count(*)::text from jsonb_array_elements(q::jsonb) e where e ->> 'appeal_id' = ap1::text), '0');
  q := pg_temp.run_as(r3, 'select public.admin_academy_appeal_queue()::text');
  q := pg_temp.run_as(r4, 'select public.admin_academy_appeal_queue()::text');
  r := r || pg_temp.chk('A6b', 'before anyone claims it, the unclaimed appeal is offered with scored false', (select e ->> 'scored' from jsonb_array_elements(q::jsonb) e where e ->> 'appeal_id' = ap1::text), 'false');
  q := pg_temp.run_as(r3, 'select public.admin_academy_appeal_queue()::text');
  r := r || pg_temp.chk('A7', 'the reviewer who decided it does not see it, but sees the other one', (select count(*)::text from jsonb_array_elements(q::jsonb) e where e ->> 'appeal_id' = ap1::text) || ' '
    || (select count(*)::text from jsonb_array_elements(q::jsonb) e where e ->> 'appeal_id' = ap2::text), '0 1');
  r := r || pg_temp.chk('A8', 'a reviewer who scored cannot claim it', pg_temp.run_as(r1, format('select public.admin_academy_claim_appeal(%L)::text', ap1)), 'ERR: took_part');
  r := r || pg_temp.chk('A9', 'the reviewer who decided it cannot claim it', pg_temp.run_as(r3, format('select public.admin_academy_claim_appeal(%L)::text', ap1)), 'ERR: took_part');
  r := r || pg_temp.chk('A10', 'an unauthorised admin cannot claim it', pg_temp.run_as(xo, format('select public.admin_academy_claim_appeal(%L)::text', ap1)), 'ERR: not allowed');
  perform pg_temp.run_as(r4, format('select public.admin_academy_claim_appeal(%L)::text', ap1));
  r := r || pg_temp.chk('A11', 'a reviewer who took no part claims it', (select status from public.academy_practical_appeals where id = ap1), 'claimed');
  r := r || pg_temp.chk('A12', 'it cannot be claimed twice', pg_temp.run_as(r4, format('select public.admin_academy_claim_appeal(%L)::text', ap1)), 'ERR: appeal_not_open');
  r := r || pg_temp.chk('A13', 'no decision before the appeal reviewer has scored', pg_temp.run_as(r4, format('select public.admin_academy_decide_appeal(%L, %L)::text', ap1, 'Deciding before scoring the practical')), 'ERR: score_first');
  r := r || pg_temp.chk('A14', 'the appeal review is a fresh review (role appeal)', pg_temp.score(r4, s2, pg_temp.rate_all(4)), '{"role": "appeal"}');
  r := r || pg_temp.chk('A15', 'only the claiming reviewer decides it', pg_temp.run_as(r2, format('select public.admin_academy_decide_appeal(%L, %L)::text', ap1, 'Deciding an appeal I did not claim')), 'ERR: not_your_appeal');
  r := r || pg_temp.chk('A16', 'upheld: the practical is passed', pg_temp.run_as(r4, format('select public.admin_academy_decide_appeal(%L, %L)::text', ap1, 'Fresh scoring met the minimum everywhere')), '{"outcome": "upheld"}');
  r := r || pg_temp.chk('A17', 'practical_passed_at is set by the appeal decision; both decisions are kept', (select (practical_passed_at is not null)::text from public.academy_course_completions where tutor_id = tb and course_code = 'f01')
    || ' ' || (select count(*)::text from public.academy_practical_decisions where submission_id = s2), 'true 2');
  r := r || pg_temp.chk('A18', 'the tutor sees the upheld appeal', (pg_temp.run_as(tb, 'select public.my_academy_practicals()::text')::jsonb -> 0 -> 'appeal' ->> 'outcome') || ' ' || (pg_temp.run_as(tb, 'select public.my_academy_practicals()::text')::jsonb -> 0 ->> 'outcome'), 'upheld passed');
  -- dismissed: the not-yet stands
  perform pg_temp.run_as(r3, format('select public.admin_academy_claim_appeal(%L)::text', ap2));
  perform pg_temp.score(r3, s5, pg_temp.rate(array[4, 2, 4, 4, 4, 4, 4, 4, 4, 4, 4]));
  r := r || pg_temp.chk('A19', 'dismissed: fresh scoring still below the minimum', pg_temp.run_as(r3, format('select public.admin_academy_decide_appeal(%L, %L)::text', ap2, 'Fresh scoring did not meet the minimum')), '{"outcome": "dismissed"}');
  r := r || pg_temp.chk('A20', 'the not-yet stands and no pass was recorded', (select outcome from public.academy_practical_submissions where id = s5) || ' ' || (select (practical_passed_at is null)::text from public.academy_course_completions where tutor_id = tc and course_code = 'f01'), 'not_yet true');

  -- 8. the sample rule and the second review ---------------------------------------------------------------------------------------------------------------
  update public.academy_standard_values set value = '0' where version = 1 and key in ('practical_double_score_pct', 'practical_double_score_first_n');
  s8 := pg_temp.book(td, 'f01', 'live_scenario', 'Grade 9', now() + interval '1 day');
  s10 := pg_temp.book(tc, 'f01', 'live_scenario', 'Grade 9', now() + interval '1 day');
  update public.academy_standard_values set value = '100' where version = 1 and key = 'practical_double_score_pct';
  s9 := pg_temp.book(td, 'f02', 'live_scenario', 'Grade 9', now() + interval '1 day');
  r := r || pg_temp.chk('D1', 'with the sample at 0 percent and no first-N the practical is scored once; at 100 percent it is double scored',
    (select double_scored::text from public.academy_practical_submissions where id = s8) || ' ' || (select double_scored::text from public.academy_practical_submissions where id = s9), 'false true');
  perform pg_temp.past(s8); perform pg_temp.past(s9); perform pg_temp.past(s10);
  perform pg_temp.score(r1, s8, pg_temp.rate_all(4));
  r := r || pg_temp.chk('D2', 'a single passing review on a practical that is not double scored needs no second', pg_temp.score(r2, s8, pg_temp.rate_all(4)), 'ERR: second_review_not_needed');
  q := pg_temp.run_as(r2, 'select public.admin_academy_practical_to_decide()::text');
  r := r || pg_temp.chk('Q2', 'one passing review on a practical outside the sample is offered for decision', (select count(*)::text from jsonb_array_elements(q::jsonb) e where e ->> 'id' = s8::text), '1');
  r := r || pg_temp.chk('D3', 'and it is decided on that one review', pg_temp.decide(r2, s8, 'One review, all met, not in the sample'), '{"basis": "single_review", "outcome": "passed", "weak_competencies": []}');
  perform pg_temp.score(r1, s9, pg_temp.rate_all(4));
  q := pg_temp.run_as(r2, 'select public.admin_academy_practical_to_decide()::text');
  r := r || pg_temp.chk('Q3', 'a single review on a double-scored practical is not offered for decision', (select count(*)::text from jsonb_array_elements(q::jsonb) e where e ->> 'id' = s9::text), '0');
  r := r || pg_temp.chk('D4', 'a practical in the sample cannot be decided on one review', pg_temp.decide(r2, s9, 'Trying to decide on a single review'), 'ERR: second_review_needed');
  perform pg_temp.score(r1, s10, pg_temp.rate(array[4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 2]));
  r := r || pg_temp.chk('D5', 'a first review below the minimum always gets a second, even outside the sample', pg_temp.score(r2, s10, pg_temp.rate(array[4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 2])), '{"role": "second"}');

  -- 9. practical_passed_at is written in ONE place ------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('O1', 'only academy_practical_record_pass writes practical_passed_at', (select string_agg(p.proname, ',' order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.prosrc ~* 'set\s+practical_passed_at'), 'academy_practical_record_pass');
  r := r || pg_temp.chk('O2', 'and only the two decision functions call it', (select string_agg(p.proname, ',' order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.prosrc like '%academy_practical_record_pass(%' and p.proname <> 'academy_practical_record_pass'), 'admin_academy_decide_appeal,admin_academy_decide_practical');

  -- 10. privacy ------------------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('P1', 'anon cannot book', pg_temp.run_anon('select public.book_my_academy_practical(''f01'', ''live_scenario'', null, null, null, now())::text'), 'ERR: permission denied for function book_my_academy_practical');
  r := r || pg_temp.chk('P2', 'anon cannot score', pg_temp.run_anon('select public.admin_academy_submit_practical_scores(gen_random_uuid(), ''[]''::jsonb)::text'), 'ERR: permission denied for function admin_academy_submit_practical_scores');
  r := r || pg_temp.chk('P3', 'a tutor cannot use the reviewer queue', pg_temp.run_as(ta, 'select public.admin_academy_practical_queue()::text'), 'ERR: not allowed');
  r := r || pg_temp.chk('P4', 'a tutor cannot score', pg_temp.score(ta, s9, pg_temp.rate_all(4)), 'ERR: not allowed');
  r := r || pg_temp.chk('P5', 'a non-admin cannot read the overview', pg_temp.run_as(tb, 'select public.admin_academy_practical_overview()::text'), 'ERR: not allowed');
  r := r || pg_temp.chk('P6', 'the helpers are internal', pg_temp.run_as(r1, format('select public.academy_practical_ratings(%L)::text', gen_random_uuid())), 'ERR: permission denied for function academy_practical_ratings');
  r := r || pg_temp.chk('P7', 'the tables cannot be read directly', pg_temp.run_as(r1, 'select count(*)::text from public.academy_practical_scores'), 'ERR: permission denied for table academy_practical_scores');
  r := r || pg_temp.chk('P8', 'a tutor cannot read the tables either', pg_temp.run_as(ta, 'select count(*)::text from public.academy_practical_submissions'), 'ERR: permission denied for table academy_practical_submissions');
  j := (pg_temp.run_as(vo, 'select public.admin_academy_practical_overview()::text'))::jsonb;
  r := r || pg_temp.chk('P9', 'the overview counts, and names nobody', (j -> 'by_status' ->> 'decided') || ' ' || (position(ta::text in j::text) = 0)::text, '7 true');

  nlines := (length(r) - length(replace(r, E'\n', '')));
  nfail := (length(r) - length(replace(r, 'FAIL', ''))) / 4;
  perform set_config('test.report', E'ACADEMY PRACTICAL SCORING PROOF\n' || r || nlines || ' lines, ' || nfail || ' FAIL' || E'\n', true);
end $$;
