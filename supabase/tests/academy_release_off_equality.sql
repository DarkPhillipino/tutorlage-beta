-- Before / after proof for PM line 221 (4): the paid-lesson path with the Academy's switches OFF behaves as it does without the Academy.
-- Run it TWICE, each time as one rolled-back statement, and compare the two outputs (the printed text has no ids and no clock times):
--   BEFORE  node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/academy_release_off_equality.sql <level engine> <safeguarding files>
--   AFTER   the same, plus the 14 Academy migrations 20261228100000 to 20261228250000 at the end of the list
-- Path: a parent pays by Tutorlage credit, a tutor claims (as the Worker does, service role), the video room is opened and joined, the
-- lesson is completed, the charge and the tutor's level are read. Once with safeguarding enforcement off (production today), once on.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  minor text := ((now() at time zone 'Africa/Johannesburg')::date - interval '12 years')::date::text;
  v_off uuid := gen_random_uuid(); v_sup uuid := gen_random_uuid(); v_rep uuid := gen_random_uuid();
  v_p uuid := gen_random_uuid(); v_m uuid := gen_random_uuid(); v_x uuid := gen_random_uuid();
  tA uuid := gen_random_uuid(); tB uuid := gen_random_uuid();
  c_caps uuid; s1 uuid; e_m uuid; q uuid; s uuid; t text; j jsonb; v_enf text; v_tutor uuid; k text; v_code text; v_codeA text; v_codeB text; i int := 0;
