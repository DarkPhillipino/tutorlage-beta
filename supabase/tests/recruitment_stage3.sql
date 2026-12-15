-- Rolled-back proof of the two stage 3 migrations of the recruitment standards (10 Dec 2026, PM line 172 (e)):
--   20261223120000_offering_status.sql, 20261223120100_subject_monitoring.sql
-- They sit on stage 1 (20261223100000 to 100500), stage 2 (20261223110000 to 110200) and every older migration, so run them in ONE rolled-back statement:
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/recruitment_stage3.sql <older migrations a database lacks> <stage 1, 2 and 3 files>
-- Fixtures are made-up people (example.invalid). Groups:
--   M monitoring: switch OFF does nothing; at least five ratings; 2 low = warning, 3 low = flag; idempotent; no subject counts for none; chronology;
--     nothing automatic beyond "under review"; a rating after an admin decision; a rating after a suspension
--   N the warning words and one notice per event            O decisions: who may, reason needed, the log, the audit trail, a second decision refused
--   B booking checks read the status: the request check, the claim's fit code, the insert check, the tutor-page booking, the public read, the plan request;
--     under review changes nothing; an agreed booking is untouched; re-adding does not wash a restriction; lifting works
--   E the empty-subject check (own switch)                    Q the queue and its history          K nobody outside can read or write the new tables
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  v_off uuid := gen_random_uuid();   -- verification officer
  v_sup uuid := gen_random_uuid();   -- support agent
  v_adm uuid := gen_random_uuid();   -- super admin
  v_stu uuid := gen_random_uuid();   -- the learner who rates every lesson
  v_ta uuid := gen_random_uuid();    -- warning at 2 low, flag at 3, idempotence
  v_tb uuid := gen_random_uuid();    -- exactly five ratings, four low
  v_tc uuid := gen_random_uuid();    -- lessons with no subject
  v_td uuid := gen_random_uuid();    -- chronology
  v_te uuid := gen_random_uuid();    -- ratings after an admin decision
  v_tf uuid := gen_random_uuid();    -- ratings after a suspension
  v_tg uuid := gen_random_uuid();    -- booking checks
  v_th uuid := gen_random_uuid();    -- no approved subject at all
  v_ti uuid := gen_random_uuid();    -- only a suspended subject
  v_tj uuid := gen_random_uuid();    -- demotion review in the queue
  v_tk uuid := gen_random_uuid();    -- an approved subject, not touched
  v_enrZ10 uuid; v_enrZ12 uuid; v_enrQ10 uuid;
  s uuid; s2 uuid; rv uuid; v_case uuid; v_flag uuid; v_win uuid; v_acc uuid;
  i int;
  t text; t2 text; t0 text;
  v_floor constant text := '2C';
  v_sess_md5 text;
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
    -- a lesson completed p_days_ago days ago; p_evid 'admin' (officer confirmation) or null (none); p_rating null = not rated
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
    -- a verified subject for a tutor (the stage 1 gate asks for a verified mark, which the helper seeds)
    execute $mk$
      create function pg_temp.offer(p_tutor uuid, p_subject text, p_min text, p_max text) returns void language plpgsql as $f$
      begin
        perform pg_temp.seed_verified_mark(p_tutor, p_subject);
        insert into public.tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status)
        values (p_tutor, p_subject, 'caps', p_min, p_max, 'verified');
      end $f$ $mk$;
    -- open warnings / open flags / resolved cases
    execute $mk$
      create function pg_temp.cs(p_t uuid) returns text language sql as $f$
        select 'w' || count(*) filter (where kind = 'warning' and status = 'open') || ' f' || count(*) filter (where kind = 'flag' and status = 'open') || ' r' || count(*) filter (where status = 'resolved')
          from public.tutor_subject_cases where tutor_id = p_t $f$ $mk$;
    execute $mk$
      create function pg_temp.nt(p_t uuid, p_type text) returns text language sql as $f$ select count(*)::text from public.notifications where profile_id = p_t and type = p_type $f$ $mk$;
    execute $mk$
      create function pg_temp.st(p_t uuid, p_key text) returns text language sql as $f$ select coalesce((select status from public.tutor_offering_status where tutor_id = p_t and subject_key = p_key), 'none') $f$ $mk$;

    insert into public.system_settings (setting_key, setting_value) values ('module7_gate_on', 'false'::jsonb)
      on conflict (setting_key) do update set setting_value = excluded.setting_value;
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'rs3.' || x.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', x.role, 'first_name', x.k, 'surname', 'Rs3', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (v_off, 'officer', 'student'), (v_sup, 'support', 'student'), (v_adm, 'boss', 'student'), (v_stu, 'learner', 'student'),
                   (v_ta, 'ta', 'tutor'), (v_tb, 'tb', 'tutor'), (v_tc, 'tc', 'tutor'), (v_td, 'td', 'tutor'), (v_te, 'te', 'tutor'), (v_tf, 'tf', 'tutor'),
                   (v_tg, 'tg', 'tutor'), (v_th, 'th', 'tutor'), (v_ti, 'ti', 'tutor'), (v_tj, 'tj', 'tutor'), (v_tk, 'tk', 'tutor')) x(id, k, role);
    update public.profiles set date_of_birth = adult::date where id in (v_stu, v_ta, v_tb, v_tc, v_td, v_te, v_tf, v_tg, v_th, v_ti, v_tj, v_tk);
    insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
      (v_off, 'Vic', 'Officer', 'rs3.officer.' || uid || '@example.invalid', '', 'verification_officer', true),
      (v_sup, 'Sam', 'Support', 'rs3.support.' || uid || '@example.invalid', '', 'support_agent', true),
      (v_adm, 'Sue', 'Boss', 'rs3.boss.' || uid || '@example.invalid', '', 'super_admin', true);
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = v_floor, credential_floor_sub_tier_id = v_floor, is_verified = true
     where id in (v_ta, v_tb, v_tc, v_td, v_te, v_tf, v_tg, v_th, v_ti, v_tj, v_tk);
    insert into public.student_subject_enrollments (student_id, subject_name, grade_level) values (v_stu, 'Zorology', 'Grade 10') returning id into v_enrZ10;
    insert into public.student_subject_enrollments (student_id, subject_name, grade_level) values (v_stu, 'Zorology', 'Grade 12') returning id into v_enrZ12;
    insert into public.student_subject_enrollments (student_id, subject_name, grade_level) values (v_stu, 'Quilology', 'Grade 10') returning id into v_enrQ10;
    perform pg_temp.offer(v_ta, 'Zorology', 'Grade 8', 'Grade 12');
    perform pg_temp.offer(v_tb, 'Zorology', 'Grade 8', 'Grade 12');
    perform pg_temp.offer(v_td, 'Zorology', 'Grade 8', 'Grade 12');
    perform pg_temp.offer(v_te, 'Zorology', 'Grade 8', 'Grade 12');
    perform pg_temp.offer(v_tf, 'Zorology', 'Grade 8', 'Grade 12');
    perform pg_temp.offer(v_tg, 'Zorology', 'Grade 8', 'Grade 12');
    perform pg_temp.offer(v_tg, 'Quilology', 'Grade 8', 'Grade 12');
    perform pg_temp.offer(v_tk, 'Zorology', 'Grade 8', 'Grade 12');
    r := r || pg_temp.chk('S0', 'setup: both stage 3 switches and both older ones read OFF',
      public.subject_monitoring_on()::text || ' ' || public.empty_subject_gate_on()::text || ' ' || public.assessment_engine_on()::text, 'false false false');

    -- ============================== M. monitoring ==============================
    -- ta: five rated lessons with two low ratings, with the monitoring switch OFF: nothing is recorded
    i := 0;
    for t in select unnest(array['5','3','5','3','5']) loop
      i := i + 1;
      perform pg_temp.lesson(v_ta, v_stu, 50 - i, t::int, 'admin', v_enrZ10);
    end loop;
    perform public.fn_recalculate_tutor_tier(v_ta);
    r := r || pg_temp.chk('M0', 'switch OFF: five rated lessons with two low ratings leave no record, no case, no notice',
      (select count(*) from public.tutor_subject_ratings where tutor_id = v_ta) || ' ' || pg_temp.cs(v_ta) || ' ' || pg_temp.nt(v_ta, 'subject_warning'), '0 w0 f0 r0 0');
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'subject_monitoring_on';
    r := r || pg_temp.chk('M1', 'the monitoring switch reads ON', public.subject_monitoring_on()::text, 'true');
    perform public.fn_recalculate_tutor_tier(v_ta);
    r := r || pg_temp.chk('M2', 'turned on: the history is taken in order, the second low came with only four ratings (nothing), the fifth rating brings the warning at five ratings and two low',
      (select count(*) from public.tutor_subject_ratings where tutor_id = v_ta) || ' ' || pg_temp.cs(v_ta) || ' ' || pg_temp.nt(v_ta, 'subject_warning') || ' ' || pg_temp.st(v_ta, 'zorology'), '5 w1 f0 r0 1 none');
    r := r || pg_temp.chk('M3', 'the warning carries the words of the spec with the subject filled in, and is in plain words',
      (select title || ' | ' || body from public.notifications where profile_id = v_ta and type = 'subject_warning'),
      'Zorology performance warning | Your recent Zorology lessons have received two ratings of three stars or below. Please review your lesson preparation, subject knowledge and student feedback. Continued poor performance may result in administrative review and restrictions on your ability to offer this subject.');
    r := r || pg_temp.chk('M4', 'the separate counters: five completed, five valid rated, the latest-ten figures, the class (developing = 5 to 9)',
      (select completed_lessons || '/' || valid_rated_lessons || '/' || window_size || '/' || window_low || '/' || sample_class from public.tutor_subject_counters where tutor_id = v_ta and subject_key = 'zorology'), '5/5/5/2/developing');
    perform pg_temp.lesson(v_ta, v_stu, 44, 3, 'admin', v_enrZ10);
    perform public.fn_recalculate_tutor_tier(v_ta);
    r := r || pg_temp.chk('M5', 'the third low in the latest ten raises the admin flag (and keeps the one warning), the subject is "under review", still nothing restricted',
      pg_temp.cs(v_ta) || ' ' || pg_temp.st(v_ta, 'zorology') || ' ' || (select count(*) from public.tutor_offering_decisions where tutor_id = v_ta and decision = 'flag_opened' and source = 'monitor'), 'w1 f1 r0 under_review 1');
    r := r || pg_temp.chk('M6', 'one notice per event: the warning notice once, the "under review" notice once, nothing else',
      pg_temp.nt(v_ta, 'subject_warning') || ' ' || pg_temp.nt(v_ta, 'subject_status'), '1 1');
    perform public.fn_recalculate_tutor_tier(v_ta);
    perform public.fn_recalculate_tutor_tier(v_ta);
    perform public.fn_subject_monitor_step(v_ta);
    r := r || pg_temp.chk('M7', 'recalculating again and again changes nothing: no second warning, no second flag, no second notice, no second rating row',
      pg_temp.cs(v_ta) || ' ' || pg_temp.nt(v_ta, 'subject_warning') || ' ' || pg_temp.nt(v_ta, 'subject_status') || ' ' || (select count(*) from public.tutor_subject_ratings where tutor_id = v_ta), 'w1 f1 r0 1 1 6');
    begin
      insert into public.tutor_subject_cases (tutor_id, subject_key, offering_key, subject_name, kind, window_size, window_low, rated_total)
      values (v_ta, 'zorology', 'zorology', 'Zorology', 'flag', 6, 3, 6);
      r := r || 'M8 FAIL a second open flag was accepted' || E'\n';
    exception when unique_violation then
      r := r || 'M8 the database itself refuses a second open flag for the same subject: ok' || E'\n';
    end;
    -- fewer than five ratings: no rule at all, however low
    for i in 1..4 loop perform pg_temp.lesson(v_tb, v_stu, 40 - i, 1, 'admin', v_enrZ10); end loop;
    perform public.fn_recalculate_tutor_tier(v_tb);
    r := r || pg_temp.chk('M9', 'four ratings, all one star: fewer than five, so no warning, no flag, no status change',
      (select count(*) from public.tutor_subject_ratings where tutor_id = v_tb) || ' ' || pg_temp.cs(v_tb) || ' ' || pg_temp.st(v_tb, 'zorology'), '4 w0 f0 r0 none');
    perform pg_temp.lesson(v_tb, v_stu, 35, 5, 'admin', v_enrZ10);
    perform public.fn_recalculate_tutor_tier(v_tb);
    r := r || pg_temp.chk('M10', 'the fifth rating (four low in five) opens the warning and the flag together, each with its own notice',
      pg_temp.cs(v_tb) || ' ' || pg_temp.nt(v_tb, 'subject_warning') || ' ' || pg_temp.nt(v_tb, 'subject_status') || ' ' || pg_temp.st(v_tb, 'zorology'), 'w1 f1 r0 1 1 under_review');
    -- a lesson with no subject counts for no subject
    for i in 1..6 loop perform pg_temp.lesson(v_tc, v_stu, 40 - i, 1, 'admin', null); end loop;
    perform public.fn_recalculate_tutor_tier(v_tc);
    r := r || pg_temp.chk('M11', 'six one-star lessons with no subject: counted for no subject at all',
      (select count(*) from public.tutor_subject_ratings where tutor_id = v_tc) || ' ' || pg_temp.cs(v_tc) || ' ' || (select count(*) from public.tutor_subject_counters where tutor_id = v_tc), '0 w0 f0 r0 0');
    -- a rating without evidence is neutral for the monitoring too
    for i in 1..5 loop perform pg_temp.lesson(v_tk, v_stu, 30 - i, 1, null, v_enrZ10); end loop;
    perform public.fn_recalculate_tutor_tier(v_tk);
    r := r || pg_temp.chk('M12', 'five one-star lessons with no proof they were held: neutral, nothing recorded',
      (select count(*) from public.tutor_subject_ratings where tutor_id = v_tk) || ' ' || pg_temp.cs(v_tk), '0 w0 f0 r0');

    -- chronology: ten good lessons are in; two LOW lessons that were completed much EARLIER are rated late: they sit in their place, outside the latest ten
    for i in 1..10 loop perform pg_temp.lesson(v_td, v_stu, 40 - i, 5, 'admin', v_enrZ10); end loop;
    perform public.fn_recalculate_tutor_tier(v_td);
    perform pg_temp.lesson(v_td, v_stu, 90, 1, 'admin', v_enrZ10);
    perform pg_temp.lesson(v_td, v_stu, 89, 1, 'admin', v_enrZ10);
    perform public.fn_recalculate_tutor_tier(v_td);
    r := r || pg_temp.chk('M13', 'two low ratings of lessons completed long ago arrive after ten good recent ones: recorded (12), but the latest ten has no low rating, so no warning',
      (select count(*) from public.tutor_subject_ratings where tutor_id = v_td) || ' ' || pg_temp.cs(v_td) || ' ' ||
      (select window_size || '/' || window_low from public.tutor_subject_counters where tutor_id = v_td and subject_key = 'zorology'), '12 w0 f0 r0 10/0');
    -- the other direction: new low lessons push the old good ones out of the window
    for i in 1..3 loop perform pg_temp.lesson(v_td, v_stu, 20 - i, 2, 'admin', v_enrZ10); end loop;
    perform public.fn_recalculate_tutor_tier(v_td);
    r := r || pg_temp.chk('M14', 'three newer low lessons: the latest ten now holds them (3 low): warning and flag, ordered by when the lesson was completed',
      pg_temp.cs(v_td) || ' ' || (select window_size || '/' || window_low from public.tutor_subject_counters where tutor_id = v_td and subject_key = 'zorology'), 'w1 f1 r0 10/3');

    -- ===== ratings after an admin decision =====
    for i in 1..5 loop perform pg_temp.lesson(v_te, v_stu, 60 - i, case when i <= 3 then 1 else 5 end, 'admin', v_enrZ10); end loop;
    perform public.fn_recalculate_tutor_tier(v_te);
    r := r || pg_temp.chk('M15', 'te: five ratings, three low: warning and flag', pg_temp.cs(v_te) || ' ' || pg_temp.st(v_te, 'zorology'), 'w1 f1 r0 under_review');
    select id into v_flag from public.tutor_subject_cases where tutor_id = v_te and kind = 'flag';
    -- O: who may decide, and what is needed
    r := r || pg_temp.has('O1', 'a support agent cannot decide a flag', pg_temp.run_as(v_sup, format('select public.admin_decide_subject_case(%L::uuid, %L, %L)::text', v_flag, 'no_action', 'looked at it, fine')), 'ERR:%');
    r := r || pg_temp.has('O2', 'a tutor cannot', pg_temp.run_as(v_te, format('select public.admin_decide_subject_case(%L::uuid, %L, %L)::text', v_flag, 'no_action', 'looked at it, fine')), 'ERR:%');
    r := r || pg_temp.has('O3', 'a reason is required', pg_temp.run_as(v_off, format('select public.admin_decide_subject_case(%L::uuid, %L, %L)::text', v_flag, 'no_action', 'ok')), 'ERR: Say what was decided%');
    r := r || pg_temp.has('O4', 'only a listed outcome', pg_temp.run_as(v_off, format('select public.admin_decide_subject_case(%L::uuid, %L, %L)::text', v_flag, 'delete_tutor', 'looked at it, fine')), 'ERR: Choose a listed outcome%');
    r := r || pg_temp.has('O5', 'a restriction needs real grades', pg_temp.run_as(v_off, format('select public.admin_decide_subject_case(%L::uuid, %L, %L, %L, %L)::text', v_flag, 'restrict_grades', 'only the lower grades for now', 'Grade 12', 'Grade 8')), 'ERR: Choose the grades%');
    r := r || pg_temp.chk('O6', 'none of those refusals changed anything', pg_temp.cs(v_te) || ' ' || pg_temp.st(v_te, 'zorology') || ' ' || (select count(*) from public.tutor_offering_decisions where tutor_id = v_te and source = 'admin'), 'w1 f1 r0 under_review 0');
    r := r || pg_temp.chk('O7', 'the officer decides: no action',
      pg_temp.run_as(v_off, format('select public.admin_decide_subject_case(%L::uuid, %L, %L)::text', v_flag, 'no_action', 'checked the lessons and the comments: fine')), '');
    r := r || pg_temp.chk('O8', 'the flag and the warning are closed, the subject is active again, the decision is in the log with the reason',
      pg_temp.cs(v_te) || ' ' || pg_temp.st(v_te, 'zorology') || ' ' || (select outcome from public.tutor_subject_cases where id = v_flag) || ' ' ||
      (select decision || ':' || from_status || '>' || to_status || ':' || reason from public.tutor_offering_decisions where tutor_id = v_te and source = 'admin'),
      'w0 f0 r2 active no_action no_action:under_review>active:checked the lessons and the comments: fine');
    r := r || pg_temp.chk('O9', 'the audit trail has the decision, and the tutor has a plain notice (no accusation)',
      (select count(*) from public.admin_audit_logs where target_entity_id = v_flag)::text || ' ' ||
      (select body from public.notifications where profile_id = v_te and type = 'subject_status' and body like '%made no change%'),
      '1 Tutorlage looked at your recent Zorology lessons and made no change.');
    r := r || pg_temp.has('O10', 'a decided flag cannot be decided again', pg_temp.run_as(v_off, format('select public.admin_decide_subject_case(%L::uuid, %L, %L)::text', v_flag, 'warn', 'a second go at it, no')), 'ERR: That flag is already decided%');
    -- a late rating for a lesson completed BEFORE the decision never re-opens it
    perform pg_temp.lesson(v_te, v_stu, 30, 1, 'admin', v_enrZ10);
    perform pg_temp.lesson(v_te, v_stu, 29, 1, 'admin', v_enrZ10);
    perform public.fn_recalculate_tutor_tier(v_te);
    r := r || pg_temp.chk('M16', 'two low ratings of lessons completed before the decision arrive afterwards: recorded, shown, but nothing is opened again',
      (select count(*) from public.tutor_subject_ratings where tutor_id = v_te) || ' ' || pg_temp.cs(v_te) || ' ' || pg_temp.st(v_te, 'zorology'), '7 w0 f0 r2 active');
    -- time passes: the decision is moved 20 days back, then a NEW pattern appears in lessons completed after it
    update public.tutor_offering_decisions set decided_at = now() - interval '20 days' where tutor_id = v_te;
    update public.tutor_subject_cases set resolved_at = now() - interval '20 days' where tutor_id = v_te and status = 'resolved';
    for i in 1..5 loop perform pg_temp.lesson(v_te, v_stu, 15 - i, case when i <= 3 then 2 else 5 end, 'admin', v_enrZ10); end loop;
    perform public.fn_recalculate_tutor_tier(v_te);
    r := r || pg_temp.chk('M17', 'five new lessons after the decision with three low: a NEW warning and a NEW flag (the old ones stay closed, the old lessons do not count)',
      pg_temp.cs(v_te) || ' ' || pg_temp.st(v_te, 'zorology') || ' ' || (select count(*) from public.tutor_subject_cases where tutor_id = v_te), 'w1 f1 r2 under_review 4');

    -- ===== suspension: an admin decision; later ratings are recorded and open nothing =====
    for i in 1..5 loop perform pg_temp.lesson(v_tf, v_stu, 50 - i, case when i <= 3 then 1 else 5 end, 'admin', v_enrZ10); end loop;
    perform public.fn_recalculate_tutor_tier(v_tf);
    select id into v_case from public.tutor_subject_cases where tutor_id = v_tf and kind = 'flag';
    r := r || pg_temp.chk('M18', 'tf: warning and flag raised', pg_temp.cs(v_tf), 'w1 f1 r0');
    r := r || pg_temp.chk('M19', 'the officer suspends the subject', pg_temp.run_as(v_off, format('select public.admin_decide_subject_case(%L::uuid, %L, %L)::text', v_case, 'suspend_subject', 'three of five rated one star, with comments about the content')), '');
    r := r || pg_temp.chk('M20', 'suspended, flag decided, the tutor told in plain words once',
      pg_temp.st(v_tf, 'zorology') || ' ' || pg_temp.cs(v_tf) || ' ' || (select body from public.notifications where profile_id = v_tf and type = 'subject_status' and body like '%can''t take new bookings%'),
      'suspended w0 f0 r2 You can''t take new bookings for Zorology for now. Lessons that are already agreed are not affected. Tutorlage will be in touch about the next steps.');
    for i in 1..3 loop perform pg_temp.lesson(v_tf, v_stu, 8 - i, 1, 'admin', v_enrZ10); end loop;
    perform public.fn_recalculate_tutor_tier(v_tf);
    r := r || pg_temp.chk('M21', 'three more low ratings after the decision: recorded (8), nothing new is opened, the status stays as the admin set it',
      (select count(*) from public.tutor_subject_ratings where tutor_id = v_tf) || ' ' || pg_temp.cs(v_tf) || ' ' || pg_temp.st(v_tf, 'zorology'), '8 w0 f0 r2 suspended');
    r := r || pg_temp.chk('M22', 'a restriction by the monitor never happens: no automatic decision is anything but "flag opened"',
      (select count(*) from public.tutor_offering_decisions where source = 'monitor' and decision <> 'flag_opened')::text || ' ' ||
      (select count(*) from public.tutor_offering_decisions where source = 'monitor' and to_status <> 'under_review')::text, '0 0');

    -- ============================== B. the booking checks read the status ==============================
    -- tg offers Zorology and Quilology, Grades 8 to 12. A completed lesson with the learner lets the learner ask for the tutor again.
    s := pg_temp.lesson(v_tg, v_stu, 100, null, null, v_enrZ10);
    insert into public.sessions (student_id, tutor_id, booked_by_profile_id, scheduled_start, duration_hours, hourly_rate_charged, platform_commission_pct,
                                 gross_amount, tutor_payout_amount, status, enrollment_id)
    values (v_stu, v_tg, v_stu, now() + interval '3 days', 1, 300, 20, 300, 240, 'scheduled', v_enrZ10) returning id into s2;
    select md5(string_agg(x::text, '|' order by x.id)) into v_sess_md5 from public.sessions x where x.tutor_id = v_tg;
    r := r || pg_temp.chk('B0', 'no status row anywhere for tg: the request check says yes to both subjects and no to one it does not teach',
      coalesce(public.tutor_qualify_problem(v_tg, 'Zorology', 'Grade 10', null, null), 'ok') || ' ' || coalesce(public.tutor_qualify_problem(v_tg, 'Quilology', 'Grade 10', null, null), 'ok') || ' ' ||
      coalesce(public.tutor_qualify_problem(v_tg, 'Merology', 'Grade 10', null, null), 'ok'), 'ok ok no_subject');
    -- the status reaches the booking checks: a request for Zorology, Grade 10, sent to tg
    insert into public.session_requests (student_id, requested_by_profile_id, enrollment_id, requested_tutor_id, tier_id, min_sub_tier_id, requested_start, duration_hours, paystack_reference, payment_status, charged_amount, currency_code)
    values (v_stu, v_stu, v_enrZ10, v_tg, 2, v_floor, now() + interval '5 days', 1, 'rs3req_' || uid, 'paid', 300, 'ZAR') returning id into v_case;
    r := r || pg_temp.chk('B1', 'the claim looks at request_fit_code, which looks at the request check (read from the definitions)',
      ((select pg_get_functiondef('public.claim_session_request(uuid, uuid)'::regprocedure)) like '%request_fit_code%')::text || ' ' ||
      ((select pg_get_functiondef('public.request_fit_code(uuid, uuid)'::regprocedure)) like '%tutor_qualify_problem%')::text, 'true true');
    r := r || pg_temp.chk('B2', 'fit code before any decision is not "not_approved"', (coalesce(public.request_fit_code(v_tg, v_case), 'ok') = 'not_approved')::text, 'false');
    perform public.apply_offering_status(v_tg, 'zorology', 'under_review', null, null, 'fixture', null, 'admin', 'fixture');
    r := r || pg_temp.chk('B3', 'UNDER REVIEW changes nothing for bookings', coalesce(public.tutor_qualify_problem(v_tg, 'Zorology', 'Grade 10', null, null), 'ok') || ' ' || (coalesce(public.request_fit_code(v_tg, v_case), 'ok') = 'not_approved')::text, 'ok false');
    r := r || pg_temp.has('B4', 'an admin may only change a status with a reason, and not as support',
      pg_temp.run_as(v_sup, format('select public.admin_set_offering_status(%L::uuid, %L, %L, null, null, %L)::text', v_tg, 'Zorology', 'suspended', 'a good long reason here')), 'ERR:%');
    r := r || pg_temp.has('B5', 'no reason, no change', pg_temp.run_as(v_off, format('select public.admin_set_offering_status(%L::uuid, %L, %L, null, null, %L)::text', v_tg, 'Zorology', 'suspended', 'no')), 'ERR: Say what was decided%');
    r := r || pg_temp.chk('B6', 'the officer suspends Zorology (the name is read as the key, capitals and spaces do not matter)',
      pg_temp.run_as(v_off, format('select public.admin_set_offering_status(%L::uuid, %L, %L, null, null, %L)::text', v_tg, ' ZOROLOGY ', 'suspended', 'complaints upheld after the review')), '');
    r := r || pg_temp.chk('B7', 'the request check now refuses Zorology in every grade, and still accepts Quilology',
      coalesce(public.tutor_qualify_problem(v_tg, 'Zorology', 'Grade 10', null, null), 'ok') || ' ' || coalesce(public.tutor_qualify_problem(v_tg, 'Zorology', 'Grade 8', null, null), 'ok') || ' ' ||
      coalesce(public.tutor_qualify_problem(v_tg, 'Quilology', 'Grade 10', null, null), 'ok') || ' ' || public.tutor_qualifies(v_tg, 'Zorology', 'Grade 10', null, null)::text, 'not_approved not_approved ok false');
    r := r || pg_temp.chk('B8', 'the fit code of a waiting request now says not approved', coalesce(public.request_fit_code(v_tg, v_case), 'ok'), 'not_approved');
    t := pg_temp.run_as(v_stu, format($q$select public.addressed_request_problem(%L::uuid, %L::uuid, %L::uuid, %L, %L::uuid, null)$q$, v_stu, v_stu, v_tg, v_floor, v_enrZ10));
    r := r || pg_temp.chk('B9', 'the insert check (the one every addressed request and the tutor-page booking pass) refuses it in the family''s usual words', t, 'This tutor doesn''t teach that subject.');
    t := pg_temp.run_as(v_stu, format($q$select public.addressed_request_problem(%L::uuid, %L::uuid, %L::uuid, %L, %L::uuid, null)$q$, v_stu, v_stu, v_tg, v_floor, v_enrQ10));
    r := r || pg_temp.chk('B10', 'and accepts the other subject', t, 'null');
    t := pg_temp.run_as(v_stu, format($q$insert into public.session_requests (student_id, requested_by_profile_id, enrollment_id, requested_tutor_id, min_sub_tier_id, requested_start, duration_hours, paystack_reference)
                                       values (%L::uuid, %L::uuid, %L::uuid, %L::uuid, %L, now() + interval '6 days', 1, %L) returning 'inserted'$q$, v_stu, v_stu, v_enrZ10, v_tg, v_floor, 'rs3ins_' || uid));
    r := r || pg_temp.chk('B11', 'a request row inserted by the family itself for the suspended subject is refused by the database', t, 'ERR: This tutor isn''t approved for that subject, grade and curriculum. You can send the request to any available tutor.');
    t := pg_temp.run_as(v_stu, format($q$select public.confirm_page_booking(%L::uuid, %L::uuid, %L::uuid, %L, now() + interval '7 days', 1, %L, 300)::text$q$, v_stu, v_enrZ10, v_tg, v_floor, 'rs3page' || uid));
    if to_regprocedure('public.confirm_page_booking(uuid,uuid,uuid,text,timestamp with time zone,numeric,text,integer)') is null then
      r := r || 'B12 not run: confirm_page_booking is not on the dev chain. In production it inserts into session_requests, so it meets the same insert guard as B11' || E'
