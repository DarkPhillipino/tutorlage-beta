-- Rolled-back privacy test for every Academy function and table (Tutorlage Academy, D21). Made-up people, made-up course content.
-- Chain: the level/assessment migrations a database lacks, then the Academy files 100000 to 150000, then this file.
-- It asks one question over and over: who gets NOTHING? A student, a parent, an admin whose role has no Academy duty (support, finance), another tutor, anonymous.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  ad uuid := gen_random_uuid(); sup uuid := gen_random_uuid(); fin uuid := gen_random_uuid();
  stu uuid := gen_random_uuid(); par uuid := gen_random_uuid();
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); tc uuid := gen_random_uuid(); rev uuid; att2 uuid; units uuid[];
  who uuid; wname text; fn text; res text; bad text; att uuid; unit uuid; items_json text; course_json text; n int; nfail int; nlines int; lst text;
  tutor_calls text[]; admin_calls text[];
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
        return coalesce(v, 'null');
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
                  'competency', 'diagnostic_judgement', 'critical', n = 1, 'question', 'Q ' || f || n, 'options', jsonb_build_array('right', 'wrong1', 'wrong2'), 'explanation', 'SECRETEXPLANATION'))
             from unnest(array['A', 'B']) f, generate_series(1, 10) n)
          || (select jsonb_agg(jsonb_build_object('code', p_code || '-D-' || lpad(n::text, 2, '0'), 'form', 'D', 'objective', 'o1',
                  'competency', 'assessment_literacy', 'critical', false, 'question', 'QD' || n, 'options', jsonb_build_array('right', 'wrong1', 'wrong2'), 'explanation', 'SECRETEXPLANATION'))
             from generate_series(1, 3) n)
          || (select jsonb_agg(jsonb_build_object('code', p_code || '-R-' || lpad(n::text, 2, '0'), 'form', 'R', 'objective', 'o' || ((n + 1) / 2),
                  'competency', 'assessment_literacy', 'critical', false, 'question', 'QR' || n, 'options', jsonb_build_array('right', 'wrong1', 'wrong2'), 'explanation', 'SECRETEXPLANATION'))
             from generate_series(1, 10) n),
        'remediation', (select jsonb_agg(jsonb_build_object('objective', 'o' || n, 'title', 'Card o' || n, 'content', 'Do this.')) from generate_series(1, 5) n))
    $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (ad, z, 'authenticated', 'authenticated', 'acad.d21.ad.' || ad || '@example.invalid', jsonb_build_object('first_name', 'Ada', 'date_of_birth', adult), '{}'),
    (sup, z, 'authenticated', 'authenticated', 'acad.d21.sp.' || sup || '@example.invalid', jsonb_build_object('first_name', 'Sue', 'date_of_birth', adult), '{}'),
    (fin, z, 'authenticated', 'authenticated', 'acad.d21.fi.' || fin || '@example.invalid', jsonb_build_object('first_name', 'Finn', 'date_of_birth', adult), '{}'),
    (stu, z, 'authenticated', 'authenticated', 'acad.d21.st.' || stu || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Stu', 'date_of_birth', adult), '{}'),
    (par, z, 'authenticated', 'authenticated', 'acad.d21.pa.' || par || '@example.invalid', jsonb_build_object('role', 'parent', 'first_name', 'Pat', 'date_of_birth', adult), '{}'),
    (ta, z, 'authenticated', 'authenticated', 'acad.d21.ta.' || ta || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tia', 'date_of_birth', adult), '{}'),
    (tb, z, 'authenticated', 'authenticated', 'acad.d21.tb.' || tb || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tom', 'date_of_birth', adult), '{}'),
    (tc, z, 'authenticated', 'authenticated', 'acad.d21.tc.' || tc || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tess', 'date_of_birth', adult), '{}');
  insert into public.admin_profiles (id, first_name, surname, email, admin_role) values
    (ad, 'Ada', 'Admin', 'acad.d21.ad.' || ad || '@example.invalid', 'super_admin'),
    (sup, 'Sue', 'Support', 'acad.d21.sp.' || sup || '@example.invalid', 'support_agent'),
    (fin, 'Finn', 'Finance', 'acad.d21.fi.' || fin || '@example.invalid', 'finance_manager');
  update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A', is_verified = true where id in (ta, tb, tc);
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_enabled';
  -- an approved made-up course, an open attempt of ta, and the same approved course for the engine
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('at08', 1)::text));
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''at08'', 1, ''Test Reviewer'', ''test review'')::text');
  insert into public.academy_course_attempts (tutor_id, course_code, version, route, form, items) values (ta, 'at08', 1, 'course', 'A', '[]'::jsonb) returning id into att;
  select u.id into unit from public.academy_course_units u where u.course_code = 'at08' and u.version = 1 order by u.sequence limit 1;

  -- 1. the inventory: who CAN execute what ----------------------------------------------------------------------------------------------------------
  select string_agg(p.proname, ' ' order by p.proname) into lst from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.proname like '%academy%' and has_function_privilege('anon', p.oid, 'execute');
  r := r || pg_temp.chk('P1', 'anonymous can execute NO Academy function', coalesce(lst, 'none'), 'none');
  select string_agg(p.proname, ' ' order by p.proname) into lst from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.proname like '%academy%' and has_function_privilege('authenticated', p.oid, 'execute')
     and p.proname !~ '^(admin_academy_|my_academy_|start_my_academy_|submit_my_academy_|complete_my_academy_|log_my_academy_|abandon_my_academy_|book_my_academy_|register_my_academy_|cancel_my_academy_|appeal_my_academy_|set_my_academy_|delete_my_academy_|academy_may_upload_recording$|academy_may_read_recording$)';
  r := r || pg_temp.chk('P2', 'a signed-in user can execute ONLY the named tutor and admin entry points (no internal helper, including academy_switch and academy_gate_readiness)', coalesce(lst, 'none'), 'none');
  select string_agg(p.proname, ' ' order by p.proname) into lst from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.proname ~ '^admin_academy_' and has_function_privilege('authenticated', p.oid, 'execute') and p.prosrc not like '%admin_role_in(%' and p.prosrc not like '%academy_practical_reviewer()%' and p.prosrc not like '%academy_stage_actor()%';
  r := r || pg_temp.chk('P3', 'every admin entry point checks the administrator role, or the reviewer authorisation, in its own body', coalesce(lst, 'none'), 'none');
  r := r || pg_temp.chk('P3b', 'the stage actor check reads the administrator row and the role or a live reviewer authorisation', ((select prosrc from pg_proc where proname = 'academy_stage_actor' and pronamespace = 'public'::regnamespace) like '%academy_practical_admin()%' and (select prosrc from pg_proc where proname = 'academy_stage_actor' and pronamespace = 'public'::regnamespace) like '%academy_reviewer_authorisations%')::text, 'true');
  select string_agg(p.proname, ' ' order by p.proname) into lst from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.proname ~ '^(my_academy_|start_my_academy_|submit_my_academy_|complete_my_academy_|log_my_academy_|abandon_my_academy_|book_my_academy_|register_my_academy_|cancel_my_academy_|appeal_my_academy_|set_my_academy_|delete_my_academy_)' and has_function_privilege('authenticated', p.oid, 'execute')
     and p.prosrc not like '%academy_caller_tutor()%';
  r := r || pg_temp.chk('P4', 'every tutor entry point resolves the caller as a tutor (never a parameter) in its own body', coalesce(lst, 'none'), 'none');
  r := r || pg_temp.chk('P4b', 'no tutor entry point takes a tutor id argument', coalesce((select string_agg(p.proname, ' ') from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^(my_academy_|start_my_academy_|submit_my_academy_|complete_my_academy_|log_my_academy_|abandon_my_academy_|book_my_academy_|register_my_academy_|cancel_my_academy_|appeal_my_academy_|set_my_academy_|delete_my_academy_)'
                        and pg_get_function_arguments(p.oid) ~* '(tutor|profile|user)_?id'), 'none'), 'none');
  select string_agg(c.relname, ' ' order by c.relname) into lst from pg_class c
   where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname like 'academy\_%' and not c.relrowsecurity;
  r := r || pg_temp.chk('P5', 'every Academy table has row level security on', coalesce(lst, 'none'), 'none');
  select string_agg(distinct g.table_name || ':' || g.grantee, ' ' order by g.table_name || ':' || g.grantee) into lst from information_schema.role_table_grants g
   where g.table_schema = 'public' and g.table_name like 'academy\_%' and g.grantee in ('anon', 'authenticated', 'PUBLIC');
  r := r || pg_temp.chk('P6', 'no Academy table is granted to anonymous or signed-in users', coalesce(lst, 'none'), 'none');

  -- 2. the matrix: who gets NOTHING -------------------------------------------------------------------------------------------------------------------
  tutor_calls := array[
    'select public.my_academy_status()::text', 'select public.my_academy_courses()::text', 'select public.my_academy_course(''at08'')::text',
    'select public.my_academy_offers()::text', 'select public.my_academy_enrolments()::text', 'select public.my_academy_tier4_note()::text',
    'select public.my_academy_enrol(''at08'')::text', 'select public.start_my_academy_assessment(''at08'')::text', 'select public.start_my_academy_readiness(''at08'')::text',
    format('select public.start_my_academy_review(%L)::text', att), format('select public.submit_my_academy_assessment(%L, array[1,1,1])::text', att),
    format('select public.complete_my_academy_unit(%L)::text', unit), 'select public.log_my_academy_event(''academy_opened'', ''f01'')::text',
    format('select public.abandon_my_academy_attempt(%L)::text', att),
    'select public.my_academy_practicals()::text', 'select public.book_my_academy_practical(''at08'', ''live_scenario'', null, null, null, now() + interval ''1 day'')::text',
    format('select public.register_my_academy_demonstration(%L, ''x/y'', ''v1'')::text', att), format('select public.cancel_my_academy_practical(%L)::text', att),
    format('select public.appeal_my_academy_practical(%L, ''a reason that is long enough'')::text', att),
    'select public.my_academy_stage_appeal()::text', 'select public.appeal_my_academy_stage(''a statement that is long enough'')::text',
    'select public.my_academy_practical_screen()::text', format('select public.set_my_academy_training_consent(%L, true)::text', att), format('select public.delete_my_academy_recording(%L)::text', att),
    format('select public.my_academy_recording_views(%L)::text', att)];
  admin_calls := array[
    'select public.admin_academy_overview()::text', 'select public.admin_academy_courses()::text', 'select public.admin_academy_course(''at08'')::text',
    'select public.admin_academy_course_stats(''at08'')::text', 'select public.admin_academy_offers()::text', 'select public.admin_academy_progression_policies()::text',
    'select public.admin_academy_legacy_dry_run()::text', 'select public.admin_academy_tier_dry_run()::text', format('select public.admin_academy_tier_eligibility(%L)::text', ta),
    'select public.admin_academy_evaluator_exceptions()::text', 'select public.admin_academy_evaluator_summary()::text',
    'select public.admin_academy_save_offer(''at08'')::text', 'select public.admin_academy_register_adapter(''x_bot'', ''ai'', ''A made-up adapter for privacy tests'')::text',
    format('select public.admin_academy_grant_enrolment(%L, ''at08'', ''granted by someone who should not'')::text', ta),
    'select public.admin_academy_load_course(''{}''::jsonb)::text', 'select public.admin_academy_approve_course(''at08'', 1, ''Nobody'', ''none'')::text',
    'select public.admin_academy_apply_legacy()::text', 'select public.admin_academy_save_policy(4, array[''at08''], null, ''nothing to see here'')::text',
    'select public.admin_academy_supersessions()::text', 'select public.admin_academy_record_supersession(''at08'', 2, ''Nobody Here'', ''nothing to see here'')::text',
    'select public.admin_academy_practical_queue()::text', 'select public.admin_academy_appeal_queue()::text', 'select public.admin_academy_practical_to_decide()::text', 'select public.admin_academy_practical_overview()::text',
    'select public.admin_academy_practical_disagreements()::text', format('select public.admin_academy_claim_appeal(%L)::text', att),
    format('select public.admin_academy_decide_practical(%L, ''nothing to see here'')::text', att), format('select public.admin_academy_decide_appeal(%L, ''nothing to see here'')::text', att),
    format('select public.admin_academy_submit_practical_scores(%L, ''[]''::jsonb)::text', att),
    format('select public.admin_academy_open_recording(%L)::text', att), 'select public.admin_academy_live_scenarios()::text', format('select public.admin_academy_set_meeting_link(%L, ''https://example.invalid/call'')::text', att),
    'select public.admin_academy_stage_board()::text', format('select public.admin_academy_decide_stage(%L, ''suspend'', ''nothing to see here'')::text', ta),
    'select public.admin_academy_spot_check_queue()::text', format('select public.admin_academy_tutor_lessons(%L)::text', ta), 'select public.admin_academy_stage_appeal_queue()::text', format('select public.admin_academy_claim_stage_appeal(%L)::text', att),
    format('select public.admin_academy_decide_stage_appeal(%L, ''dismissed'', ''nothing to see here'')::text', att), format('select public.admin_academy_check_evidence(%L, ''confirmed'', ''nothing to see here'')::text', att),
    format('select public.admin_academy_record_observed_evidence(%L, %L, ''explanation'', 3, ''nothing to see here'', ''nothing here'')::text', ta, att),
    format('select public.admin_academy_record_legacy_evidence(%L, ''explanation'', 3, current_date - 10, ''nothing to see here'', ''nothing to see here'', ''nothing here'')::text', ta)];
  foreach wname in array array['student', 'parent', 'support admin', 'finance admin', 'another tutor (tb, no data)'] loop
    who := case wname when 'student' then stu when 'parent' then par when 'support admin' then sup when 'finance admin' then fin else tb end;
    bad := '';
    -- the tutor entry points: only a tutor may use them, so a student, parent or non-Academy admin gets an error from each (tb IS a tutor: checked separately below)
    if wname <> 'another tutor (tb, no data)' then
      foreach fn in array tutor_calls loop
        res := pg_temp.run_as(who, fn);
        if res not like 'ERR:%' then bad := bad || ' [' || left(fn, 60) || ' => ' || left(res, 40) || ']'; end if;
      end loop;
    end if;
    foreach fn in array admin_calls loop
      res := pg_temp.run_as(who, fn);
      if res not like 'ERR:%' then bad := bad || ' [' || left(fn, 60) || ' => ' || left(res, 40) || ']'; end if;
    end loop;
    r := r || pg_temp.chk('M-' || left(wname, 7), wname || ': every call is refused (' || case when wname = 'another tutor (tb, no data)' then cardinality(admin_calls) else cardinality(tutor_calls) + cardinality(admin_calls) end || ' calls)', coalesce(nullif(bad, ''), 'none non-refused'), 'none non-refused');
  end loop;
  bad := '';
  foreach fn in array tutor_calls || admin_calls loop
    res := pg_temp.run_anon(fn);
    if res not like 'ERR:%' then bad := bad || ' [' || left(fn, 60) || ' => ' || left(res, 40) || ']'; end if;
  end loop;
  r := r || pg_temp.chk('M-anon', 'anonymous: every call is refused (' || (cardinality(tutor_calls) + cardinality(admin_calls)) || ' calls)', coalesce(nullif(bad, ''), 'none non-refused'), 'none non-refused');
  -- direct table reads, every role: nothing
  bad := '';
  n := 0;
  foreach fn in array (select array_agg(c.relname::text order by c.relname) from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname like 'academy\_%') loop
    n := n + 1;
    foreach wname in array array['student', 'parent', 'support', 'finance', 'tutor_a', 'tutor_b', 'admin'] loop
      who := case wname when 'student' then stu when 'parent' then par when 'support' then sup when 'finance' then fin when 'tutor_a' then ta when 'tutor_b' then tb else ad end;
      res := pg_temp.run_as(who, 'select count(*)::text from public.' || fn);
      if res not like 'ERR:%' then bad := bad || ' ' || fn || '/' || wname; end if;
    end loop;
    res := pg_temp.run_anon('select count(*)::text from public.' || fn);
    if res not like 'ERR:%' then bad := bad || ' ' || fn || '/anon'; end if;
  end loop;
  r := r || pg_temp.chk('M-tables', 'no role reads any Academy table directly, all tables x 8 roles', coalesce(nullif(bad, ''), 'none readable'), 'none readable');

  -- 3. one tutor cannot reach another tutor's work ------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('T1', 'tb cannot submit ta''s attempt', pg_temp.run_as(tb, format('select public.submit_my_academy_assessment(%L, array[1,1,1])::text', att)), 'ERR: attempt_not_found');
  -- a due delayed review of ta: only ta can open it; tb gets review_not_due (the same refusal as for a review that does not exist)
  insert into public.academy_course_attempts (tutor_id, course_code, version, route, form, items, submitted_at, score, total, critical_passed, passed)
    values (ta, 'at08', 1, 'course', 'A', '[]'::jsonb, now() - interval '2 days', 10, 10, true, true) returning id into att2;
  insert into public.academy_course_completions (tutor_id, course_code, version, attempt_id, route) values (ta, 'at08', 1, att2, 'course');
  insert into public.academy_delayed_reviews (tutor_id, course_code, version, completion_id, due_day, due_at)
    select ta, 'at08', 1, c.id, 7, now() - interval '1 day' from public.academy_course_completions c where c.tutor_id = ta returning id into rev;
  r := r || pg_temp.chk('T2', 'tb cannot read ta''s attempt questions (internal) or open ta''s due review', pg_temp.run_as(tb, format('select public.academy_attempt_questions(%L)::text', att)) || ' | ' || pg_temp.run_as(tb, format('select public.start_my_academy_review(%L)::text', rev)),
                        'ERR: permission denied for function academy_attempt_questions | ERR: review_not_due');
  update public.academy_course_attempts set submitted_at = now(), score = 0, total = 10, critical_passed = false, passed = false where id = att;
  r := r || pg_temp.chk('T2b', '...while ta can open their own (the refusal is about ownership, not a broken call)', (pg_temp.run_as(ta, format('select public.start_my_academy_review(%L)::text', rev)) like 'ERR:%')::text, 'false');
  r := r || pg_temp.chk('T3', 'ta cannot call the internal question reader either (it holds the answer order)', pg_temp.run_as(ta, format('select public.academy_attempt_questions(%L)::text', att)), 'ERR: permission denied for function academy_attempt_questions');
  r := r || pg_temp.chk('T4', 'tb''s status and courses show nothing of ta''s attempt', (select (pg_temp.run_as(tb, 'select public.my_academy_courses()::text') like '%' || att::text || '%')::text), 'false');
  -- the answer key and the explanations never travel before submit
  select array_agg(u.id) into units from public.academy_course_units u where u.course_code = 'at08' and u.version = 1;
  foreach unit in array units loop
    perform pg_temp.run_as(tc, format('select public.complete_my_academy_unit(%L)::text', unit));
  end loop;
  res := pg_temp.run_as(tc, 'select public.start_my_academy_assessment(''at08'')::text');
  r := r || pg_temp.chk('T6', 'an assessment that has just started carries no explanation text and no "correct" field', case when res like 'ERR:%' then res else (res like '%SECRETEXPLANATION%' or res ~* '"(correct|answer|is_correct|key)')::text end, case when res like 'ERR:%' then res else 'false' end);
  r := r || pg_temp.chk('T6b', 'the course page carries no item text and no explanation', (pg_temp.run_as(ta, 'select public.my_academy_course(''at08'')::text') ~ '(SECRETEXPLANATION|Q A1|"options")')::text, 'false');
  r := r || pg_temp.chk('T6c', 'the courses list carries no item text and no explanation', (pg_temp.run_as(ta, 'select public.my_academy_courses()::text') ~ '(SECRETEXPLANATION|Q A1|"options")')::text, 'false');

  r := r || pg_temp.chk('P7', 'the restriction breaks nothing: the admin overview still shows readiness and a tutor still sees status', ((pg_temp.run_as(ad, 'select (public.admin_academy_overview() -> ''readiness'' ->> ''ready'')') ~ '^(true|false)$') and (pg_temp.run_as(ta, 'select (public.my_academy_status() ->> ''available'')') = 'true'))::text, 'true');
  r := r || pg_temp.chk('P7b', 'but a signed-in user cannot call the two helpers', pg_temp.run_as(stu, 'select public.academy_switch(''academy_enabled'')::text') || ' | ' || pg_temp.run_as(ta, 'select public.academy_gate_readiness()::text'), 'ERR: permission denied for function academy_switch | ERR: permission denied for function academy_gate_readiness');

  nlines := (length(r) - length(replace(r, E'\n', '')));
  nfail := (length(r) - length(replace(r, 'FAIL', ''))) / 4;
  perform set_config('test.report', E'ACADEMY PRIVACY PROOF\n' || r || nlines || ' lines, ' || nfail || ' FAIL' || E'\n', true);
end $$;
