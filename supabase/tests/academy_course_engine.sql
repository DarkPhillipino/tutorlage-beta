-- Rolled-back test of 20261228110000_academy_course_engine.sql (Tutorlage Academy, phase 1B). Made-up people and made-up course content, undone with everything else.
-- The runner executes 20261228100000 (foundations), then 20261228110000 (engine), then this file; every line ends "ok" or "FAIL (want ...)".
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  ad uuid := gen_random_uuid(); rv uuid := gen_random_uuid();
  t1 uuid := gen_random_uuid(); t2 uuid := gen_random_uuid(); t3 uuid := gen_random_uuid();
  j jsonb; v text; att uuid; u1 uuid; u2 uuid; rev uuid; nfail int; nlines int;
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
        return coalesce(v, 'null');
      exception when others then
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return 'ERR: ' || split_part(sqlerrm, ':', 1);
      end;
    end $f$ $mk$;
  -- made-up course: 2 units, forms A and B of 10 items (5 objectives, 2 each, the first item critical), 3 delayed items, 10 readiness items (2 per objective), 5 cards
  execute $mk$
    create function pg_temp.payload(p_code text, p_ver int, p_out boolean, p_sg boolean) returns jsonb language sql as $f$
      select jsonb_build_object('course_code', p_code, 'version', p_ver, 'title', 'Test course ' || p_code, 'minutes', 60, 'can_test_out', p_out, 'requires_safeguarding', p_sg,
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
  -- the position (0-based) of the right option, or of a wrong one, for every question of an attempt, so the test can answer without seeing the answers as a tutor
  execute $mk$
    create function pg_temp.ans(p_attempt uuid, p_wrong text[]) returns integer[] language sql as $f$
      select array_agg(case when q.code = any(p_wrong)
                 then (select (o.ord - 1)::int from jsonb_array_elements_text(i.value -> 'order') with ordinality o(v, ord) where o.v <> '1' limit 1)
                 else (select (o.ord - 1)::int from jsonb_array_elements_text(i.value -> 'order') with ordinality o(v, ord) where o.v = '1') end order by i.ord)
        from public.academy_course_attempts a
        cross join lateral jsonb_array_elements(a.items) with ordinality i(value, ord)
        join public.academy_course_items q on q.id = (i.value ->> 'q')::uuid
       where a.id = p_attempt
    $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (ad, z, 'authenticated', 'authenticated', 'acad.ce.ad.' || ad || '@example.invalid', jsonb_build_object('first_name', 'Ada', 'date_of_birth', adult), '{}'),
    (rv, z, 'authenticated', 'authenticated', 'acad.ce.rv.' || rv || '@example.invalid', jsonb_build_object('first_name', 'Rev', 'date_of_birth', adult), '{}'),
    (t1, z, 'authenticated', 'authenticated', 'acad.ce.t1.' || t1 || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tia', 'date_of_birth', adult), '{}'),
    (t2, z, 'authenticated', 'authenticated', 'acad.ce.t2.' || t2 || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tom', 'date_of_birth', adult), '{}'),
    (t3, z, 'authenticated', 'authenticated', 'acad.ce.t3.' || t3 || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tess', 'date_of_birth', adult), '{}');
  insert into public.admin_profiles (id, first_name, surname, email, admin_role) values
    (ad, 'Ada', 'Admin', 'acad.ce.ad.' || ad || '@example.invalid', 'super_admin'),
    (rv, 'Rev', 'Viewer', 'acad.ce.rv.' || rv || '@example.invalid', 'support_agent');

  -- 1. loading and approving content ------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('K1', 'a non-super admin cannot load content', pg_temp.run_as(rv, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('f01', 1, true, false)::text)), 'ERR: not allowed');
  r := r || pg_temp.chk('K2', 'a tutor cannot load content', pg_temp.run_as(t1, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('f01', 1, true, false)::text)), 'ERR: not allowed');
  j := (pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('f01', 1, true, false)::text)))::jsonb;
  r := r || pg_temp.chk('K3', 'a super admin loads a DRAFT: units, items, cards', (j ->> 'status') || ' ' || (j ->> 'units') || ' ' || (j ->> 'items') || ' ' || (j ->> 'remediation'), 'DRAFT 2 33 5');
  r := r || pg_temp.chk('K4', 'a complete draft has no problems', (select count(*)::text from unnest(public.academy_course_problems('f01', 1))), '0');
  -- an incomplete draft: form B misses one item of objective o2
  j := (pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text',
          (pg_temp.payload('f02', 1, true, false) #- '{items,13}')::text)))::jsonb;
  r := r || pg_temp.chk('K5', 'forms that do not match are reported', (select string_agg(p, ' | ') from unnest(public.academy_course_problems('f02', 1)) p where p like 'forms not equivalent%' or p like 'form B has%'),
                        'form B has 9 items, needs at least 10 | forms not equivalent on o2 (A has 2 items/0 critical, B has 1/0)');
  delete from public.academy_course_items where course_code = 'f02' and form = 'R' and objective = 'o2';
  r := r || pg_temp.chk('K5b', 'a draft with no readiness items for an objective is reported', (select count(*)::text from unnest(public.academy_course_problems('f02', 1)) p where p = 'readiness form R needs at least 2 items for o2'), '1');
  r := r || pg_temp.chk('K6', 'and an incomplete draft cannot be approved', pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''f02'', 1, ''Test Reviewer'', ''test review'')::text'), 'ERR: course_incomplete');
  r := r || pg_temp.chk('K7', 'a non-super admin cannot approve', pg_temp.run_as(rv, 'select public.admin_academy_approve_course(''f01'', 1, ''Test Reviewer'', ''test review'')::text'), 'ERR: not allowed');
  r := r || pg_temp.chk('K8', 'approval needs the reviewer''s name', pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''f01'', 1, '''', ''x'')::text'), 'ERR: invalid_field');

  -- 2. switched off: nothing shows, nothing starts ------------------------------------------------------------------------------------------
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''f01'', 1, ''Test Reviewer'', ''test review'')::text');
  r := r || pg_temp.chk('K9', 'f01 is approved', (select status from public.academy_course_versions where course_code = 'f01' and version = 1), 'APPROVED');
  r := r || pg_temp.chk('K10', 'with the Academy off a tutor sees nothing', (pg_temp.run_as(t1, 'select public.my_academy_courses()::text'))::jsonb ->> 'available', 'false');
  r := r || pg_temp.chk('K11', 'and cannot start', pg_temp.run_as(t1, 'select public.start_my_academy_assessment(''f01'')::text'), 'ERR: academy_not_available');
  v := 'ok';
  begin
    update public.academy_course_items set question = 'changed' where course_code = 'f01' and code = 'f01-A-01';
    v := 'EDITED';
  exception when others then v := split_part(sqlerrm, ':', 1);
  end;
  r := r || pg_temp.chk('K12', 'approved content cannot be edited', v, 'course_locked');
  r := r || pg_temp.chk('K13', 'nor replaced by a second load', pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('f01', 1, true, false)::text)), 'ERR: course_locked');

  -- 3. the course route: units, a fail on a critical item, readiness, the other form ----------------------------------------------------------
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_enabled';
  j := (pg_temp.run_as(t1, 'select public.my_academy_courses()::text'))::jsonb;
  r := r || pg_temp.chk('K14', 'switched on, the tutor sees one approved course with 0 of 2 units done', (j ->> 'available') || ' ' || jsonb_array_length(j -> 'courses') || ' ' || (j -> 'courses' -> 0 ->> 'units_done'), 'true 1 0');
  r := r || pg_temp.chk('K15', 'the course is not started before its units are done', pg_temp.run_as(t1, 'select public.start_my_academy_assessment(''f01'')::text'), 'ERR: units_not_finished');
  select id into u1 from public.academy_course_units where course_code = 'f01' and sequence = 1;
  select id into u2 from public.academy_course_units where course_code = 'f01' and sequence = 2;
  perform pg_temp.run_as(t1, format('select public.complete_my_academy_unit(%L)::text', u1));
  perform pg_temp.run_as(t1, format('select public.complete_my_academy_unit(%L)::text', u2));
  r := r || pg_temp.chk('K16', 'finishing a unit moves the tutor to in_training and logs the start once',
                        (select stage from public.tutor_teaching_stage where tutor_id = t1) || ' ' || (select count(*) from public.academy_events where tutor_id = t1 and event = 'foundations_started'), 'in_training 1');
  j := (pg_temp.run_as(t1, 'select public.start_my_academy_assessment(''f01'')::text'))::jsonb;
  att := (j ->> 'attempt_id')::uuid;
  r := r || pg_temp.chk('K17', 'the first attempt is form A with 10 questions', (select form from public.academy_course_attempts where id = att) || ' ' || jsonb_array_length(j -> 'questions'), 'A 10');
  r := r || pg_temp.chk('K18', 'the questions carry no answer, no critical flag, no objective', (j::text like '%"critical"%' or j::text like '%"objective"%')::text, 'false');
  r := r || pg_temp.chk('K19', 'starting again returns the same open attempt', ((pg_temp.run_as(t1, 'select public.start_my_academy_assessment(''f01'')::text'))::jsonb ->> 'attempt_id')::text, att::text);
  -- 8 of 10 right is 80 percent, but the critical item o1 is wrong: it fails
  j := (pg_temp.run_as(t1, format('select public.submit_my_academy_assessment(%L, %L::integer[])::text', att, pg_temp.ans(att, array['f01-A-01', 'f01-A-02']))))::jsonb;
  r := r || pg_temp.chk('K20', '8 of 10 with a critical item wrong fails, and names the weak objective', (j ->> 'passed') || ' ' || (j ->> 'score') || ' ' || (j ->> 'critical_passed') || ' ' || (j -> 'failed_objectives' ->> 0), 'false 8 false o1');
  r := r || pg_temp.chk('K21', 'help used is recorded on every answer', (select count(*) filter (where x ->> 'help' = 'independent')::text from public.academy_course_attempts a, jsonb_array_elements(a.answers) x where a.id = att), '10');
  r := r || pg_temp.chk('K22', 'no new attempt until readiness is shown (and no waiting period)', pg_temp.run_as(t1, 'select public.start_my_academy_assessment(''f01'')::text'), 'ERR: readiness_first');
  j := (pg_temp.run_as(t1, 'select public.my_academy_course(''f01'')::text'))::jsonb;
  r := r || pg_temp.chk('K23', 'the tutor sees only the card for the weak objective', (j ->> 'needs_readiness') || ' ' || jsonb_array_length(j -> 'remediation') || ' ' || (j -> 'remediation' -> 0 ->> 'objective'), 'true 1 o1');
  j := (pg_temp.run_as(t1, 'select public.start_my_academy_readiness(''f01'')::text'))::jsonb;
  att := (j ->> 'attempt_id')::uuid;
  r := r || pg_temp.chk('K24', 'readiness is fresh items on the weak objective only (2 here)', jsonb_array_length(j -> 'questions')::text, '2');
  j := (pg_temp.run_as(t1, format('select public.submit_my_academy_assessment(%L, %L::integer[])::text', att, pg_temp.ans(att, array[]::text[]))))::jsonb;
  r := r || pg_temp.chk('K25', 'all right on the weak objective shows readiness', (j ->> 'route') || ' ' || (j ->> 'passed'), 'readiness true');
  r := r || pg_temp.chk('K26', 'remediation and readiness were logged', (select count(*) from public.academy_events where tutor_id = t1 and event = 'remediation_started') || ' ' ||
                        (select count(*) from public.academy_events where tutor_id = t1 and event = 'readiness_shown'), '1 1');
  j := (pg_temp.run_as(t1, 'select public.start_my_academy_assessment(''f01'')::text'))::jsonb;
  att := (j ->> 'attempt_id')::uuid;
  r := r || pg_temp.chk('K27', 'the next attempt is the OTHER equivalent form (B)', (select form from public.academy_course_attempts where id = att), 'B');
  j := (pg_temp.run_as(t1, format('select public.submit_my_academy_assessment(%L, %L::integer[])::text', att, pg_temp.ans(att, array[]::text[]))))::jsonb;
  r := r || pg_temp.chk('K28', 'form B all right passes', (j ->> 'passed') || ' ' || (j ->> 'score') || '/' || (j ->> 'total'), 'true 10/10');
  r := r || pg_temp.chk('K29', 'a pass books the delayed reviews for days 2, 7 and 30', (select string_agg(due_day::text, ',' order by due_day) from public.academy_delayed_reviews where tutor_id = t1), '2,7,30');
  j := (pg_temp.run_as(t1, 'select public.my_academy_course(''f01'')::text'))::jsonb;
  r := r || pg_temp.chk('K30', 'knowledge passed is NOT done: the practical task is still needed', (j ->> 'knowledge_passed') || ' ' || (j ->> 'practical_passed') || ' ' || (j ->> 'done'), 'true false false');
  r := r || pg_temp.chk('K31', 'a passed course cannot be started again', pg_temp.run_as(t1, 'select public.start_my_academy_assessment(''f01'')::text'), 'ERR: already_passed');
  r := r || pg_temp.chk('K32', 'a quiz score is learning data: nothing is written to the evidence table', (select count(*) from public.academy_evidence where tutor_id = t1)::text, '0');

  -- 4. the practical task scored (phase 1C will write this), and the foundations stage ------------------------------------------------------
  update public.academy_course_completions set practical_passed_at = now(), practical_note = 'scored 3 or more by a reviewer (test)' where tutor_id = t1 and course_code = 'f01';
  r := r || pg_temp.chk('K33', 'with the practical scored 3 or more, the course is done', public.academy_course_done(t1, 'f01')::text, 'true');
  r := r || pg_temp.chk('K34', 'but Foundations are not done while other required courses are not', public.academy_refresh_foundations(t1)::text || ' ' || (select stage from public.tutor_teaching_stage where tutor_id = t1), 'false in_training');
  -- shrink the requirement to f01 only (a setting), as a test of the stage change
  update public.academy_standard_values set value = '["f01"]'::jsonb where key = 'foundations_courses';
  v := public.academy_refresh_foundations(t1)::text;
  r := r || pg_temp.chk('K35', 'once every required course is done the stage becomes foundations_completed, once', v || ' ' ||
                        (select stage from public.tutor_teaching_stage where tutor_id = t1) || ' ' || (select count(*) from public.academy_events where tutor_id = t1 and event = 'foundations_completed'), 'true foundations_completed 1');
  update public.academy_standard_values set value = '["f01","f02","f03","f04","f05","f06"]'::jsonb where key = 'foundations_courses';

  -- 5. delayed review: parallel items, never takes a pass away ---------------------------------------------------------------------------
  select id into rev from public.academy_delayed_reviews where tutor_id = t1 and due_day = 2;
  r := r || pg_temp.chk('K36', 'a review is not offered before it is due', pg_temp.run_as(t1, format('select public.start_my_academy_review(%L)::text', rev)), 'ERR: review_not_due');
  update public.academy_delayed_reviews set due_at = now() - interval '1 hour' where id = rev;
  j := (pg_temp.run_as(t1, format('select public.start_my_academy_review(%L)::text', rev)))::jsonb;
  att := (j ->> 'attempt_id')::uuid;
  r := r || pg_temp.chk('K37', 'a review is 3 parallel items', jsonb_array_length(j -> 'questions')::text, '3');
  -- all three wrong: recorded, and it never takes a pass away
  j := (pg_temp.run_as(t1, format('select public.submit_my_academy_assessment(%L, %L::integer[])::text', att, pg_temp.ans(att, array['f01-D-01', 'f01-D-02', 'f01-D-03']))))::jsonb;
  r := r || pg_temp.chk('K38', 'a review with every answer wrong is recorded and takes nothing away',
                        (j ->> 'score') || ' ' || (select score || '/' || total from public.academy_delayed_reviews where id = rev) || ' ' ||
                        (select count(*) from public.academy_course_completions where tutor_id = t1 and course_code = 'f01'), '0 0/3 1');

  -- 6. test-out: no units, the same check -----------------------------------------------------------------------------------------------
  j := (pg_temp.run_as(t2, 'select public.start_my_academy_assessment(''f01'', ''test_out'')::text'))::jsonb;
  att := (j ->> 'attempt_id')::uuid;
  r := r || pg_temp.chk('K39', 'test-out needs no units', (select route || ' ' || form from public.academy_course_attempts where id = att), 'test_out A');
  r := r || pg_temp.chk('K40', 'an answer list of the wrong length is refused', pg_temp.run_as(t2, format('select public.submit_my_academy_assessment(%L, array[0,1]::integer[])::text', att)), 'ERR: answer_every_question');
  j := (pg_temp.run_as(t2, format('select public.submit_my_academy_assessment(%L, %L::integer[])::text', att, pg_temp.ans(att, array[]::text[]))))::jsonb;
  r := r || pg_temp.chk('K41', 'passing by test-out is recorded as test-out', (j ->> 'passed') || ' ' || (select route from public.academy_course_completions where tutor_id = t2 and course_code = 'f01'), 'true test_out');

  -- 7. the compulsory course (f06) and the operational limit ----------------------------------------------------------------------------
  r := r || pg_temp.chk('K42', 'f06 cannot be loaded as something a tutor may test out of',
                        (position('academy_course_f06_compulsory' in pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('f06', 1, true, true)::text))) > 0)::text, 'true');
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('f06', 1, false, true)::text));
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''f06'', 1, ''Test Reviewer'', ''test review'')::text');
  r := r || pg_temp.chk('K43', 'a tutor cannot test out of f06', pg_temp.run_as(t3, 'select public.start_my_academy_assessment(''f06'', ''test_out'')::text'), 'ERR: test_out_not_allowed');
  update public.academy_standard_values set value = '0'::jsonb where key = 'knowledge_attempts_per_day';
  r := r || pg_temp.chk('K44', 'the daily attempt limit is a setting', pg_temp.run_as(t3, 'select public.start_my_academy_assessment(''f01'', ''test_out'')::text'), 'ERR: daily_limit');
  update public.academy_standard_values set value = '6'::jsonb where key = 'knowledge_attempts_per_day';
  declare shim boolean := false;
  begin
    if to_regprocedure('public.safeguarding_course_done(uuid)') is null then
      execute 'create function public.safeguarding_course_done(p_tutor uuid) returns boolean language sql as $s$ select false $s$';
      shim := true;
    end if;
    -- t3 completes f06 Part 2 and has the practical scored, but the safeguarding course (Part 1) is not done
    for u1 in select id from public.academy_course_units where course_code = 'f06' loop
      perform pg_temp.run_as(t3, format('select public.complete_my_academy_unit(%L)::text', u1));
    end loop;
    j := (pg_temp.run_as(t3, 'select public.start_my_academy_assessment(''f06'')::text'))::jsonb;
    att := (j ->> 'attempt_id')::uuid;
    perform pg_temp.run_as(t3, format('select public.submit_my_academy_assessment(%L, %L::integer[])::text', att, pg_temp.ans(att, array[]::text[])));
    update public.academy_course_completions set practical_passed_at = now() where tutor_id = t3 and course_code = 'f06';
    r := r || pg_temp.chk('K45', 'f06 is NOT done without the safeguarding course, even with the quiz and the practical', public.academy_course_done(t3, 'f06')::text, 'false');
    if shim then
      execute 'create or replace function public.safeguarding_course_done(p_tutor uuid) returns boolean language sql as $s$ select true $s$';
      r := r || pg_temp.chk('K46', 'and done once the safeguarding course is done (test shim)', public.academy_course_done(t3, 'f06')::text, 'true');
    else
      r := r || 'K46 (the real safeguarding_course_done exists here: positive path needs a real completion, not run) ok' || E'\n';
    end if;
  end;

  -- 8. who can see what ----------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('K47', 'a tutor cannot read the course tables (the answers live there)', left(pg_temp.run_as(t1, 'select count(*)::text from public.academy_course_items'), 27), 'ERR: permission denied for ');
  r := r || pg_temp.chk('K48', 'a tutor cannot call the admin view', pg_temp.run_as(t1, 'select public.admin_academy_courses()::text'), 'ERR: not allowed');
  r := r || pg_temp.chk('K49', 'support staff cannot either', pg_temp.run_as(rv, 'select public.admin_academy_course(''f01'')::text'), 'ERR: not allowed');
  j := (pg_temp.run_as(ad, 'select public.admin_academy_course(''f01'')::text'))::jsonb;
  r := r || pg_temp.chk('K50', 'the reviewer sees the answers: the first option is the right one', (select x -> 'options' ->> 0 from jsonb_array_elements(j -> 'items') x where x ->> 'code' = 'f01-A-01'), 'right');
  j := (pg_temp.run_as(ad, 'select public.admin_academy_course_stats(''f01'')::text'))::jsonb;
  r := r || pg_temp.chk('K51', 'measurement: started, passed, done, tested out, first-attempt passes, attempts, weakest objective',
                        (j ->> 'tutors_started') || ' ' || (j ->> 'tutors_passed_knowledge') || ' ' || (j ->> 'tutors_done') || ' ' || (j ->> 'tested_out') || ' ' ||
                        (j ->> 'first_attempt_passed') || ' ' || (j ->> 'attempts_submitted') || ' ' || (j -> 'weakest_objectives' ->> 'o1'), '2 2 1 1 1 3 1');
  r := r || pg_temp.chk('K52', 'nothing in this engine writes teaching evidence', (select count(*) from public.academy_evidence where tutor_id in (t1, t2, t3))::text, '0');

  nlines := (length(r) - length(replace(r, E'\n', '')));
  nfail := (length(r) - length(replace(r, 'FAIL', ''))) / 4;
  perform set_config('test.report', E'ACADEMY COURSE ENGINE PROOF\n' || r || nlines || ' lines, ' || nfail || ' FAIL' || E'\n', true);
end $$;
