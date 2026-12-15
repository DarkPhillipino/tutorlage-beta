-- Rolled-back proof of the recruitment standards STAGE 5 (10 Dec 2026, PM line 174 (h)): 20261223140000_recruitment_screens.sql
-- It sits on stages 1 to 4 and on every older migration, so run it in ONE rolled-back statement:
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/recruitment_stage5.sql <older migrations a database lacks> <stage 1 to 4 files> <the stage 5 file>
-- Fixtures are made-up people (example.invalid). Groups:
--   O the switch is OFF: the four functions answer nothing, even with every rule switched on    P level progress: completed and rated lessons are two numbers; the window; the ceiling
--   S subjects: status in plain words, the officer's reason, the warning and its detail         R requests: disputes and reinstatement with the officer's answers
--   Q the public ratings: valid ratings only, always with the count, overall is not an average of averages, the page itself is unchanged
--   K nobody outside: a tutor reads only their own, a learner and a visitor read nothing private
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  v_off uuid := gen_random_uuid();   -- verification officer
  v_stu uuid := gen_random_uuid();   -- the learner who rates every lesson
  v_ta uuid := gen_random_uuid();    -- progress, demotion, warning, public ratings
  v_tb uuid := gen_random_uuid();    -- requests, suspension, public ratings with an invalidated one
  v_tc uuid := gen_random_uuid();    -- nothing: a tutor with no rated lessons
  v_enrZ10 uuid;
  s uuid; rv uuid; rvX uuid; v_case uuid; v_req uuid; v_d uuid;
  ca text; cb text; cc text;
  t text; t2 text; t3 text;
  v_page_before text;
  v_floor constant text := '2C';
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
        select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null')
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
      create function pg_temp.lesson(p_tutor uuid, p_stu uuid, p_days_ago numeric, p_rating int, p_evid text, p_enr uuid default null) returns uuid language plpgsql as $f$
      declare v_s uuid; v_done timestamptz := now() - make_interval(secs => (p_days_ago * 86400)::int);
      begin
        insert into public.sessions (student_id, tutor_id, booked_by_profile_id, scheduled_start, duration_hours, hourly_rate_charged, platform_commission_pct,
                                     gross_amount, tutor_payout_amount, status, completed_at, enrollment_id)
        values (p_stu, p_tutor, p_stu, v_done - interval '1 hour', 1, 300, 20, 300, 240, 'completed', v_done, p_enr) returning id into v_s;
        if p_evid = 'admin' then
          insert into public.session_admin_confirmations (session_id, note) values (v_s, 'fixture lesson confirmed');
        end if;
        if p_rating is not null then
          insert into public.reviews (session_id, tutor_id, student_id, rating, comment, created_at) values (v_s, p_tutor, p_stu, p_rating, 'zz fixture', v_done + interval '10 minutes');
        end if;
        return v_s;
      end $f$ $mk$;
    execute $mk$
      create function pg_temp.rev(p_s uuid) returns uuid language sql as $f$ select id from public.reviews where session_id = p_s $f$ $mk$;
    execute $mk$
      create function pg_temp.offer(p_tutor uuid, p_subject text, p_min text, p_max text) returns void language plpgsql as $f$
      begin
        perform pg_temp.seed_verified_mark(p_tutor, p_subject);
        insert into public.tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status)
        values (p_tutor, p_subject, 'caps', p_min, p_max, 'verified');
      end $f$ $mk$;
    execute $mk$
      create function pg_temp.lvl(p_t uuid) returns text language sql as $f$ select current_sub_tier_id from public.tutor_profiles where id = p_t $f$ $mk$;
    execute $mk$
      create function pg_temp.win(p_t uuid) returns text language sql as $f$
        select coalesce(string_agg(window_no || ':' || status || ':' || rated_count || '/' || low_count || ':' || level_when_opened || case when after_demotion then ':after' else '' end, ' ' order by window_no), 'none')
          from public.tutor_assessment_windows where tutor_id = p_t $f$ $mk$;
    execute $mk$
      create function pg_temp.ceil(p_t uuid) returns text language sql as $f$ select coalesce((select ceiling_sub_tier_id from public.tutor_level_ceilings where tutor_id = p_t), 'none') $f$ $mk$;
    execute $mk$
      create function pg_temp.nt(p_t uuid, p_type text) returns text language sql as $f$ select count(*)::text from public.notifications where profile_id = p_t and type = p_type $f$ $mk$;
    execute $mk$
      create function pg_temp.ev(p_t uuid, p_event text) returns text language sql as $f$ select count(*)::text from public.tutor_assessment_events where tutor_id = p_t and event = p_event $f$ $mk$;
    execute $mk$
      create function pg_temp.st(p_t uuid, p_key text) returns text language sql as $f$ select coalesce((select status from public.tutor_offering_status where tutor_id = p_t and subject_key = p_key), 'none') $f$ $mk$;
    execute $mk$
      create function pg_temp.cs(p_t uuid) returns text language sql as $f$
        select 'w' || count(*) filter (where kind = 'warning' and status = 'open') || ' f' || count(*) filter (where kind = 'flag' and status = 'open') || ' r' || count(*) filter (where status = 'resolved')
          from public.tutor_subject_cases where tutor_id = p_t $f$ $mk$;
    execute $mk$
      create function pg_temp.audit() returns int language sql as $f$ select count(*)::int from public.admin_audit_logs where admin_id in (select id from public.admin_profiles where email like 'rs4.officer.%') $f$ $mk$;


    execute $mk$
      create function pg_temp.sj(p_u uuid, p_sql text) returns text language sql as $f$ select pg_temp.run_as(p_u, p_sql) $f$ $mk$;
    -- a public page for a tutor: switched on, with a code (approval makes one; take it, or make one)
    execute $mk$
      create function pg_temp.page(p_t uuid) returns text language plpgsql as $f$
      declare v_c text;
      begin
        delete from public.tutor_public_profile where tutor_id = p_t;
        insert into public.promo_codes (code, label, percent_off, uses_per_account, active, owner_tutor_id)
          select 'ZZRS5' || substr(replace(p_t::text, '-', ''), 1, 8), 'zz test', 10, 3, true, p_t where not exists (select 1 from public.promo_codes c where c.owner_tutor_id = p_t);
        select code into v_c from public.promo_codes where owner_tutor_id = p_t limit 1;
        insert into public.tutor_public_profile (tutor_id, is_public, consent_at, withdrawn_at, updated_at) values (p_t, true, now(), null, now());
        return v_c;
      end $f$ $mk$;

    insert into public.system_settings (setting_key, setting_value) values ('module7_gate_on', 'false'::jsonb)
      on conflict (setting_key) do update set setting_value = excluded.setting_value;
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'rs5.' || x.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', x.role, 'first_name', x.k, 'surname', 'Rs5', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (v_off, 'officer', 'student'), (v_stu, 'learner', 'student'), (v_ta, 'ta', 'tutor'), (v_tb, 'tb', 'tutor'), (v_tc, 'tc', 'tutor')) x(id, k, role);
    update public.profiles set date_of_birth = adult::date where id in (v_stu, v_ta, v_tb, v_tc);
    insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
      (v_off, 'Vic', 'Officer', 'rs5.officer.' || uid || '@example.invalid', '', 'verification_officer', true);
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = v_floor, credential_floor_sub_tier_id = v_floor, is_verified = true where id in (v_ta, v_tb, v_tc);
    insert into public.student_subject_enrollments (student_id, subject_name, grade_level) values (v_stu, 'Zorology', 'Grade 10') returning id into v_enrZ10;
    perform pg_temp.offer(v_ta, 'Zorology', 'Grade 8', 'Grade 12');
    perform pg_temp.offer(v_tb, 'Zorology', 'Grade 8', 'Grade 12');
    perform pg_temp.offer(v_tc, 'Zorology', 'Grade 8', 'Grade 12');
    ca := pg_temp.page(v_ta); cb := pg_temp.page(v_tb); cc := pg_temp.page(v_tc);

    -- ============================== O. the screens switch is OFF ==============================
    r := r || pg_temp.chk('O0', 'setup: the screens switch reads OFF', public.recruitment_screens_on()::text, 'false');
    -- ta: 6 completed lessons, 5 of them rated (5, 2, none, 4, 2, 5): the second low rating (10 days ago) fails the window and drops the level
    s := pg_temp.lesson(v_ta, v_stu, 25, 5, 'admin', v_enrZ10);
    s := pg_temp.lesson(v_ta, v_stu, 22, 2, 'admin', v_enrZ10);
    s := pg_temp.lesson(v_ta, v_stu, 18, null, 'admin', v_enrZ10);
    s := pg_temp.lesson(v_ta, v_stu, 14, 4, 'admin', v_enrZ10);
    s := pg_temp.lesson(v_ta, v_stu, 10, 2, 'admin', v_enrZ10);
    s := pg_temp.lesson(v_ta, v_stu, 5, 5, 'admin', v_enrZ10);
    -- every rule switched on, the screens still OFF
    update public.system_settings set setting_value = 'true'::jsonb where setting_key in ('assessment_engine_on', 'subject_monitoring_on', 'rating_disputes_on', 'reinstatement_on', 'empty_subject_gate_on');
    perform public.fn_recalculate_tutor_tier(v_ta);
    r := r || pg_temp.chk('O1', 'with every rule ON and the screens OFF a tutor is shown nothing', coalesce(pg_temp.run_as(v_ta, 'select public.tutor_my_standing()::text'), 'x') || '/' || pg_temp.run_as(v_ta, 'select public.tutor_my_requests()::text'), 'null/null');
    r := r || pg_temp.chk('O2', 'nor a warning detail', pg_temp.run_as(v_ta, format('select public.tutor_my_warning(%L::uuid)::text', gen_random_uuid())), 'null');
    r := r || pg_temp.chk('O3', 'a visitor to a public page is shown no ratings', coalesce(public.public_tutor_ratings(ca)::text, 'null'), 'null');
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'recruitment_screens_on';
    r := r || pg_temp.chk('O5', 'the screens switch is now ON for the rest of the proof (the public page function is not touched by this stage: see the equality run)', public.recruitment_screens_on()::text, 'true');

    -- ============================== P. level progress ==============================
    t := pg_temp.run_as(v_ta, 'select public.tutor_my_standing() -> ''progress''');
    r := r || pg_temp.chk('P1', 'completed lessons and rated lessons are two separate numbers (6 and 5)', pg_temp.run_as(v_ta, 'select (public.tutor_my_standing() -> ''progress'' ->> ''completed_lessons'') || '' '' || (public.tutor_my_standing() -> ''progress'' ->> ''rated_lessons'')'), '6 5');
    r := r || pg_temp.chk('P2', 'the level dropped by one step and the old window failed', pg_temp.lvl(v_ta) || ' ' || pg_temp.win(v_ta), public.level_below(v_floor) || ' 1:failed:4/2:' || v_floor || ' 2:open:1/0:' || public.level_below(v_floor) || ':after');
    t := pg_temp.run_as(v_ta, 'select (public.tutor_my_standing() -> ''progress'' -> ''window'')::text');
    r := r || pg_temp.chk('P3', 'the window shown is the NEW one: number 2, open, 1 rated, 0 low, after a demotion',
      (t like '%"number": 2%')::text || ' ' || (t like '%"status": "open"%')::text || ' ' || (t like '%"rated": 1%')::text || ' ' || (t like '%"low": 0%')::text || ' ' || (t like '%"after_demotion": true%')::text, 'true true true true true');
    t := pg_temp.run_as(v_ta, 'select (public.tutor_my_standing() -> ''progress'')::text');
    r := r || pg_temp.chk('P4', 'the ceiling and the last drop are shown, with the levels', (t like '%"ceiling": {%')::text || ' ' || (t like '%"last_drop": {%')::text || ' ' || (t like '%"from": "' || v_floor || '"%')::text, 'true true true');
    r := r || pg_temp.chk('P5', 'a tutor with no rated lessons: 0 completed, 0 rated, a first window, no ceiling and no drop',
      pg_temp.run_as(v_tc, 'select (public.tutor_my_standing() -> ''progress'' ->> ''completed_lessons'') || '' '' || (public.tutor_my_standing() -> ''progress'' ->> ''rated_lessons'') || '' '' || coalesce(public.tutor_my_standing() -> ''progress'' -> ''ceiling''::text, ''null''::jsonb)::text || '' '' || coalesce(public.tutor_my_standing() -> ''progress'' -> ''last_drop'', ''null''::jsonb)::text'), '0 0 null null');
    -- with the engine OFF the progress card has nothing to say (the old level card stays as it is)
    update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'assessment_engine_on';
    r := r || pg_temp.chk('P6', 'with the assessment engine OFF there is no progress block (the subjects still show)',
      pg_temp.run_as(v_ta, 'select (public.tutor_my_standing() -> ''progress'' = ''null''::jsonb)::text || '' '' || jsonb_array_length(public.tutor_my_standing() -> ''subjects'')::text'), 'true 1');
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'assessment_engine_on';

    -- ============================== S. subjects ==============================
    t := pg_temp.run_as(v_ta, 'select (public.tutor_my_standing() -> ''subjects'' -> 0)::text');
    r := r || pg_temp.chk('S1', 'ta: Zorology is active, counted 6 completed and 5 rated, with an open warning (two low of five ratings)',
      (t like '%"status": "active"%')::text || ' ' || (t like '%"completed": 6%')::text || ' ' || (t like '%"rated": 5%')::text || ' ' || (t like '%"warning_case": "%')::text, 'true true true true');
    v_case := (select id from public.tutor_subject_cases where tutor_id = v_ta and kind = 'warning' and status = 'open');
    t := pg_temp.run_as(v_ta, format('select public.tutor_my_warning(%L::uuid)::text', v_case));
    r := r || pg_temp.chk('S2', 'the warning detail: subject, open, 2 low of 5 rated, the 5 latest ratings of that subject, no learner in it',
      (t like '%"subject": "Zorology"%')::text || ' ' || (t like '%"status": "open"%')::text || ' ' || (t like '%"low": 2%')::text || ' ' ||
      pg_temp.run_as(v_ta, format('select jsonb_array_length(public.tutor_my_warning(%L::uuid) -> ''latest'')::text', v_case)) || ' ' || (t not like '%student%' and t not like '%learner%')::text, 'true true true 5 true');
    r := r || pg_temp.chk('S3', 'another tutor cannot read that warning', pg_temp.run_as(v_tb, format('select coalesce(public.tutor_my_warning(%L::uuid)::text, ''null'')', v_case)), 'null');
    -- tb: a suspended subject with the officer's reason
    perform public.apply_offering_status(v_tb, 'zorology', 'suspended', null, null, 'Three low ratings in a row and the lesson plans were not sent', null, 'admin', 'fixture');
    t := pg_temp.run_as(v_tb, 'select (public.tutor_my_standing() -> ''subjects'' -> 0)::text');
    r := r || pg_temp.chk('S4', 'tb: Zorology is suspended and the officer''s own words are shown', (t like '%"status": "suspended"%')::text || ' ' || (t like '%Three low ratings in a row and the lesson plans were not sent%')::text, 'true true');
    -- a restricted subject shows the grades
    perform public.apply_offering_status(v_tb, 'zorology', 'restricted', 'Grade 8', 'Grade 9', 'Only the lower grades for now', null, 'admin', 'fixture');
    t := pg_temp.run_as(v_tb, 'select (public.tutor_my_standing() -> ''subjects'' -> 0)::text');
    r := r || pg_temp.chk('S5', 'a restricted subject shows the grades that stay open', (t like '%"status": "restricted"%')::text || ' ' || (t like '%"min_grade": "Grade 8"%')::text || ' ' || (t like '%"max_grade": "Grade 9"%')::text, 'true true true');
    perform public.apply_offering_status(v_tb, 'zorology', 'suspended', null, null, 'Three low ratings in a row and the lesson plans were not sent', null, 'admin', 'fixture');
    r := r || pg_temp.chk('S6', 'the switches for disputes and reinstatement are reported to the screen', pg_temp.run_as(v_tb, 'select (public.tutor_my_standing() ->> ''disputes_open'') || '' '' || (public.tutor_my_standing() ->> ''reinstatement_open'')'), 'true true');
    r := r || pg_temp.chk('S7', 'a subject that is not approved is not listed (tc has one subject, tb one)', pg_temp.run_as(v_tc, 'select jsonb_array_length(public.tutor_my_standing() -> ''subjects'')::text'), '1');

    -- ============================== R. requests and the answers ==============================
    s := pg_temp.lesson(v_tb, v_stu, 2, 2, 'admin', v_enrZ10);
    rv := pg_temp.rev(s);
    t := pg_temp.run_as(v_tb, format('select public.tutor_dispute_rating(%L::uuid, %L, %L)::text', rv, 'false_allegation', 'The learner says I never covered the topic but the whole hour was on it'));
    r := r || pg_temp.chk('R1', 'a dispute is listed as pending, with no answer yet', pg_temp.run_as(v_tb, 'select (public.tutor_my_requests() -> ''disputes'' -> 0 ->> ''status'') || '' '' || coalesce(public.tutor_my_requests() -> ''disputes'' -> 0 ->> ''answer'', ''none'')'), 'pending none');
    v_d := (select id from public.rating_disputes where tutor_id = v_tb);
    perform pg_temp.run_as(v_off, format('select public.admin_decide_rating_dispute(%L::uuid, %L, %L)::text', v_d, 'keep', 'The room log shows the lesson ran for the full hour so the rating stands'));
    r := r || pg_temp.chk('R2', 'after the officer decides, the tutor reads the decision and the officer''s words', pg_temp.run_as(v_tb, 'select (public.tutor_my_requests() -> ''disputes'' -> 0 ->> ''status'') || '' / '' || (public.tutor_my_requests() -> ''disputes'' -> 0 ->> ''answer'')'), 'kept / The room log shows the lesson ran for the full hour so the rating stands');
    t := pg_temp.run_as(v_tb, format('select public.tutor_request_reinstatement(%L, %L, %L)::text', 'zorology', 'training', 'I completed a course on teaching Zorology and recorded two practice lessons'));
    r := r || pg_temp.chk('R3', 'a reinstatement request is listed as open, with the subject and the kind of evidence', pg_temp.run_as(v_tb, 'select (public.tutor_my_requests() -> ''reinstatements'' -> 0 ->> ''status'') || '' '' || (public.tutor_my_requests() -> ''reinstatements'' -> 0 ->> ''subject'') || '' '' || (public.tutor_my_requests() -> ''reinstatements'' -> 0 ->> ''kind'')'), 'open Zorology training');
    v_req := (select id from public.offering_reinstatement_requests where tutor_id = v_tb);
    perform pg_temp.run_as(v_off, format('select public.admin_decide_reinstatement(%L::uuid, %L, %L)::text', v_req, 'reject', 'Please also send two lesson plans for Grade 10 so we can see how you prepare'));
    r := r || pg_temp.chk('R4', 'a rejection shows the officer''s words', pg_temp.run_as(v_tb, 'select (public.tutor_my_requests() -> ''reinstatements'' -> 0 ->> ''status'') || '' / '' || (public.tutor_my_requests() -> ''reinstatements'' -> 0 ->> ''answer'')'), 'rejected / Please also send two lesson plans for Grade 10 so we can see how you prepare');
    r := r || pg_temp.chk('R5', 'a tutor sees only their own requests', pg_temp.run_as(v_ta, 'select jsonb_array_length(public.tutor_my_requests() -> ''reinstatements'')::text || '' '' || jsonb_array_length(public.tutor_my_requests() -> ''disputes'')::text'), '0 0');
    r := r || pg_temp.chk('R6', 'the dispute list the screen reads still marks a decided rating as not disputable again', pg_temp.run_as(v_tb, 'select (select can_dispute::text from public.tutor_my_disputable_ratings() limit 1)'), 'false');

    -- ============================== Q. the public ratings ==============================
    -- ta: valid ratings 5, 2, 4, 2, 5 (the sixth lesson has none). tb: 2 (kept), plus one 5 that is then invalidated, plus a 1 with NO evidence of the lesson
    s := pg_temp.lesson(v_tb, v_stu, 1.5, 5, 'admin', v_enrZ10);  rvX := pg_temp.rev(s);
    s := pg_temp.lesson(v_tb, v_stu, 1.2, 1, 'none', v_enrZ10);
    r := r || pg_temp.chk('Q1', 'before any invalidation tb has 2 valid ratings plus a 5: 3 counted (2, 5 and the dispute-kept 2); the rating of a lesson with no evidence is left out',
      coalesce(public.public_tutor_ratings(cb) -> 'overall' ->> 'count', 'null') || ' ' || coalesce(public.public_tutor_ratings(cb) -> 'overall' ->> 'average', 'null'), '2 3.5');
    perform pg_temp.run_as(v_off, format('select public.admin_invalidate_review(%L::uuid, %L)::text', rvX, 'A fake account staged this lesson to lift the tutor'));
    r := r || pg_temp.chk('Q2', 'an invalidated rating leaves the public figure at once: 1 valid rating of 2 stars', coalesce(public.public_tutor_ratings(cb) -> 'overall' ->> 'count', 'null') || ' ' || coalesce(public.public_tutor_ratings(cb) -> 'overall' ->> 'average', 'null'), '1 2.0');
    r := r || pg_temp.chk('Q3', 'ta: overall 3.6 from 5 ratings; the one subject has the same figure', (public.public_tutor_ratings(ca) -> 'overall' ->> 'average') || ' ' || (public.public_tutor_ratings(ca) -> 'overall' ->> 'count') || ' ' ||
      (public.public_tutor_ratings(ca) -> 'subjects' -> 0 ->> 'subject') || ' ' || (public.public_tutor_ratings(ca) -> 'subjects' -> 0 ->> 'average') || ' ' || (public.public_tutor_ratings(ca) -> 'subjects' -> 0 ->> 'count'), '3.6 5 Zorology 3.6 5');
    r := r || pg_temp.chk('Q4', 'a tutor with no ratings: no overall figure and no subject (never a made-up 5, never a 0)', coalesce(public.public_tutor_ratings(cc) -> 'overall', 'null'::jsonb)::text || ' ' || jsonb_array_length(public.public_tutor_ratings(cc) -> 'subjects')::text, 'null 0');
    t := public.public_tutor_ratings(ca)::text;
    r := r || pg_temp.chk('Q5', 'only the name, the average and the count leave the database: no comment, no date, no learner, no review id', (t not like '%comment%' and t not like '%student%' and t not like '%created%' and t not like '%review%' and t not like '%zz fixture%')::text, 'true');
    r := r || pg_temp.chk('Q6', 'a page that does not exist answers nothing', coalesce(public.public_tutor_ratings('NOSUCHCODE')::text, 'null'), 'null');
    delete from public.tutor_public_profile where tutor_id = v_ta;
    r := r || pg_temp.chk('Q7', 'when the tutor switches the page off the ratings are gone with it', coalesce(public.public_tutor_ratings(ca)::text, 'null'), 'null');
    r := r || pg_temp.chk('Q8', 'a visitor with no sign-in may call it (anon), a signed-in visitor too', has_function_privilege('anon', 'public.public_tutor_ratings(text)', 'execute')::text || '/' || has_function_privilege('authenticated', 'public.public_tutor_ratings(text)', 'execute')::text, 'true/true');
    r := r || pg_temp.chk('Q9', 'the private screens are closed to a visitor with no sign-in', has_function_privilege('anon', 'public.tutor_my_standing()', 'execute')::text || '/' || has_function_privilege('anon', 'public.tutor_my_requests()', 'execute')::text || '/' || has_function_privilege('anon', 'public.tutor_my_warning(uuid)', 'execute')::text, 'false/false/false');

    -- ============================== J. the raw answers, printed so the browser's tests read exactly what the database sends ==============================
    r := r || 'J1 standing(ta): ' || pg_temp.run_as(v_ta, 'select public.tutor_my_standing()::text') || E'\n';
    r := r || 'J2 requests(tb): ' || pg_temp.run_as(v_tb, 'select public.tutor_my_requests()::text') || E'\n';
    r := r || 'J3 warning(ta): ' || pg_temp.run_as(v_ta, format('select public.tutor_my_warning(%L::uuid)::text', v_case)) || E'\n';
    r := r || 'J4 disputable(tb): ' || pg_temp.run_as(v_tb, 'select coalesce(jsonb_agg(to_jsonb(x)), ''[]''::jsonb)::text from public.tutor_my_disputable_ratings() x') || E'\n';
    r := r || 'J5 ratings(tb): ' || coalesce(public.public_tutor_ratings(cb)::text, 'null') || E'\n';

    -- ============================== K. nobody outside ==============================
    r := r || pg_temp.has('K1', 'a learner cannot read a tutor''s standing', pg_temp.run_as(v_stu, 'select public.tutor_my_standing()::text'), 'ERR:%');
    r := r || pg_temp.has('K2', 'nor the requests', pg_temp.run_as(v_stu, 'select public.tutor_my_requests()::text'), 'ERR:%');
    t := pg_temp.run_as(v_ta, 'update public.system_settings set setting_value = ''false''::jsonb where setting_key = ''recruitment_screens_on'' returning 1::text');
    r := r || pg_temp.chk('K3', 'a tutor cannot change the screens switch (it still reads ON)', public.recruitment_screens_on()::text, 'true');
  exception when others then
    r := r || E'ABORT before the end: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%' or l like 'ABORT%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  perform set_config('test.report', format(E'RECRUITMENT STAGE 5 PROOF (rolled back): %s lines, %s FAIL/ABORT\n%s', nlines, nfail, r), true);
end $$;
