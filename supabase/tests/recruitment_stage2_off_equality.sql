-- Before / after proof for PM line 170 (g) 6: with the switch OFF the level code does exactly what production does today.
-- This file only USES the existing level code (lessons, reviews, the recalculation, notices, my_level_progress, the drift scan) on made-up tutors and
-- prints what happened, with no ids and no clock times. Run it TWICE, each time as one rolled-back statement, and compare the two outputs:
--   BEFORE  node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/recruitment_stage2_off_equality.sql <older migrations a database lacks> [<test-only shim>]
--   AFTER   the same, plus the three stage 2 migrations (and the stage 1 ones) at the end of the list
-- The outputs must be identical, line for line (the sha of the printed text is on the last line).
do $$
declare
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  v_stu uuid := gen_random_uuid();
  v_t uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  v_name text[] := array['A freeze at the floor', 'B promotion', 'C ordinary demotion', 'D other freeze reason', 'E discount-code lesson', 'F prior hours', 'G recovery from a freeze'];
  r text := '';
  i int; j int; k int;
  v_json text;
  v_rows text;
begin
  begin
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'eq.' || x.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', x.role, 'first_name', x.k, 'surname', 'Eq', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (select v_stu as id, 'learner' as k, 'student' as role
            union all select v_t[g], 'tutor' || g, 'tutor' from generate_series(1, 7) g) x;
    update public.profiles set date_of_birth = adult::date where id = v_stu or id = any (v_t);
    delete from public.notifications where profile_id = any (v_t);

    -- A: floor 2C, ratings 5,1,5,1,5,5 -> the rating freeze holds the level
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C', credential_floor_sub_tier_id = '2C', is_verified = true where id = v_t[1];
    -- B: bottom level, twelve five-star lessons -> promoted
    update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A', credential_floor_sub_tier_id = null, is_verified = true where id = v_t[2];
    -- C: sits at 2C with nothing behind it and no floor -> ordinary demotion on the first recalculation
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C', credential_floor_sub_tier_id = null, is_verified = true where id = v_t[3];
    -- D: frozen by an officer for another reason
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2A', credential_floor_sub_tier_id = null, tier_frozen = true, freeze_reason = 'Held for review by Tutorlage.', is_verified = true where id = v_t[4];
    -- E: a free discount-code lesson, which the level maths leaves out
    update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1B', credential_floor_sub_tier_id = null, is_verified = true where id = v_t[5];
    -- F: prior hours earn a level
    update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A', credential_floor_sub_tier_id = null, is_verified = true where id = v_t[6];
    -- G: frozen by the rating rule, then recovers
    update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1B', credential_floor_sub_tier_id = null, is_verified = true where id = v_t[7];

    -- lessons (all completed in the past, one learner)
    for i in 1..6 loop
      insert into public.sessions (student_id, tutor_id, booked_by_profile_id, scheduled_start, duration_hours, hourly_rate_charged, platform_commission_pct, gross_amount, tutor_payout_amount, status, completed_at)
      values (v_stu, v_t[1], v_stu, now() - make_interval(days => 60 - i), 1, 300, 20, 300, 240, 'completed', now() - make_interval(days => 60 - i) + interval '1 hour');
      insert into public.reviews (session_id, tutor_id, student_id, rating, comment, created_at)
      select s.id, v_t[1], v_stu, case when i in (2, 4) then 1 else 5 end, 'eq', s.completed_at + interval '10 minutes'
        from public.sessions s where s.tutor_id = v_t[1] and s.scheduled_start = now() - make_interval(days => 60 - i) limit 1;
    end loop;
    for i in 1..12 loop
      insert into public.sessions (student_id, tutor_id, booked_by_profile_id, scheduled_start, duration_hours, hourly_rate_charged, platform_commission_pct, gross_amount, tutor_payout_amount, status, completed_at)
      values (v_stu, v_t[2], v_stu, now() - make_interval(days => 90 - i), 1, 50, 20, 50, 40, 'completed', now() - make_interval(days => 90 - i) + interval '1 hour');
    end loop;
    insert into public.reviews (session_id, tutor_id, student_id, rating, comment, created_at)
    select s.id, v_t[2], v_stu, 5, 'eq', s.completed_at + interval '10 minutes' from public.sessions s where s.tutor_id = v_t[2];
    insert into public.sessions (student_id, tutor_id, booked_by_profile_id, scheduled_start, duration_hours, hourly_rate_charged, platform_commission_pct, gross_amount, tutor_payout_amount, status, completed_at)
    values (v_stu, v_t[3], v_stu, now() - interval '30 days', 1, 300, 20, 300, 240, 'completed', now() - interval '30 days' + interval '1 hour');
    insert into public.sessions (student_id, tutor_id, booked_by_profile_id, scheduled_start, duration_hours, hourly_rate_charged, platform_commission_pct, gross_amount, tutor_payout_amount, status, completed_at, tutor_discount_rand)
    values (v_stu, v_t[5], v_stu, now() - interval '30 days', 1, 300, 20, 0, 0, 'completed', now() - interval '30 days' + interval '1 hour', 300);
    insert into public.reviews (session_id, tutor_id, student_id, rating, comment, created_at)
    select s.id, v_t[5], v_stu, 5, 'eq', s.completed_at + interval '10 minutes' from public.sessions s where s.tutor_id = v_t[5];
    insert into public.tutor_prior_hours (tutor_id, hours, reason, proof_reference, added_by) values (v_t[6], 12, 'eq fixture', 'eq fixture proof', v_stu);
    for i in 1..6 loop
      insert into public.sessions (student_id, tutor_id, booked_by_profile_id, scheduled_start, duration_hours, hourly_rate_charged, platform_commission_pct, gross_amount, tutor_payout_amount, status, completed_at)
      values (v_stu, v_t[7], v_stu, now() - make_interval(days => 120 - i), 1, 80, 20, 80, 64, 'completed', now() - make_interval(days => 120 - i) + interval '1 hour');
    end loop;
    insert into public.reviews (session_id, tutor_id, student_id, rating, comment, created_at)
    select s.id, v_t[7], v_stu, 3, 'eq', s.completed_at + interval '10 minutes' from public.sessions s where s.tutor_id = v_t[7];

    -- recalculate every tutor (twice, as the nightly job and the triggers would), then a recovery for G
    for k in 1..2 loop
      for i in 1..7 loop perform public.fn_recalculate_tutor_tier(v_t[i]); end loop;
    end loop;
    for i in 1..30 loop
      insert into public.sessions (student_id, tutor_id, booked_by_profile_id, scheduled_start, duration_hours, hourly_rate_charged, platform_commission_pct, gross_amount, tutor_payout_amount, status, completed_at)
      values (v_stu, v_t[7], v_stu, now() - make_interval(days => 80 - i), 1, 80, 20, 80, 64, 'completed', now() - make_interval(days => 80 - i) + interval '1 hour');
    end loop;
    insert into public.reviews (session_id, tutor_id, student_id, rating, comment, created_at)
    select s.id, v_t[7], v_stu, 5, 'eq', s.completed_at + interval '10 minutes' from public.sessions s where s.tutor_id = v_t[7] and s.scheduled_start > now() - interval '100 days';
    for i in 1..7 loop perform public.fn_recalculate_tutor_tier(v_t[i]); end loop;
    perform public.tutor_drift_scan();

    for i in 1..7 loop
      r := r || '== ' || v_name[i] || E'\n';
      select concat_ws(' | ', current_sub_tier_id, current_tier_id::text, tier_frozen::text, coalesce(freeze_reason, '-'), avg_rating::text, total_reviews_count::text,
                       total_completed_hours::text, total_sessions_completed::text, repeat_student_rate_pct::text) into v_rows from public.tutor_profiles where id = v_t[i];
      r := r || 'profile: ' || v_rows || E'\n';
      select coalesce(string_agg(action_type || ' ' || old_sub_tier || '>' || new_sub_tier || ' ' || coalesce(message, ''), E'\n  ' order by action_type, old_sub_tier, new_sub_tier, message), '-') into v_rows
        from public.tutor_progression_logs where tutor_id = v_t[i];
      r := r || E'logs:\n  ' || v_rows || E'\n';
      select coalesce(string_agg(type || ' | ' || title || ' | ' || body, E'\n  ' order by type, title, body), '-') into v_rows from public.notifications where profile_id = v_t[i];
      r := r || E'notices:\n  ' || v_rows || E'\n';
      select coalesce(string_agg(kind, ',' order by kind), '-') into v_rows from public.tutor_drift_findings where tutor_id = v_t[i] and resolved_at is null;
      r := r || 'drift: ' || v_rows || E'\n';
      perform set_config('request.jwt.claims', json_build_object('sub', v_t[i], 'role', 'authenticated')::text, true);
      set local role authenticated;
      begin
        select public.my_level_progress()::text into v_json;
      exception when others then
        v_json := 'ERR: ' || sqlerrm;
      end;
      reset role;
      r := r || 'progress: ' || v_json || E'\n';
    end loop;
  exception when others then
    r := r || E'ABORT: ' || sqlerrm || E'\n';
  end;
  perform set_config('test.report', E'OFF-EQUALITY SCENARIO (rolled back)\n' || r || 'sha ' || md5(r), true);
end $$;
