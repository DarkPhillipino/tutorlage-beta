-- Rolled-back proof of stage 4, parts 2 to 4, of the recruitment standards (10 Dec 2026, PM line 173 (C) 2 to 5):
--   20261223130200_rating_disputes.sql, 20261223130300_reinstatement.sql, 20261223130400_level_reconciliation.sql
-- They sit on the room evidence migrations (20261223130000, 130100), on stages 1 to 3 and on every older migration, so run them in ONE rolled-back statement:
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/recruitment_stage4.sql <older migrations a database lacks> <stage 1 to 3 files> <the five stage 4 files>
-- Fixtures are made-up people (example.invalid). Groups:
--   O all three switches OFF: nothing is open to a tutor or an officer, nothing is recorded
--   D disputes: who may dispute what and when, a pending dispute still counts, keep, invalidate, the recount once, nothing twice
--   R a demotion an invalidated rating would have prevented: the case, the refusals, the restore, one notice, the audit trail, a new valid failure still demotes
--   I reinstatement: the request with evidence, reject, approve, the next five lessons, a low rating reaches an officer and suspends nothing
--   Q the officer queue and the detail screens        K nobody outside can read or write the new tables or call the inner functions
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  v_off uuid := gen_random_uuid();   -- verification officer
  v_sup uuid := gen_random_uuid();   -- support agent
  v_stu uuid := gen_random_uuid();   -- the learner who rates every lesson
  v_ta uuid := gen_random_uuid();    -- a demotion that an invalidated rating would have prevented
  v_tb uuid := gen_random_uuid();    -- disputes
  v_tc uuid := gen_random_uuid();    -- reinstatement, no low rating after it
  v_td uuid := gen_random_uuid();    -- reinstatement, a low rating after it
  v_te uuid := gen_random_uuid();    -- a later drop exists: restore refused, keep
  v_tf uuid := gen_random_uuid();    -- a lesson in no window
  v_enrZ10 uuid; v_enrQ10 uuid;
  s uuid; rv uuid; rv2 uuid; rvA uuid; rvB uuid; v_d1 uuid; v_d2 uuid; v_d3 uuid; v_case uuid; v_flag uuid; v_req uuid; v_req2 uuid; v_rec uuid;
  i int;
  t text; t2 text;
  n0 int; n1 int; n2 int; a0 int; a1 int;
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

    insert into public.system_settings (setting_key, setting_value) values ('module7_gate_on', 'false'::jsonb)
      on conflict (setting_key) do update set setting_value = excluded.setting_value;
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'rs4.' || x.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', x.role, 'first_name', x.k, 'surname', 'Rs4', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (v_off, 'officer', 'student'), (v_sup, 'support', 'student'), (v_stu, 'learner', 'student'),
                   (v_ta, 'ta', 'tutor'), (v_tb, 'tb', 'tutor'), (v_tc, 'tc', 'tutor'), (v_td, 'td', 'tutor'), (v_te, 'te', 'tutor'), (v_tf, 'tf', 'tutor')) x(id, k, role);
    update public.profiles set date_of_birth = adult::date where id in (v_stu, v_ta, v_tb, v_tc, v_td, v_te, v_tf);
    insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
      (v_off, 'Vic', 'Officer', 'rs4.officer.' || uid || '@example.invalid', '', 'verification_officer', true),
      (v_sup, 'Sam', 'Support', 'rs4.support.' || uid || '@example.invalid', '', 'support_agent', true);
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = v_floor, credential_floor_sub_tier_id = v_floor, is_verified = true
     where id in (v_ta, v_tb, v_tc, v_td, v_te, v_tf);
    insert into public.student_subject_enrollments (student_id, subject_name, grade_level) values (v_stu, 'Zorology', 'Grade 10') returning id into v_enrZ10;
    insert into public.student_subject_enrollments (student_id, subject_name, grade_level) values (v_stu, 'Quilology', 'Grade 10') returning id into v_enrQ10;
    perform pg_temp.offer(v_ta, 'Zorology', 'Grade 8', 'Grade 12');
    perform pg_temp.offer(v_tb, 'Zorology', 'Grade 8', 'Grade 12');
    perform pg_temp.offer(v_tc, 'Zorology', 'Grade 8', 'Grade 12');
    perform pg_temp.offer(v_tc, 'Quilology', 'Grade 8', 'Grade 12');
    perform pg_temp.offer(v_td, 'Zorology', 'Grade 8', 'Grade 12');
    perform pg_temp.offer(v_te, 'Zorology', 'Grade 8', 'Grade 12');
    perform pg_temp.offer(v_tf, 'Zorology', 'Grade 8', 'Grade 12');
    v_below := public.level_below(v_floor);
    v_below2 := public.level_below(v_below);

    -- ============================== O. everything OFF ==============================
    r := r || pg_temp.chk('O0', 'setup: the three stage 4 switches and the older ones read OFF',
      public.rating_disputes_on()::text || ' ' || public.reinstatement_on()::text || ' ' || public.assessment_engine_on()::text || ' ' || public.subject_monitoring_on()::text, 'false false false false');
    s := pg_temp.lesson(v_tb, v_stu, 25, 2, 'admin', v_enrZ10);
    rv := pg_temp.rev(s);
    r := r || pg_temp.has('O1', 'a tutor cannot dispute while the switch is OFF', pg_temp.run_as(v_tb, format('select public.tutor_dispute_rating(%L::uuid, %L, %L)::text', rv, 'false_allegation', 'This rating is false and here is why in plain words')), 'ERR: Disputes are not open yet');
    r := r || pg_temp.chk('O2', 'and the list of ratings they could dispute is empty', pg_temp.run_as(v_tb, 'select count(*)::text from public.tutor_my_disputable_ratings()'), '0');
    r := r || pg_temp.has('O3', 'an officer cannot invalidate', pg_temp.run_as(v_off, format('select public.admin_invalidate_review(%L::uuid, %L)::text', rv, 'testing while it is off')), 'ERR: Disputes are not switched on');
    r := r || pg_temp.chk('O4', 'a tutor sees no reinstatement options', pg_temp.run_as(v_tb, 'select count(*)::text from public.tutor_my_reinstatement_options()'), '0');
    r := r || pg_temp.has('O5', 'and cannot ask', pg_temp.run_as(v_tb, format('select public.tutor_request_reinstatement(%L, %L, %L)::text', 'zorology', 'study', 'I have done a course and here is the proof of it')), 'ERR: Reinstatement requests are not open yet');
    update public.system_settings set setting_value = 'true'::jsonb where setting_key in ('assessment_engine_on', 'subject_monitoring_on', 'rating_disputes_on');
    r := r || pg_temp.chk('O6', 'the engine, the monitor and the disputes are now ON for the rest of the proof', public.assessment_engine_on()::text || ' ' || public.subject_monitoring_on()::text || ' ' || public.rating_disputes_on()::text, 'true true true');

    -- ============================== D. disputes ==============================
    -- tb: the lesson of O (rated 2, 25 days ago), L1 rated 2 and completed 20 days ago (late), L2 rated 2 and completed 3 days ago, L3 rated 5 (2.5 days ago)
    s := pg_temp.lesson(v_tb, v_stu, 20, 2, 'admin', v_enrZ10);   rvA := pg_temp.rev(s);
    s := pg_temp.lesson(v_tb, v_stu, 3, 2, 'admin', v_enrZ10);    rvB := pg_temp.rev(s);
    s := pg_temp.lesson(v_tb, v_stu, 2.5, 5, 'admin', v_enrZ10);  rv2 := pg_temp.rev(s);
    perform public.fn_recalculate_tutor_tier(v_tb);
    r := r || pg_temp.chk('D0', 'setup: the tutor has four rated lessons: two low ones fail window 1 at the second, two more follow in window 2, no case yet', pg_temp.win(v_tb) || ' | ' || (select count(*) from public.tutor_subject_ratings where tutor_id = v_tb), '1:failed:2/2:' || v_floor || ' 2:open:2/1:' || v_below || ':after | 4');
    r := r || pg_temp.has('D1', 'a rating of five stars cannot be disputed', pg_temp.run_as(v_tb, format('select public.tutor_dispute_rating(%L::uuid, %L, %L)::text', rv2, 'false_allegation', 'This rating is wrong and here is a long reason')), 'ERR: Only a rating of 3 stars or lower%');
    r := r || pg_temp.has('D2', 'nobody can dispute another tutor''s rating', pg_temp.run_as(v_ta, format('select public.tutor_dispute_rating(%L::uuid, %L, %L)::text', rvB, 'false_allegation', 'This rating is wrong and here is a long reason')), 'ERR: No such rating');
    r := r || pg_temp.has('D3', 'a reason of a few words is refused', pg_temp.run_as(v_tb, format('select public.tutor_dispute_rating(%L::uuid, %L, %L)::text', rvB, 'false_allegation', 'unfair')), 'ERR: Tell us what is wrong%');
    r := r || pg_temp.has('D4', 'a ground that is not on the list is refused (disagreement alone is not one)', pg_temp.run_as(v_tb, format('select public.tutor_dispute_rating(%L::uuid, %L, %L)::text', rvB, 'i_disagree', 'I simply think I deserved more stars than this')), 'ERR: Choose one of the listed grounds');
    r := r || pg_temp.has('D5', 'after 7 days an ordinary ground is refused', pg_temp.run_as(v_tb, format('select public.tutor_dispute_rating(%L::uuid, %L, %L)::text', rvA, 'false_allegation', 'This rating is wrong and here is a long reason')), 'ERR: The 7 days for disputing%');
    t := pg_temp.run_as(v_tb, format('select public.tutor_dispute_rating(%L::uuid, %L, %L)::text', rvA, 'fraud', 'The learner was never in my lesson that day and I can show it'));
    r := r || pg_temp.chk('D6', 'after 7 days a serious ground (fraud) is accepted and marked late', (t ~ '^[0-9a-f-]{36}$')::text || ' ' || (select late::text from public.rating_disputes where review_id = rvA), 'true true');
    v_d1 := (select id from public.rating_disputes where review_id = rvA);
    t := pg_temp.run_as(v_tb, format('select public.tutor_dispute_rating(%L::uuid, %L, %L)::text', rvB, 'platform_failure', 'The lesson dropped out three times and the learner left early'));
    r := r || pg_temp.chk('D7', 'within 7 days an ordinary ground is accepted, not late', (t ~ '^[0-9a-f-]{36}$')::text || ' ' || (select late::text from public.rating_disputes where review_id = rvB), 'true false');
    v_d2 := (select id from public.rating_disputes where review_id = rvB);
    r := r || pg_temp.has('D8', 'one dispute per rating', pg_temp.run_as(v_tb, format('select public.tutor_dispute_rating(%L::uuid, %L, %L)::text', rvB, 'platform_failure', 'The lesson dropped out three times and the learner left early')), 'ERR: This rating has already been disputed');
    r := r || pg_temp.chk('D9', 'A PENDING DISPUTE DOES NOT EXCLUDE THE RATING: both disputed ratings still count (valid, in the window, level drop still standing)',
      public.review_is_valid_rated(rvA)::text || ' ' || public.review_is_valid_rated(rvB)::text || ' ' || (select count(*) from public.tutor_assessment_ratings where tutor_id = v_tb and voided_at is null) || ' ' || pg_temp.win(v_tb) || ' ' || pg_temp.lvl(v_tb),
      'true true 4 1:failed:2/2:' || v_floor || ' 2:open:2/1:' || v_below || ':after ' || v_below);
    r := r || pg_temp.chk('D10', 'the tutor sees their low ratings with the dispute state', pg_temp.run_as(v_tb, 'select string_agg(rating || coalesce(dispute_status, ''-'') || can_dispute::text, '','' order by rated_at) from public.tutor_my_disputable_ratings()'), '2-true,2pendingfalse,2pendingfalse');
    r := r || pg_temp.has('D11', 'a support agent cannot decide a dispute', pg_temp.run_as(v_sup, format('select public.admin_decide_rating_dispute(%L::uuid, %L, %L)::text', v_d2, 'keep', 'trying to decide without the right role')), 'ERR:%');
    r := r || pg_temp.has('D12', 'the decision needs a reason', pg_temp.run_as(v_off, format('select public.admin_decide_rating_dispute(%L::uuid, %L, %L)::text', v_d2, 'keep', 'no')), 'ERR: Say what was decided%');
    a0 := pg_temp.audit();
    t := pg_temp.run_as(v_off, format('select public.admin_decide_rating_dispute(%L::uuid, %L, %L)::text', v_d2, 'keep', 'The platform log shows the lesson ran for the full hour so the rating stands'));
    r := r || pg_temp.chk('D13', 'KEEP: the dispute is closed, the rating counts exactly as before, the tutor gets one notice, one audit line',
      t || ' ' || (select status from public.rating_disputes where id = v_d2) || ' ' || public.review_is_valid_rated(rvB)::text || ' ' || pg_temp.win(v_tb) || ' ' || pg_temp.nt(v_tb, 'rating_dispute') || ' ' || (pg_temp.audit() - a0),
      ' kept true 1:failed:2/2:' || v_floor || ' 2:open:2/1:' || v_below || ':after 1 1');
    r := r || pg_temp.has('D14', 'a decided dispute cannot be decided again', pg_temp.run_as(v_off, format('select public.admin_decide_rating_dispute(%L::uuid, %L, %L)::text', v_d2, 'invalidate', 'trying again after it was already decided')), 'ERR: That dispute is already decided');
    -- INVALIDATE: the late fraud dispute. The rating is one of the two low ratings that failed window 1, so the window loses its basis
    a0 := pg_temp.audit();
    t := pg_temp.run_as(v_off, format('select public.admin_decide_rating_dispute(%L::uuid, %L, %L)::text', v_d1, 'invalidate', 'The learner confirmed in writing that this lesson was never held'));
    r := r || pg_temp.chk('D15', 'INVALIDATE: the rating no longer counts, its window line is voided (kept for the audit), the window is recounted',
      t || ' ' || (select status from public.rating_disputes where id = v_d1) || ' ' || public.review_is_valid_rated(rvA)::text || ' ' || (select (voided_at is not null)::text from public.tutor_assessment_ratings where review_id = rvA)
        || ' ' || pg_temp.win(v_tb), ' invalidated false true 1:failed:1/1:' || v_floor || ' 2:open:2/1:' || v_below || ':after');
    r := r || pg_temp.chk('D16', 'the window had two low ratings and now has one: the level is NOT changed here, a reconciliation case is opened for an officer instead',
      pg_temp.lvl(v_tb) || ' ' || pg_temp.ceil(v_tb) || ' ' || (select count(*) from public.level_reconciliations where tutor_id = v_tb and status = 'open'), v_below || ' ' || v_below || ' 1');
    r := r || pg_temp.chk('D17', 'once: one invalidation row, one recount event, one notice to the tutor, one audit line for the decision, the counters re-run (valid rated lessons 3)',
      (select count(*) from public.review_invalidations where review_id = rvA) || ' ' || pg_temp.ev(v_tb, 'rating_invalidated') || ' ' || pg_temp.nt(v_tb, 'rating_dispute') || ' ' || (pg_temp.audit() - a0) || ' ' ||
      (select valid_rated_lessons from public.tutor_lesson_counters where tutor_id = v_tb), '1 1 2 1 3');
    -- the same invalidation again, by the officer's direct function: nothing happens a second time
    n0 := (select count(*) from public.tutor_assessment_events where tutor_id = v_tb);
    a0 := pg_temp.audit();
    t := pg_temp.run_as(v_off, format('select public.admin_invalidate_review(%L::uuid, %L)::text', rvA, 'doing the same thing again to prove nothing changes'));
    r := r || pg_temp.chk('D18', 'IDEMPOTENT: invalidating the same rating again adds no event, no notice, no audit line, no second case and changes no counter',
      t || ' ' || ((select count(*) from public.tutor_assessment_events where tutor_id = v_tb) - n0) || ' ' || pg_temp.nt(v_tb, 'rating_dispute') || ' ' || (pg_temp.audit() - a0) || ' ' || (select count(*) from public.level_reconciliations where tutor_id = v_tb) || ' ' ||
      (select valid_rated_lessons from public.tutor_lesson_counters where tutor_id = v_tb) || ' ' || pg_temp.win(v_tb), ' 0 2 0 1 3 1:failed:1/1:' || v_floor || ' 2:open:2/1:' || v_below || ':after');
    perform public.fn_recalculate_tutor_tier(v_tb);
    perform public.fn_recalculate_tutor_tier(v_tb);
    r := r || pg_temp.chk('D19', 'and recalculating again changes nothing either', pg_temp.win(v_tb) || ' ' || pg_temp.ev(v_tb, 'rating_voided') || ' ' || (select count(*) from public.level_reconciliations where tutor_id = v_tb), '1:failed:1/1:' || v_floor || ' 2:open:2/1:' || v_below || ':after 1 1');
    -- a rating that was never in a window (no proof the lesson was held) is invalidated directly
    s := pg_temp.lesson(v_tf, v_stu, 5, 1, null, v_enrZ10);
    rv := pg_temp.rev(s);
    t := pg_temp.run_as(v_off, format('select public.admin_invalidate_review(%L::uuid, %L)::text', rv, 'a fake account staged this lesson to hurt the tutor'));
    r := r || pg_temp.chk('D20', 'an officer invalidates a rating with no dispute (it was in no window): recorded once, no window changes, the tutor is told once, no case',
      t || ' ' || (select count(*) from public.review_invalidations where review_id = rv) || ' ' || pg_temp.win(v_tf) || ' ' || pg_temp.nt(v_tf, 'rating_dispute') || ' ' || (select count(*) from public.level_reconciliations where tutor_id = v_tf), ' 1 none 1 0');
    r := r || pg_temp.chk('D21', 'the event says where the rating was', (select detail ->> 'window_result' from public.tutor_assessment_events where tutor_id = v_tf and event = 'rating_invalidated'), 'not_in_window');

    -- ============================== R. a demotion an invalidated rating would have prevented ==============================
    -- ta: five rated lessons (5, 3, 5, 4, 2): the second low rating fails the window at the fifth lesson
    i := 0;
    for t in select unnest(array['5', '3', '5', '4', '2']) loop
      i := i + 1;
      s := pg_temp.lesson(v_ta, v_stu, 35 - i, t::int, 'admin', v_enrZ10);
      if i = 2 then rvA := pg_temp.rev(s); end if;
      if i = 5 then rvB := pg_temp.rev(s); end if;
    end loop;
    perform public.fn_recalculate_tutor_tier(v_ta);
    r := r || pg_temp.chk('R0', 'before: two low ratings (3 and 2 stars) failed window 1, the tutor moved down one level, the ceiling is set, the demotion notice was written once',
      pg_temp.win(v_ta) || ' | ' || pg_temp.lvl(v_ta) || ' ' || pg_temp.ceil(v_ta) || ' ' || pg_temp.nt(v_ta, 'tier_demotion'), '1:failed:5/2:' || v_floor || ' 2:open:0/0:' || v_below || ':after | ' || v_below || ' ' || v_below || ' 1');
    s := pg_temp.lesson(v_ta, v_stu, 20, 5, 'admin', v_enrZ10);
    s := pg_temp.lesson(v_ta, v_stu, 19, 4, 'admin', v_enrZ10);
    perform public.fn_recalculate_tutor_tier(v_ta);
    r := r || pg_temp.chk('R1', 'two good lessons since the drop are in the new window', pg_temp.win(v_ta), '1:failed:5/2:' || v_floor || ' 2:open:2/0:' || v_below || ':after');
    -- without any invalidation, a restore has nothing to restore
    r := r || pg_temp.has('R2', 'there is no case yet, so there is nothing to restore', pg_temp.run_as(v_off, format('select public.admin_decide_level_reconciliation(%L::uuid, %L, %L)::text', gen_random_uuid(), 'restore', 'trying a case that does not exist')), 'ERR: No such case');
    t := pg_temp.run_as(v_off, format('select public.admin_invalidate_review(%L::uuid, %L)::text', rvA, 'The 3-star review was left by an account that was not the learner'));
    v_rec := (select id from public.level_reconciliations where tutor_id = v_ta);
    r := r || pg_temp.chk('R3', 'an officer invalidates the 3-star rating: the window now has one low rating, the level and the ceiling are UNCHANGED, one open case',
      t || ' ' || pg_temp.win(v_ta) || ' | ' || pg_temp.lvl(v_ta) || ' ' || pg_temp.ceil(v_ta) || ' ' || (select status || ':' || level_before || '>' || level_after from public.level_reconciliations where id = v_rec),
      ' 1:failed:4/1:' || v_floor || ' 2:open:2/0:' || v_below || ':after | ' || v_below || ' ' || v_below || ' open:' || v_floor || '>' || v_below);
    r := r || pg_temp.chk('R4', 'the officer''s queue shows it', pg_temp.run_as(v_off, format('select count(*)::text from public.admin_subject_level_queue() q where q.item_kind = %L and q.item_id = %L::uuid and q.item_status = %L', 'level_reconciliation', v_rec, 'open')), '1');
    r := r || pg_temp.has('R5', 'a support agent cannot restore', pg_temp.run_as(v_sup, format('select public.admin_decide_level_reconciliation(%L::uuid, %L, %L)::text', v_rec, 'restore', 'trying without the right role at all')), 'ERR:%');
    r := r || pg_temp.has('R6', 'a restore needs a reason', pg_temp.run_as(v_off, format('select public.admin_decide_level_reconciliation(%L::uuid, %L, %L)::text', v_rec, 'restore', 'ok')), 'ERR: Say what was decided%');
    r := r || pg_temp.has('R7', 'the level cannot go above the one the tutor held before the drop', pg_temp.run_as(v_off, format('select public.admin_decide_level_reconciliation(%L::uuid, %L, %L, %L)::text', v_rec, 'restore', 'trying a level that is too high', '4D')), 'ERR: The level cannot be higher%');
    n0 := (select count(*) from public.notifications where profile_id = v_ta and type = 'tier_promotion');
    n1 := (select count(*) from public.tutor_progression_logs where tutor_id = v_ta and action_type = 'PROMOTION');
    a0 := pg_temp.audit();
    t := pg_temp.run_as(v_off, format('select public.admin_decide_level_reconciliation(%L::uuid, %L, %L)::text', v_rec, 'restore', 'One of the two low ratings was invalidated so the window never failed'));
    r := r || pg_temp.chk('R8', 'RESTORE: the level is back, the ceiling is gone, window 1 is open again with the ratings it kept and the ones since the drop, window 2 is superseded',
      t || ' ' || pg_temp.lvl(v_ta) || ' ' || pg_temp.ceil(v_ta) || ' | ' || pg_temp.win(v_ta), ' ' || v_floor || ' none | -1:superseded:0/0:' || v_below || ':after 1:open:6/1:' || v_floor);
    r := r || pg_temp.chk('R9', 'ONE notice and one history line for the level change, one audit line, the case closed with who and why',
      ((select count(*) from public.notifications where profile_id = v_ta and type = 'tier_promotion') - n0) || ' ' || ((select count(*) from public.tutor_progression_logs where tutor_id = v_ta and action_type = 'PROMOTION') - n1) || ' ' || (pg_temp.audit() - a0) || ' ' ||
      (select status || ':' || restored_level || ':' || (decided_by is not null)::text from public.level_reconciliations where id = v_rec), '1 1 1 restored:' || v_floor || ':true');
    r := r || pg_temp.chk('R10', 'the history keeps everything: the voided line is still there, marked, the failed window is on record in the events',
      (select count(*) from public.tutor_assessment_ratings where tutor_id = v_ta and voided_at is not null) || ' ' || pg_temp.ev(v_ta, 'window_failed') || ' ' || pg_temp.ev(v_ta, 'window_basis_lost') || ' ' || pg_temp.ev(v_ta, 'level_restored'), '1 1 1 1');
    r := r || pg_temp.has('R11', 'a restored case cannot be decided again', pg_temp.run_as(v_off, format('select public.admin_decide_level_reconciliation(%L::uuid, %L, %L)::text', v_rec, 'keep', 'trying to decide the same case twice')), 'ERR: That case is already decided');
    perform public.fn_recalculate_tutor_tier(v_ta);
    perform public.fn_recalculate_tutor_tier(v_ta);
    r := r || pg_temp.chk('R12', 'recalculating again leaves the level where it is: no second drop, no second notice', pg_temp.lvl(v_ta) || ' ' || pg_temp.win(v_ta) || ' ' || pg_temp.nt(v_ta, 'tier_demotion') || ' ' || pg_temp.nt(v_ta, 'tier_promotion'),
      v_floor || ' -1:superseded:0/0:' || v_below || ':after 1:open:6/1:' || v_floor || ' 1 ' || (n0 + 1)::text);
    -- a valid failure afterwards still demotes: a second low rating (a real one) falls in the reopened window
    s := pg_temp.lesson(v_ta, v_stu, 10, 1, 'admin', v_enrZ10);
    perform public.fn_recalculate_tutor_tier(v_ta);
    r := r || pg_temp.chk('R13', 'a later low rating that stands makes the second low in the reopened window: it fails again at that point, by the ordinary rule (level down, ceiling set)',
      pg_temp.win(v_ta) || ' | ' || pg_temp.lvl(v_ta) || ' ' || pg_temp.ceil(v_ta), '-1:superseded:0/0:' || v_below || ':after 1:failed:7/2:' || v_floor || ' 2:open:0/0:' || v_below || ':after | ' || v_below || ' ' || v_below);

    -- te: a LATER level drop exists, so restoring the first one is refused, and keep is allowed
    i := 0;
    for t in select unnest(array['5', '3', '5', '4', '2']) loop
      i := i + 1;
      s := pg_temp.lesson(v_te, v_stu, 45 - i, t::int, 'admin', v_enrZ10);
      if i = 2 then rvA := pg_temp.rev(s); end if;
    end loop;
    for i in 1..2 loop s := pg_temp.lesson(v_te, v_stu, 38 - i, 1, 'admin', v_enrZ10); end loop;
    perform public.fn_recalculate_tutor_tier(v_te);
    r := r || pg_temp.chk('R14', 'setup (te): window 1 failed, then window 2 failed on two one-star ratings: two drops', pg_temp.win(v_te) || ' | ' || pg_temp.lvl(v_te), '1:failed:5/2:' || v_floor || ' 2:failed:2/2:' || v_below || ':after 3:open:0/0:' || v_below2 || ':after | ' || v_below2);
    perform pg_temp.run_as(v_off, format('select public.admin_invalidate_review(%L::uuid, %L)::text', rvA, 'The 3-star review came from a duplicate account'));
    v_rec := (select id from public.level_reconciliations where tutor_id = v_te);
    t := pg_temp.run_as(v_off, format('select public.admin_decide_level_reconciliation(%L::uuid, %L, %L)::text', v_rec, 'restore', 'Trying to put the level back although a later drop exists'));
    r := r || pg_temp.has('R15', 'RESTORE is refused when a later drop exists (nothing changed)', t || ' | ' || pg_temp.lvl(v_te) || ' ' || (select status from public.level_reconciliations where id = v_rec), 'ERR: A later level drop exists%| ' || v_below2 || ' open');
    t := pg_temp.run_as(v_off, format('select public.admin_decide_level_reconciliation(%L::uuid, %L, %L)::text', v_rec, 'keep', 'The later valid drop justifies the lower level so it stays'));
    r := r || pg_temp.chk('R16', 'KEEP: the case closes, the level is untouched, no notice', t || ' ' || (select status from public.level_reconciliations where id = v_rec) || ' ' || pg_temp.lvl(v_te) || ' ' || pg_temp.nt(v_te, 'tier_promotion'), ' kept ' || v_below2 || ' 0');

    -- ============================== I. reinstatement ==============================
    -- tc: five lessons with two low ratings, then a third low: the flag is raised and an officer SUSPENDS the subject
    i := 0;
    for t in select unnest(array['5', '2', '5', '3', '5', '2']) loop
      i := i + 1;
      s := pg_temp.lesson(v_tc, v_stu, 80 - i, t::int, 'admin', v_enrZ10);
    end loop;
    perform public.fn_recalculate_tutor_tier(v_tc);
    v_flag := (select id from public.tutor_subject_cases where tutor_id = v_tc and kind = 'flag' and status = 'open');
    r := r || pg_temp.chk('I0', 'setup (tc): three low ratings in six: a flag, the subject is under review', pg_temp.cs(v_tc) || ' ' || pg_temp.st(v_tc, 'zorology'), 'w1 f1 r0 under_review');
    perform pg_temp.run_as(v_off, format('select public.admin_decide_subject_case(%L::uuid, %L, %L)::text', v_flag, 'suspend_subject', 'Three low ratings in six lessons and the explanations were not enough, so Zorology is suspended until the tutor shows they have worked on it'));
    r := r || pg_temp.chk('I1', 'the officer suspends the subject', pg_temp.st(v_tc, 'zorology') || ' ' || public.offering_hidden(v_tc, 'zorology')::text, 'suspended true');
    update public.tutor_subject_cases set resolved_at = now() - interval '60 days' where tutor_id = v_tc;
    update public.tutor_offering_decisions set decided_at = now() - interval '60 days' where tutor_id = v_tc;
    r := r || pg_temp.chk('I2', 'the switch for reinstatement is still OFF: the tutor sees no options and cannot ask', pg_temp.run_as(v_tc, 'select count(*)::text from public.tutor_my_reinstatement_options()') || ' ' ||
      (pg_temp.run_as(v_tc, format('select public.tutor_request_reinstatement(%L, %L, %L)::text', 'zorology', 'study', 'I have done a course and here is the proof of it')) like 'ERR: Reinstatement requests are not open yet')::text, '0 true');
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'reinstatement_on';
    r := r || pg_temp.chk('I3', 'switched on: the tutor is told the subject and the concern the officer wrote', pg_temp.run_as(v_tc, 'select subject_name || '' / '' || status || '' / '' || (concern like ''Three low ratings%'')::text from public.tutor_my_reinstatement_options()'), 'Zorology / suspended / true');
    r := r || pg_temp.has('I4', 'a subject that is open cannot be asked for', pg_temp.run_as(v_tc, format('select public.tutor_request_reinstatement(%L, %L, %L)::text', 'quilology', 'study', 'I have done a course and here is the proof of it')), 'ERR: That subject is not suspended or restricted');
    r := r || pg_temp.has('I5', 'a kind of evidence that is not listed is refused', pg_temp.run_as(v_tc, format('select public.tutor_request_reinstatement(%L, %L, %L)::text', 'zorology', 'wish', 'I have done a course and here is the proof of it')), 'ERR: Choose one of the listed kinds%');
    r := r || pg_temp.has('I6', 'a few words of evidence are refused', pg_temp.run_as(v_tc, format('select public.tutor_request_reinstatement(%L, %L, %L)::text', 'zorology', 'study', 'I studied')), 'ERR: Tell us what you have done%');
    t := pg_temp.run_as(v_tc, format('select public.tutor_request_reinstatement(%L, %L, %L)::text', 'zorology', 'training', 'I completed a course on teaching Zorology and recorded two practice lessons that I can share'));
    v_req := (select id from public.offering_reinstatement_requests where tutor_id = v_tc);
    r := r || pg_temp.chk('I7', 'a request with evidence is accepted, and a second one while it is open is refused', (t ~ '^[0-9a-f-]{36}$')::text || ' ' ||
      (pg_temp.run_as(v_tc, format('select public.tutor_request_reinstatement(%L, %L, %L)::text', 'zorology', 'study', 'I have done more reading and here is the proof of it too')) like 'ERR: You already have an open request%')::text, 'true true');
    r := r || pg_temp.has('I8', 'a support agent cannot decide it', pg_temp.run_as(v_sup, format('select public.admin_decide_reinstatement(%L::uuid, %L, %L)::text', v_req, 'approve', 'trying without the right role at all')), 'ERR:%');
    t := pg_temp.run_as(v_off, format('select public.admin_decide_reinstatement(%L::uuid, %L, %L)::text', v_req, 'reject', 'Please also send two lesson plans for Grade 10 so we can see how you prepare'));
    r := r || pg_temp.chk('I9', 'REJECT: the subject stays suspended, the tutor is told what is still needed, the history has the rejection',
      t || ' ' || pg_temp.st(v_tc, 'zorology') || ' ' || (select status from public.offering_reinstatement_requests where id = v_req) || ' ' ||
      (select count(*) from public.notifications where profile_id = v_tc and body like '%cannot reopen it yet. What we would like to see: Please also send two lesson plans%') || ' ' ||
      (select count(*) from public.tutor_offering_decisions where tutor_id = v_tc and decision = 'reinstatement_rejected'), ' suspended rejected 1 1');
    t := pg_temp.run_as(v_tc, format('select public.tutor_request_reinstatement(%L, %L, %L)::text', 'zorology', 'preparation', 'Here are two lesson plans for Grade 10 and the notes I prepared for each topic'));
    v_req2 := (select id from public.offering_reinstatement_requests where tutor_id = v_tc and status = 'open');
    r := r || pg_temp.chk('I10', 'a second request after a rejection is allowed (no fixed cap)', (t ~ '^[0-9a-f-]{36}$')::text || ' ' || (select count(*) from public.offering_reinstatement_requests where tutor_id = v_tc), 'true 2');
    n0 := (select count(*) from public.notifications where profile_id = v_tc and type = 'subject_status');
    t := pg_temp.run_as(v_off, format('select public.admin_decide_reinstatement(%L::uuid, %L, %L)::text', v_req2, 'approve', 'The lesson plans are good and the practice lessons showed the problem was preparation'));
    r := r || pg_temp.chk('I11', 'APPROVE: the subject is open again, one notice, the monitoring row is there, the whole history is kept (suspended, rejected, reinstated)',
      t || ' ' || pg_temp.st(v_tc, 'zorology') || ' ' || public.offering_hidden(v_tc, 'zorology')::text || ' ' || ((select count(*) from public.notifications where profile_id = v_tc and type = 'subject_status') - n0) || ' ' ||
      (select status from public.subject_reinstatement_monitoring where request_id = v_req2) || ' ' ||
      (select string_agg(decision, '>' order by decided_at, to_status desc) from public.tutor_offering_decisions where tutor_id = v_tc and subject_key = 'zorology' and decision in ('suspend_subject', 'reinstatement_rejected', 'reinstated')),
      ' active false 1 monitoring suspend_subject>reinstatement_rejected>reinstated');
    r := r || pg_temp.has('I12', 'an approved request cannot be decided again', pg_temp.run_as(v_off, format('select public.admin_decide_reinstatement(%L::uuid, %L, %L)::text', v_req2, 'reject', 'trying to decide the same request twice')), 'ERR: That request is already decided');
    -- the approval is backdated so the lessons below (all in the past) come after it
    update public.subject_reinstatement_monitoring set approved_at = now() - interval '15 days' where request_id = v_req2;
    update public.tutor_offering_decisions set decided_at = now() - interval '15 days' where tutor_id = v_tc and decided_at > now() - interval '1 hour';
    for i in 1..4 loop s := pg_temp.lesson(v_tc, v_stu, 14 - i, 5, 'admin', v_enrZ10); end loop;
    perform public.fn_recalculate_tutor_tier(v_tc);
    r := r || pg_temp.chk('I13', 'four good lessons after the reopening: still being watched, no flag, nothing changed', (select status from public.subject_reinstatement_monitoring where request_id = v_req2) || ' ' || pg_temp.cs(v_tc) || ' ' || pg_temp.st(v_tc, 'zorology'), 'monitoring w0 f0 r2 active');
    s := pg_temp.lesson(v_tc, v_stu, 8, 4, 'admin', v_enrZ10);
    perform public.fn_recalculate_tutor_tier(v_tc);
    r := r || pg_temp.chk('I14', 'the fifth good lesson completes the monitoring, after which ordinary monitoring carries on', (select status from public.subject_reinstatement_monitoring where request_id = v_req2) || ' ' || pg_temp.ev(v_tc, 'reinstatement_monitoring_complete'), 'completed 1');

    -- td: reinstated (through the officer's own status function), then a low rating among the next five
    perform pg_temp.run_as(v_off, format('select public.admin_set_offering_status(%L::uuid, %L, %L, null, null, %L)::text', v_td, 'zorology', 'suspended', 'Suspended after a review of the lesson recordings'));
    insert into public.offering_reinstatement_requests (tutor_id, subject_key, subject_name, status_when_asked, evidence_kind, evidence_note)
    values (v_td, 'zorology', 'Zorology', 'suspended', 'results', 'My latest results in the subject are attached and are above eighty percent') returning id into v_req;
    perform pg_temp.run_as(v_off, format('select public.admin_decide_reinstatement(%L::uuid, %L, %L)::text', v_req, 'approve', 'The new results show the subject knowledge is there'));
    update public.subject_reinstatement_monitoring set approved_at = now() - interval '15 days' where request_id = v_req;
    update public.tutor_offering_decisions set decided_at = now() - interval '15 days' where tutor_id = v_td;
    s := pg_temp.lesson(v_td, v_stu, 12, 5, 'admin', v_enrZ10);
    s := pg_temp.lesson(v_td, v_stu, 10, 3, 'admin', v_enrZ10);
    perform public.fn_recalculate_tutor_tier(v_td);
    r := r || pg_temp.chk('I15', 'ONE low rating among the first five after the reopening reaches an officer as a flag (the subject goes "under review", bookings stay open) and suspends NOTHING',
      pg_temp.cs(v_td) || ' ' || pg_temp.st(v_td, 'zorology') || ' ' || public.offering_hidden(v_td, 'zorology')::text || ' ' || (select status from public.subject_reinstatement_monitoring where request_id = v_req) || ' ' ||
      (select source from public.tutor_subject_cases where tutor_id = v_td and kind = 'flag' and status = 'open'), 'w0 f1 r0 under_review false flagged reinstatement');
    perform public.fn_recalculate_tutor_tier(v_td);
    perform public.fn_recalculate_tutor_tier(v_td);
    r := r || pg_temp.chk('I16', 'recalculating again opens no second flag and writes no second notice', pg_temp.cs(v_td) || ' ' || (select count(*) from public.tutor_offering_decisions where tutor_id = v_td and decision = 'flag_opened'), 'w0 f1 r0 1');

    -- ============================== Q. the queue and the detail screens ==============================
    r := r || pg_temp.chk('Q1', 'the queue holds the new kinds (open): a dispute (none left pending), a reinstatement request (none), a level case (none)',
      pg_temp.run_as(v_off, 'select count(*) filter (where item_kind = ''rating_dispute'')::text || '' '' || count(*) filter (where item_kind = ''reinstatement'')::text || '' '' || count(*) filter (where item_kind = ''level_reconciliation'')::text from public.admin_subject_level_queue()'), '0 0 1');
    r := r || pg_temp.chk('Q2', 'and with the done ones included: 2 disputes, 3 reinstatement requests, 2 level cases',
      pg_temp.run_as(v_off, 'select count(*) filter (where item_kind = ''rating_dispute'')::text || '' '' || count(*) filter (where item_kind = ''reinstatement'')::text || '' '' || count(*) filter (where item_kind = ''level_reconciliation'')::text from public.admin_subject_level_queue(true)'), '2 3 3');
    r := r || pg_temp.has('Q3', 'a support agent cannot read the queue', pg_temp.run_as(v_sup, 'select count(*)::text from public.admin_subject_level_queue()'), 'ERR:%');
    t := pg_temp.run_as(v_off, format('select public.admin_rating_dispute_detail(%L::uuid)::text', v_d1));
    r := r || pg_temp.chk('Q4', 'the dispute detail shows the rating, the lesson proof, whether it still counts and the window line',
      (t like '%"stars": 2%')::text || ' ' || (t like '%"counts_now": false%')::text || ' ' || (t like '%"room_evidence"%')::text || ' ' || (t like '%"window"%')::text, 'true true true true');
    t := pg_temp.run_as(v_off, format('select public.admin_level_reconciliation_detail(%L::uuid)::text', v_rec));
    r := r || pg_temp.chk('Q5', 'the level case detail shows the window ratings, the later windows and the current level', (t like '%"ratings"%')::text || ' ' || (t like '%"later_windows"%')::text || ' ' || (t like '%"current_level"%')::text, 'true true true');
    t := pg_temp.run_as(v_off, format('select public.admin_reinstatement_detail(%L::uuid)::text', v_req));
    r := r || pg_temp.chk('Q6', 'the reinstatement detail shows the evidence, the monitoring and the offering history', (t like '%"evidence_kind": "results"%')::text || ' ' || (t like '%"monitoring"%')::text || ' ' || (t like '%"offering"%')::text, 'true true true');

    -- ============================== K. nobody outside ==============================
    for t in select unnest(array['rating_disputes', 'level_reconciliations', 'offering_reinstatement_requests', 'subject_reinstatement_monitoring']) loop
      r := r || pg_temp.has('K1', 'a signed-in tutor cannot read ' || t, pg_temp.run_as(v_tb, format('select count(*)::text from public.%I', t)), 'ERR: permission denied%');
    end loop;
    r := r || pg_temp.has('K2', 'a tutor cannot write a dispute decision', pg_temp.run_as(v_tb, format('update public.rating_disputes set status = %L', 'invalidated')), 'ERR: permission denied%');
    r := r || pg_temp.has('K3', 'a tutor cannot call the invalidation', pg_temp.run_as(v_tb, format('select public.fn_invalidate_review(%L::uuid, %L, null, null)::text', rv, 'trying it myself')), 'ERR: permission denied%');
    r := r || pg_temp.has('K4', 'nor the window recount', pg_temp.run_as(v_tb, format('select public.fn_window_recount(%L::uuid, %L::uuid)::text', v_tb, rv)), 'ERR: permission denied%');
    r := r || pg_temp.has('K5', 'a tutor cannot invalidate a rating through the officer function', pg_temp.run_as(v_tb, format('select public.admin_invalidate_review(%L::uuid, %L)::text', rv, 'trying it myself as a tutor')), 'ERR: Admins only');
    r := r || pg_temp.has('K6', 'a learner cannot dispute anything', pg_temp.run_as(v_stu, format('select public.tutor_dispute_rating(%L::uuid, %L, %L)::text', rv, 'fraud', 'trying it as a learner with a long enough reason')), 'ERR:%');
  exception when others then
    r := r || E'ABORT before the end: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%' or l like 'ABORT%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  perform set_config('test.report', format(E'RECRUITMENT STAGE 4 PROOF (rolled back): %s lines, %s FAIL/ABORT\n%s', nlines, nfail, r), true);
end $$;
