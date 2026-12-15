-- Rolled-back proof of the three stage 2 migrations of the recruitment standards (9 Dec 2026, PM line 170):
--   20261223110000_lesson_subject_grade_snapshot.sql, 20261223110100_valid_rated_lesson.sql, 20261223110200_assessment_engine.sql
-- They sit on the stage 1 migrations (20261223100000 to 100400) and on every older migration, so run them in ONE rolled-back statement:
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/recruitment_stage2.sql <older migrations a database lacks> <stage 1 files> <the three stage 2 files>
-- Fixtures are made-up people (example.invalid). Groups:
--   A snapshot columns and the backfill     B valid rated lesson and room evidence     C switch OFF = nothing changes
--   D early demotion, floor and freeze      E ten lessons with one low rating passes   F Level 1 failure = account review
--   G 4.70 average with a ceiling           H new window, re-promotion, second failure  I admin-assigned level, drift, my progress
--   J the notice                            K nobody outside can read or write the new tables
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  v_off uuid := gen_random_uuid();   -- verification officer
  v_sup uuid := gen_random_uuid();   -- support agent
  v_stu uuid := gen_random_uuid();   -- the learner who rates every lesson
  v_ta uuid := gen_random_uuid();    -- early demotion
  v_tb uuid := gen_random_uuid();    -- ten lessons, one low
  v_tc uuid := gen_random_uuid();    -- bottom level
  v_td uuid := gen_random_uuid();    -- high average with a ceiling
  v_te uuid := gen_random_uuid();    -- second window passed, re-promotion
  v_tf uuid := gen_random_uuid();    -- second failure
  v_tg uuid := gen_random_uuid();    -- snapshots, evidence, unrated lessons
  v_th uuid := gen_random_uuid();    -- engine off
  v_ti uuid := gen_random_uuid();    -- admin-assigned level
  v_tj uuid := gen_random_uuid();    -- the freeze and the window failure in the same recalculation
  v_enr uuid;
  s uuid; s2 uuid; rv uuid; rm uuid; v_case uuid;
  i int; n int;
  t text; u text;
  v_floor constant text := '2C';
  v_below text;
  v_below2 text;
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
      create function pg_temp.q(p_sql text) returns text language plpgsql as $f$
      declare v text;
      begin execute p_sql into v; return coalesce(v, 'null'); end $f$ $mk$;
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
    -- the learner's lesson, completed p_days_ago days ago; p_evid 'admin' (officer confirmation), 'room' (both admitted) or null (none); p_rating null = not rated
    execute $mk$
      create function pg_temp.lesson(p_tutor uuid, p_stu uuid, p_days_ago numeric, p_rating int, p_evid text, p_enr uuid default null) returns uuid language plpgsql as $f$
      declare v_s uuid; v_rm uuid; v_done timestamptz := now() - make_interval(secs => (p_days_ago * 86400)::int);
      begin
        insert into public.sessions (student_id, tutor_id, booked_by_profile_id, scheduled_start, duration_hours, hourly_rate_charged, platform_commission_pct,
                                     gross_amount, tutor_payout_amount, status, completed_at, enrollment_id)
        values (p_stu, p_tutor, p_stu, v_done - interval '1 hour', 1, 300, 20, 300, 240, 'completed', v_done, p_enr) returning id into v_s;
        if p_evid = 'admin' then
          insert into public.session_admin_confirmations (session_id, note) values (v_s, 'fixture lesson confirmed');
        elsif p_evid = 'room' then
          insert into public.video_rooms (code, host_id, session_id, expires_at) values (translate(upper(substr(md5(v_s::text), 1, 8)), '01', 'GH'), p_tutor, v_s, now() + interval '1 day') returning id into v_rm;
          insert into public.video_room_members (room_id, profile_id, status, admitted_at) values (v_rm, p_tutor, 'left', v_done - interval '50 minutes'), (v_rm, p_stu, 'left', v_done - interval '50 minutes');
        end if;
        if p_rating is not null then
          insert into public.reviews (session_id, tutor_id, student_id, rating, comment, created_at) values (v_s, p_tutor, p_stu, p_rating, 'zz fixture', v_done + interval '10 minutes');
        end if;
        return v_s;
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
      create function pg_temp.notes(p_t uuid, p_title text) returns text language sql as $f$ select count(*)::text from public.notifications where profile_id = p_t and title = p_title $f$ $mk$;

    -- the Module 7 rule is off in production and may be on in an older database: this proof is about the recruitment rules
    insert into public.system_settings (setting_key, setting_value) values ('module7_gate_on', 'false'::jsonb)
      on conflict (setting_key) do update set setting_value = excluded.setting_value;
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'rs2.' || x.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', x.role, 'first_name', x.k, 'surname', 'Rs2', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (v_off, 'officer', 'student'), (v_sup, 'support', 'student'), (v_stu, 'learner', 'student'),
                   (v_ta, 'ta', 'tutor'), (v_tb, 'tb', 'tutor'), (v_tc, 'tc', 'tutor'), (v_td, 'td', 'tutor'), (v_te, 'te', 'tutor'),
                   (v_tf, 'tf', 'tutor'), (v_tg, 'tg', 'tutor'), (v_th, 'th', 'tutor'), (v_ti, 'ti', 'tutor'), (v_tj, 'tj', 'tutor')) x(id, k, role);
    update public.profiles set date_of_birth = adult::date where id in (v_stu, v_ta, v_tb, v_tc, v_td, v_te, v_tf, v_tg, v_th, v_ti, v_tj);
    insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
      (v_off, 'Vic', 'Officer', 'rs2.officer.' || uid || '@example.invalid', '', 'verification_officer', true),
      (v_sup, 'Sam', 'Support', 'rs2.support.' || uid || '@example.invalid', '', 'support_agent', true);
    -- every fixture tutor holds the credential floor 2C (so ordinary maintenance wants 2C), unless a group changes that
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = v_floor, credential_floor_sub_tier_id = v_floor, is_verified = true
     where id in (v_ta, v_tb, v_te, v_tf, v_tg, v_th, v_ti, v_td, v_tj);
    update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A', credential_floor_sub_tier_id = null, is_verified = true where id = v_tc;
    v_below := public.level_below(v_floor);
    v_below2 := public.level_below(v_below);
    insert into public.student_subject_enrollments (student_id, subject_name, grade_level) values (v_stu, 'Zorology', 'Grade 10') returning id into v_enr;
    r := r || pg_temp.chk('S0', 'setup: floor 2C, the level below it, the engine switch', v_floor || ' ' || v_below || ' ' || public.assessment_engine_on()::text, '2C 2B false');

    -- ============================== A. snapshot columns and the backfill ==============================
    s := pg_temp.lesson(v_tg, v_stu, 90, 5, null, v_enr);
    r := r || pg_temp.chk('A1', 'a lesson booked with an enrolment carries its subject and grade', (select subject_name || '/' || grade_level from public.sessions where id = s), 'Zorology/Grade 10');
    r := r || pg_temp.chk('A2', 'its review carries them too', (select subject_name || '/' || grade_level from public.reviews where session_id = s), 'Zorology/Grade 10');
    s2 := pg_temp.lesson(v_tg, v_stu, 89, 5, null, null);
    r := r || pg_temp.chk('A3', 'a lesson booked without an enrolment has no subject (nothing invented)', (select coalesce(subject_name, 'null') || '/' || coalesce(grade_level, 'null') from public.sessions where id = s2), 'null/null');
    update public.student_subject_enrollments set subject_name = 'Changed', grade_level = 'Grade 8' where id = v_enr;
    r := r || pg_temp.chk('A4', 'changing the enrolment later does not change the old lesson', (select subject_name || '/' || grade_level from public.sessions where id = s), 'Zorology/Grade 10');
    update public.student_subject_enrollments set subject_name = 'Zorology', grade_level = 'Grade 10' where id = v_enr;
    -- for this proof only (rolled back): let a signed-in user update these two tables, so the guard is what stops the change
    grant update on public.sessions, public.reviews to authenticated;
    create policy zz_test_upd_sessions on public.sessions for update to authenticated using (true) with check (true);
    create policy zz_test_upd_reviews on public.reviews for update to authenticated using (true) with check (true);
    t := pg_temp.run_as(v_stu, format('with x as (update public.sessions set subject_name = %L, duration_hours = 1 where id = %L::uuid returning 1) select count(*)::text from x', 'Forged', s));
    r := r || pg_temp.chk('A5', 'a browser can update the lesson but cannot rewrite the subject', (t = '1')::text || ' ' || (select subject_name from public.sessions where id = s) || ' [' || t || ']', 'true Zorology [1]');
    t := pg_temp.run_as(v_stu, format('with x as (update public.reviews set grade_level = %L, comment = %L where session_id = %L::uuid returning 1) select count(*)::text from x', 'Forged', 'edited', s));
    r := r || pg_temp.chk('A6', 'nor on the review', (t = '1')::text || ' ' || (select grade_level || '/' || comment from public.reviews where session_id = s) || ' [' || t || ']', 'true Grade 10/edited [1]');
    -- the backfill, as written in the migration, restores a row that was empty
    update public.sessions set subject_name = null, grade_level = null where id = s;
    update public.reviews set subject_name = null, grade_level = null where session_id = s;
    update public.sessions x set subject_name = e.subject_name, grade_level = e.grade_level
      from public.student_subject_enrollments e where e.id = x.enrollment_id and x.subject_name is null and x.grade_level is null;
    update public.reviews y set subject_name = x.subject_name, grade_level = x.grade_level
      from public.sessions x where x.id = y.session_id and y.subject_name is null and y.grade_level is null and x.subject_name is not null;
    r := r || pg_temp.chk('A7', 'the backfill restores a lesson and its review that have an enrolment; one without stays empty',
      (select x.subject_name || '/' || y.subject_name from public.sessions x join public.reviews y on y.session_id = x.id where x.id = s) || ' ' ||
      (select coalesce(subject_name, 'null') from public.sessions where id = s2), 'Zorology/Zorology null');

    -- ============================== B. valid rated lesson and room evidence ==============================
    s := pg_temp.lesson(v_tg, v_stu, 80, 4, null);
    rv := (select id from public.reviews where session_id = s);
    r := r || pg_temp.chk('B1', 'a rating with no room evidence and no confirmation is not a valid rated lesson', public.review_is_valid_rated(rv)::text, 'false');
    r := r || pg_temp.chk('B2', 'it is listed for an officer', pg_temp.run_as(v_off, format('select count(*)::text from public.admin_rated_lessons_without_evidence() where review_id = %L::uuid', rv)), '1');
    r := r || pg_temp.has('B3', 'a support agent cannot list them', pg_temp.run_as(v_sup, 'select count(*)::text from public.admin_rated_lessons_without_evidence()'), 'ERR:%');
    r := r || pg_temp.has('B4', 'a tutor cannot confirm a lesson', pg_temp.run_as(v_tg, format('select public.admin_confirm_lesson(%L::uuid, %L)::text', s, 'I was there honestly')), 'ERR:%');
    r := r || pg_temp.chk('B5', 'the officer confirms it by hand (the level step runs)', pg_temp.run_as(v_off, format('select public.admin_confirm_lesson(%L::uuid, %L)::text', s, 'seen in the room log')), '');
    r := r || pg_temp.chk('B6', 'now it is a valid rated lesson', public.review_is_valid_rated(rv)::text, 'true');
    s := pg_temp.lesson(v_tg, v_stu, 70, 4, 'room');
    r := r || pg_temp.chk('B7', 'a lesson where the tutor and the learner were both admitted to the room is valid without a confirmation', public.review_is_valid_rated((select id from public.reviews where session_id = s))::text, 'true');
    s2 := pg_temp.lesson(v_tg, v_stu, 60, 4, null);
    insert into public.video_rooms (code, host_id, session_id, expires_at) values ('ZZZZZZZA', v_tg, s2, now() + interval '1 day') returning id into rm;
    insert into public.video_room_members (room_id, profile_id, status, admitted_at) values (rm, v_tg, 'left', now() - interval '60 days');
    r := r || pg_temp.chk('B8', 'a room only the tutor entered is no evidence', public.review_is_valid_rated((select id from public.reviews where session_id = s2))::text, 'false');
    insert into public.review_invalidations (review_id, reason) values ((select id from public.reviews where session_id = s), 'fixture: invalidated');
    r := r || pg_temp.chk('B9', 'an invalidated review is not valid', public.review_is_valid_rated((select id from public.reviews where session_id = s))::text, 'false');
    r := r || pg_temp.chk('B10', 'the tutor has completed lessons and fewer valid rated lessons, kept separately (engine off: counters not kept yet)',
      public.assessment_engine_on()::text || ' ' || (select count(*) from public.sessions where tutor_id = v_tg and status = 'completed') || ' ' || (select count(*) from public.reviews rr where rr.tutor_id = v_tg and public.review_is_valid_rated(rr.id)), 'false 5 1');

    -- ============================== C. switch OFF: the engine does nothing ==============================
    update public.tutor_profiles set current_sub_tier_id = v_floor where id = v_th;
    for i in 1..6 loop
      perform pg_temp.lesson(v_th, v_stu, 50 - i, case when i in (2, 4) then 1 else 5 end, 'admin');
    end loop;
    r := r || pg_temp.chk('C1', 'two low ratings with the switch OFF: no window, no ceiling, no counters', pg_temp.win(v_th) || ' ' || pg_temp.ceil(v_th) || ' ' || (select count(*) from public.tutor_lesson_counters where tutor_id = v_th), 'none none 0');
    r := r || pg_temp.chk('C2', 'the old level code ran (credential floor holds the level)', pg_temp.lvl(v_th), v_floor);
    r := r || pg_temp.chk('C3', 'no notice says the level changed, none says account review', pg_temp.notes(v_th, 'Your tutor level has changed') || ' ' || pg_temp.notes(v_th, 'Your account is being reviewed'), '0 0');
    r := r || pg_temp.chk('C4', 'the legacy function and the wrapper both exist', (to_regprocedure('public.fn_recalculate_tutor_tier_legacy(uuid)') is not null)::text || ' ' || (to_regprocedure('public.fn_recalculate_tutor_tier(uuid)') is not null)::text, 'true true');

    -- from here the switch is ON
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'assessment_engine_on';
    r := r || pg_temp.chk('C5', 'the switch reads ON', public.assessment_engine_on()::text, 'true');
    perform public.fn_recalculate_tutor_tier(v_th);
    r := r || pg_temp.chk('C6', 'turning it on and recalculating picks up the history in order: ratings 5,1,5,1 fail the window at the 4th lesson', pg_temp.win(v_th), '1:failed:4/2:2C 2:open:2/0:2B:after');

    -- ============================== D. early demotion, credential floor, freeze ==============================
    for i in 1..3 loop perform pg_temp.lesson(v_ta, v_stu, 50 - i, 5, 'admin'); end loop;
    r := r || pg_temp.chk('D1', 'three good lessons: window 1 open at 3/0, level unchanged', pg_temp.win(v_ta) || ' ' || pg_temp.lvl(v_ta), '1:open:3/0:2C 2C');
    perform pg_temp.lesson(v_ta, v_stu, 46, 3, 'admin');
    r := r || pg_temp.chk('D2', 'one 3-star rating is one low: nothing yet', pg_temp.win(v_ta) || ' ' || pg_temp.lvl(v_ta), '1:open:4/1:2C 2C');
    perform pg_temp.lesson(v_ta, v_stu, 45, 5, 'admin');
    perform pg_temp.lesson(v_ta, v_stu, 44, 1, 'admin');
    r := r || pg_temp.chk('D3', 'the second low (1 star, 6th lesson) fails the window at once and moves the tutor down ONE level', pg_temp.win(v_ta) || ' ' || pg_temp.lvl(v_ta), '1:failed:6/2:2C 2:open:0/0:2B:after ' || v_below);
    r := r || pg_temp.chk('D4', 'the ceiling is that one level (it beat the credential floor and the rating freeze)', pg_temp.ceil(v_ta) || ' ' || (select tier_frozen::text from public.tutor_profiles where id = v_ta), v_below || ' true');
    r := r || pg_temp.chk('D5', 'the decision is in the audit chain: failed, opened, level changed (ordinary result was the floor)',
      (select string_agg(event, ',' order by event) from public.tutor_assessment_events where tutor_id = v_ta) || ' | ' ||
      (select detail ->> 'ordinary_result' || '>' || (detail ->> 'to') from public.tutor_assessment_events where tutor_id = v_ta and event = 'level_changed' order by created_at desc, id desc limit 1),
      'level_changed,window_failed,window_opened,window_opened | 2C>' || v_below);
    r := r || pg_temp.chk('D6', 'the log row is a DEMOTION with the new wording (levels from the data)', (select action_type || ': ' || message from public.tutor_progression_logs
      where tutor_id = v_ta and action_type = 'DEMOTION' order by created_at desc limit 1), 'DEMOTION: Your tutor level has changed from 2C to ' || v_below || '. Two of the ten rated lessons we look at were rated 3 stars or lower, so your level steps down by one. A new set of ten rated lessons starts now. Your qualifications and the subjects you are approved for are not affected.');
    -- later good ratings cannot undo it
    for i in 1..3 loop perform pg_temp.lesson(v_ta, v_stu, 40 - i, 5, 'admin'); end loop;
    r := r || pg_temp.chk('D7', 'three more good lessons: still the lower level, window 2 counts them (3/0)', pg_temp.win(v_ta) || ' ' || pg_temp.lvl(v_ta), '1:failed:6/2:2C 2:open:3/0:2B:after ' || v_below);
    r := r || pg_temp.chk('D8', 'each rating was used once: ratings rows = 9, window 1 holds 6', (select count(*) from public.tutor_assessment_ratings where tutor_id = v_ta) || ' ' || (select count(*) from public.tutor_assessment_ratings x join public.tutor_assessment_windows w on w.id = x.window_id where w.tutor_id = v_ta and w.window_no = 1), '9 6');
    r := r || pg_temp.chk('D9', 'counters: completed and valid rated lessons are kept apart',
      (select completed_lessons || '/' || valid_rated_lessons from public.tutor_lesson_counters where tutor_id = v_ta), '9/9');

    -- ============================== E. ten lessons, one low: passed, and a later low does not fail it ==============================
    for i in 1..10 loop perform pg_temp.lesson(v_tb, v_stu, 60 - i, case when i = 3 then 2 else 5 end, 'admin'); end loop;
    r := r || pg_temp.chk('E1', 'ten valid rated lessons with one low: the window is passed, level unchanged, no ceiling', pg_temp.win(v_tb) || ' ' || pg_temp.lvl(v_tb) || ' ' || pg_temp.ceil(v_tb), '1:passed:10/1:2C 2C none');
    perform pg_temp.lesson(v_tb, v_stu, 40, 1, 'admin');
    r := r || pg_temp.chk('E2', 'an 11th lesson with a low rating is outside the window: no new window, no demotion', pg_temp.win(v_tb) || ' ' || pg_temp.lvl(v_tb), '1:passed:10/1:2C 2C');
    -- unrated lessons and lessons without evidence are neutral
    for i in 1..4 loop perform pg_temp.lesson(v_tc, v_stu, 70 - i, null, null); end loop;
    for i in 1..3 loop perform pg_temp.lesson(v_tc, v_stu, 60 - i, 1, null); end loop;
    perform public.fn_recalculate_tutor_tier(v_tc);
    r := r || pg_temp.chk('E3', 'unrated lessons and low ratings with no evidence are neutral: no window opens, counters keep them apart',
      pg_temp.win(v_tc) || ' ' || (select completed_lessons || '/' || valid_rated_lessons from public.tutor_lesson_counters where tutor_id = v_tc), 'none 7/0');

    -- ============================== F. Level 1 failure = account review, no automatic suspension ==============================
    for i in 1..4 loop perform pg_temp.lesson(v_tc, v_stu, 30 - i, case when i in (2, 3) then 2 else 5 end, 'admin'); end loop;
    r := r || pg_temp.chk('F1', 'two lows at the bottom level fail the window; there is no lower level, so nothing moves', pg_temp.win(v_tc) || ' ' || pg_temp.lvl(v_tc), '1:failed:3/2:1A 2:open:1/0:1A:after 1A');
    select id into v_case from public.tutor_account_review_cases where tutor_id = v_tc and status = 'open';
    r := r || pg_temp.chk('F2', 'an account review case was opened for an officer (and only one)', (select count(*) from public.tutor_account_review_cases where tutor_id = v_tc)::text || ' ' || (v_case is not null)::text, '1 true');
    r := r || pg_temp.chk('F3', 'the tutor got one bell notice, and no DEMOTION row or level-changed notice',
      pg_temp.notes(v_tc, 'Your account is being reviewed') || ' ' || pg_temp.notes(v_tc, 'Your tutor level has changed') || ' ' || (select count(*) from public.tutor_progression_logs where tutor_id = v_tc and action_type = 'DEMOTION'), '1 0 0');
    r := r || pg_temp.chk('F4', 'nothing was suspended or restricted on its own', (select is_verified::text || ' ' || onboarding_status::text from public.tutor_profiles where id = v_tc), 'true ' || (select onboarding_status::text from public.tutor_profiles where id = v_tc));
    r := r || pg_temp.chk('F5', 'a further failure does not open a second case while one is open',
      (select count(*) from (select pg_temp.lesson(v_tc, v_stu, 20 - g, 1, 'admin') from generate_series(1, 2) g) q)::text || ' ' || (select count(*) from public.tutor_account_review_cases where tutor_id = v_tc and status = 'open'), '2 1');
    r := r || pg_temp.has('F6', 'a support agent cannot close it', pg_temp.run_as(v_sup, format('select public.admin_close_account_review(%L::uuid, %L, %L)::text', v_case, 'warning', 'a warning has been given')), 'ERR:%');
    r := r || pg_temp.chk('F7', 'the officer closes it with a recorded outcome', pg_temp.run_as(v_off, format('select public.admin_close_account_review(%L::uuid, %L, %L)::text', v_case, 'warning', 'a warning has been given')), '');
    r := r || pg_temp.chk('F8', 'closed with that outcome', (select status || '/' || outcome from public.tutor_account_review_cases where id = v_case), 'closed/warning');

    -- ============================== G. a 4.70 average does not stop the demotion ==============================
    update public.tutor_profiles set current_sub_tier_id = v_floor where id = v_td;
    for i in 1..30 loop perform pg_temp.lesson(v_td, v_stu, 150 - i, 5, null); end loop;   -- thirty five-star ratings with no evidence: neutral for the window, in the average
    r := r || pg_temp.chk('G1', 'thirty ratings without evidence: no window, high average', pg_temp.win(v_td) || ' ' || (select avg_rating::text from public.tutor_profiles where id = v_td), 'none 5.00');
    perform pg_temp.lesson(v_td, v_stu, 100, 3, 'admin');
    perform pg_temp.lesson(v_td, v_stu, 99, 2, 'admin');
    r := r || pg_temp.chk('G2', 'two lows still fail the window and demote one level although the average is well above 4.70', pg_temp.win(v_td) || ' ' || pg_temp.lvl(v_td) || ' ' || (select (avg_rating > 4.7)::text || '/' || tier_frozen::text from public.tutor_profiles where id = v_td), '1:failed:2/2:2C 2:open:0/0:2B:after ' || v_below || ' true/false');

    -- ============================== H. a new window, re-promotion, second failure ==============================
    for i in 1..20 loop perform pg_temp.lesson(v_te, v_stu, 200 - i, 5, null); end loop;   -- twenty five-star ratings with no evidence: the average stays high, the window ignores them
    for i in 1..10 loop perform pg_temp.lesson(v_te, v_stu, 80 - i, case when i in (1, 2) then 1 else 5 end, 'admin'); end loop;
    r := r || pg_temp.chk('H1', 'tutor te: first window failed at the 2nd lesson (two 1-star), demoted, new window holds the other eight', pg_temp.win(v_te) || ' ' || pg_temp.lvl(v_te), '1:failed:2/2:2C 2:open:8/0:2B:after ' || v_below);
    perform pg_temp.lesson(v_te, v_stu, 60, 5, 'admin');
    r := r || pg_temp.chk('H2', 'still held down at 9 of 10', pg_temp.lvl(v_te) || ' ' || pg_temp.ceil(v_te), v_below || ' ' || v_below);
    perform pg_temp.lesson(v_te, v_stu, 59, 5, 'admin');
    r := r || pg_temp.chk('H3', 'the second window is passed at ten: the ceiling is lifted and the ordinary rules decide (the floor gives the level back)', pg_temp.win(v_te) || ' ' || pg_temp.ceil(v_te) || ' ' || pg_temp.lvl(v_te), '1:failed:2/2:2C 2:passed:10/0:2B:after none 2C');
    r := r || pg_temp.chk('H4', 'the way back is a promotion with its own notice title', (select count(*)::text from public.tutor_progression_logs where tutor_id = v_te and action_type = 'PROMOTION') || ' ' || pg_temp.notes(v_te, 'Tier upgraded!'), '1 1');   -- counted, not 'the last row': every row of one rolled-back run has the same time

    for i in 1..3 loop perform pg_temp.lesson(v_tf, v_stu, 90 - i, 1, 'admin'); end loop;
    r := r || pg_temp.chk('H5', 'tutor tf: two lows fail window 1 (2C to the level below); the third 1-star belongs to window 2', pg_temp.win(v_tf) || ' ' || pg_temp.lvl(v_tf), '1:failed:2/2:2C 2:open:1/1:2B:after ' || v_below);
    perform pg_temp.lesson(v_tf, v_stu, 80, 2, 'admin');
    r := r || pg_temp.chk('H6', 'a second failure in the new window demotes one more level from where the window opened', pg_temp.win(v_tf) || ' ' || pg_temp.lvl(v_tf) || ' ' || pg_temp.ceil(v_tf), '1:failed:2/2:2C 2:failed:2/2:2B:after 3:open:0/0:' || v_below2 || ':after ' || v_below2 || ' ' || v_below2);
    r := r || pg_temp.chk('H7', 'each demotion sent one notice titled "Your tutor level has changed", and none of the old generic ones carries the level wording',
      pg_temp.notes(v_tf, 'Your tutor level has changed') || ' ' || (select count(*) from public.notifications where profile_id = v_tf and title = 'Account update' and body like 'Your tutor level%'), '2 0');

    -- ============================== I. an admin-assigned level is not protected; drift; my progress ==============================
    for i in 1..3 loop perform pg_temp.lesson(v_ti, v_stu, 90 - i, 1, 'admin'); end loop;
    update public.tutor_profiles set current_sub_tier_id = v_floor where id = v_ti;
    perform public.fn_recalculate_tutor_tier(v_ti);
    r := r || pg_temp.chk('I1', 'an officer sets the old level by hand over a ceiling: the next recalculation puts the ceiling back', pg_temp.lvl(v_ti) || ' ' || pg_temp.ceil(v_ti), v_below || ' ' || v_below);
    update public.tutor_profiles set current_sub_tier_id = v_floor where id = v_ti;
    perform public.tutor_drift_scan();
    r := r || pg_temp.chk('I2', 'the drift check flags a level above the ceiling as unexplained', (select count(*)::text from public.tutor_drift_findings where tutor_id = v_ti and kind = 'level_unexplained' and resolved_at is null), '1');
    perform public.fn_recalculate_tutor_tier(v_ti);
    perform public.tutor_drift_scan();
    r := r || pg_temp.chk('I3', 'and not once the level is back under the ceiling', (select count(*)::text from public.tutor_drift_findings where tutor_id = v_ti and kind = 'level_unexplained' and resolved_at is null), '0');
    t := pg_temp.run_as(v_ti, 'select public.my_level_progress()::text');
    r := r || pg_temp.chk('I4', 'the tutor''s own progress says the level is held by the assessment, with the ceiling', (t like '%"held_by_assessment": true%')::text || ' ' || (t like '%"ceiling": "' || v_below || '"%')::text, 'true true');
    t := pg_temp.run_as(v_tb, 'select public.my_level_progress()::text');
    r := r || pg_temp.chk('I5', 'a tutor with no ceiling sees no such key', (t like '%held_by_assessment%')::text, 'false');

    -- ============================== J. the notice ==============================
    r := r || pg_temp.chk('J1', 'a demotion bell notice: one, titled Your tutor level has changed, carrying the data wording',
      (select count(*) || ' ' || bool_and(body like 'Your tutor level has changed from 2C to ' || v_below || '.%')::text from public.notifications where profile_id = v_ta and title = 'Your tutor level has changed'), '1 true');
    r := r || pg_temp.chk('J2', 'no second generic notice for it (the rating freeze keeps its own, older notice)', (select count(*) from public.notifications where profile_id = v_ta and title = 'Account update' and body like 'Your tutor level%')::text, '0');
    -- PM line 172 (a): one notice per event. Tutor tj: eight unrated-evidence 5s (neutral for the window, in the average), then a valid 4, a valid 3 (one low), then a valid 1:
    -- the average is 4.70 before the last lesson (no freeze yet) and 4.36 after it, so the window failure and the rating freeze land in the SAME recalculation.
    for i in 1..8 loop perform pg_temp.lesson(v_tj, v_stu, 200 - i, 5, null); end loop;
    perform pg_temp.lesson(v_tj, v_stu, 190, 4, 'admin');
    perform pg_temp.lesson(v_tj, v_stu, 189, 3, 'admin');
    r := r || pg_temp.chk('L0', 'before the last lesson: window open at 2/1, no freeze, no notice', pg_temp.win(v_tj) || ' ' || (select tier_frozen::text from public.tutor_profiles where id = v_tj) || ' ' || (select count(*)::text from public.notifications where profile_id = v_tj and type like 'tier\_%'), '1:open:2/1:2C false 0');
    perform pg_temp.lesson(v_tj, v_stu, 188, 1, 'admin');
    r := r || pg_temp.chk('L1', 'the window failure and the rating freeze in one recalculation: ONE notice (the demotion), no freeze notice, the freeze itself applied, recorded in the history',
      (select count(*)::text from public.notifications where profile_id = v_tj and type like 'tier\_%') || ' ' || (select count(*)::text from public.notifications where profile_id = v_tj and type = 'tier_freeze') || ' ' ||
      (select tier_frozen::text from public.tutor_profiles where id = v_tj) || ' ' || (select count(*)::text from public.tutor_assessment_events where tutor_id = v_tj and event = 'freeze_applied') || ' ' || pg_temp.lvl(v_tj), '1 0 true 1 ' || v_below);
    r := r || pg_temp.chk('L2', 'a freeze that is NOT part of a window event still writes its own notice (tutor tb: frozen at lesson 3, free again at lesson 10, frozen again at lesson 11: two freeze events, two notices, no window failure among them)',
      (select count(*)::text from public.notifications where profile_id = v_tb and type = 'tier_freeze') || ' ' || (select tier_frozen::text from public.tutor_profiles where id = v_tb), '2 true');
    update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'assessment_engine_on';
    insert into public.tutor_progression_logs (tutor_id, old_sub_tier, new_sub_tier, action_type, message) values (v_tg, '2C', '2B', 'DEMOTION', 'fixture demotion');
    r := r || pg_temp.chk('J3', 'with the switch OFF a demotion keeps the old title', (select title from public.notifications where profile_id = v_tg and body = 'fixture demotion'), 'Account update');
    r := r || pg_temp.chk('J4', 'and my_level_progress shows no assessment keys', (pg_temp.run_as(v_ta, 'select public.my_level_progress()::text') like '%held_by_assessment%')::text, 'false');
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'assessment_engine_on';

    -- ============================== K. nobody outside can read or write the new tables ==============================
    for t in select unnest(array['tutor_assessment_windows', 'tutor_assessment_ratings', 'tutor_level_ceilings', 'tutor_assessment_events',
                                 'tutor_account_review_cases', 'tutor_lesson_counters', 'session_admin_confirmations', 'review_invalidations']) loop
      r := r || pg_temp.has('K1', 'a signed-in tutor cannot read ' || t, pg_temp.run_as(v_ta, format('select count(*)::text from public.%I', t)), 'ERR: permission denied%');
    end loop;
    r := r || pg_temp.has('K2', 'a tutor cannot write a ceiling', pg_temp.run_as(v_ta, format('insert into public.tutor_level_ceilings (tutor_id, ceiling_sub_tier_id) values (%L::uuid, %L)', v_ta, '4D')), 'ERR: permission denied%');
    r := r || pg_temp.has('K3', 'an officer reads the story of a tutor through the function', pg_temp.run_as(v_off, format('select (public.admin_tutor_assessment(%L::uuid) -> %L ->> 0)::text', v_ta, 'windows')), '%"status": "failed"%');
    r := r || pg_temp.has('K4', 'a support agent cannot', pg_temp.run_as(v_sup, format('select public.admin_tutor_assessment(%L::uuid)::text', v_ta)), 'ERR:%');
    r := r || pg_temp.has('K5', 'a tutor cannot call the level functions', pg_temp.run_as(v_ta, format('select public.fn_recalculate_tutor_tier(%L::uuid)::text', v_ta)), 'ERR: permission denied%');
    r := r || pg_temp.has('K6', 'nor the window step', pg_temp.run_as(v_ta, format('select public.fn_assessment_step(%L::uuid)::text', v_ta)), 'ERR: permission denied%');
  exception when others then
    r := r || E'ABORT before the end: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%' or l like 'ABORT%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  perform set_config('test.report', format(E'RECRUITMENT STAGE 2 PROOF (rolled back): %s lines, %s FAIL/ABORT\n%s', nlines, nfail, r), true);
end $$;