begin
  begin
    execute $mk$
      create function pg_temp.chk(p_id text, p_label text, p_got text, p_want text) returns text language sql as $f$
        select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null')
               || case when p_got is not distinct from p_want then ' ok' else ' FAIL (want ' || coalesce(p_want, 'null') || ')' end || E'\n'
      $f$ $mk$;
    execute $mk$
      create function pg_temp.has(p_id text, p_label text, p_got text, p_pat text) returns text language sql as $f$
        select p_id || ' ' || p_label || ': ' || left(coalesce(p_got, 'null'), 200)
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
          perform set_config('request.jwt.claims', '', true);
          return coalesce(v, 'null');
        exception when others then
          reset role;
          perform set_config('request.jwt.claims', '', true);
          return 'ERR: ' || sqlerrm;
        end;
      end $f$ $mk$;
    execute $mk$
      create function pg_temp.own(p_sql text) returns text language plpgsql as $f$
      begin execute p_sql; return 'done'; exception when others then return 'ERR: ' || sqlerrm; end $f$ $mk$;
    execute $mk$
      create function pg_temp.wb(p uuid) returns text language sql as $f$
        select coalesce((select available_rand || '/' || held_rand from public.wallets where profile_id = p), '0/0')
      $f$ $mk$;
    execute $mk$
      create function pg_temp.lesson(p_tutor uuid, p_payer uuid, p_student uuid, p_enr uuid, p_start timestamptz, p_price integer, p_status text, p_school uuid)
      returns table (request uuid, session uuid) language plpgsql as $f$
      declare q uuid; s uuid;
      begin
        insert into public.session_requests (student_id, enrollment_id, requested_by_profile_id, requested_start, duration_hours, status, payment_status, paystack_reference,
               min_sub_tier_id, tier_id, charged_amount, institution_id, currency_code, paid_from_wallet, wallet_hold_rand)
        values (p_student, p_enr, p_payer, greatest(p_start, now() + interval '1 day'), 1, 'pending', 'initiated', 'sg5_' || gen_random_uuid(), '1A', 1, p_price, p_school, 'ZAR', true, p_price)
        returning id into q;
        perform public.wallet_post(p_payer, 'hold', -p_price, p_price, 'hold:' || q, p_payer, null, q);
        insert into public.sessions (student_id, tutor_id, status, scheduled_start, booked_by_profile_id, hourly_rate_charged, gross_amount, platform_commission_pct, tutor_payout_amount)
        values (p_student, p_tutor, p_status::public.session_status, p_start, p_payer, p_price, p_price, 30, round(p_price * 0.7)) returning id into s;
        update public.session_requests set status = 'accepted', payment_status = 'wallet_paid', resulting_session_id = s where id = q;
        return query select q, s;
      end $f$ $mk$;
    -- the new staff role cannot be stored in the same transaction that adds it, so the role reading is given it directly (as in the phase 3 proof)
    execute format($sw$
      create or replace function public.safeguarding_staff_role() returns text language sql stable security definer set search_path = public as $f$
        select case when auth.uid() = %L then 'screening_representative' else (select a.admin_role::text from public.admin_profiles a where a.id = auth.uid() and a.is_active) end $f$ $sw$, v_rep);
    -- ---- people -------------------------------------------------------------------------------------------------------------------------
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'sg5.' || x.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', x.role, 'first_name', x.f, 'surname', 'Madeup', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (v_off, 'officer', 'student', 'Vic'), (v_sup, 'support', 'student', 'Sam'), (v_rep, 'rep', 'student', 'Rae'), (v_p, 'parent', 'parent', 'Pat'), (v_x, 'other', 'parent', 'Xia'),
                   (tA, 'ta', 'tutor', 'Ann'), (tB, 'tb', 'tutor', 'Ben')) x(id, k, role, f);
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
      (v_m, z, 'authenticated', 'authenticated', 'sg5.m.' || uid || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Mia', 'date_of_birth', minor),
       jsonb_build_object('created_by_guardian', v_p, 'relationship', 'mother'));
    update public.profiles set date_of_birth = adult::date where id in (v_p, v_x, tA, tB);
    insert into public.admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
      (v_off, 'Vic', 'Officer', 'sg5.of.' || uid || '@example.invalid', '', 'verification_officer', true),
      (v_sup, 'Sam', 'Support', 'sg5.sp.' || uid || '@example.invalid', '', 'support_agent', true);
    update public.system_settings set setting_value = 'false'::jsonb where setting_key in ('safeguarding_form_open', 'safeguarding_enforcement_on', 'free_sessions_enabled');
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C', is_verified = true where id in (tA, tB);
    select id into c_caps from public.curricula where code = 'CAPS';
    insert into public.schools_institutions (name, curriculum, curriculum_id) values ('ZZ Lesson check school', 'caps', c_caps) returning id into s1;
    insert into public.student_subject_enrollments (student_id, subject_name, grade_level) values (v_m, 'Zorology', 'Grade 10') returning id into e_m;
    perform pg_temp.seed_verified_mark(tA, 'Zorology');
    perform pg_temp.seed_verified_mark(tB, 'Zorology');
    insert into public.tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status)
      values (tA, 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified'), (tB, 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified');
    insert into public.tutor_availability (tutor_id, day_of_week, start_time, end_time) select u, d, '00:00', '24:00' from unnest(array[tA, tB]) u, generate_series(0, 6) d;
    insert into public.safeguarding_cases (tutor_id, applicable_policy_version) values (tA, 1), (tB, 1) on conflict (tutor_id) do nothing;
    for t, j in
      select x.c, to_jsonb(x) from (values ('CRIMINAL_BACKGROUND', 'SAPS_69I_REPORT', null::text), ('CERTIFIED_IDENTITY', 'CERTIFIED_IDENTITY_DOCUMENT', null),
                                           ('NRSO', 'NRSO_CLEARANCE', 'NRSO_FORM_8_ORGANISATION'), ('NCPR', 'NCPR_CLEARANCE', 'NCPR_FORM_29_ORGANISATION')) x(c, k, p)
    loop
      insert into public.safeguarding_verification_decisions (tutor_id, check_type, decision, pathway_type, evidence_kind, verification_method, issuer, reviewed_by, reviewed_at,
             reason_code, applicable_policy_version)
      values (tA, t, 'VERIFIED', j ->> 'p', j ->> 'k', 'original_seen', 'fixture issuer', v_off, now(), 'fixture_ok', (public.safeguarding_current_policy()).version);
    end loop;
    perform public.wallet_post(v_p, 'topup', 5000, 0, 'sg5-top:' || uid, null, 'test');
    v_codeA := public.ensure_tutor_page_address(tA);
    v_codeB := public.ensure_tutor_page_address(tB);
    insert into public.tutor_public_profile (tutor_id, is_public, basis, basis_at, updated_at) values (tA, true, 'test', now(), now()), (tB, true, 'test', now(), now())
      on conflict (tutor_id) do update set is_public = true, withdrawn_at = null;
    r := r || pg_temp.chk('S0', 'set-up: screened and unscreened tutor, both with a public page',
      (public.safeguarding_capabilities_for(tA) ->> 'state') || (public.safeguarding_capabilities_for(tB) ->> 'state') || ' ' || (public.public_tutor_page(v_codeB) is not null)::text, 'DB true');


    delete from public.tutor_availability where tutor_id in (tA, tB);
    insert into public.tutor_availability (tutor_id, day_of_week, start_time, end_time) select u, d, '00:00', '24:00' from unnest(array[tA, tB]) u, generate_series(0, 6) d;
    update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A', is_verified = true where id in (tA, tB);
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'wallet_payments_enabled';
    insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on)
    select u, 'police_clearance'::public.doc_type, 'fixture/' || gen_random_uuid(), 'verified'::public.verification_status, current_date - 10 from unnest(array[tA, tB]) u;
    execute $mk$
      create function pg_temp.svc(p_sql text) returns text language plpgsql as $f$
      declare v text;
      begin
        perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
        set local role service_role;
        begin
          execute p_sql into v; reset role; perform set_config('request.jwt.claims', '', true); return coalesce(v, 'null');
        exception when others then
          reset role; perform set_config('request.jwt.claims', '', true); return 'ERR: ' || sqlerrm;
        end;
      end $f$ $mk$;

    foreach v_enf in array array['false', 'true'] loop
      update public.system_settings set setting_value = v_enf::jsonb where setting_key = 'safeguarding_enforcement_on';
      foreach v_tutor in array array[tA, tB] loop
        i := i + 1;
        k := 'enforcement=' || v_enf || ' tutor=' || case when v_tutor = tA then 'screened' else 'unscreened' end || ' ';
        r := r || k || '1 rule: ' || coalesce((public.safeguarding_booking_eligibility(v_p, v_m, v_tutor) - 'decision_id')::text, 'null') || E'\n';
        q := null; s := null;
        t := pg_temp.own(format('insert into public.session_requests (id, student_id, enrollment_id, curriculum_id, requested_by_profile_id, requested_start, duration_hours, status, payment_status, paystack_reference, min_sub_tier_id, tier_id, charged_amount, institution_id, currency_code, expires_at)
              values (%L, %L, %L, %L, %L, now() + interval ''%s days'', 1, ''pending'', ''initiated'', %L, ''1A'', 1, 200, %L, ''ZAR'', now() + interval ''2 days'')',
              md5(uid || i)::uuid, v_m, e_m, c_caps, v_p, 2 + i, 'ac221_' || i || uid, s1));
        r := r || k || '2 request: ' || t || E'\n';
        q := md5(uid || i)::uuid;
        t := pg_temp.run_as(v_p, format('select public.send_request_wallet(%L)::text', q));
        r := r || k || '3 pay by credit: ' || regexp_replace(t, '[0-9a-f]{8}-[0-9a-f-]{27}', '#', 'g') || ' wallet ' || pg_temp.wb(v_p) || E'\n';
        t := pg_temp.svc(format('select public.claim_session_request(%L, %L)::text', q, v_tutor));
        r := r || k || '4 claim: ' || regexp_replace(t, '[0-9a-f]{8}-[0-9a-f-]{27}', '#', 'g') || E'\n';
        select resulting_session_id into s from public.session_requests where id = q;
        r := r || k || '5 request now: ' || (select status::text || ' ' || payment_status::text from public.session_requests where id = q) || ' | lesson: ' || coalesce((select status::text || ' ' || gross_amount || ' ' || tutor_payout_amount from public.sessions where id = s), 'none') || E'\n';
        if s is null then continue; end if;
        update public.sessions set scheduled_start = now() + interval '5 minutes' where id = s;
        r := r || k || '6 lesson held: ' || public.safeguarding_lesson_held(s)::text || E'\n';
        v_code := 'ACAACAA' || chr(65 + i);
        t := pg_temp.svc(format('select (x.code = %L)::text from public.open_video_session_room(%L, %L, %L) x', v_code, s, v_tutor, v_code));
        r := r || k || '7 room opened: ' || t || E'\n';
        t := pg_temp.svc(format('select x.member_status || '' '' || x.is_host from public.join_video_room(%L, %L) x', v_code, v_tutor));
        r := r || k || '8 tutor joins: ' || t || E'\n';
        t := pg_temp.svc(format('select x.member_status || '' '' || x.is_host from public.join_video_room(%L, %L) x', v_code, v_m));
        r := r || k || '9 learner joins: ' || t || E'\n';
        update public.sessions set scheduled_start = now() - interval '2 hours', status = 'scheduled' where id = s;
        t := pg_temp.run_as(v_tutor, format('select public.complete_session(%L)::text', s));
        r := r || k || '10 complete: ' || t || ' | lesson: ' || (select status::text || ' ' || (completed_at is not null) from public.sessions where id = s) || ' wallet ' || pg_temp.wb(v_p) || E'\n';
        t := pg_temp.own(format('select public.fn_recalculate_tutor_tier(%L)', v_tutor));
        r := r || k || '11 level: ' || t || ' ' || (select current_tier_id || ' ' || current_sub_tier_id from public.tutor_profiles where id = v_tutor) || E'\n';
      end loop;
    end loop;
    r := r || '12 bells: ' || coalesce((select string_agg(n.type || 'x' || n.c, ',' order by n.type) from (select type, count(*) c from public.notifications where profile_id in (v_p, v_m, tA, tB) group by type) n), 'none') || E'\n';
    update public.system_settings set setting_value = setting_value where setting_key in ('safeguarding_enforcement_on', 'free_sessions_enabled');
    r := r || '13 another setting can still be saved: done' || E'\n';
  exception when others then
    r := r || 'ABORT: ' || sqlerrm || E'\n';
  end;
  raise exception E'REPORT % lines, md5 %\n%', (select count(*) from regexp_split_to_table(r, E'\n') l where l <> ''), md5(r), r;
end;
$$;
