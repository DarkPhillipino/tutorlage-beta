-- Before / after proof for PM line 172: with both stage 3 switches OFF and no status row anywhere, every booking check answers exactly as it does today.
-- This file only USES the existing booking checks (the request check, "does this tutor qualify", the insert check, the fit code of a waiting request,
-- the families' read of approved subjects, the insert guard) on made-up tutors, and prints what each answered, with no ids and no clock times.
-- Run it TWICE, each time as one rolled-back statement, and compare the two outputs:
--   BEFORE  node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/recruitment_stage3_off_equality.sql <older migrations a database lacks> <stage 1 and stage 2 files>
--   AFTER   the same, plus the two stage 3 migrations at the end of the list
-- The outputs must be identical, line for line (the md5 of the printed text is on the last line).
do $$
declare
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  v_stu uuid := gen_random_uuid();
  v_t uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];   -- 1 two subjects, 2 one subject, 3 no subject at all
  v_floor constant text := '2C';
  v_e10 uuid; v_e12 uuid; v_eq uuid; v_eu uuid;   -- enrolments: Zorology 10, Zorology 12, Quilology 10, a subject nobody teaches
  v_req uuid;
  r text := '';
  gr text; sname text; k int;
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
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'eq3.' || x.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', x.role, 'first_name', x.k, 'surname', 'Eq', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (select v_stu as id, 'learner' as k, 'student' as role
            union all select v_t[g], 'tutor' || g, 'tutor' from generate_series(1, 3) g) x;
    update public.profiles set date_of_birth = adult::date where id = v_stu or id = any (v_t);
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = v_floor, credential_floor_sub_tier_id = v_floor, is_verified = true where id = any (v_t);
    perform pg_temp.seed_verified_mark(v_t[1], 'Zorology');
    perform pg_temp.seed_verified_mark(v_t[1], 'Quilology');
    perform pg_temp.seed_verified_mark(v_t[2], 'Zorology');
    insert into public.tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status) values
      (v_t[1], 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified'), (v_t[1], 'Quilology', 'caps', 'Grade 8', 'Grade 10', 'verified'),
      (v_t[2], 'Zorology', 'caps', 'Grade 8', 'Grade 10', 'verified');
    insert into public.student_subject_enrollments (student_id, subject_name, grade_level) values (v_stu, 'Zorology', 'Grade 10') returning id into v_e10;
    insert into public.student_subject_enrollments (student_id, subject_name, grade_level) values (v_stu, 'Zorology', 'Grade 12') returning id into v_e12;
    insert into public.student_subject_enrollments (student_id, subject_name, grade_level) values (v_stu, 'Quilology', 'Grade 10') returning id into v_eq;
    insert into public.student_subject_enrollments (student_id, subject_name, grade_level) values (v_stu, 'Merology', 'Grade 10') returning id into v_eu;
    -- a lesson each, so a family may ask each tutor by name
    for k in 1..3 loop
      insert into public.sessions (student_id, tutor_id, booked_by_profile_id, scheduled_start, duration_hours, hourly_rate_charged, platform_commission_pct, gross_amount, tutor_payout_amount, status, completed_at)
      values (v_stu, v_t[k], v_stu, now() - interval '40 days', 1, 300, 20, 300, 240, 'completed', now() - interval '40 days' + interval '1 hour');
    end loop;

    -- A. the request check and "does this tutor qualify": every tutor x every subject/grade a request can carry
    for k in 1..3 loop
      for sname, gr in select * from (values ('Zorology', 'Grade 8'), ('Zorology', 'Grade 10'), ('Zorology', 'Grade 12'), ('Quilology', 'Grade 10'), ('Quilology', 'Grade 12'), ('Merology', 'Grade 10'),
                                              ('zorology ', 'Grade 10'), ('Zorology', null), (null, null), ('', null)) v(a, b) loop
        r := r || format(E'A tutor%s %s / %s: %s | %s\n', k, coalesce(sname, '(none)'), coalesce(gr, '(none)'),
          coalesce(public.tutor_qualify_problem(v_t[k], sname, gr, null, null), 'ok'), public.tutor_qualifies(v_t[k], sname, gr, null, null)::text);
      end loop;
    end loop;

    -- B. the insert check (the one every addressed request and the tutor-page booking pass), as the family: every tutor x every enrolment, and with none
    for k in 1..3 loop
      r := r || format(E'B tutor%s: z10=%s | z12=%s | q10=%s | unknown=%s | none=%s\n', k,
        pg_temp.run_as(v_stu, format($q$select coalesce(public.addressed_request_problem(%L::uuid, %L::uuid, %L::uuid, %L, %L::uuid, null), 'ok')$q$, v_stu, v_stu, v_t[k], v_floor, v_e10)),
        pg_temp.run_as(v_stu, format($q$select coalesce(public.addressed_request_problem(%L::uuid, %L::uuid, %L::uuid, %L, %L::uuid, null), 'ok')$q$, v_stu, v_stu, v_t[k], v_floor, v_e12)),
        pg_temp.run_as(v_stu, format($q$select coalesce(public.addressed_request_problem(%L::uuid, %L::uuid, %L::uuid, %L, %L::uuid, null), 'ok')$q$, v_stu, v_stu, v_t[k], v_floor, v_eq)),
        pg_temp.run_as(v_stu, format($q$select coalesce(public.addressed_request_problem(%L::uuid, %L::uuid, %L::uuid, %L, %L::uuid, null), 'ok')$q$, v_stu, v_stu, v_t[k], v_floor, v_eu)),
        pg_temp.run_as(v_stu, format($q$select coalesce(public.addressed_request_problem(%L::uuid, %L::uuid, %L::uuid, %L, null, null), 'ok')$q$, v_stu, v_stu, v_t[k], v_floor)));
    end loop;

    -- C. the insert guard itself (a request row made by the family), and the fit code of a waiting request, for each enrolment and tutor
    for k in 1..3 loop
      for sname in select unnest(array['z10', 'z12', 'q10', 'none']) loop
        r := r || format(E'C tutor%s %s: insert=%s\n', k, sname,
          pg_temp.run_as(v_stu, format($q$insert into public.session_requests (student_id, requested_by_profile_id, enrollment_id, requested_tutor_id, min_sub_tier_id, requested_start, duration_hours, paystack_reference)
                                          values (%L::uuid, %L::uuid, %L::uuid, %L::uuid, %L, now() + interval '6 days', 1, %L) returning 'inserted'$q$,
                                  v_stu, v_stu, case sname when 'z10' then v_e10 when 'z12' then v_e12 when 'q10' then v_eq else null end, v_t[k], v_floor, 'eq3_' || sname || k || uid)));
      end loop;
    end loop;
    for v_req in select id from public.session_requests where student_id = v_stu order by paystack_reference loop
      for k in 1..3 loop
        r := r || format(E'D request %s tutor%s fit: %s\n', (select paystack_reference from public.session_requests where id = v_req), k, coalesce(public.request_fit_code(v_t[k], v_req), 'ok'));
      end loop;
    end loop;

    -- E. what a family reads of approved subjects, and what each tutor reads of their own
    for k in 1..3 loop
      r := r || format(E'E tutor%s: family sees [%s] | the tutor sees [%s]\n', k,
        pg_temp.run_as(v_stu, format('select coalesce(string_agg(subject_name || %L || min_grade_level || %L || max_grade_level, %L order by subject_name), %L) from public.tutor_subject_competencies where tutor_id = %L::uuid', ' ', '-', ',', '-', v_t[k])),
        pg_temp.run_as(v_t[k], format('select coalesce(string_agg(subject_name, %L order by subject_name), %L) from public.tutor_subject_competencies where tutor_id = %L::uuid', ',', '-', v_t[k])));
    end loop;
  exception when others then
    r := r || E'ABORT before the end: ' || sqlerrm || E'\n';
  end;
  perform set_config('test.report', format(E'STAGE 3 OFF-EQUALITY (rolled back)\n%s\nmd5 of the lines above: %s', r, md5(r)), true);
end $$;
