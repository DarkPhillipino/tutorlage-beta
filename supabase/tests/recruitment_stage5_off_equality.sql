-- Before / after proof for PM line 174 (h) 5: with recruitment_screens_on OFF (as shipped), migration 20261223140000 changes nothing any parent or real tutor sees or gets.
-- Run it TWICE, each time as one rolled-back statement, and compare the two outputs:
--   BEFORE  node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/recruitment_stage5_off_equality.sql <older migrations a database lacks> <stage 1 to 4 files, 20261223100000 to 20261223130400>
--   AFTER   the same, plus 20261223140000 at the end of the list
-- Part 1 is the stage 4 equality run again (engine, monitor, flags, notices, officer queue). Part 2 compares the database itself: the definition of every function that existed
-- before (public_tutor_page among them), every row-access rule, every grant on a table, every column, and every setting except the one new switch.
-- The printed text has no ids and no clock times, so the two outputs must be identical (the md5 of the text is on the last line).
do $$
declare
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  v_off uuid := gen_random_uuid(); v_stu uuid := gen_random_uuid();
  v_ta uuid := gen_random_uuid(); v_tb uuid := gen_random_uuid();
  v_floor constant text := '2C';
  v_enr uuid; s uuid; rv uuid; i int; t text;
  r text := '';
