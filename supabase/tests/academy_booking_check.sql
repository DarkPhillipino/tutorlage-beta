-- Rolled-back test of 20261228190000_academy_booking_check.sql (Tutorlage Academy, phase 1D rest). Made-up people, made-up subject (Zorology), nothing kept.
-- Chain: the level/assessment migrations a database lacks, the safeguarding migrations 20261224 to 20261227 (enum files left out), 20261228100000 to 20261228190000, then this file.
-- Groups: Z gate off, nothing changes   B the Academy input to the booking rule (create, change, lesson entry)   S the manual process for every stage   P privacy and who may call what
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  minor text := ((now() at time zone 'Africa/Johannesburg')::date - interval '12 years')::date::text;
  v_off uuid := gen_random_uuid();
  v_sup uuid := gen_random_uuid();
  v_rep uuid := gen_random_uuid();   -- the screening representative
  v_p uuid := gen_random_uuid();     -- a parent who pays
  v_m uuid := gen_random_uuid();     -- the parent's child
  v_x uuid := gen_random_uuid();     -- another parent, no link to the child
  tA uuid := gen_random_uuid();      -- fully screened (state D)
  tB uuid := gen_random_uuid();      -- not screened (state A)
  ad uuid := gen_random_uuid(); r1 uuid := gen_random_uuid(); r2 uuid := gen_random_uuid(); r3 uuid := gen_random_uuid(); r4 uuid := gen_random_uuid(); rv uuid := gen_random_uuid(); xo uuid := gen_random_uuid();
  tC uuid := gen_random_uuid(); tD uuid := gen_random_uuid(); tE uuid := gen_random_uuid(); tF uuid := gen_random_uuid();
  q3 uuid; sa uuid; sb uuid; sc uuid; sd uuid; se uuid; sf uuid; sg uuid; ra uuid; rb uuid; rc uuid; rd uuid; re uuid; rf uuid; rg uuid; sp1 uuid; sp2 uuid; scope1 uuid; scope2 uuid; e2 uuid; ver int;
  c_caps uuid; s1 uuid; e_m uuid; q uuid; q2 uuid; v_inc uuid; v_rev uuid;
  s_soon uuid; s_later uuid; s_run uuid; s_ok uuid; s_done uuid; r_soon uuid; r_later uuid; r_run uuid; r_ok uuid; r_done uuid;
  v_codeA text; v_codeB text; t text; j jsonb; n int;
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

    -- ============================== the Academy set-up for this test ==============================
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
  execute $mk$
    create function pg_temp.complete(p_tutor uuid, p_code text, p_ver int) returns void language plpgsql as $f$
    declare v_att uuid;
    begin
      insert into public.academy_course_attempts (tutor_id, course_code, version, route, form, items, submitted_at, score, total, critical_passed, passed)
      values (p_tutor, p_code, p_ver, 'course', 'A', '[]'::jsonb, now(), 10, 10, true, true) returning id into v_att;
      insert into public.academy_course_completions (tutor_id, course_code, version, attempt_id, route) values (p_tutor, p_code, p_ver, v_att, 'course');
    end $f$ $mk$;

    execute $mk$
      create function pg_temp.grant_reviewer(p_admin uuid, p_min text, p_max text) returns void language sql as $f$
        insert into public.academy_reviewer_authorisations (admin_id, reviewer_type, subject_key, curriculum, min_grade, max_grade, competencies, evidence_note, benchmark_passed_at)
        values (p_admin, 'pedagogical', 'zorology', 'caps', p_min, p_max, '{}', 'Made-up authorisation for the test', now())
      $f$ $mk$;
    execute $mk$
      create function pg_temp.decide(p_admin uuid, p_tutor uuid, p_action text, p_note text, p_cp int, p_scope jsonb) returns text language sql as $f$
        select pg_temp.run_as(p_admin, format('select public.admin_academy_decide_stage(%L, %L, %L, %L, %L::jsonb)::text', p_tutor, p_action, p_note, p_cp, p_scope::text))
      $f$ $mk$;
    execute $mk$
      create function pg_temp.setstage(p_tutor uuid, p_stage text) returns void language sql as $f$
        insert into public.tutor_teaching_stage (tutor_id, stage) values (p_tutor, p_stage) on conflict (tutor_id) do update set stage = excluded.stage, changed_at = now()
      $f$ $mk$;
    execute $mk$
      create function pg_temp.setscope(p_tutor uuid, p_cur text, p_min text, p_max text) returns uuid language plpgsql as $f$
      declare v uuid;
      begin
        delete from public.tutor_teaching_scopes where tutor_id = p_tutor;
        insert into public.tutor_teaching_scopes (tutor_id, subject_key, subject_name, curriculum, min_grade, max_grade, basis, subject_competency, teaching_competency, stage)
        values (p_tutor, 'zorology', 'Zorology', p_cur, p_min, p_max, 'academy', 'passed', 'passed', 'provisional') returning id into v;
        return v;
      end $f$ $mk$;
    execute $mk$
      create function pg_temp.req(p_tutor uuid, p_ref text) returns text language plpgsql as $f$
      begin
        return pg_temp.own(format('insert into public.session_requests (student_id, enrollment_id, curriculum_id, requested_by_profile_id, requested_start, duration_hours, status, payment_status, paystack_reference, min_sub_tier_id, tier_id, charged_amount, institution_id, currency_code, requested_tutor_id, expires_at)
          values (%L, %L, %L, %L, now() + interval ''6 days'', 1, ''pending'', ''initiated'', %L, ''1A'', 1, 200, %L, ''ZAR'', %L, now() + interval ''2 days'')', current_setting('ac1d.m'), current_setting('ac1d.e'), current_setting('ac1d.c'), current_setting('ac1d.p'), p_ref, current_setting('ac1d.s'), p_tutor));
      end $f$ $mk$;
    execute $mk$
      create function pg_temp.taken(p_tutor uuid) returns text language plpgsql as $f$
      begin
        return pg_temp.own(format('insert into public.sessions (student_id, tutor_id, status, scheduled_start, booked_by_profile_id, hourly_rate_charged, gross_amount, platform_commission_pct, tutor_payout_amount)
          values (%L, %L, ''scheduled'', now() + interval ''7 days'', %L, 100, 100, 30, 70)', current_setting('ac1d.m'), p_tutor, current_setting('ac1d.p')));
      end $f$ $mk$;

    perform set_config('ac1d.m', v_m::text, true); perform set_config('ac1d.e', e_m::text, true); perform set_config('ac1d.c', c_caps::text, true);
    perform set_config('ac1d.p', v_p::text, true); perform set_config('ac1d.s', s1::text, true);
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'ac1d.' || x.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', x.role, 'first_name', x.f, 'surname', 'Madeup', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (ad, 'ad', 'student', 'Ada'), (r1, 'r1', 'student', 'Rae'), (r2, 'r2', 'student', 'Rob'), (r3, 'r3', 'student', 'Ria'), (xo, 'xo', 'student', 'Xia'),
                   (tC, 'tc', 'tutor', 'Cat'), (tD, 'td', 'tutor', 'Dan'), (tE, 'te', 'tutor', 'Eve'), (tF, 'tf', 'tutor', 'Fay')) x(id, k, role, f);
    update public.profiles set date_of_birth = adult::date where id in (tC, tD, tE, tF);
    insert into public.admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
      (ad, 'Ada', 'Admin', 'ac1d.ad.' || uid || '@example.invalid', '', 'super_admin', true),
      (r1, 'Rae', 'One', 'ac1d.r1.' || uid || '@example.invalid', '', 'support_agent', true),
      (r2, 'Rob', 'Two', 'ac1d.r2.' || uid || '@example.invalid', '', 'support_agent', true),
      (r3, 'Ria', 'Three', 'ac1d.r3.' || uid || '@example.invalid', '', 'support_agent', true),
      (xo, 'Xia', 'Outsider', 'ac1d.xo.' || uid || '@example.invalid', '', 'support_agent', true);
    update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A', is_verified = true where id in (tC, tD, tE, tF);
    perform pg_temp.grant_reviewer(r1, 'Grade 8', 'Grade 12');
    perform pg_temp.grant_reviewer(r2, 'Grade 8', 'Grade 12');
    perform pg_temp.grant_reviewer(r3, 'Grade 8', 'Grade 10');
    perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('f01', 1)::text));
    perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''f01'', 1, ''Test Reviewer'', ''test review'')::text');
    perform pg_temp.complete(tC, 'f01', 1);
    insert into public.academy_practical_submissions (tutor_id, completion_id, course_code, kind, subject_key, curriculum, grade, status, outcome, standard_version, decided_at)
    select tC, (select id from public.academy_course_completions where tutor_id = tC limit 1), 'f01', 'live_scenario', 'zorology', 'caps', g, 'decided', 'passed', 1, now()
      from unnest(array['Grade 9', 'Grade 11', 'Grade 12']) g;
    perform pg_temp.setstage(tC, 'competency_assessed');
    perform pg_temp.setstage(tD, 'provisional'); perform pg_temp.setscope(tD, 'CAPS', 'Grade 8', 'Grade 10');
    perform pg_temp.setstage(tE, 'provisional'); perform pg_temp.setscope(tE, 'CAPS', 'Grade 8', 'Grade 10');
    perform pg_temp.setstage(tF, 'provisional'); perform pg_temp.setscope(tF, 'CAPS', 'Grade 8', 'Grade 10');
    insert into public.tutor_teaching_scopes (tutor_id, subject_key, subject_name, curriculum, min_grade, max_grade, basis, subject_competency, teaching_competency, stage)
    values (tF, 'zorology', 'Zorology', 'CAPS', 'Grade 11', 'Grade 12', 'academy', 'passed', 'passed', 'provisional');
    insert into public.sessions (student_id, tutor_id, status, scheduled_start, booked_by_profile_id, hourly_rate_charged, gross_amount, platform_commission_pct, tutor_payout_amount, completed_at)
    select v_m, x.tt, 'completed'::public.session_status, now() - interval '1 day', v_p, 100, 100, 30, 70, now()
      from (values (tD, 3), (tE, 10), (tF, 3)) x(tt, n), generate_series(1, 10) g where g <= x.n;
    r := r || pg_temp.chk('Z0', 'the migration switched nothing on', (select count(*)::text from public.system_settings where setting_key = 'academy_gate_on' and setting_value = 'true'::jsonb), '0');

    -- ============================== Z. the gate is off: nothing changes ==============================
    delete from public.tutor_teaching_stage where tutor_id in (tA, tB);
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'safeguarding_enforcement_on';
    r := r || pg_temp.chk('Z1', 'gate off: the check allows anyone', public.academy_booking_check(tA, 'Zorology', 'CAPS', 'Grade 10') ->> 'allowed', 'true');
    r := r || pg_temp.chk('Z2', 'gate off: the screened tutor with no teaching stage is still eligible, as before', public.safeguarding_booking_eligibility(v_p, v_m, tA) ->> 'eligible', 'true');
    r := r || pg_temp.chk('Z3', 'gate off: a request naming that tutor is accepted', pg_temp.req(tA, 'ac1d_z3'), 'done');
    r := r || pg_temp.chk('Z4', 'the booking rule carries the Academy input once, after the safeguarding reasons',
      (position('academy_booking_reasons' in pg_get_functiondef('public.safeguarding_booking_eligibility(uuid, uuid, uuid)'::regprocedure)) > position('RECIPIENT_AUTHORISATION_REQUIRED' in pg_get_functiondef('public.safeguarding_booking_eligibility(uuid, uuid, uuid)'::regprocedure)))::text
      || ' ' || ((length(pg_get_functiondef('public.safeguarding_booking_eligibility(uuid, uuid, uuid)'::regprocedure)) - length(replace(pg_get_functiondef('public.safeguarding_booking_eligibility(uuid, uuid, uuid)'::regprocedure), 'academy_booking_reasons', ''))) / length('academy_booking_reasons')), 'true 1');
    r := r || pg_temp.chk('Z5', 'the other callers carry the note', (select count(*)::text from pg_proc where pronamespace = 'public'::regnamespace and proname in ('safeguarding_request_check', 'safeguarding_session_recipient_check') and prosrc like '%academy_note_booking_scope%'), '2');

    -- ============================== B. the Academy input to the booking rule (create, change, lesson entry) ==============================
    alter table public.system_settings disable trigger academy_gate_switch_guard;
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_gate_on';
    r := r || pg_temp.chk('B1', 'gate on: a tutor with no teaching stage is refused, with the Academy words',
      (public.safeguarding_booking_eligibility(v_p, v_m, tA) -> 'reason_codes' ->> 0) || ' | ' || (public.safeguarding_booking_eligibility(v_p, v_m, tA) ->> 'message'),
      'ACADEMY_STAGE | This tutor is not yet approved to teach this subject and grade. Please select another tutor.');
    r := r || pg_temp.chk('B2', 'safeguarding is read first: an unscreened tutor gets its code first and its words, never the Academy words',
      (public.safeguarding_booking_eligibility(v_p, v_m, tB) -> 'reason_codes' ->> 0) || ' ' || ((public.safeguarding_booking_eligibility(v_p, v_m, tB) -> 'reason_codes') ? 'ACADEMY_STAGE')::text || ' ' || left(public.safeguarding_booking_eligibility(v_p, v_m, tB) ->> 'message', 30),
      'TUTOR_SCREENING_INCOMPLETE true This tutor has not completed t');
    perform pg_temp.setstage(tA, 'legacy'); perform pg_temp.setscope(tA, 'CAPS', 'Grade 8', 'Grade 9');
    r := r || pg_temp.has('B3', 'create: a request for a grade outside the scope (Grade 10, scope Grade 8 to 9) is refused', pg_temp.req(tA, 'ac1d_b3'), 'ERR: This tutor is not yet approved to teach this subject and grade.%');
    perform pg_temp.setscope(tA, 'CAPS', 'Grade 8', 'Grade 12');
    r := r || pg_temp.chk('B4', 'create: widening the scope to Grade 8 to 12 lets it through', pg_temp.req(tA, 'ac1d_b4'), 'done');
    r := r || pg_temp.chk('B5', 'and the decision is written down as eligible', (select eligible::text || ' ' || cardinality(reason_codes) from public.booking_eligibility_decisions where tutor_id = tA and stage = 'request' order by id desc limit 1), 'true 0');
    perform pg_temp.setscope(tA, 'IB', 'Grade 8', 'Grade 12');
    r := r || pg_temp.has('B6', 'create: a scope in another curriculum does not cover a CAPS request', pg_temp.req(tA, 'ac1d_b6'), 'ERR: This tutor is not yet approved%');
    perform pg_temp.setscope(tA, 'CAPS', 'Grade 8', 'Grade 12');
    perform pg_temp.setstage(tA, 'suspended');
    r := r || pg_temp.has('B7', 'create: a suspended tutor is refused', pg_temp.req(tA, 'ac1d_b7'), 'ERR: This tutor is not yet approved%');
    perform pg_temp.setstage(tA, 'competency_assessed');
    r := r || pg_temp.has('B8', 'create: a tutor still at competency_assessed (no activation decision yet) is refused', pg_temp.req(tA, 'ac1d_b8'), 'ERR: This tutor is not yet approved%');
    perform pg_temp.setstage(tA, 'restricted');
    r := r || pg_temp.chk('B9', 'create: a restricted tutor is allowed inside the scope that is left', pg_temp.req(tA, 'ac1d_b9'), 'done');
    perform pg_temp.setstage(tA, 'provisional');
    r := r || pg_temp.chk('B10', 'create: a provisional tutor inside scope is allowed', pg_temp.req(tA, 'ac1d_b10'), 'done');
    r := r || pg_temp.chk('B11', 'the scope note is cleared after every use', (coalesce(current_setting('academy.booking_scope', true), '') = '')::text, 'true');
    perform pg_temp.setstage(tA, 'suspended');
    r := r || pg_temp.has('B12', 'change/confirm: a tutor who takes a request outside the Academy rule is refused at the claim', pg_temp.taken(tA), 'ERR: This tutor is not yet approved%');
    perform pg_temp.setstage(tA, 'provisional');
    r := r || pg_temp.chk('B13', 'and the same claim goes through when the tutor is in scope', pg_temp.taken(tA), 'done');
    -- lesson entry
    update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'academy_gate_on';
    select request, session into rb, sb from pg_temp.lesson(tA, v_p, v_m, e_m, now() + interval '3 days', 150, 'scheduled', s1);
    select request, session into rc, sc from pg_temp.lesson(tA, v_p, v_m, e_m, now() - interval '10 minutes', 140, 'in_progress', s1);
    perform pg_temp.setstage(tA, 'suspended');
    r := r || pg_temp.chk('B14', 'gate off: a suspended tutor''s lessons are not held', public.safeguarding_lesson_held(sb)::text || ' ' || public.safeguarding_lesson_held(sc)::text, 'false false');
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_gate_on';
    r := r || pg_temp.chk('B15', 'lesson entry: a lesson not yet started is held, a lesson under way is not', public.safeguarding_lesson_held(sb)::text || ' ' || public.safeguarding_lesson_held(sc)::text, 'true false');
    t := (public.safeguarding_hold_ineligible_lessons())::text;
    r := r || pg_temp.chk('B16', 'nothing is cancelled or refunded by it', (select status::text from public.sessions where id = sb), 'scheduled');
    insert into public.video_rooms (session_id, code, expires_at, host_id) values (sb, 'ACDTEST2', now() + interval '2 hours', tA);
    r := r || pg_temp.has('B17', 'no room can be entered for it', pg_temp.own(format('select public.video_room_enter(%L, %L, null)', (select id from public.video_rooms where code = 'ACDTEST2'), v_m)), 'ERR: room_closed%');
    perform pg_temp.setstage(tA, 'provisional');
    r := r || pg_temp.chk('B18', 'back in scope: not held', public.safeguarding_lesson_held(sb)::text, 'false');
    update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'academy_gate_on';
    perform pg_temp.setstage(tA, 'not_started');
    r := r || pg_temp.chk('B19', 'gate off again: the screened tutor with no scope is eligible as before', public.safeguarding_booking_eligibility(v_p, v_m, tA) ->> 'eligible', 'true');

    -- ============================== S. the manual process for every stage ==============================
    j := pg_temp.run_as(ad, 'select public.admin_academy_stage_board()::text')::jsonb;
    r := r || pg_temp.chk('S1', 'the board lists all nine stages, each with its named process', jsonb_array_length(j)::text || ' ' || (select count(*)::text from jsonb_array_elements(j) e where length(e ->> 'process') > 10 and e ->> 'owner' is not null and e ->> 'queue' is not null), '9 9');
    r := r || pg_temp.chk('S2', 'it shows the tutors in each stage', (select (e ->> 'count') from jsonb_array_elements(j) e where e ->> 'stage' = 'competency_assessed') || ' ' || (select (e ->> 'count') from jsonb_array_elements(j) e where e ->> 'stage' = 'provisional'), '1 3');
    r := r || pg_temp.chk('S3', 'a provisional tutor shows the lesson facts the process reads', (select (t2 ->> 'lessons_counted') from jsonb_array_elements(j) e, jsonb_array_elements(e -> 'tutors') t2 where e ->> 'stage' = 'provisional' and left(t2 ->> 'name', 3) = 'Dan'), '3');
    r := r || pg_temp.chk('S3b', 'the passed practicals are listed for the stages that can add a scope, and only for those', (select (t2 -> 'passed_practicals' ->> 0 is not null)::text from jsonb_array_elements(j) e, jsonb_array_elements(e -> 'tutors') t2 where e ->> 'stage' = 'competency_assessed') || ' ' || (select (e -> 'tutors' -> 0 -> 'passed_practicals' is null or e -> 'tutors' -> 0 -> 'passed_practicals' = 'null'::jsonb)::text from jsonb_array_elements(j) e where e ->> 'stage' = 'established'), 'true true');
    r := r || pg_temp.has('S4', 'an administrator with no reviewer authorisation, not a super administrator or officer, is refused', pg_temp.run_as(xo, 'select public.admin_academy_stage_board()::text'), 'ERR: not allowed%');
    r := r || pg_temp.has('S5', 'a tutor is refused the board and the decisions', pg_temp.run_as(tA, 'select public.admin_academy_stage_board()::text') || pg_temp.run_as(tA, format('select public.admin_academy_decide_stage(%L, ''suspend'', ''a long enough note'')::text', tD)), 'ERR: not allowed%ERR: not allowed%');
    r := r || pg_temp.has('S6', 'an authorised reviewer reads the board', pg_temp.run_as(r1, 'select jsonb_array_length(public.admin_academy_stage_board())::text'), '9');
    update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'safeguarding_enforcement_on';   -- off again: the safeguarding words are tested by S11 below
    -- activation
    r := r || pg_temp.chk('S7', 'authority is not competence: a super administrator with no authorisation cannot activate', pg_temp.decide(ad, tC, 'activate', 'A long enough note for the record', null, '{"subject_key":"zorology","subject_name":"Zorology","curriculum":"caps","min_grade":"Grade 9","max_grade":"Grade 11"}'::jsonb), 'ERR: outside_authorisation');
    r := r || pg_temp.chk('S8', 'a decision needs a note', pg_temp.decide(r1, tC, 'activate', 'short', null, '{"subject_key":"zorology","subject_name":"Zorology","curriculum":"caps","min_grade":"Grade 9","max_grade":"Grade 11"}'::jsonb), 'ERR: note_needed');
    r := r || pg_temp.chk('S9', 'a scope must be whole', pg_temp.decide(r1, tC, 'activate', 'A long enough note for the record', null, '{"subject_key":"zorology","subject_name":"Zorology","curriculum":"caps","min_grade":"Grade 11","max_grade":"Grade 9"}'::jsonb), 'ERR: bad_scope');
    r := r || pg_temp.chk('S10', 'a pass in one grade gives no other grade: Grade 10 was never passed', pg_temp.decide(r1, tC, 'activate', 'A long enough note for the record', null, '{"subject_key":"zorology","subject_name":"Zorology","curriculum":"caps","min_grade":"Grade 9","max_grade":"Grade 10"}'::jsonb), 'ERR: no_passed_practical_for_scope');
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'safeguarding_enforcement_on';
    r := r || pg_temp.chk('S11', 'the safeguarding rule is read first: an unscreened tutor cannot be activated', pg_temp.decide(r1, tC, 'activate', 'A long enough note for the record', null, '{"subject_key":"zorology","subject_name":"Zorology","curriculum":"caps","min_grade":"Grade 9","max_grade":"Grade 11"}'::jsonb), 'ERR: safeguarding_first');
    update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'safeguarding_enforcement_on';
    r := r || pg_temp.chk('S12', 'a reviewer who covers the scope activates the tutor into Provisional', pg_temp.decide(r1, tC, 'activate', 'A long enough note for the record', null, '{"subject_key":"zorology","subject_name":"Zorology","curriculum":"caps","min_grade":"Grade 9","max_grade":"Grade 11"}'::jsonb) ::jsonb ->> 'stage', 'provisional');
    r := r || pg_temp.chk('S13', 'it wrote one scope, one history row and one event', (select count(*)::text from public.tutor_teaching_scopes where tutor_id = tC and basis = 'academy' and revoked_at is null) || ' '
      || (select count(*)::text from public.tutor_teaching_stage_history where tutor_id = tC and to_stage = 'provisional') || ' ' || (select count(*)::text from public.academy_events where tutor_id = tC and event = 'tutor_activated'), '1 1 1');
    r := r || pg_temp.chk('S14', 'it cannot be done twice', pg_temp.decide(r1, tC, 'activate', 'A long enough note for the record', null, '{"subject_key":"zorology","subject_name":"Zorology","curriculum":"caps","min_grade":"Grade 9","max_grade":"Grade 11"}'::jsonb), 'ERR: wrong_stage');
    r := r || pg_temp.chk('S15', 'a reviewer for Grade 8 to 10 cannot add a Grade 12 scope', pg_temp.decide(r3, tC, 'add_scope', 'A long enough note for the record', null, '{"subject_key":"zorology","subject_name":"Zorology","curriculum":"caps","min_grade":"Grade 12","max_grade":"Grade 12"}'::jsonb), 'ERR: outside_authorisation');
    r := r || pg_temp.chk('S16', 'a reviewer for Grade 8 to 12 can', pg_temp.decide(r2, tC, 'add_scope', 'A long enough note for the record', null, '{"subject_key":"zorology","subject_name":"Zorology","curriculum":"caps","min_grade":"Grade 12","max_grade":"Grade 12"}'::jsonb) ::jsonb ->> 'stage', 'provisional');
    -- the 3 / 6 / 10 lesson decisions
    r := r || pg_temp.chk('S17', 'a checkpoint must be 3, 6 or 10', pg_temp.decide(r1, tD, 'confirm', 'A long enough note for the record', 5, null), 'ERR: bad_checkpoint');
    r := r || pg_temp.chk('S18', 'the 6-lesson decision waits for six lessons', pg_temp.decide(r1, tD, 'confirm', 'A long enough note for the record', 6, null), 'ERR: checkpoint_not_reached');
    r := r || pg_temp.chk('S19', 'only listed actions exist', pg_temp.decide(r1, tD, 'promote', 'A long enough note for the record', 3, null), 'ERR: bad_action');
    r := r || pg_temp.chk('S20', 'a super administrator with no authorisation cannot decide a checkpoint either', pg_temp.decide(ad, tD, 'confirm', 'A long enough note for the record', 3, null), 'ERR: outside_authorisation');
    r := r || pg_temp.chk('S21', 'a reviewer for the scope records the 3-lesson decision', pg_temp.decide(r3, tD, 'confirm', 'A long enough note for the record', 3, null) ::jsonb ->> 'stage', 'provisional');
    r := r || pg_temp.chk('S22', 'it is recorded with the lessons counted', (select lessons_counted::text || ' ' || decision from public.academy_provisional_reviews where tutor_id = tD), '3 confirm');
    r := r || pg_temp.chk('S23', 'a checkpoint is decided once', pg_temp.decide(r3, tD, 'targeted_training', 'A long enough note for the record', 3, null), 'ERR: checkpoint_already_decided');
    r := r || pg_temp.chk('S24', 'a tutor cannot decide their own review', pg_temp.decide(tD, tD, 'confirm', 'A long enough note for the record', 3, null), 'ERR: not allowed');
    r := r || pg_temp.chk('S25', 'Established is refused without real-world observed evidence, and nothing is left behind',
      split_part(pg_temp.decide(r1, tE, 'confirm', 'A long enough note for the record', 10, null), ':', 2) || ' ' || (select count(*)::text from public.academy_provisional_reviews where tutor_id = tE) || ' ' || (select stage from public.tutor_teaching_stage where tutor_id = tE),
      ' established_needs_observed_real_world_evidence 0 provisional');
    insert into public.academy_evidence (tutor_id, evidence_type, competency, rating, note, reviewer_id, consent_reference, standard_version)
    values (tE, 'real_world_observed', 'explanation', 3, 'Observed a real lesson with consent.', r1, 'consent-ref-1', 1);
    r := r || pg_temp.chk('S25b', 'observed evidence with no spot check by a second reviewer is still refused (PM line 218, amendment A8)',
      split_part(pg_temp.decide(r1, tE, 'confirm', 'A long enough note for the record', 10, null), ':', 2) || ' ' || (select stage from public.tutor_teaching_stage where tutor_id = tE), ' established_needs_spot_check provisional');
    insert into public.academy_evidence_checks (evidence_id, tutor_id, checker_id, outcome, note)
      select e.id, e.tutor_id, r2, 'confirmed', 'Second reviewer confirmed the observed lesson' from public.academy_evidence e where e.tutor_id = tE and e.evidence_type = 'real_world_observed' limit 1;
    r := r || pg_temp.chk('S26', 'with observed real-world evidence and a spot check the tenth-lesson confirm makes the tutor Established', pg_temp.decide(r1, tE, 'confirm', 'A long enough note for the record', 10, null) ::jsonb ->> 'stage', 'established');
    r := r || pg_temp.chk('S27', 'restricting a scope needs the scope named', pg_temp.decide(r1, tF, 'restrict_scope', 'A long enough note for the record', 3, null), 'ERR: bad_scope');
    scope2 := (select id from public.tutor_teaching_scopes where tutor_id = tF and min_grade = 'Grade 11');
    r := r || pg_temp.chk('S28', 'restrict_scope revokes that scope and the tutor becomes Restricted', pg_temp.decide(r1, tF, 'restrict_scope', 'A long enough note for the record', 3, jsonb_build_object('scope_id', scope2)) ::jsonb ->> 'stage', 'restricted');
    r := r || pg_temp.chk('S29', 'the revoked scope is kept with its reason; the other scope is live', (select count(*)::text from public.tutor_teaching_scopes where tutor_id = tF and revoked_at is not null and revoke_reason is not null) || ' ' || (select count(*)::text from public.tutor_teaching_scopes where tutor_id = tF and revoked_at is null), '1 1');
    r := r || pg_temp.chk('S30', 'a reviewer for the remaining scope reinstates a restricted tutor to Provisional', pg_temp.decide(r1, tF, 'reinstate', 'New evidence, long enough to read.', null, null) ::jsonb ->> 'stage', 'provisional');
    r := r || pg_temp.chk('S31', 'suspending is a super administrator''s decision only', pg_temp.decide(r1, tD, 'suspend', 'A long enough note for the record', null, null), 'ERR: not allowed');
    r := r || pg_temp.chk('S32', 'a super administrator suspends with a reason', pg_temp.decide(ad, tD, 'suspend', 'A long enough note for the record', null, null) ::jsonb ->> 'stage', 'suspended');
    r := r || pg_temp.chk('S33', 'a reviewer cannot lift a suspension', pg_temp.decide(r1, tD, 'reinstate', 'A long enough note for the record', null, null), 'ERR: not allowed');
    r := r || pg_temp.chk('S34', 'a super administrator can', pg_temp.decide(ad, tD, 'reinstate', 'A long enough note for the record', null, null) ::jsonb ->> 'stage', 'provisional');
    r := r || pg_temp.chk('S35', 'every change is in the stage history, kept for good', (select count(*)::text from public.tutor_teaching_stage_history where tutor_id = tD and to_stage in ('suspended', 'provisional')), '3');

    -- ============================== P. who may call what ==============================
    r := r || pg_temp.has('P1', 'the booking check is internal', pg_temp.run_as(v_p, format('select public.academy_booking_check(%L, null, null, null)::text', tA)), 'ERR: permission denied for function academy_booking_check%');
    r := r || pg_temp.has('P2', 'so are its helpers', pg_temp.run_as(v_p, format('select public.academy_booking_reasons(%L)::text', tA)) || pg_temp.run_as(v_p, format('select public.academy_lesson_outside_scope(%L)::text', sb)), 'ERR: permission denied%ERR: permission denied%');
    r := r || pg_temp.has('P3', 'a parent cannot read the board or decide', pg_temp.run_as(v_p, 'select public.admin_academy_stage_board()::text') || pg_temp.run_as(v_p, format('select public.admin_academy_decide_stage(%L, ''suspend'', ''a long enough note'')::text', tD)), 'ERR: not allowed%ERR: not allowed%');
    r := r || pg_temp.chk('P4', 'the new functions are not callable by anyone not signed in', (select count(*)::text from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('admin_academy_stage_board', 'admin_academy_decide_stage') and has_function_privilege('anon', p.oid, 'execute')), '0');
    alter table public.system_settings enable trigger academy_gate_switch_guard;


  exception when others then
    r := r || 'ABORT: ' || sqlerrm || E'\n';
  end;
  nlines := (select count(*) from regexp_split_to_table(r, E'\n') l where l <> '');
  nfail := (select count(*) from regexp_split_to_table(r, E'\n') l where l like '% FAIL%' or l like 'ABORT%');
  raise exception E'REPORT % lines, % FAIL/ABORT\n%', nlines, nfail, r;
end;
$$;