';
    else
      r := r || pg_temp.chk('B12', 'the tutor-page booking is refused by the same insert guard as B11 (found on production, where confirm_page_booking exists)', t, 'ERR: This tutor isn''t approved for that subject, grade and curriculum. You can send the request to any available tutor.');
    end if;
    r := r || pg_temp.chk('B13', 'an AGREED lesson is untouched by all of this (rows, statuses, times: identical)',
      (select md5(string_agg(x::text, '|' order by x.id)) = v_sess_md5 from public.sessions x where x.tutor_id = v_tg)::text, 'true');
    -- the public read
    t := pg_temp.run_as(v_stu, format('select string_agg(subject_name, %L order by subject_name) from public.tutor_subject_competencies where tutor_id = %L::uuid', ',', v_tg));
    t2 := pg_temp.run_as(v_tg, format('select string_agg(subject_name, %L order by subject_name) from public.tutor_subject_competencies where tutor_id = %L::uuid', ',', v_tg));
    r := r || pg_temp.chk('B14', 'a family reading the public list of approved subjects no longer sees the suspended one, the tutor still sees all their own', t || ' | ' || t2, 'Quilology | Quilology,Zorology');
    r := r || pg_temp.chk('B15', 'the public page and the plan request read the status (read from the definitions)',
      ((select pg_get_functiondef('public.public_tutor_page(text)'::regprocedure)) like '%offering_effective_range%')::text || ' ' ||
      ((select pg_get_functiondef('public.request_custom_plan(uuid, uuid, uuid, text, date, timestamp with time zone[], integer, text, text, text)'::regprocedure)) like '%offering_blocked%')::text, 'true true');
    -- re-adding does not wash it
    t := (select count(*) from public.tutor_subject_competencies where tutor_id = v_tg and subject_key = 'zorology')::text;
    t2 := pg_temp.run_as(v_tg, format('select public.tutor_stop_offering(id)::text is not null from public.tutor_subject_competencies where tutor_id = %L::uuid and subject_key = %L', v_tg, 'zorology'));
    r := r || pg_temp.chk('B16', 'the tutor stops offering Zorology and adds it again: still not bookable (the status belongs to the subject, not to the row)',
      t || ' ' || t2 || ' ' || (select count(*) from public.tutor_subject_competencies where tutor_id = v_tg and subject_key = 'zorology')::text, '1 true 0');
    insert into public.tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status)
    values (v_tg, 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified');
    r := r || pg_temp.chk('B17', 'after re-adding: still refused, same stable offering id, one status row',
      coalesce(public.tutor_qualify_problem(v_tg, 'Zorology', 'Grade 10', null, null), 'ok') || ' ' ||
      (select (select offering_id from public.tutor_subject_competencies where tutor_id = v_tg and subject_key = 'zorology') = (select offering_id from public.tutor_offering_status where tutor_id = v_tg and subject_key = 'zorology'))::text || ' ' ||
      (select count(*) from public.tutor_offering_status where tutor_id = v_tg), 'not_approved true 1');
    -- restricted by grade
    r := r || pg_temp.chk('B18', 'the officer restricts Zorology to Grade 8 to Grade 10', pg_temp.run_as(v_off, format('select public.admin_set_offering_status(%L::uuid, %L, %L, %L, %L, %L)::text', v_tg, 'zorology', 'restricted', 'Grade 8', 'Grade 10', 'lower grades only until the next review')), '');
    r := r || pg_temp.chk('B19', 'Grade 10 and Grade 8 are accepted, Grade 11 and Grade 12 are not, a grade that is not on the list is not blocked by a restriction',
      coalesce(public.tutor_qualify_problem(v_tg, 'Zorology', 'Grade 10', null, null), 'ok') || ' ' || coalesce(public.tutor_qualify_problem(v_tg, 'Zorology', 'Grade 8', null, null), 'ok') || ' ' ||
      coalesce(public.tutor_qualify_problem(v_tg, 'Zorology', 'Grade 11', null, null), 'ok') || ' ' || coalesce(public.tutor_qualify_problem(v_tg, 'Zorology', 'Grade 12', null, null), 'ok') || ' ' ||
      coalesce(public.tutor_qualify_problem(v_tg, 'Zorology', 'Grade Z', null, null), 'ok'), 'ok ok not_approved not_approved ok');
    t := pg_temp.run_as(v_stu, format($q$select public.addressed_request_problem(%L::uuid, %L::uuid, %L::uuid, %L, %L::uuid, null)$q$, v_stu, v_stu, v_tg, v_floor, v_enrZ12));
    r := r || pg_temp.chk('B20', 'the insert check refuses a Grade 12 enrolment and accepts a Grade 10 one', t || ' | ' ||
      pg_temp.run_as(v_stu, format($q$select coalesce(public.addressed_request_problem(%L::uuid, %L::uuid, %L::uuid, %L, %L::uuid, null), 'ok')$q$, v_stu, v_stu, v_tg, v_floor, v_enrZ10)), 'This tutor doesn''t teach that subject. | ok');
    r := r || pg_temp.chk('B21', 'the range a family is shown is cut down to the allowed grades (8 to 10), a suspended subject shows nothing',
      (select mn || '-' || mx from public.offering_effective_range(v_tg, 'zorology', 'Grade 8', 'Grade 12')) || ' ' ||
      (select coalesce(mn, 'null') from public.offering_effective_range(v_tg, 'zorology', 'Grade 11', 'Grade 12')) || ' ' ||
      (select mn || '-' || mx from public.offering_effective_range(v_tg, 'quilology', 'Grade 8', 'Grade 12')), 'Grade 8-Grade 10 null Grade 8-Grade 12');
    r := r || pg_temp.has('B22', 'only a super admin can remove a subject', pg_temp.run_as(v_off, format('select public.admin_set_offering_status(%L::uuid, %L, %L, null, null, %L)::text', v_tg, 'zorology', 'removed', 'taken off for good')), 'ERR: Only a super admin%');
    t := pg_temp.run_as(v_adm, format('select public.admin_set_offering_status(%L::uuid, %L, %L, null, null, %L)::text', v_tg, 'zorology', 'removed', 'taken off for good'));
    r := r || pg_temp.chk('B23', 'a super admin removes it: the family cannot book it, and the tutor is told once in plain words',
      t || ' ' || coalesce(public.tutor_qualify_problem(v_tg, 'Zorology', 'Grade 10', null, null), 'ok') || ' ' ||
      (select count(*) from public.notifications where profile_id = v_tg and type = 'subject_status' and body like '%taken off%') || ' ' ||
      (select body from public.notifications where profile_id = v_tg and type = 'subject_status' and body like '%taken off%'),
      ' not_approved 1 Zorology has been taken off what you offer. Lessons that are already agreed are not affected.');
    t := pg_temp.run_as(v_off, format('select public.admin_set_offering_status(%L::uuid, %L, %L, null, null, %L)::text', v_tg, 'zorology', 'active', 'reviewed again, all good now'));
    r := r || pg_temp.chk('B24', 'lifted to active: bookable again, in every grade',
      t || ' ' || coalesce(public.tutor_qualify_problem(v_tg, 'Zorology', 'Grade 12', null, null), 'ok'), ' ok');
    r := r || pg_temp.chk('B25', 'the log keeps every step (nothing is erased): five decisions, five different statuses',
      (select string_agg(to_status, ',' order by to_status) from public.tutor_offering_decisions where tutor_id = v_tg and subject_key = 'zorology'), 'active,removed,restricted,suspended,under_review');
    r := r || pg_temp.has('B26', 'an officer reads the tutor''s statuses and the log through the function', pg_temp.run_as(v_off, format('select (public.admin_tutor_offering_status(%L::uuid) -> %L)::text', v_tg, 'decisions')), '%"to_status": "removed"%');

    -- ============================== E. the empty-subject check ==============================
    -- th has no approved subject at all; ti only a suspended one; tk (above) has an approved one. Each has had a lesson with the learner.
    perform pg_temp.lesson(v_th, v_stu, 90, null, null, null);
    perform pg_temp.lesson(v_ti, v_stu, 90, null, null, null);
    perform pg_temp.lesson(v_tk, v_stu, 90, null, null, null);
    perform pg_temp.offer(v_ti, 'Zorology', 'Grade 8', 'Grade 12');
    perform public.apply_offering_status(v_ti, 'zorology', 'suspended', null, null, 'fixture', null, 'admin', 'fixture');
    r := r || pg_temp.chk('E1', 'switch OFF (today): a request with no subject is accepted for a tutor with no approved subject, for one with only a suspended subject, and for one with a good subject',
      coalesce(public.tutor_qualify_problem(v_th, null, null, null, null), 'ok') || ' ' || coalesce(public.tutor_qualify_problem(v_ti, '', null, null, null), 'ok') || ' ' || coalesce(public.tutor_qualify_problem(v_tk, null, null, null, null), 'ok'), 'ok ok ok');
    r := r || pg_temp.chk('E2', 'switch OFF: the insert check for a request with no subject says yes to all three',
      pg_temp.run_as(v_stu, format($q$select coalesce(public.addressed_request_problem(%L::uuid, %L::uuid, %L::uuid, %L, null, null), 'ok')$q$, v_stu, v_stu, v_th, v_floor)) || ' ' ||
      pg_temp.run_as(v_stu, format($q$select coalesce(public.addressed_request_problem(%L::uuid, %L::uuid, %L::uuid, %L, null, null), 'ok')$q$, v_stu, v_stu, v_ti, v_floor)) || ' ' ||
      pg_temp.run_as(v_stu, format($q$select coalesce(public.addressed_request_problem(%L::uuid, %L::uuid, %L::uuid, %L, null, null), 'ok')$q$, v_stu, v_stu, v_tk, v_floor)), 'ok ok ok');
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'empty_subject_gate_on';
    r := r || pg_temp.chk('E3', 'switch ON: a request with no subject now needs a tutor with an approved subject that is not suspended or removed',
      coalesce(public.tutor_qualify_problem(v_th, null, null, null, null), 'ok') || ' ' || coalesce(public.tutor_qualify_problem(v_ti, '', null, null, null), 'ok') || ' ' || coalesce(public.tutor_qualify_problem(v_tk, null, null, null, null), 'ok'), 'not_approved not_approved ok');
    r := r || pg_temp.chk('E4', 'switch ON: the same in the insert check, in the usual words, the family is not asked for anything new',
      pg_temp.run_as(v_stu, format($q$select coalesce(public.addressed_request_problem(%L::uuid, %L::uuid, %L::uuid, %L, null, null), 'ok')$q$, v_stu, v_stu, v_th, v_floor)) || ' | ' ||
      pg_temp.run_as(v_stu, format($q$select coalesce(public.addressed_request_problem(%L::uuid, %L::uuid, %L::uuid, %L, null, null), 'ok')$q$, v_stu, v_stu, v_tk, v_floor)),
      'That tutor can''t take this request right now. You can send it to any available tutor. | ok');
    r := r || pg_temp.chk('E5', 'a request WITH a subject is not changed by that switch', coalesce(public.tutor_qualify_problem(v_tk, 'Zorology', 'Grade 10', null, null), 'ok') || ' ' || coalesce(public.tutor_qualify_problem(v_th, 'Zorology', 'Grade 10', null, null), 'ok'), 'ok no_subject');
    update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'empty_subject_gate_on';

    -- ============================== Q. the queue ==============================
    -- tj: a level drop (engine on), an account review, and a rated lesson with no evidence, all in one queue
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'assessment_engine_on';
    i := 0;
    for t in select unnest(array['5','1','5','1']) loop
      i := i + 1;
      perform pg_temp.lesson(v_tj, v_stu, 70 - i, t::int, 'admin', v_enrZ10);
    end loop;
    perform public.fn_recalculate_tutor_tier(v_tj);
    s := pg_temp.lesson(v_tj, v_stu, 60, 4, null, v_enrZ10);   -- rated, no evidence
    insert into public.tutor_account_review_cases (tutor_id, reason) values (v_tj, 'fixture: bottom level') returning id into v_acc;
    select id into v_win from public.tutor_assessment_windows where tutor_id = v_tj and status = 'failed';
    select id into v_flag from public.tutor_subject_cases where tutor_id = v_tf and kind = 'flag';
    r := r || pg_temp.chk('Q1', 'the officer sees the four kinds of open item (te has an open flag, tj has a level drop, an account review and an unproved lesson)',
      pg_temp.run_as(v_off, format($q$select string_agg(distinct item_kind, ',' order by item_kind) from public.admin_subject_level_queue(false) where tutor_id in (%L::uuid, %L::uuid)$q$, v_te, v_tj)),
      'account_review,demotion_review,lesson_without_evidence,subject_flag');
    r := r || pg_temp.has('Q2', 'a support agent cannot open the queue', pg_temp.run_as(v_sup, 'select count(*)::text from public.admin_subject_level_queue(false)'), 'ERR:%');
    r := r || pg_temp.has('Q3', 'nor a tutor', pg_temp.run_as(v_te, 'select count(*)::text from public.admin_subject_level_queue(false)'), 'ERR:%');
    r := r || pg_temp.has('Q4', 'a level drop needs a reason', pg_temp.run_as(v_off, format('select public.admin_review_demotion(%L::uuid, %L, %L)::text', v_win, 'confirmed', 'ok')), 'ERR: Say what was decided%');
    t := pg_temp.run_as(v_off, format('select public.admin_review_demotion(%L::uuid, %L, %L)::text', v_win, 'confirmed', 'the two low ratings were genuine'));
    t2 := pg_temp.run_as(v_off, format($q$select count(*)::text from public.admin_subject_level_queue(false) where item_id = %L::uuid$q$, v_win));
    r := r || pg_temp.chk('Q5', 'the officer confirms the level drop, it leaves the open list and stays in the history with who and why',
      t || ' ' || t2 || ' ' || pg_temp.run_as(v_off, format($q$select item_status || ':' || decision || ':' || reason || ':' || decided_by_name from public.admin_subject_level_queue(true) where item_id = %L::uuid$q$, v_win)),
      ' 0 done:confirmed:the two low ratings were genuine:officer Rs3');
    r := r || pg_temp.has('Q6', 'a second review of the same level drop is refused', pg_temp.run_as(v_off, format('select public.admin_review_demotion(%L::uuid, %L, %L)::text', v_win, 'referred', 'a second look, no thanks')), 'ERR: That level drop is already reviewed%');
    t := pg_temp.run_as(v_off, format('select public.admin_close_account_review(%L::uuid, %L, %L)::text', v_acc, 'no_action', 'looked at the lessons: nothing to do'));
    t2 := pg_temp.run_as(v_off, format($q$select count(*)::text from public.admin_subject_level_queue(false) where item_id = %L::uuid$q$, v_acc));
    r := r || pg_temp.chk('Q7', 'the account review is closed with the existing function and moves to the history',
      t || ' ' || t2 || ' ' || pg_temp.run_as(v_off, format($q$select item_status || ':' || decision from public.admin_subject_level_queue(true) where item_id = %L::uuid$q$, v_acc)),
      ' 0 done:no_action');
    t := pg_temp.run_as(v_off, format('select public.admin_confirm_lesson(%L::uuid, %L)::text', s, 'seen in the room log'));
    t2 := pg_temp.run_as(v_off, format($q$select count(*)::text from public.admin_subject_level_queue(false) where item_id = %L::uuid$q$, s));
    r := r || pg_temp.chk('Q8', 'the unproved lesson is confirmed with the existing function and moves to the history',
      t || ' ' || t2 || ' ' || pg_temp.run_as(v_off, format($q$select item_status || ':' || decision from public.admin_subject_level_queue(true) where item_id = %L::uuid$q$, s)),
      ' 0 done:confirmed');
    r := r || pg_temp.chk('Q9', 'the decided flag of tf (suspension) is not in the open list but is in the history with its outcome, the open flag of te is in the open list',
      pg_temp.run_as(v_off, format($q$select count(*)::text from public.admin_subject_level_queue(false) where item_id = %L::uuid$q$, v_flag)) || ' ' ||
      pg_temp.run_as(v_off, format($q$select item_status || ':' || decision from public.admin_subject_level_queue(true) where item_id = %L::uuid$q$, v_flag)) || ' ' ||
      pg_temp.run_as(v_off, format($q$select count(*)::text from public.admin_subject_level_queue(false) where tutor_id = %L::uuid and item_kind = 'subject_flag'$q$, v_te)),
      '0 done:suspend_subject 1');
    r := r || pg_temp.chk('Q10', 'every decision above is in the audit log (flag, level drop, account review, lesson)',
      (select count(*) from public.admin_audit_logs where target_entity_id in (v_flag, v_win, v_acc, s))::text, '4');
    t := pg_temp.run_as(v_off, format('select public.admin_subject_case_detail(%L::uuid)::text', v_flag));
    r := r || pg_temp.chk('Q11', 'the detail of a flag, for the officer, holds the latest ratings, the counters and the decisions',
      (t like '%"recent_ratings"%')::text || ' ' || (t like '%"decisions"%')::text || ' ' || (t like '%"counter"%')::text, 'true true true');

    -- ============================== K. nobody outside can read or write the new tables or call the inner functions ==============================
    for t in select unnest(array['tutor_offering_status', 'tutor_offering_decisions', 'tutor_subject_ratings', 'tutor_subject_cases', 'tutor_subject_counters', 'tutor_demotion_reviews']) loop
      r := r || pg_temp.has('K1', 'a signed-in tutor cannot read ' || t, pg_temp.run_as(v_ta, format('select count(*)::text from public.%I', t)), 'ERR: permission denied%');
    end loop;
    r := r || pg_temp.has('K2', 'a tutor cannot write a status', pg_temp.run_as(v_ta, format('insert into public.tutor_offering_status (tutor_id, subject_key, subject_name, status) values (%L::uuid, %L, %L, %L)', v_ta, 'zorology', 'Zorology', 'active')), 'ERR: permission denied%');
    r := r || pg_temp.has('K3', 'a tutor cannot call the status function', pg_temp.run_as(v_ta, format('select public.apply_offering_status(%L::uuid, %L, %L, null, null, %L, null, %L, %L)::text', v_ta, 'zorology', 'active', 'x', 'admin', 'x')), 'ERR: permission denied%');
    r := r || pg_temp.has('K4', 'nor the monitor', pg_temp.run_as(v_ta, format('select public.fn_subject_monitor_step(%L::uuid)::text', v_ta)), 'ERR: permission denied%');
    r := r || pg_temp.has('K5', 'nor decide a flag of their own', pg_temp.run_as(v_ta, format('select public.admin_decide_subject_case(%L::uuid, %L, %L)::text', v_flag, 'no_action', 'deciding my own flag now')), 'ERR:%');
    r := r || pg_temp.has('K6', 'a family cannot ask which tutors are suspended: the helper functions are closed', pg_temp.run_as(v_stu, format('select public.offering_blocked(%L::uuid, %L, %L)::text', v_tg, 'zorology', 'Grade 10')), 'ERR: permission denied%');
  exception when others then
    r := r || E'ABORT before the end: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%' or l like 'ABORT%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  perform set_config('test.report', format(E'RECRUITMENT STAGE 3 PROOF (rolled back): %s lines, %s FAIL/ABORT\n%s', nlines, nfail, r), true);
end $$;