begin
  begin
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
      create function pg_temp.lesson(p_tutor uuid, p_stu uuid, p_days_ago numeric, p_rating int, p_enr uuid) returns uuid language plpgsql as $f$
      declare v_s uuid; v_done timestamptz := now() - make_interval(secs => (p_days_ago * 86400)::int);
      begin
        insert into public.sessions (student_id, tutor_id, booked_by_profile_id, scheduled_start, duration_hours, hourly_rate_charged, platform_commission_pct,
                                     gross_amount, tutor_payout_amount, status, completed_at, enrollment_id)
        values (p_stu, p_tutor, p_stu, v_done - interval '1 hour', 1, 300, 20, 300, 240, 'completed', v_done, p_enr) returning id into v_s;
        insert into public.session_admin_confirmations (session_id, note) values (v_s, 'fixture lesson confirmed');
        if p_rating is not null then
          insert into public.reviews (session_id, tutor_id, student_id, rating, comment, created_at) values (v_s, p_tutor, p_stu, p_rating, 'zz fixture', v_done + interval '10 minutes');
        end if;
        return v_s;
      end $f$ $mk$;
    insert into public.system_settings (setting_key, setting_value) values ('module7_gate_on', 'false'::jsonb)
      on conflict (setting_key) do update set setting_value = excluded.setting_value;
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'eq5.' || x.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', x.role, 'first_name', x.k, 'surname', 'Eq', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (v_off, 'officer', 'student'), (v_stu, 'learner', 'student'), (v_ta, 'ta', 'tutor'), (v_tb, 'tb', 'tutor')) x(id, k, role);
    update public.profiles set date_of_birth = adult::date where id in (v_stu, v_ta, v_tb);
    insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active)
    values (v_off, 'Vic', 'Officer', 'eq5.officer.' || uid || '@example.invalid', '', 'verification_officer', true);
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = v_floor, credential_floor_sub_tier_id = v_floor, is_verified = true where id in (v_ta, v_tb);
    insert into public.student_subject_enrollments (student_id, subject_name, grade_level) values (v_stu, 'Zorology', 'Grade 10') returning id into v_enr;
    perform pg_temp.seed_verified_mark(v_ta, 'Zorology');
    insert into public.tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status) values (v_ta, 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified');
    perform pg_temp.seed_verified_mark(v_tb, 'Zorology');
    insert into public.tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status) values (v_tb, 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified');
    -- the stage 2 and 3 switches are ON, the stage 4 ones stay as shipped
    update public.system_settings set setting_value = 'true'::jsonb where setting_key in ('assessment_engine_on', 'subject_monitoring_on');
    -- ta: two low ratings among five fail the window; tb: three low ratings in six open a flag
    i := 0;
    for t in select unnest(array['5', '3', '5', '4', '2']) loop
      i := i + 1; s := pg_temp.lesson(v_ta, v_stu, 40 - i, t::int, v_enr); if i = 2 then rv := (select id from public.reviews where session_id = s); end if;
    end loop;
    i := 0;
    for t in select unnest(array['5', '2', '5', '3', '5', '2']) loop
      i := i + 1; s := pg_temp.lesson(v_tb, v_stu, 30 - i, t::int, v_enr);
    end loop;
    s := pg_temp.lesson(v_ta, v_stu, 3, 5, v_enr);
    perform public.fn_recalculate_tutor_tier(v_ta); perform public.fn_recalculate_tutor_tier(v_tb);
    r := r || 'W ' || (select coalesce(string_agg(t.k || ' ' || w.window_no || ':' || w.status || ':' || w.rated_count || '/' || w.low_count || ':' || w.level_when_opened, ' | ' order by t.k, w.window_no), 'none')
                         from public.tutor_assessment_windows w join (values (v_ta, 'ta'), (v_tb, 'tb')) t(id, k) on t.id = w.tutor_id) || E'\n';
    r := r || 'L ' || (select string_agg(p.k || ' ' || tp.current_sub_tier_id, ' | ' order by p.k) from public.tutor_profiles tp join (values (v_ta, 'ta'), (v_tb, 'tb')) p(id, k) on p.id = tp.id) || E'\n';
    r := r || 'C ' || (select coalesce(string_agg(ceiling_sub_tier_id, ' ' order by ceiling_sub_tier_id), 'none') from public.tutor_level_ceilings where tutor_id in (v_ta, v_tb)) || E'\n';
    r := r || 'E ' || (select coalesce(string_agg(e.event || ':' || e.n, ' ' order by e.event), 'none') from (select event, count(*) n from public.tutor_assessment_events where tutor_id in (v_ta, v_tb) group by event) e) || E'\n';
    r := r || 'N ' || (select coalesce(string_agg(n.type || ':' || n.c, ' ' order by n.type), 'none') from (select type, count(*) c from public.notifications where profile_id in (v_ta, v_tb) group by type) n) || E'\n';
    r := r || 'S ' || (select coalesce(string_agg(c.kind || ':' || c.status || ':' || c.subject_key, ' ' order by c.kind, c.status), 'none') from public.tutor_subject_cases c where c.tutor_id in (v_ta, v_tb)) || E'\n';
    r := r || 'O ' || (select coalesce(string_agg(o.subject_key || ':' || o.status, ' ' order by o.status), 'none') from public.tutor_offering_status o where o.tutor_id in (v_ta, v_tb)) || E'\n';
    r := r || 'D ' || (select coalesce(string_agg(d.decision || ':' || d.n, ' ' order by d.decision), 'none') from (select decision, count(*) n from public.tutor_offering_decisions where tutor_id in (v_ta, v_tb) group by decision) d) || E'\n';
    r := r || 'V ' || (select string_agg(public.review_is_valid_rated(rv2.id)::text, ',' order by rv2.created_at, rv2.id) from public.reviews rv2 where rv2.tutor_id in (v_ta, v_tb)) || E'\n';
    r := r || 'R ' || (select string_agg(public.session_has_room_evidence(x.id)::text, ',' order by x.completed_at, x.id) from public.sessions x where x.tutor_id in (v_ta, v_tb)) || E'\n';
    -- the old way of invalidating a rating: a plain row (stage 2). Nothing recounts, as before.
    insert into public.review_invalidations (review_id, invalidated_by, reason) values (rv, v_off, 'fixture invalidation by row');
    perform public.fn_recalculate_tutor_tier(v_ta);
    r := r || 'W2 ' || (select coalesce(string_agg(w.window_no || ':' || w.status || ':' || w.rated_count || '/' || w.low_count, ' | ' order by w.window_no), 'none') from public.tutor_assessment_windows w where w.tutor_id = v_ta) || E'\n';
    r := r || 'L2 ' || (select current_sub_tier_id from public.tutor_profiles where id = v_ta) || E'\n';
    -- the officer queue: the old kinds only, no ids
    r := r || 'Q ' || pg_temp.run_as(v_off, 'select coalesce(string_agg(q.item_kind || ''/'' || q.item_status || ''/'' || coalesce(q.subject, ''-'') || ''/'' || q.summary, '' | '' order by q.item_kind, q.item_status, q.summary), ''none'') from public.admin_subject_level_queue(true) q where q.tutor_name like ''ta %'' or q.tutor_name like ''tb %''') || E'\n';
    -- part 2: the database itself. The five new functions and the one new setting are left out; everything else must be byte for byte the same.
    r := r || 'F ' || (select count(*) || ' functions, md5 ' || md5(string_agg(p.oid::regprocedure::text || ':' || md5(pg_get_functiondef(p.oid)) || ':' || coalesce(array_to_string(p.proacl, ','), 'default'), '|' order by p.oid::regprocedure::text))
                         from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                        where n.nspname = 'public' and p.prokind in ('f', 'p')
                          and p.proname not in ('recruitment_screens_on', 'tutor_my_standing', 'tutor_my_requests', 'tutor_my_warning', 'public_tutor_ratings')) || E'\n';
    r := r || 'F1 public_tutor_page ' || coalesce((select md5(pg_get_functiondef(p.oid)) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'public_tutor_page' limit 1), 'missing') || E'\n';
    r := r || 'P ' || (select count(*) || ' rules, md5 ' || md5(string_agg(schemaname || '.' || tablename || ':' || policyname || ':' || cmd || ':' || array_to_string(roles, ',') || ':' || coalesce(qual, '') || ':' || coalesce(with_check, ''), '|' order by schemaname, tablename, policyname)) from pg_policies) || E'\n';
    r := r || 'G ' || (select count(*) || ' grants, md5 ' || md5(string_agg(table_schema || '.' || table_name || ':' || grantee || ':' || privilege_type, '|' order by table_schema, table_name, grantee, privilege_type)) from information_schema.role_table_grants where table_schema in ('public', 'storage')) || E'\n';
    r := r || 'T ' || (select count(*) || ' columns, md5 ' || md5(string_agg(table_name || '.' || column_name || ':' || data_type || ':' || coalesce(column_default, ''), '|' order by table_name, ordinal_position)) from information_schema.columns where table_schema = 'public') || E'\n';
    r := r || 'K ' || (select count(*) || ' settings, md5 ' || md5(string_agg(setting_key || '=' || setting_value::text, '|' order by setting_key)) from public.system_settings where setting_key <> 'recruitment_screens_on') || E'\n';
    r := r || 'TR ' || (select count(*) || ' triggers, md5 ' || md5(string_agg(c.relname || ':' || t.tgname || ':' || t.tgfoid::regproc::text, '|' order by c.relname, t.tgname)) from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and not t.tgisinternal) || E'\n';
  exception when others then
    r := r || E'ABORT: ' || sqlerrm || E'\n';
  end;
  perform set_config('test.report', r || 'md5 ' || md5(r), true);
end $$;
