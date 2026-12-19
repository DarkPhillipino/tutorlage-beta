-- Rolled-back test of 20261228140000_academy_evaluator_adapters.sql (Tutorlage Academy, D20). Made-up people, made-up course content, made-up evaluator output.
-- Chain: the level/assessment migrations a database lacks, then the Academy files 100000 to 140000, then this file.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  ad uuid := gen_random_uuid(); vo uuid := gen_random_uuid(); stu uuid := gen_random_uuid();
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid();
  j jsonb; v text; att uuid := gen_random_uuid(); res uuid; res_f uuid; res_sg uuid; res_ok uuid; exc uuid; exc_sg uuid; exc_fl uuid;
  h_before text; h_after text; nfail int; nlines int;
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
  -- a fingerprint of everything an evaluator must NOT change
  execute $mk$
    create function pg_temp.state_hash(p_tutor uuid) returns text language sql as $f$
      select md5(coalesce((select string_agg(a::text, '|' order by a.id) from public.academy_course_attempts a where a.tutor_id = p_tutor), '')
        || coalesce((select string_agg(c::text, '|' order by c.id) from public.academy_course_completions c where c.tutor_id = p_tutor), '')
        || coalesce((select s::text from public.tutor_teaching_stage s where s.tutor_id = p_tutor), '')
        || coalesce((select t.current_sub_tier_id from public.tutor_profiles t where t.id = p_tutor), ''))
    $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (ad, z, 'authenticated', 'authenticated', 'acad.d20.ad.' || ad || '@example.invalid', jsonb_build_object('first_name', 'Ada', 'date_of_birth', adult), '{}'),
    (vo, z, 'authenticated', 'authenticated', 'acad.d20.vo.' || vo || '@example.invalid', jsonb_build_object('first_name', 'Vic', 'date_of_birth', adult), '{}'),
    (stu, z, 'authenticated', 'authenticated', 'acad.d20.st.' || stu || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Stu', 'date_of_birth', adult), '{}'),
    (ta, z, 'authenticated', 'authenticated', 'acad.d20.ta.' || ta || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tia', 'date_of_birth', adult), '{}'),
    (tb, z, 'authenticated', 'authenticated', 'acad.d20.tb.' || tb || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tom', 'date_of_birth', adult), '{}');
  insert into public.admin_profiles (id, first_name, surname, email, admin_role) values
    (ad, 'Ada', 'Admin', 'acad.d20.ad.' || ad || '@example.invalid', 'super_admin'),
    (vo, 'Vic', 'Officer', 'acad.d20.vo.' || vo || '@example.invalid', 'verification_officer');
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('at08', 1)::text));
  -- a FAILED attempt of ta on the made-up course: an evaluator must never change it, and a technical failure must never become one
  insert into public.academy_course_attempts (id, tutor_id, course_code, version, route, form, items, submitted_at, score, total, critical_passed, passed)
  values (att, ta, 'at08', 1, 'course', 'A', '[]'::jsonb, now(), 4, 10, false, false);

  -- 1. adapters ---------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('E1', 'an officer cannot register an adapter', pg_temp.run_as(vo, 'select public.admin_academy_register_adapter(''shadow_ai'', ''ai'', ''A made-up AI scorer, shadow only'')::text'), 'ERR: not allowed');
  v := pg_temp.run_as(ad, 'select public.admin_academy_register_adapter(''shadow_ai'', ''ai'', ''A made-up AI scorer, shadow only'')::text');
  r := r || pg_temp.chk('E1b', 'a super admin registers one: always shadow', (select mode || ' ' || status from public.academy_evaluator_adapters where code = 'shadow_ai'), 'shadow registered');
  r := r || pg_temp.chk('E1c', 'a bad kind or a repeated code is refused', pg_temp.run_as(ad, 'select public.admin_academy_register_adapter(''x_bot'', ''oracle'', ''Not a real kind of evaluator'')::text') || ' ' || pg_temp.run_as(ad, 'select public.admin_academy_register_adapter(''shadow_ai'', ''ai'', ''Same code a second time over'')::text'), 'ERR: invalid_field ERR: invalid_field');
  begin
    update public.academy_evaluator_adapters set mode = 'decides' where code = 'shadow_ai';
    r := r || 'E2 an adapter cannot be taken out of shadow by any update: NOT REFUSED FAIL' || E'\n';
  exception when check_violation then
    r := r || 'E2 an adapter cannot be taken out of shadow by any update (check constraint): ok' || E'\n';
  end;

  -- 2. recording: stored, never used, never touches an attempt ---------------------------------------------------------------------------------------
  h_before := pg_temp.state_hash(ta);
  res_ok := public.academy_record_evaluator_result('shadow_ai', ta, att, 'rubric-1', 'evidence-ref-001', 'model-test-1', 'ok', '{"clarity": 3, "accuracy": 4}'::jsonb, 0.91, '{}', null);
  r := r || pg_temp.chk('E3', 'an ok result is stored with its criteria and confidence, no exception', (select r2.status || ' ' || (r2.criteria ->> 'accuracy') || ' ' || r2.confidence || ' ' || (select count(*) from public.academy_evaluator_exceptions e where e.result_id = r2.id) from public.academy_evaluator_results r2 where r2.id = res_ok), 'ok 4 0.910 0');
  res_f := public.academy_record_evaluator_result('shadow_ai', ta, att, 'rubric-1', 'evidence-ref-001', 'model-test-1', 'technical_failure', '{"clarity": 1}'::jsonb, 0.5, '{}', 'the model timed out');
  r := r || pg_temp.chk('E4', 'a technical failure is its own status, criteria and confidence are dropped', (select status || ' ' || criteria::text || ' ' || coalesce(confidence::text, 'none') from public.academy_evaluator_results where id = res_f), 'technical_failure {} none');
  r := r || pg_temp.chk('E4b', '...it opens an exception of its own kind', (select e.kind || ' ' || e.status from public.academy_evaluator_exceptions e where e.result_id = res_f), 'technical_failure open');
  res := public.academy_record_evaluator_result('shadow_ai', ta, att, 'rubric-1', 'evidence-ref-001', 'model-test-1', 'ok', '{"clarity": 1}'::jsonb, 0.3, array['low_confidence', 'disagrees_with_human'], null);
  r := r || pg_temp.chk('E5', 'flags open a flagged exception', (select e.kind || ' ' || e.status from public.academy_evaluator_exceptions e where e.result_id = res), 'flagged open');
  res_sg := public.academy_record_evaluator_result('shadow_ai', ta, att, 'rubric-1', 'evidence-ref-002', 'model-test-1', 'ok', '{"clarity": 2}'::jsonb, 0.8, array['safeguarding_concern'], null);
  r := r || pg_temp.chk('E5b', 'a safeguarding concern opens a safeguarding exception', (select e.kind from public.academy_evaluator_exceptions e where e.result_id = res_sg), 'safeguarding');
  h_after := pg_temp.state_hash(ta);
  r := r || pg_temp.chk('E6', 'four results later the attempt, completions, stage and level are byte-for-byte unchanged (a technical failure is not a failed attempt)', (h_before = h_after)::text, 'true');
  r := r || pg_temp.chk('E6b', '...the attempt is still exactly what the tutor did: not passed, score 4', (select passed::text || ' ' || score from public.academy_course_attempts where id = att), 'false 4');
  r := r || pg_temp.chk('E7', 'no role can call the recorder (internal)', pg_temp.run_as(ad, format('select public.academy_record_evaluator_result(''shadow_ai'', %L, %L, ''r'', ''e'', ''v'', ''ok'', ''{}''::jsonb, 0.5, ''{}''::text[])::text', ta, att)), 'ERR: permission denied for function academy_record_evaluator_result');
  begin
    perform public.academy_record_evaluator_result('nobody', ta, att, 'r', 'e', 'v', 'ok', '{}'::jsonb, 0.5, '{}');
    r := r || 'E7c unknown adapter: NOT REFUSED FAIL' || E'\n';
  exception when others then
    r := r || pg_temp.chk('E7c', 'an unknown adapter is refused', split_part(sqlerrm, ':', 1), 'adapter_not_available');
  end;
  perform pg_temp.run_as(ad, 'select public.admin_academy_set_adapter_status(''shadow_ai'', ''paused'', ''paused while the model is retrained'')::text');
  begin
    perform public.academy_record_evaluator_result('shadow_ai', ta, att, 'r', 'e', 'v', 'ok', '{}'::jsonb, 0.5, '{}');
    r := r || 'E7d paused adapter: NOT REFUSED FAIL' || E'\n';
  exception when others then
    r := r || pg_temp.chk('E7d', 'a paused adapter records nothing', split_part(sqlerrm, ':', 1), 'adapter_not_available');
  end;
  perform pg_temp.run_as(ad, 'select public.admin_academy_set_adapter_status(''shadow_ai'', ''registered'', ''the model was retrained and is back'')::text');

  -- 3. the exception queue -------------------------------------------------------------------------------------------------------------------------
  j := (pg_temp.run_as(vo, 'select public.admin_academy_evaluator_exceptions()::text'))::jsonb;
  r := r || pg_temp.chk('E8', 'an officer reads the open queue: 3 exceptions, safeguarding one not overridable', jsonb_array_length(j)::text || ' ' || (select count(*)::text from jsonb_array_elements(j) x where (x ->> 'overridable')::boolean = false), '3 1');
  r := r || pg_temp.chk('E8b', 'a tutor, a student and anonymous get nothing from the queue', pg_temp.run_as(ta, 'select public.admin_academy_evaluator_exceptions()::text') || ' | ' || pg_temp.run_as(stu, 'select public.admin_academy_evaluator_summary()::text') || ' | ' || pg_temp.run_anon('select public.admin_academy_evaluator_exceptions()::text'),
                        'ERR: not allowed | ERR: not allowed | ERR: permission denied for function admin_academy_evaluator_exceptions');
  r := r || pg_temp.chk('E8c', 'the summary is counts only', (pg_temp.run_as(vo, 'select (public.admin_academy_evaluator_summary() ->> ''results'') || '' '' || (public.admin_academy_evaluator_summary() ->> ''technical_failures'') || '' '' || (public.admin_academy_evaluator_summary() ->> ''open_exceptions'')')), '4 1 3');
  select e.id into exc from public.academy_evaluator_exceptions e where e.result_id = res_f;
  select e.id into exc_sg from public.academy_evaluator_exceptions e where e.result_id = res_sg;
  select e.id into exc_fl from public.academy_evaluator_exceptions e where e.result_id = res;
  r := r || pg_temp.chk('E9', 'an officer cannot resolve', pg_temp.run_as(vo, format('select public.admin_academy_resolve_exception(%L, ''checked the evidence by hand'')::text', exc)), 'ERR: not allowed');
  r := r || pg_temp.chk('E9b', 'resolving needs a note', pg_temp.run_as(ad, format('select public.admin_academy_resolve_exception(%L, ''ok'')::text', exc)), 'ERR: invalid_field');
  perform pg_temp.run_as(ad, format('select public.admin_academy_resolve_exception(%L, ''the model timed out; re-run by hand and checked'')::text', exc));
  r := r || pg_temp.chk('E9c', 'a technical failure can be resolved', (select status from public.academy_evaluator_exceptions where id = exc), 'resolved');
  perform pg_temp.run_as(ad, format('select public.admin_academy_pause_exception(%L, ''waiting for the second reviewer to look'')::text', exc_fl));
  r := r || pg_temp.chk('E9d', 'an exception can be paused', (select status from public.academy_evaluator_exceptions where id = exc_fl), 'paused');

  -- 4. overrides: reason AND evidence, an audit row, never for safeguarding ---------------------------------------------------------------------------
  r := r || pg_temp.chk('E10', 'an override needs an evidence reference', pg_temp.run_as(ad, format('select public.admin_academy_override_exception(%L, ''proceed'', ''the human scorer disagrees with the model'', '''')::text', exc_fl)), 'ERR: invalid_field');
  r := r || pg_temp.chk('E10b', 'an override needs a reason', pg_temp.run_as(ad, format('select public.admin_academy_override_exception(%L, ''proceed'', ''x'', ''scoring sheet 12, page 3'')::text', exc_fl)), 'ERR: invalid_field');
  r := r || pg_temp.chk('E10c', 'an officer cannot override', pg_temp.run_as(vo, format('select public.admin_academy_override_exception(%L, ''proceed'', ''the human scorer disagrees'', ''scoring sheet 12, page 3'')::text', exc_fl)), 'ERR: not allowed');
  r := r || pg_temp.chk('E10d', 'a safeguarding exception cannot be overridden, whatever is offered', pg_temp.run_as(ad, format('select public.admin_academy_override_exception(%L, ''proceed'', ''the scorer is sure it is fine'', ''scoring sheet 12, page 3'')::text', exc_sg)), 'ERR: not_overridable');
  r := r || pg_temp.chk('E10e', '...and it is still open', (select status from public.academy_evaluator_exceptions where id = exc_sg), 'open');
  perform pg_temp.run_as(ad, format('select public.admin_academy_override_exception(%L, ''hold'', ''the human scorer disagrees with the model'', ''scoring sheet 12, page 3'')::text', exc_fl));
  r := r || pg_temp.chk('E11', 'a proper override is recorded with reason, evidence and the decision', (select status || ' ' || override_decision || ' ' || override_evidence from public.academy_evaluator_exceptions where id = exc_fl), 'overridden hold scoring sheet 12, page 3');
  r := r || pg_temp.chk('E11b', 'and it changes nothing about the attempt, the stage or the level', (pg_temp.state_hash(ta) = h_before)::text, 'true');
  r := r || pg_temp.chk('E11c', 'a second override of the same exception is refused', pg_temp.run_as(ad, format('select public.admin_academy_override_exception(%L, ''proceed'', ''changing my mind a second time'', ''scoring sheet 13'')::text', exc_fl)), 'ERR: no open exception');

  -- 5. the audit log -------------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('E12', 'every step wrote an audit row', (select string_agg(action || ':' || n, ' ' order by action) from (select action, count(*) n from public.academy_evaluator_audit group by action) a),
                        'adapter_registered:1 adapter_status:2 exception_opened:3 exception_overridden:1 exception_paused:1 exception_resolved:1 result_recorded:4');
  begin
    update public.academy_evaluator_audit set detail = '{}' where id = (select min(id) from public.academy_evaluator_audit);
    r := r || 'E12b audit update: NOT REFUSED FAIL' || E'\n';
  exception when others then
    r := r || pg_temp.chk('E12b', 'the audit log cannot be edited', split_part(sqlerrm, ':', 1), 'the evaluator audit log is append-only');
  end;
  begin
    delete from public.academy_evaluator_audit;
    r := r || 'E12c audit delete: NOT REFUSED FAIL' || E'\n';
  exception when others then
    r := r || pg_temp.chk('E12c', 'nor deleted', split_part(sqlerrm, ':', 1), 'the evaluator audit log is append-only');
  end;

  -- 6. "stored, never used": no decision function mentions the results table -------------------------------------------------------------------------
  r := r || pg_temp.chk('E13', 'only the recorder and the two admin reads mention the results table in any function body in the database',
                        (select string_agg(p.proname, ' ' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosrc ilike '%academy_evaluator_results%'),
                        'academy_record_evaluator_result admin_academy_evaluator_exceptions admin_academy_evaluator_summary');
  r := r || pg_temp.chk('E13b', 'no view, trigger function or policy reads it either', (select count(*)::text from pg_views v where v.schemaname = 'public' and v.definition ilike '%academy_evaluator%')
                        || ' ' || (select count(*)::text from pg_policies pl where pl.tablename like 'academy_evaluator%'), '0 0');
  r := r || pg_temp.chk('E13c', 'the Tier 4 gate and the completion writers do not mention any evaluator table', (select count(*)::text from pg_proc p where p.pronamespace = 'public'::regnamespace
                        and p.proname in ('academy_tier_gate_calc', 'fn_recalculate_tutor_tier_engine', 'submit_my_academy_assessment', 'start_my_academy_assessment') and p.prosrc ilike '%evaluator%'), '0');

  -- 7. no direct access ----------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('E14', 'no signed-in user reads any evaluator table directly', pg_temp.run_as(ta, 'select count(*)::text from public.academy_evaluator_results') || ' | ' || pg_temp.run_as(ad, 'select count(*)::text from public.academy_evaluator_exceptions'),
                        'ERR: permission denied for table academy_evaluator_results | ERR: permission denied for table academy_evaluator_exceptions');
  r := r || pg_temp.chk('E14b', 'anonymous cannot read the audit log', pg_temp.run_anon('select count(*)::text from public.academy_evaluator_audit'), 'ERR: permission denied for table academy_evaluator_audit');

  nlines := (length(r) - length(replace(r, E'\n', '')));
  nfail := (length(r) - length(replace(r, 'FAIL', ''))) / 4;
  perform set_config('test.report', E'ACADEMY EVALUATOR ADAPTERS PROOF\n' || r || nlines || ' lines, ' || nfail || ' FAIL' || E'\n', true);
end $$;
