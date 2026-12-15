-- Rolled-back proof of SAFEGUARDING PHASE 4 and 5a (15 Dec 2026): migrations 20261227100000 to 20261227110000 (and the private content seed).
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/safeguarding_phase45.sql <every migration after dev's last, enum files left out>
-- Fixtures are made-up people (example.invalid). Groups:
--   S switches off: nothing shown, no notice      V course version: seed, who may read and approve, locked once approved
--   T the tutor's course and assessment           D the dashboard reading          R recording the two checks
--   A the admin cohort and case                   X who may call what
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  v_off uuid := gen_random_uuid();
  v_sup uuid := gen_random_uuid();
  v_adm uuid := gen_random_uuid();   -- super admin
  v_l uuid := gen_random_uuid();
  tA uuid := gen_random_uuid();      -- the course taker
  tB uuid := gen_random_uuid();      -- the screened one
  v_doc uuid; v_docA uuid; v_idoc uuid; v_att uuid;
  n int; t text; j jsonb; m record; v_ans int[]; v_bad int[]; v_right int[];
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
        select p_id || ' ' || p_label || ': ' || left(coalesce(p_got, 'null'), 160)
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
          return coalesce(v, 'null');
        exception when others then
          reset role;
          return 'ERR: ' || sqlerrm;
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
          return coalesce(v, 'null');
        exception when others then
          reset role;
          return 'ERR: ' || sqlerrm;
        end;
      end $f$ $mk$;
    -- the positions (0-based, as shown) that are right for an open attempt
    execute $mk$
      create function pg_temp.right_answers(p_attempt uuid) returns int[] language sql as $f$
        select array_agg((select o.ord::int - 1 from jsonb_array_elements_text(i.value -> 'order') with ordinality o(v, ord) where o.v = '1') order by i.ord)
          from public.safeguarding_assessment_attempts a cross join lateral jsonb_array_elements(a.items) with ordinality i(value, ord)
         where a.id = p_attempt
      $f$ $mk$;

    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'sg45.' || x.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', x.role, 'first_name', x.k, 'surname', 'Sg', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (v_off, 'officer', 'student'), (v_sup, 'support', 'student'), (v_adm, 'boss', 'student'), (v_l, 'learner', 'student'),
                   (tA, 'ta', 'tutor'), (tB, 'tb', 'tutor')) x(id, k, role);
    update public.profiles set date_of_birth = adult::date where id in (v_l, tA, tB);
    insert into public.admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
      (v_off, 'Vic', 'Officer', 'sg45.o.' || uid || '@example.invalid', '', 'verification_officer', true),
      (v_sup, 'Sam', 'Support', 'sg45.s.' || uid || '@example.invalid', '', 'support_agent', true),
      (v_adm, 'Sue', 'Boss', 'sg45.b.' || uid || '@example.invalid', '', 'super_admin', true);
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C', is_verified = true where id in (tA, tB);
    insert into public.safeguarding_cases (tutor_id, applicable_policy_version) values (tA, 1), (tB, 1) on conflict (tutor_id) do nothing;
    update public.system_settings set setting_value = 'false'::jsonb where setting_key in ('safeguarding_form_open', 'safeguarding_enforcement_on');

    -- ============================== S. switches off ==============================
    r := r || pg_temp.chk('S1', 'the dashboard shows nothing to a tutor', pg_temp.run_as(tB, 'select public.my_safeguarding_dashboard() ->> ''show'''), 'false');
    select count(*) into n from public.notifications where profile_id = tB;
    perform public.safeguarding_notify(tB, 'x', 'y');
    r := r || pg_temp.chk('S2', 'no notice is written', ((select count(*) from public.notifications where profile_id = tB) - n)::text, '0');

    -- ============================== V. the course version ==============================
    r := r || pg_temp.chk('V1', 'version 1 is a draft', (select status from public.safeguarding_course_versions where version = 1), 'DRAFT');
    r := r || pg_temp.chk('V2', 'six modules, 36 questions, 10 critical',
      (select count(*) from public.safeguarding_course_modules where course_version = 1)::text || ' ' ||
      (select count(*)::text || ' ' || count(*) filter (where critical) from public.safeguarding_assessment_questions where course_version = 1), '6 36 10');
    r := r || pg_temp.chk('V3', 'no question repeats an option', (select count(*)::text from public.safeguarding_assessment_questions q
        where (select count(distinct o) from unnest(q.options) o) <> cardinality(q.options)), '0');
    r := r || pg_temp.chk('V4', 'a tutor sees no course while it is a draft', pg_temp.run_as(tA, 'select public.my_safeguarding_course() ->> ''available'''), 'false');
    r := r || pg_temp.has('V5', 'support cannot read the answers', pg_temp.run_as(v_sup, 'select public.admin_safeguarding_course()::text'), 'ERR:%');
    r := r || pg_temp.has('V6', 'a tutor cannot read the answers', pg_temp.run_as(tA, 'select public.admin_safeguarding_course()::text'), 'ERR:%');
    r := r || pg_temp.chk('V7', 'the officer can read it', pg_temp.run_as(v_off, 'select jsonb_array_length(public.admin_safeguarding_course() -> ''questions'')::text'), '36');
    r := r || pg_temp.has('V8', 'the officer cannot approve', pg_temp.run_as(v_off, 'select public.admin_approve_safeguarding_course(1, ''A Reviewer'', ''read it'')::text'), 'ERR:%');
    r := r || pg_temp.has('V9', 'approval needs a reviewer name', pg_temp.run_as(v_adm, 'select public.admin_approve_safeguarding_course(1, '''', ''read it'')::text'), 'ERR: invalid_field%');
    r := r || pg_temp.has('V10', 'a tutor cannot read the question table', pg_temp.run_as(tA, 'select count(*)::text from public.safeguarding_assessment_questions'), 'ERR:%');
    t := pg_temp.run_as(v_adm, 'select public.admin_approve_safeguarding_course(1, ''A Reviewer'', ''read in full'')::text');
    r := r || pg_temp.chk('V11', 'the super admin approves', (select status || ' ' || approved_by_name from public.safeguarding_course_versions where version = 1), 'APPROVED A Reviewer');
    begin
      update public.safeguarding_course_modules set title = 'changed' where course_version = 1 and sequence = 1;
      t := 'changed';
    exception when others then t := 'locked';
    end;
    r := r || pg_temp.chk('V12', 'an approved module cannot be changed', t, 'locked');

    -- ============================== T. the tutor's course ==============================
    t := pg_temp.run_as(tA, 'select public.my_safeguarding_course()::text');
    r := r || pg_temp.chk('T1', 'six modules offered, none done', (select count(*)::text || ' ' || count(*) filter (where (x ->> 'completed')::boolean) from jsonb_array_elements(t::jsonb -> 'modules') x), '6 0');
    r := r || pg_temp.chk('T2', 'the course view holds no answers or explanations', ((t like '%Never promise secrecy to a child.%') or (t like '%"options"%'))::text, 'false');
    r := r || pg_temp.has('T3', 'no assessment before the modules', pg_temp.run_as(tA, 'select public.start_my_course_assessment()::text'), 'ERR: modules_not_finished%');
    r := r || pg_temp.has('T4', 'a learner is not a tutor', pg_temp.run_as(v_l, 'select public.my_safeguarding_course()::text'), 'ERR: not_a_tutor%');
    for m in select id from public.safeguarding_course_modules where course_version = 1 order by sequence loop
      t := pg_temp.run_as(tA, format('select public.complete_my_course_module(%L)::text', m.id));
    end loop;
    r := r || pg_temp.chk('T5', 'all six modules are done', (select count(*)::text from public.tutor_course_progress where tutor_id = tA), '6');
    t := pg_temp.run_as(tA, 'select public.start_my_course_assessment()::text');
    v_att := (t::jsonb ->> 'attempt_id')::uuid;
    r := r || pg_temp.chk('T6', 'twenty questions', jsonb_array_length(t::jsonb -> 'questions')::text, '20');
    r := r || pg_temp.chk('T7', 'the questions carry no answer, explanation or critical mark',
      ((t like '%explanation%') or (t like '%critical%') or (t like '%correct%' and t like '%"answer"%'))::text, 'false');
    r := r || pg_temp.chk('T8', 'every critical question is in the attempt',
      (select count(*)::text from public.safeguarding_assessment_attempts a, jsonb_array_elements(a.items) i
         join public.safeguarding_assessment_questions q on q.id = (i ->> 'q')::uuid where a.id = v_att and q.critical), '10');
    r := r || pg_temp.chk('T9', 'starting again returns the same open attempt', pg_temp.run_as(tA, 'select public.start_my_course_assessment() ->> ''attempt_id'''), v_att::text);
    r := r || pg_temp.has('T10', 'every question must be answered', pg_temp.run_as(tA, format('select public.submit_my_course_assessment(%L, array[0,1])::text', v_att)), 'ERR: answer_every_question%');
    r := r || pg_temp.has('T11', 'another tutor cannot submit it', pg_temp.run_as(tB, format('select public.submit_my_course_assessment(%L, array[0])::text', v_att)), 'ERR: attempt_not_found%');
    -- one critical question wrong, all else right: score 19 and still not passed
    v_right := pg_temp.right_answers(v_att);
    select i.ord::int into n from public.safeguarding_assessment_attempts a, jsonb_array_elements(a.items) with ordinality i(value, ord)
      join public.safeguarding_assessment_questions q on q.id = (i.value ->> 'q')::uuid where a.id = v_att and q.critical limit 1;
    v_bad := v_right;
    v_bad[n] := (v_bad[n] + 1) % 4;
    t := pg_temp.run_as(tA, format('select public.submit_my_course_assessment(%L, %L::int[])::text', v_att, v_bad));
    r := r || pg_temp.chk('T12', 'one critical wrong fails although the score passes', (t::jsonb ->> 'score') || ' ' || (t::jsonb ->> 'passed') || ' ' || (t::jsonb ->> 'critical_passed'), '19 false false');
    r := r || pg_temp.chk('T13', 'the wrong answer comes back with its explanation', (jsonb_array_length(t::jsonb -> 'wrong'))::text || ' ' || (length(t::jsonb #>> '{wrong,0,explanation}') > 10)::text, '1 true');
    r := r || pg_temp.has('T14', 'it cannot be submitted twice', pg_temp.run_as(tA, format('select public.submit_my_course_assessment(%L, %L::int[])::text', v_att, v_right)), 'ERR: attempt_already_submitted%');
    r := r || pg_temp.chk('T15', 'no completion yet', public.safeguarding_course_done(tA)::text, 'false');
    t := pg_temp.run_as(tA, 'select public.start_my_course_assessment()::text');
    v_att := (t::jsonb ->> 'attempt_id')::uuid;
    t := pg_temp.run_as(tA, format('select public.submit_my_course_assessment(%L, %L::int[])::text', v_att, pg_temp.right_answers(v_att)));
    r := r || pg_temp.chk('T16', 'a second attempt, all right, passes', (t::jsonb ->> 'score') || ' ' || (t::jsonb ->> 'passed'), '20 true');
    r := r || pg_temp.chk('T17', 'the training is current', public.safeguarding_course_done(tA)::text, 'true');
    r := r || pg_temp.chk('T18', 'renewal is twelve months on', (select (renewal_due_at::date - completed_at::date between 365 and 366)::text from public.safeguarding_course_completions where tutor_id = tA), 'true');
    r := r || pg_temp.chk('T19', 'the tutor sees the completion', pg_temp.run_as(tA, 'select public.my_safeguarding_course() #>> ''{completion,current}'''), 'true');
    r := r || pg_temp.chk('T20', 'the course alone makes nobody eligible', (public.safeguarding_capabilities_for(tA) ->> 'state' <> 'D')::text, 'true');

    -- ============================== D. the dashboard ==============================
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'safeguarding_form_open';
    t := pg_temp.run_as(tB, 'select public.my_safeguarding_dashboard()::text');
    r := r || pg_temp.chk('D1', 'it shows once the form is open', t::jsonb ->> 'show', 'true');
    r := r || pg_temp.chk('D2', 'six items in order', (select string_agg(x ->> 'key', ',') from jsonb_array_elements(t::jsonb -> 'items') x), 'identity,discipline,training,criminal,nrso,ncpr');
    r := r || pg_temp.chk('D3', 'their statuses for an approved tutor with nothing', (select string_agg(x ->> 'status', ',') from jsonb_array_elements(t::jsonb -> 'items') x), 'done,action,action,action,action,action');
    r := r || pg_temp.chk('D4', 'published, not available', t::jsonb ->> 'status', 'published_unavailable');
    r := r || pg_temp.chk('D5', 'screening 0 of 3, form 0 of 4', (t::jsonb #>> '{screening,done}') || '/' || (t::jsonb #>> '{screening,total}') || ' ' || (t::jsonb #>> '{form,done}') || '/' || (t::jsonb #>> '{form,total}'), '0/3 0/4');
    r := r || pg_temp.chk('D6', 'the course taker''s training item is done', pg_temp.run_as(tA, 'select public.my_safeguarding_dashboard() #>> ''{items,2,status}'''), 'done');
    r := r || pg_temp.chk('D7', 'a learner is shown nothing', pg_temp.run_as(v_l, 'select public.my_safeguarding_dashboard() ->> ''show'''), 'false');

    -- ============================== R. recording the two checks ==============================
    insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status) values (tB, 'police_clearance', tB::text || '/' || gen_random_uuid()::text || '.pdf', 'pending') returning id into v_doc;
    insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status) values (tA, 'police_clearance', tA::text || '/' || gen_random_uuid()::text || '.pdf', 'pending') returning id into v_docA;
    r := r || pg_temp.has('R1', 'support cannot record', pg_temp.run_as(v_sup, format('select public.admin_record_safeguarding_check(%L, ''CRIMINAL_BACKGROUND'', ''VERIFIED'', ''{}'')::text', tB)), 'ERR: not_allowed%');
    r := r || pg_temp.has('R2', 'a tutor cannot record', pg_temp.run_as(tB, format('select public.admin_record_safeguarding_check(%L, ''CRIMINAL_BACKGROUND'', ''VERIFIED'', ''{}'')::text', tB)), 'ERR: not_allowed%');
    r := r || pg_temp.has('R3', 'a register result is not recorded here', pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_check(%L, ''NRSO'', ''VERIFIED'', ''{}'')::text', tB)), 'ERR: invalid_field%');
    r := r || pg_temp.has('R4', 'a verification needs how it was checked', pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_check(%L, ''CRIMINAL_BACKGROUND'', ''VERIFIED'', %L)::text', tB,
      jsonb_build_object('reason', 'genuine', 'issuer', 'SAPS', 'document_id', v_doc, 'evidence_kind', 'SAPS_69I_REPORT'))), 'ERR: invalid_field: method%');
    r := r || pg_temp.has('R5', 'another tutor''s document is refused', pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_check(%L, ''CRIMINAL_BACKGROUND'', ''VERIFIED'', %L)::text', tB,
      jsonb_build_object('reason', 'genuine', 'method', 'Phoned the station that issued it', 'issuer', 'SAPS', 'document_id', v_docA, 'evidence_kind', 'SAPS_69I_REPORT'))), 'ERR: invalid_field: document_id%');
    r := r || pg_temp.has('R6', 'an old certificate is refused at first review', pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_check(%L, ''CRIMINAL_BACKGROUND'', ''VERIFIED'', %L)::text', tB,
      jsonb_build_object('reason', 'genuine', 'method', 'Phoned the station that issued it', 'issuer', 'SAPS', 'document_id', v_doc, 'evidence_kind', 'SAPS_365_CERTIFICATE', 'issued_on', (current_date - interval '11 months')::date))), 'ERR: invalid_field: issued_on%');
    r := r || pg_temp.has('R7', 'the identity check needs the certified copy', pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_check(%L, ''CERTIFIED_IDENTITY'', ''VERIFIED'', %L)::text', tB,
      jsonb_build_object('reason', 'genuine', 'method', 'Compared with the original', 'issuer', 'Commissioner of oaths', 'document_id', v_doc))), 'ERR: invalid_field: document_id%');
    select count(*) into n from public.notifications where profile_id = tB;
    t := pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_check(%L, ''CRIMINAL_BACKGROUND'', ''ADDITIONAL_INFORMATION_REQUIRED'', %L)::text', tB, jsonb_build_object('reason', 'unreadable copy')));
    r := r || pg_temp.chk('R8', 'asking for more is recorded and the tutor is told', t || ' ' || ((select count(*) from public.notifications where profile_id = tB) - n)::text, ' 1');
    r := r || pg_temp.chk('R9', 'the criminal item waits on the tutor', pg_temp.run_as(tB, 'select public.my_safeguarding_dashboard() #>> ''{items,3,status}'''), 'action');
    t := pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_check(%L, ''CRIMINAL_BACKGROUND'', ''VERIFIED'', %L)::text', tB,
      jsonb_build_object('reason', 'genuine', 'method', 'Phoned the station that issued it', 'issuer', 'SAPS', 'document_id', v_doc, 'evidence_kind', 'SAPS_69I_REPORT', 'renewal_due_on', (current_date + 300))));
    r := r || pg_temp.chk('R10', 'a full verification is accepted', t, '');
    r := r || pg_temp.chk('R11', 'the criminal item is done; screening 1 of 3',
      pg_temp.run_as(tB, 'select (public.my_safeguarding_dashboard() #>> ''{items,3,status}'') || '' '' || (public.my_safeguarding_dashboard() #>> ''{screening,done}'')'), 'done 1');
    r := r || pg_temp.chk('R12', 'the second decision replaces the first, both kept',
      (select count(*)::text || ' ' || count(supersedes_id)::text from public.safeguarding_verification_decisions where tutor_id = tB), '2 1');
    r := r || pg_temp.has('R13', 'a past renewal date is refused', pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_check(%L, ''CRIMINAL_BACKGROUND'', ''VERIFIED'', %L)::text', tB,
      jsonb_build_object('reason', 'genuine', 'method', 'Phoned the station that issued it', 'issuer', 'SAPS', 'document_id', v_doc, 'evidence_kind', 'SAPS_69I_REPORT', 'renewal_due_on', (current_date - 1)))), 'ERR: invalid_field: renewal_due_on%');
    t := pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_check(%L, ''CRIMINAL_BACKGROUND'', ''INELIGIBLE'', %L)::text', tB, jsonb_build_object('reason', 'see the record')));
    r := r || pg_temp.chk('R14', 'a refusal''s notice says nothing about why',
      (select count(*)::text || ' ' || bool_or(body ilike '%criminal%' or body ilike '%ineligible%' or body ilike '%refus%')::text
         from public.notifications where profile_id = tB and title = 'An update on your safeguarding checks'), '1 false');

    -- ============================== A. cohort and case ==============================
    t := pg_temp.run_as(v_off, 'select public.admin_safeguarding_cohort()::text');
    r := r || pg_temp.chk('A1', 'both fixtures are in the cohort', (select count(*)::text from jsonb_array_elements(t::jsonb -> 'rows') x where (x ->> 'tutor_id')::uuid in (tA, tB)), '2');
    r := r || pg_temp.has('A2', 'support cannot read the cohort', pg_temp.run_as(v_sup, 'select public.admin_safeguarding_cohort()::text'), 'ERR: not_allowed%');
    r := r || pg_temp.has('A3', 'a tutor cannot read the cohort', pg_temp.run_as(tB, 'select public.admin_safeguarding_cohort()::text'), 'ERR: not_allowed%');
    t := pg_temp.run_as(v_off, format('select public.admin_safeguarding_case(%L)::text', tB));
    r := r || pg_temp.has('A3b', 'the case opens', t, '{%');
    r := r || pg_temp.chk('A4', 'the case has its parts', (t::jsonb ?& array['readiness', 'case', 'tutor', 'documents', 'applications', 'decisions', 'training', 'history'])::text, 'true');
    r := r || pg_temp.chk('A5', 'documents carry their path for the logged viewer', (select count(*)::text from jsonb_array_elements(t::jsonb -> 'documents') x where x ->> 'path' like '%.pdf'), '1');
    r := r || pg_temp.has('A6', 'a tutor cannot read a case', pg_temp.run_as(tA, format('select public.admin_safeguarding_case(%L)::text', tB)), 'ERR: not_allowed%');

    -- ============================== X. who may call what ==============================
    r := r || pg_temp.chk('X1', 'a signed-out visitor can call none of them',
      (select count(*)::text from unnest(array[
        'public.my_safeguarding_dashboard()', 'public.admin_safeguarding_cohort()', 'public.admin_safeguarding_case(uuid)',
        'public.admin_record_safeguarding_check(uuid, text, text, jsonb)', 'public.my_safeguarding_course()', 'public.start_my_course_assessment()',
        'public.submit_my_course_assessment(uuid, integer[])', 'public.complete_my_course_module(uuid)', 'public.admin_safeguarding_course(integer)',
        'public.admin_approve_safeguarding_course(integer, text, text)']) f where has_function_privilege('anon', f, 'execute')), '0');
    r := r || pg_temp.chk('X2', 'the inner helpers are not callable by a signed-in account',
      (select count(*)::text from unnest(array[
        'public.safeguarding_readiness(uuid)', 'public.safeguarding_notify(uuid, text, text)', 'public.safeguarding_course_done(uuid)',
        'public.safeguarding_course_live()', 'public.safeguarding_attempt_questions(uuid)']) f where has_function_privilege('authenticated', f, 'execute')), '0');
    r := r || pg_temp.chk('X3', 'no browser role reads the course tables',
      (select count(*)::text from unnest(array['safeguarding_course_versions', 'safeguarding_course_modules', 'safeguarding_assessment_questions',
         'tutor_course_progress', 'safeguarding_assessment_attempts', 'safeguarding_course_completions']) x
        where has_table_privilege('authenticated', 'public.' || x, 'select') or has_table_privilege('anon', 'public.' || x, 'select')
           or not (select relrowsecurity from pg_class where oid = ('public.' || x)::regclass)), '0');
  exception when others then
    r := r || 'ABORT: ' || sqlerrm || E'\n';
  end;
  nlines := (select count(*) from regexp_split_to_table(r, E'\n') l where l <> '');
  nfail := (select count(*) from regexp_split_to_table(r, E'\n') l where l like '% FAIL%' or l like 'ABORT%');
  raise exception E'REPORT % lines, % FAIL/ABORT\n%', nlines, nfail, r;
end;
$$;
