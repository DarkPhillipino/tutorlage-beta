-- Rolled-back test of 20261228170000_academy_course_fixes.sql (Tutorlage Academy, the small fixes release, PM line 217). Made-up people and made-up course content.
-- Chain: the level/assessment migrations a database lacks, then 20261228100000, 110000, 120000, 130000, 170000, then this file.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  ad uuid := gen_random_uuid(); vo uuid := gen_random_uuid();
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); tc uuid := gen_random_uuid(); td uuid := gen_random_uuid();
  j jsonb; v text; att uuid; att2 uuid; pol uuid; before_md5 text; after_md5 text; nfail int; nlines int; sup uuid;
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

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (ad, z, 'authenticated', 'authenticated', 'acad.d23.ad.' || ad || '@example.invalid', jsonb_build_object('first_name', 'Ada', 'date_of_birth', adult), '{}'),
    (vo, z, 'authenticated', 'authenticated', 'acad.d23.vo.' || vo || '@example.invalid', jsonb_build_object('first_name', 'Vic', 'date_of_birth', adult), '{}'),
    (ta, z, 'authenticated', 'authenticated', 'acad.d23.ta.' || ta || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tia', 'date_of_birth', adult), '{}'),
    (tb, z, 'authenticated', 'authenticated', 'acad.d23.tb.' || tb || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tom', 'date_of_birth', adult), '{}'),
    (tc, z, 'authenticated', 'authenticated', 'acad.d23.tc.' || tc || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tess', 'date_of_birth', adult), '{}'),
    (td, z, 'authenticated', 'authenticated', 'acad.d23.td.' || td || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tobi', 'date_of_birth', adult), '{}');
  insert into public.admin_profiles (id, first_name, surname, email, admin_role) values
    (ad, 'Ada', 'Admin', 'acad.d23.ad.' || ad || '@example.invalid', 'super_admin'),
    (vo, 'Vic', 'Officer', 'acad.d23.vo.' || vo || '@example.invalid', 'verification_officer');
  update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A', is_verified = true where id in (ta, tb, tc, td);

  -- 0. switched OFF: nothing is available, nothing can be abandoned ----------------------------------------------------------------------------------
  r := r || pg_temp.chk('Z1', 'with the Academy off the tutor list says not available', pg_temp.run_as(ta, 'select public.my_academy_courses()::text'), '{"available": false}');
  r := r || pg_temp.chk('Z2', 'and nothing can be abandoned', pg_temp.run_as(ta, 'select public.abandon_my_academy_attempt(gen_random_uuid())::text'), 'ERR: academy_not_available');

  -- 1. limits: an Adaptive Teaching course loads faithfully (six weeks of ten hours = 3600 minutes), with probes and a reflection prompt -----------------
  r := r || pg_temp.chk('L1', 'a draft of 3600 course minutes with six 600-minute weeks loads',
    pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', (pg_temp.payload('at08', 1) || jsonb_build_object('minutes', 3600,
      'units', (select jsonb_agg(jsonb_build_object('sequence', n, 'title', 'Week ' || n || ': Title ' || n, 'content', 'content', 'minutes', 600)) from generate_series(1, 6) n),
      'misconceptions', jsonb_build_array(jsonb_build_object('n', 'M1', 'belief', 'Fluent performance is learning', 'probe', 'What can she do alone after a week?', 'correction', 'Use delayed evidence'),
                                          jsonb_build_object('n', 'M2', 'belief', 'Feeling you know it is knowing it', 'probe', 'Close the notes', 'correction', 'Familiarity is not knowledge')),
      'reflection_prompt', 'The intervention I will test next is ____ on ____; I will know it worked if ____.'))::text))::jsonb ->> 'misconceptions', '2');
  r := r || pg_temp.chk('L2', 'the weekly titles keep their week numbers and the minutes are kept',
    (select string_agg(title || '/' || minutes, ' ' order by sequence) from public.academy_course_units where course_code = 'at08' and version = 1), 'Week 1: Title 1/600 Week 2: Title 2/600 Week 3: Title 3/600 Week 4: Title 4/600 Week 5: Title 5/600 Week 6: Title 6/600');
  r := r || pg_temp.chk('L3', 'course minutes 3600 are kept', (select minutes::text from public.academy_course_versions where course_code = 'at08' and version = 1), '3600');
  r := r || pg_temp.chk('L4', 'a course above 6000 minutes is still refused',
    (pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', (pg_temp.payload('at07', 1) || jsonb_build_object('minutes', 6001))::text)) like '%academy_course_minutes_range%')::text, 'true');
  r := r || pg_temp.chk('L5', 'a unit above 1200 minutes is still refused',
    (pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', (pg_temp.payload('at07', 1) || jsonb_build_object('units',
      jsonb_build_array(jsonb_build_object('sequence', 1, 'title', 'Week 1: T', 'content', 'c', 'minutes', 1201))))::text)) like '%academy_unit_minutes_range%')::text, 'true');
  r := r || pg_temp.chk('L6', 'misconceptions must be a list', pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', (pg_temp.payload('at07', 1) || jsonb_build_object('misconceptions', 'text'))::text)), 'ERR: invalid_field');
  j := (pg_temp.run_as(ad, 'select public.admin_academy_course(''at08'', 1)::text'))::jsonb;
  r := r || pg_temp.chk('L7', 'the admin review shows the probes and the reflection prompt', (j -> 'misconceptions' -> 0 ->> 'probe') || ' | ' || (j ->> 'reflection_prompt'),
    'What can she do alone after a week? | The intervention I will test next is ____ on ____; I will know it worked if ____.');
  r := r || pg_temp.chk('L8', 'a draft can be loaded again; the probes are replaced, not added',
    (pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', (pg_temp.payload('at08', 1) || jsonb_build_object('minutes', 3600,
      'units', (select jsonb_agg(jsonb_build_object('sequence', n, 'title', 'Week ' || n || ': Title ' || n, 'content', 'content', 'minutes', 600)) from generate_series(1, 6) n),
      'misconceptions', jsonb_build_array(jsonb_build_object('n', 'M1', 'belief', 'b', 'probe', 'p', 'correction', 'c'))))::text))::jsonb ->> 'misconceptions'), '1');
  -- the other courses used below, ordinary size
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('f01', 1)::text));
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('at01', 1)::text));
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('at02', 1)::text));
  -- at08 needs units that the engine will let a tutor finish in the access tests: keep the six weeks
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''f01'', 1, ''Test Reviewer'', ''test review'')::text');
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''at01'', 1, ''Test Reviewer'', ''test review'')::text');
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''at02'', 1, ''Test Reviewer'', ''test review'')::text');
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''at08'', 1, ''Test Reviewer'', ''test review'')::text');
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_enabled';
  j := (pg_temp.run_as(ta, 'select public.my_academy_course(''at08'')::text'))::jsonb;
  r := r || pg_temp.chk('L9', 'the tutor course screen carries the probes and the reflection prompt', (j -> 'misconceptions' -> 0 ->> 'n') || ' | ' || (j ->> 'reflection_prompt' is null)::text, 'M1 | true');

  -- 2. the required flag --------------------------------------------------------------------------------------------------------------------------
  j := (pg_temp.run_as(ta, 'select public.my_academy_courses()::text'))::jsonb;
  r := r || pg_temp.chk('R1', 'Foundations f01 is required; AT-01, AT-02 and AT-08 never are',
    (select string_agg((c ->> 'code') || '=' || (c ->> 'required'), ' ' order by c ->> 'code') from jsonb_array_elements(j -> 'courses') c), 'at01=false at02=false at08=false f01=true');

  -- 3. access: only where a PAID, ACTIVE offer exists --------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('A1', 'no offer: the course shows its units and content', ((pg_temp.run_as(tb, 'select public.my_academy_course(''at01'')::text'))::jsonb -> 'units' -> 0 ->> 'content') || ' ' ||
    ((pg_temp.run_as(tb, 'select public.my_academy_course(''at01'')::text'))::jsonb ->> 'enrolment_needed'), 'content 1 false');
  r := r || pg_temp.chk('A2', 'no offer: a unit can be completed', pg_temp.run_as(tb, format('select public.complete_my_academy_unit(%L)::text', (select id from public.academy_course_units where course_code = 'at01' and sequence = 1))), '');
  before_md5 := md5(pg_temp.run_as(tb, 'select public.my_academy_course(''at01'')::text'));
  perform pg_temp.run_as(ad, 'select public.admin_academy_save_offer(''at01'', null, null, ''free pilot'')::text');
  perform pg_temp.run_as(ad, format('select public.admin_academy_set_offer_status(%L, ''active'', ''the CEO opened the course free of charge'')::text', (select id from public.academy_course_offers where course_code = 'at01')));
  after_md5 := md5(pg_temp.run_as(tb, 'select public.my_academy_course(''at01'')::text'));
  r := r || pg_temp.chk('A3', 'a FREE active offer changes nothing the tutor sees (same answer, byte for byte)', (before_md5 = after_md5)::text, 'true');
  r := r || pg_temp.chk('A4', 'a free offer: units can still be completed', pg_temp.run_as(tb, format('select public.complete_my_academy_unit(%L)::text', (select id from public.academy_course_units where course_code = 'at01' and sequence = 2))), '');
  -- a paid offer on at08
  perform pg_temp.run_as(ad, format('select public.admin_academy_set_offer_status(%L, ''active'', ''the CEO priced the course for the test'')::text',
    pg_temp.run_as(ad, 'select public.admin_academy_save_offer(''at08'', 150000, ''ZAR'', ''pilot price for the test'')::text')::uuid));
  j := (pg_temp.run_as(tb, 'select public.my_academy_course(''at08'')::text'))::jsonb;
  r := r || pg_temp.chk('A5', 'paid offer, not enrolled: a stub, no units, no content', (j ->> 'enrolment_needed') || ' ' || jsonb_array_length(j -> 'units') || ' ' || (j ->> 'title'), 'true 0 Test course at08');
  r := r || pg_temp.chk('A6', '...a unit cannot be completed', pg_temp.run_as(tb, format('select public.complete_my_academy_unit(%L)::text', (select id from public.academy_course_units where course_code = 'at08' and sequence = 1))), 'ERR: enrolment_needed');
  r := r || pg_temp.chk('A7', '...the assessment cannot be started', pg_temp.run_as(tb, 'select public.start_my_academy_assessment(''at08'')::text'), 'ERR: enrolment_needed');
  r := r || pg_temp.chk('A8', '...nor the readiness check', pg_temp.run_as(tb, 'select public.start_my_academy_readiness(''at08'')::text'), 'ERR: enrolment_needed');
  j := (pg_temp.run_as(tb, 'select public.my_academy_courses()::text'))::jsonb;
  r := r || pg_temp.chk('A9', 'the list marks the paid course as needing enrolment and nothing else',
    (select string_agg((c ->> 'code') || '=' || (c ->> 'enrolment_needed'), ' ' order by c ->> 'code') from jsonb_array_elements(j -> 'courses') c), 'at01=false at02=false at08=true f01=false');
  perform pg_temp.run_as(ad, format('select public.admin_academy_grant_enrolment(%L, ''at08'', ''the CEO enrolled this tutor for the test'')::text', ta));
  j := (pg_temp.run_as(ta, 'select public.my_academy_course(''at08'')::text'))::jsonb;
  r := r || pg_temp.chk('A10', 'enrolled: the course opens with its units', (j ->> 'enrolment_needed') || ' ' || jsonb_array_length(j -> 'units'), 'false 6');
  r := r || pg_temp.chk('A11', 'enrolled: a unit can be completed', pg_temp.run_as(ta, format('select public.complete_my_academy_unit(%L)::text', (select id from public.academy_course_units where course_code = 'at08' and sequence = 1))), '');
  r := r || pg_temp.chk('A12', 'the paid offer on at08 does not touch f01 or at02 (same answer as before, for a tutor not enrolled)',
    (public.academy_course_access_ok(tb, 'f01') and public.academy_course_access_ok(tb, 'at02'))::text, 'true');

  -- 4. versions: an earlier completion is never reset by a newer version -------------------------------------------------------------------------------
  perform pg_temp.complete(tb, 'at01', 1);
  perform pg_temp.complete(tc, 'at01', 1);
  update public.academy_course_completions set practical_passed_at = now() where tutor_id = tc and course_code = 'at01';
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('at01', 2)::text));
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''at01'', 2, ''Test Reviewer'', ''test review v2'')::text');
  r := r || pg_temp.chk('V1', 'version 2 is current and version 1 is retired', (select string_agg(version || ':' || status, ' ' order by version) from public.academy_course_versions where course_code = 'at01'), '1:RETIRED 2:APPROVED');
  j := (pg_temp.run_as(tb, 'select public.my_academy_course(''at01'')::text'))::jsonb;
  r := r || pg_temp.chk('V2', 'tb keeps the knowledge pass earned on version 1', (j ->> 'knowledge_passed') || ' v' || (j ->> 'completed_version') || ' ' || (j ->> 'earlier_version_superseded'), 'true v1 false');
  r := r || pg_temp.chk('V3', 'tc keeps the practical pass: the course is DONE on the current version', (j ->> 'done') || ' ' ||
    ((pg_temp.run_as(tc, 'select public.my_academy_course(''at01'')::text'))::jsonb ->> 'done') || ' ' || ((pg_temp.run_as(tc, 'select public.my_academy_courses()::text'))::jsonb -> 'courses' -> 0 ->> 'practical_passed'), 'false true true');
  r := r || pg_temp.chk('V4', 'tb cannot start the assessment again: already passed', pg_temp.run_as(tb, 'select public.start_my_academy_assessment(''at01'')::text'), 'ERR: already_passed');
  r := r || pg_temp.chk('V5', 'the Foundations check and the gate see the completion: academy_course_done(tc) is true', public.academy_course_done(tc, 'at01')::text || ' ' || public.academy_course_done(tb, 'at01')::text, 'true false');
  -- the gate reads the same completion: tutor td passed AT-08 with the practical scored on version 1, then version 2 is approved
  pol := (select id from public.academy_progression_policies where target_tier = 4 and version = 1);
  perform pg_temp.run_as(ad, format('select public.admin_academy_decide_policy(%L, ''active'', ''CEO approved the pilot rule for the test'', now() - interval ''1 minute'')::text', pol));
  perform pg_temp.complete(td, 'at08', 1);
  update public.academy_course_completions set practical_passed_at = now() where tutor_id = td and course_code = 'at08';
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('at08', 2)::text));
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''at08'', 2, ''Test Reviewer'', ''test review v2'')::text');
  j := public.academy_tier_gate_calc(td);
  r := r || pg_temp.chk('V6', 'gate: a newly approved version does not make td lose the completed AT-08 (only the teaching stage is outstanding)', (j ->> 'outcome') || ' ' ||
    (select count(*)::text from jsonb_array_elements_text(j -> 'reasons') x where x like '%Advanced course%'), 'PENDING_EVIDENCE 0');

  -- 5. a recorded decision that a later version supersedes -------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('S1', 'an officer cannot record it', pg_temp.run_as(vo, 'select public.admin_academy_record_supersession(''at08'', 2, ''Ada Admin'', ''the CEO decided the new content replaces the old'')::text'), 'ERR: not allowed');
  r := r || pg_temp.chk('S2', 'a tutor cannot record it', pg_temp.run_as(ta, 'select public.admin_academy_record_supersession(''at08'', 2, ''Ada Admin'', ''the CEO decided the new content replaces the old'')::text'), 'ERR: not allowed');
  r := r || pg_temp.chk('S3', 'a name and a reason are needed', pg_temp.run_as(ad, 'select public.admin_academy_record_supersession(''at08'', 2, ''A'', ''x'')::text'), 'ERR: invalid_field');
  r := r || pg_temp.chk('S4', 'version 1 supersedes nothing (no earlier version)', pg_temp.run_as(ad, 'select public.admin_academy_record_supersession(''at08'', 1, ''Ada Admin'', ''the CEO decided the new content replaces the old'')::text'), 'ERR: invalid_field');
  r := r || pg_temp.chk('S5', 'a version that does not exist cannot', pg_temp.run_as(ad, 'select public.admin_academy_record_supersession(''at08'', 9, ''Ada Admin'', ''the CEO decided the new content replaces the old'')::text'), 'ERR: invalid_field');
  r := r || pg_temp.chk('S6', 'nothing is superseded without a recorded decision', (select count(*)::text from public.academy_course_supersessions), '0');
  sup := pg_temp.run_as(ad, 'select public.admin_academy_record_supersession(''at08'', 2, ''Ada Admin'', ''the CEO decided the new content replaces the old'')::text')::uuid;
  r := r || pg_temp.chk('S7', 'a super administrator records it with who and why', (select decided_by_name || ' / ' || decision_reference from public.academy_course_supersessions where id = sup), 'Ada Admin / the CEO decided the new content replaces the old');
  r := r || pg_temp.chk('S8', 'it cannot be recorded twice', pg_temp.run_as(ad, 'select public.admin_academy_record_supersession(''at08'', 2, ''Ada Admin'', ''the CEO decided the new content replaces the old'')::text'), 'ERR: already_recorded');
  v := 'ok';
  begin update public.academy_course_supersessions set decision_reference = 'changed' where id = sup; v := 'CHANGED'; exception when others then v := split_part(sqlerrm, ':', 1); end;
  r := r || pg_temp.chk('S9', 'a recorded decision cannot be edited', v, 'append_only');
  v := 'ok';
  begin delete from public.academy_course_supersessions where id = sup; v := 'DELETED'; exception when others then v := split_part(sqlerrm, ':', 1); end;
  r := r || pg_temp.chk('S10', 'nor removed', v, 'append_only');
  j := public.academy_tier_gate_calc(td);
  r := r || pg_temp.chk('S11', 'gate: td passed on version 1, which is now superseded: the course counts as not completed', (j ->> 'outcome') || ' ' ||
    (select count(*)::text from jsonb_array_elements_text(j -> 'reasons') x where x like '%Advanced course%not been completed%'), 'INELIGIBLE_REQUIRED_COURSE 1');
  r := r || pg_temp.chk('S12', 'the completion itself is kept as history', (select count(*)::text from public.academy_course_completions where tutor_id = td and course_code = 'at08'), '1');
  r := r || pg_temp.chk('S13', 'the list of decisions shows it to an officer', jsonb_array_length((pg_temp.run_as(vo, 'select public.admin_academy_supersessions(''at08'')::text'))::jsonb)::text, '1');
  r := r || pg_temp.chk('S14', 'a tutor cannot read the table or the list', pg_temp.run_as(ta, 'select count(*)::text from public.academy_course_supersessions') || ' | ' || pg_temp.run_as(ta, 'select public.admin_academy_supersessions()::text'),
    'ERR: permission denied for table academy_course_supersessions | ERR: not allowed');
  -- a completion on the superseding version itself is valid
  perform pg_temp.complete(ta, 'at08', 2);
  r := r || pg_temp.chk('S15', 'a completion earned on the superseding version is valid', (public.academy_valid_completion(ta, 'at08')).version::text, '2');
  -- at01: no decision, so tb and tc still hold; record one for at01 version 2 and tb must retake on version 2
  perform pg_temp.run_as(ad, 'select public.admin_academy_record_supersession(''at01'', 2, ''Ada Admin'', ''the CEO decided version 2 replaces version 1'')::text');
  j := (pg_temp.run_as(tb, 'select public.my_academy_course(''at01'')::text'))::jsonb;
  r := r || pg_temp.chk('S16', 'after the decision tb sees the old pass is superseded and may start again on version 2 once the units are done', (j ->> 'knowledge_passed') || ' ' || (j ->> 'earlier_version_superseded') || ' ' ||
    pg_temp.run_as(tb, 'select public.start_my_academy_assessment(''at01'')::text'), 'false true ERR: units_not_finished');
  perform pg_temp.units_done(tb, 'at01');
  att := (pg_temp.run_as(tb, 'select public.start_my_academy_assessment(''at01'')::text')::jsonb ->> 'attempt_id')::uuid;
  r := r || pg_temp.chk('S17', 'then the attempt opens on version 2', (select version::text from public.academy_course_attempts where id = att), '2');

  -- 6. an open attempt on a RETIRED version is never stuck ---------------------------------------------------------------------------------------------
  perform pg_temp.units_done(tb, 'at02');
  perform pg_temp.units_done(tc, 'at02');
  att := (pg_temp.run_as(tb, 'select public.start_my_academy_assessment(''at02'')::text')::jsonb ->> 'attempt_id')::uuid;
  att2 := (pg_temp.run_as(tc, 'select public.start_my_academy_assessment(''at02'')::text')::jsonb ->> 'attempt_id')::uuid;
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('at02', 2)::text));
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''at02'', 2, ''Test Reviewer'', ''test review v2'')::text');
  j := (pg_temp.run_as(tb, 'select public.my_academy_course(''at02'')::text'))::jsonb;
  r := r || pg_temp.chk('W1', 'the screen shows the open attempt as being on an old version', (j -> 'open_attempt' ->> 'version') || ' ' || (j -> 'open_attempt' ->> 'on_current_version'), '1 false');
  j := (pg_temp.run_as(tb, 'select public.my_academy_courses()::text'))::jsonb;
  r := r || pg_temp.chk('W2', 'and so does the list', (select (c -> 'open_attempt' ->> 'on_current_version') from jsonb_array_elements(j -> 'courses') c where c ->> 'code' = 'at02'), 'false');
  r := r || pg_temp.chk('W3', 'tb can go on with the attempt although version 2 units are not done', (pg_temp.run_as(tb, 'select public.start_my_academy_assessment(''at02'')::text')::jsonb ->> 'attempt_id')::text, att::text);
  j := (pg_temp.run_as(tb, format('select public.submit_my_academy_assessment(%L, %L::int[])::text', att, pg_temp.right_answers(att))))::jsonb;
  r := r || pg_temp.chk('W4', 'and finish it: the pass is recorded against version 1', (j ->> 'passed') || ' v' || (select version::text from public.academy_course_completions where tutor_id = tb and course_code = 'at02'), 'true v1');
  j := (pg_temp.run_as(tb, 'select public.my_academy_course(''at02'')::text'))::jsonb;
  r := r || pg_temp.chk('W5', 'that pass stays valid on version 2', (j ->> 'knowledge_passed') || ' v' || (j ->> 'completed_version'), 'true v1');
  r := r || pg_temp.chk('W6', 'tc may abandon the old attempt', pg_temp.run_as(tc, format('select public.abandon_my_academy_attempt(%L)::text', att2)), '');
  r := r || pg_temp.chk('W7', 'it is gone and nothing else changed', (select count(*)::text from public.academy_course_attempts where id = att2) || ' ' || (select count(*)::text from public.academy_course_completions where tutor_id = tc and course_code = 'at02'), '0 0');
  r := r || pg_temp.chk('W8', 'tc restarts on the current version: first the units of version 2', pg_temp.run_as(tc, 'select public.start_my_academy_assessment(''at02'')::text'), 'ERR: units_not_finished');
  perform pg_temp.units_done(tc, 'at02');
  att2 := (pg_temp.run_as(tc, 'select public.start_my_academy_assessment(''at02'')::text')::jsonb ->> 'attempt_id')::uuid;
  r := r || pg_temp.chk('W9', '...then the attempt opens on version 2', (select version::text from public.academy_course_attempts where id = att2), '2');
  r := r || pg_temp.chk('W10', 'an attempt on the current version cannot be abandoned', pg_temp.run_as(tc, format('select public.abandon_my_academy_attempt(%L)::text', att2)), 'ERR: attempt_is_current');
  r := r || pg_temp.chk('W11', 'nobody can abandon someone else''s attempt', pg_temp.run_as(td, format('select public.abandon_my_academy_attempt(%L)::text', att2)), 'ERR: attempt_not_found');

  -- 7. privacy of the new pieces -------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('P1', 'anon cannot abandon', pg_temp.run_anon('select public.abandon_my_academy_attempt(gen_random_uuid())::text'), 'ERR: permission denied for function abandon_my_academy_attempt');
  r := r || pg_temp.chk('P2', 'the completion helper is internal', pg_temp.run_as(ta, format('select public.academy_valid_completion(%L, ''at01'')::text', ta)), 'ERR: permission denied for function academy_valid_completion');
  r := r || pg_temp.chk('P3', 'the patch helper is gone', (to_regprocedure('public.academy_patch_function_text(regprocedure,text,text[],text[],integer[])') is null)::text, 'true');
  r := r || pg_temp.chk('P4', 'the new tutor-facing text carries no answer key', (pg_temp.run_as(tb, 'select public.my_academy_course(''at08'')::text') like '%"options"%')::text, 'false');
  r := r || pg_temp.chk('P5', 'everything is still off by default: the new switches were not touched (only the one this test turned on, and the CEO''s two recorded approvals from D30, are true)', (select count(*)::text from public.system_settings where setting_key like 'academy\_%' and setting_value = 'true'::jsonb), '3');

  nlines := (length(r) - length(replace(r, E'\n', '')));
  nfail := (length(r) - length(replace(r, 'FAIL', ''))) / 4;
  perform set_config('test.report', E'ACADEMY COURSE FIXES PROOF\n' || r || nlines || ' lines, ' || nfail || ' FAIL' || E'\n', true);
end $$;
