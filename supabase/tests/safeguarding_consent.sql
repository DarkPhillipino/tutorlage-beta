-- Rolled-back proof of SAFEGUARDING CONSENT WITHDRAWAL (14 Dec 2026, PM line 199): migration 20261225160000 and the revised wording in
-- 20261225120000. Run after the recruitment, phase 1, phase 2 and closing migrations in ONE rolled-back statement:
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/safeguarding_consent.sql <18 recruitment> <5 phase 1> <5 phase 2> <closing> <consent>
-- Fixtures are made-up people (example.invalid) and a made-up subject and school; files are made-up paths.
-- Groups: W wording   N nothing to withdraw   O withdraw with enforcement OFF   P applications   E enforcement ON: eligibility and booking
--         L lessons at their start   B the officer's basis   R consent given again   U everything else untouched   S who may do what
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  minor text := ((now() at time zone 'Africa/Johannesburg')::date - interval '12 years')::date::text;
  v_super uuid := gen_random_uuid();
  v_off uuid := gen_random_uuid();
  v_sup uuid := gen_random_uuid();
  v_p uuid := gen_random_uuid();     -- a parent who pays
  v_m uuid := gen_random_uuid();     -- the parent's child
  tA uuid := gen_random_uuid();      -- fully screened (state D), has bookings
  tB uuid := gen_random_uuid();      -- accepted the authorisation, not screened
  tC uuid := gen_random_uuid();      -- never accepted
  c_caps uuid; s1 uuid; e_m uuid; v_case uuid; v_w uuid; v_wb uuid;
  q1 uuid; q2 uuid; s_future uuid; s_soon uuid; s_started uuid; s_running uuid; s_free uuid; r_soon uuid; r_started uuid; r_running uuid; r_future uuid; r_today uuid; s_today uuid;
  keep0 text; t text; t2 text; j jsonb; n int;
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
      create function pg_temp.js(p text) returns jsonb language sql as $f$
        select case when p like 'ERR:%' or p is null then jsonb_build_object('err', p) else p::jsonb end
      $f$ $mk$;
    execute $mk$
      create function pg_temp.mine(p uuid) returns jsonb language sql as $f$
        select pg_temp.js(pg_temp.run_as(p, 'select public.my_safeguarding_consent()::text'))
      $f$ $mk$;
    execute $mk$
      create function pg_temp.withdraw(p uuid) returns jsonb language sql as $f$
        select pg_temp.js(pg_temp.run_as(p, 'select public.withdraw_my_safeguarding_consent()::text'))
      $f$ $mk$;
    execute $mk$
      create function pg_temp.accept(p uuid) returns jsonb language sql as $f$
        select pg_temp.js(pg_temp.run_as(p, 'select public.accept_my_safeguarding_authorisation(1, ''Made Up'', true, true)::text'))
      $f$ $mk$;
    execute $mk$
      create function pg_temp.state(p uuid) returns text language sql as $f$
        select concat_ws('/', x ->> 'status', coalesce(x ->> 'basis', '-'), x ->> 'blocks') from (select public.safeguarding_consent_state(p) as x) s
      $f$ $mk$;
    execute $mk$
      create function pg_temp.can(p uuid) returns text language sql as $f$
        select concat_ws('/', x ->> 'state', x #>> '{capabilities,can_accept_eligible_booking}', x #>> '{capabilities,can_teach_eligible_adult}', x #>> '{capabilities,can_teach_minor}',
                              x #>> '{capabilities,can_join_booked_lesson}', x #>> '{capabilities,can_publish_profile}', coalesce(public.safeguarding_booking_problem(p), 'ok'))
          from (select public.safeguarding_capabilities_for(p) as x) s
      $f$ $mk$;
    execute $mk$
      create function pg_temp.wb(p uuid) returns text language sql as $f$
        select coalesce((select available_rand || '/' || held_rand from public.wallets where profile_id = p), '0/0')
      $f$ $mk$;
    execute $mk$
      create function pg_temp.top(p uuid, p_amount int) returns void language sql as $f$
        select public.wallet_post(p, 'topup', p_amount, 0, 'sgc-top:' || gen_random_uuid(), null, 'test top-up')
      $f$ $mk$;
    execute $mk$
      create function pg_temp.nn(p uuid, p_type text) returns text language sql as $f$
        select count(*)::text from public.notifications where profile_id = p and type = p_type
      $f$ $mk$;
    -- what withdrawal must never touch: the account, qualifications, level, verification, earnings, payouts, reviews, decisions and documents
    execute $mk$
      create function pg_temp.keep(p uuid) returns text language plpgsql as $f$
      declare v text := ''; t text; x text;
      begin
        select md5(coalesce((select to_jsonb(pr)::text from public.profiles pr where pr.id = p), '') || coalesce((select to_jsonb(tp)::text from public.tutor_profiles tp where tp.id = p), '')) into v;
        foreach t in array array['wallets:profile_id', 'tutor_subject_competencies:tutor_id', 'tutor_availability:tutor_id', 'tutor_verification_documents:tutor_id',
                                 'safeguarding_verification_decisions:tutor_id', 'payouts:tutor_id', 'tutor_payouts:tutor_id', 'reviews:tutor_id', 'session_reviews:tutor_id',
                                 'account_closures:profile_id', 'safety_hold_events:profile_id'] loop
          if exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = split_part(t, ':', 1) and c.column_name = split_part(t, ':', 2)) then
            execute format('select md5(coalesce(string_agg(to_jsonb(q)::text, ''|'' order by to_jsonb(q)::text), '''')) from public.%I q where q.%I = $1', split_part(t, ':', 1), split_part(t, ':', 2)) into x using p;
            v := v || ' ' || split_part(t, ':', 1) || '=' || x;
          end if;
        end loop;
        return md5(v);
      end $f$ $mk$;
    -- a booked lesson: the request and its session, as the accept path leaves them
    execute $mk$
      create function pg_temp.lesson(p_tutor uuid, p_payer uuid, p_student uuid, p_enr uuid, p_start timestamptz, p_price integer, p_status text, p_school uuid)
      returns table (request uuid, session uuid) language plpgsql as $f$
      declare q uuid; s uuid;
      begin
        insert into public.session_requests (student_id, enrollment_id, requested_by_profile_id, requested_start, duration_hours, status, payment_status, paystack_reference,
               min_sub_tier_id, tier_id, charged_amount, institution_id, currency_code, paid_from_wallet, wallet_hold_rand)
        values (p_student, p_enr, p_payer, greatest(p_start, now() + interval '1 day'), 1, 'pending', 'initiated', 'sgc_' || gen_random_uuid(), '1A', 1, p_price, p_school, 'ZAR', true, p_price)
        returning id into q;
        perform public.wallet_post(p_payer, 'hold', -p_price, p_price, 'hold:' || q, p_payer, null, q);
        insert into public.sessions (student_id, tutor_id, status, scheduled_start, booked_by_profile_id, hourly_rate_charged, gross_amount, platform_commission_pct, tutor_payout_amount)
        values (p_student, p_tutor, p_status::public.session_status, p_start, p_payer, p_price, p_price, 30, round(p_price * 0.7)) returning id into s;
        update public.session_requests set status = 'accepted', payment_status = 'wallet_paid', resulting_session_id = s where id = q;
        return query select q, s;
      end $f$ $mk$;

    -- ---- people -------------------------------------------------------------------------------------------------------------------------
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'sgw.' || x.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', x.role, 'first_name', x.f, 'surname', 'Madeup', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (v_super, 'super', 'student', 'Sue'), (v_off, 'officer', 'student', 'Vic'), (v_sup, 'support', 'student', 'Sam'),
                   (v_p, 'parent', 'parent', 'Pat'), (tA, 'ta', 'tutor', 'Ann'), (tB, 'tb', 'tutor', 'Ben'), (tC, 'tc', 'tutor', 'Cam')) x(id, k, role, f);
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
      (v_m, z, 'authenticated', 'authenticated', 'sgw.m.' || uid || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Mia', 'date_of_birth', minor),
       jsonb_build_object('created_by_guardian', v_p, 'relationship', 'mother'));
    update public.profiles set date_of_birth = adult::date where id in (v_p, tA, tB, tC);
    insert into public.admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
      (v_super, 'Sue', 'Super', 'sgw.su.' || uid || '@example.invalid', '', 'super_admin', true),
      (v_off, 'Vic', 'Officer', 'sgw.of.' || uid || '@example.invalid', '', 'verification_officer', true),
      (v_sup, 'Sam', 'Support', 'sgw.sp.' || uid || '@example.invalid', '', 'support_agent', true);
    update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A', is_verified = true where id in (tA, tB, tC);
    select id into c_caps from public.curricula where code = 'CAPS';
    insert into public.schools_institutions (name, curriculum, curriculum_id) values ('ZZ Consent test school', 'caps', c_caps) returning id into s1;
    insert into public.student_subject_enrollments (student_id, subject_name, grade_level) values (v_m, 'Zorology', 'Grade 10') returning id into e_m;
    -- tA can be asked for by name: a verified mark and subject, and open hours (supabase/tests/helpers/seed_verified_mark.sql)
    perform pg_temp.seed_verified_mark(tA, 'Zorology');
    insert into public.tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status)
      values (tA, 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified');
    insert into public.tutor_availability (tutor_id, day_of_week, start_time, end_time) select tA, d, '00:00', '24:00' from generate_series(0, 6) d;

    -- tA: every required check verified (state D), then the authorisation
    for t, t2, j in
      select x.c, x.k, to_jsonb(x.p) from (values ('CRIMINAL_BACKGROUND', 'SAPS_69I_REPORT', null::text), ('CERTIFIED_IDENTITY', 'CERTIFIED_IDENTITY_DOCUMENT', null),
                                                  ('NRSO', 'NRSO_CLEARANCE', 'NRSO_FORM_8_ORGANISATION'), ('NCPR', 'NCPR_CLEARANCE', 'NCPR_FORM_29_ORGANISATION')) x(c, k, p)
    loop
      insert into public.safeguarding_verification_decisions (tutor_id, check_type, decision, pathway_type, evidence_kind, verification_method, issuer, reviewed_by, reviewed_at,
             reason_code, applicable_policy_version)
      values (tA, t, 'VERIFIED', j #>> '{}', t2, 'original_seen', 'fixture issuer', v_off, now(), 'fixture_ok', (public.safeguarding_current_policy()).version);
    end loop;
    perform public.wallet_post(v_p, 'topup', 1, 0, 'sgc-first:' || uid, null, 'test');
    r := r || pg_temp.chk('S0', 'set-up: an approved policy and three made-up tutors', ((public.safeguarding_current_policy()).version is not null)::text || ' ' || (select count(*)::text from public.tutor_profiles where id in (tA, tB, tC)), 'true 3');

    -- ============================== W. the wording ==============================
    select concat_ws(' | ', status, title, approved_by, approval_reference, (approved_at is not null)::text) into t from public.safeguarding_authorisation_texts where version = 1;
    r := r || pg_temp.chk('W1', 'v1 is APPROVED by the CEO with the reference', t, 'APPROVED | Tutorlage Safeguarding Screening Authorisation | CEO | PM line 199, CEO 14 Dec 2026 | true');
    select concat_ws(' ', (position('registration number 2026/791986/07' in body) > 0)::text, (position('Where processing relies on my consent' in body) = 0)::text,
                     (position(E'Withdrawal of consent\nWhere Tutorlage relies on my consent' in body) > 0)::text,
                     (position('entitlement to legitimately earned payments.' in body) < position('By accepting this authorisation' in body))::text,
                     ('CRIMINAL_BACKGROUND_VERIFICATION' = any (purposes))::text, cardinality(purposes)::text)
      into t from public.safeguarding_authorisation_texts where version = 1;
    r := r || pg_temp.chk('W2', 'company named; old consent paragraph gone; withdrawal section before the closing sentence; four purposes', t, 'true true true true true 4');

    -- ============================== N. nothing to withdraw ==============================
    r := r || pg_temp.chk('N1', 'a tutor who never accepted sees no section', pg_temp.mine(tC) ->> 'show', 'false');
    r := r || pg_temp.has('N2', '... and cannot withdraw', pg_temp.withdraw(tC) ->> 'err', 'ERR: not_accepted%');
    r := r || pg_temp.has('N3', 'a parent is refused', pg_temp.withdraw(v_p) ->> 'err', 'ERR: not_a_tutor%');
    r := r || pg_temp.has('N4', 'the form is OFF: a first acceptance is refused as before', pg_temp.accept(tC) ->> 'err', 'ERR: safeguarding_form_closed%');

    -- accept with the form ON, then switch the form OFF again: the section must still be there (PM line 199 (b))
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'safeguarding_form_open';
    t := coalesce(pg_temp.accept(tA) ->> 'version', 'x') || coalesce(pg_temp.accept(tB) ->> 'version', 'x');
    update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'safeguarding_form_open';
    r := r || pg_temp.chk('N5', 'tA and tB accepted version 1', t, '11');
    j := pg_temp.mine(tA);
    r := r || pg_temp.chk('N6', 'with the form OFF the section shows: status, version, the exact stored words', concat_ws(' ', j ->> 'show', j ->> 'status', j ->> 'version',
        ((j ->> 'body') = (select body from public.safeguarding_authorisation_texts where version = 1))::text, j ->> 'screening', coalesce(j ->> 'review', '-')), 'true GRANTED 1 true Completed -');

    -- lessons booked before anything is withdrawn
    perform pg_temp.top(v_p, 2000);
    select request, session into r_future, s_future from pg_temp.lesson(tA, v_p, v_m, e_m, now() + interval '5 days', 180, 'scheduled', s1);
    select request, session into r_soon, s_soon from pg_temp.lesson(tA, v_p, v_m, e_m, now() + interval '40 seconds', 160, 'scheduled', s1);
    select request, session into r_started, s_started from pg_temp.lesson(tA, v_p, v_m, e_m, now() - interval '5 minutes', 150, 'scheduled', s1);
    select request, session into r_running, s_running from pg_temp.lesson(tA, v_p, v_m, e_m, now() - interval '10 minutes', 140, 'in_progress', s1);
    insert into public.video_rooms (session_id, code, expires_at, host_id) values (s_soon, 'SGCTEST2', now() + interval '2 hours', tA);
    keep0 := pg_temp.keep(tA);

    -- ============================== O. withdraw, enforcement OFF ==============================
    r := r || pg_temp.chk('O1', 'before: granted, basis consent, not blocked', pg_temp.state(tA), 'GRANTED/CONSENT/false');
    t := pg_temp.can(tA);
    j := pg_temp.withdraw(tA);
    r := r || pg_temp.chk('O2', 'tA withdraws (no box, no reason); the section answers', concat_ws(' ', j ->> 'status', j ->> 'review', j ->> 'restricted', (j ->> 'withdrawn_at' is not null)::text), 'WITHDRAWN WAITING false true');
    r := r || pg_temp.chk('O3', 'withdrawn_at set; the row is kept', (select count(*)::text || ' ' || count(withdrawn_at)::text from public.safeguarding_authorisations where tutor_id = tA), '1 1');
    r := r || pg_temp.chk('O4', 'basis REVIEW_REQUIRED, blocked', pg_temp.state(tA), 'WITHDRAWN/REVIEW_REQUIRED/true');
    select w.id into v_w from public.safeguarding_consent_withdrawals w where w.tutor_id = tA;
    r := r || pg_temp.chk('O5', 'the audit event', (select event || ' ' || (actor = tA)::text || ' ' || (detail ->> 'method') from public.safeguarding_consent_events where withdrawal_id = v_w), 'WITHDRAWN true ACCOUNT_SETTINGS');
    r := r || pg_temp.chk('O6', 'bell: officer and super admin one each, support agent none, the tutor one',
      concat_ws(' ', pg_temp.nn(v_off, 'safeguarding_consent_withdrawn'), pg_temp.nn(v_super, 'safeguarding_consent_withdrawn'), pg_temp.nn(v_sup, 'safeguarding_consent_withdrawn'), pg_temp.nn(tA, 'safeguarding_consent')), '1 1 0 1');
    r := r || pg_temp.chk('O7', 'the tutor''s bell promises no cancellation while enforcement is OFF', (select (body not like '%refunded%')::text from public.notifications where profile_id = tA and type = 'safeguarding_consent'), 'true');
    r := r || pg_temp.has('O8', 'withdrawing twice is refused', pg_temp.withdraw(tA) ->> 'err', 'ERR: not_accepted%');
    r := r || pg_temp.chk('O9', 'OFF: the booking check is still only the police check', public.safeguarding_booking_problem(tA), 'police_clearance_missing');
    n := (public.safeguarding_stop_blocked_lessons() ->> 'stopped')::int;
    r := r || pg_temp.chk('O10', 'OFF: no lesson is stopped', n::text || ' ' || (select status::text from public.sessions where id = s_soon), '0 scheduled');

    -- ============================== P. applications ==============================
    select id into v_case from public.safeguarding_cases where tutor_id = tA;
    r := r || pg_temp.has('P1', 'no application can be prepared', pg_temp.own(format('update public.safeguarding_cases set current_status = ''PREPARING_APPLICATIONS'' where id = %L', v_case)), 'ERR: consent_withdrawn%');
    r := r || pg_temp.has('P2', 'nor submitted', pg_temp.own(format('update public.safeguarding_cases set current_status = ''SUBMITTED'' where id = %L', v_case)), 'ERR: consent_withdrawn%');
    r := r || pg_temp.chk('P3', 'the list says nothing was submitted before', (select already_submitted::text from public.safeguarding_consent_withdrawals where id = v_w), 'false');
    -- tB: an application already with the authority
    update public.safeguarding_cases set current_status = 'SUBMITTED', submitted_at = now() where tutor_id = tB;
    j := pg_temp.withdraw(tB);
    select w.id into v_wb from public.safeguarding_consent_withdrawals w where w.tutor_id = tB;
    r := r || pg_temp.chk('P4', 'tB''s is listed as already submitted; the case status is left as it is',
      (select already_submitted::text || ' ' || case_status_at_withdrawal from public.safeguarding_consent_withdrawals where id = v_wb) || ' ' || (select current_status from public.safeguarding_cases where tutor_id = tB), 'true SUBMITTED SUBMITTED');

    -- ============================== E. enforcement ON ==============================
    r := r || pg_temp.chk('E0', 'the capabilities row for a blocked state-D tutor before the switch (state, accept, adult, minor, join, publish)', split_part(t, '/', 1), 'D');
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'safeguarding_enforcement_on';
    r := r || pg_temp.chk('E1', 'ON + blocked: state stays D; accept, adult, minor and join are off; publish stays', pg_temp.can(tA), 'D/false/false/false/false/true/safeguarding_not_eligible');
    q1 := null;
    insert into public.session_requests (student_id, enrollment_id, requested_by_profile_id, requested_start, duration_hours, status, payment_status, paystack_reference,
           min_sub_tier_id, tier_id, charged_amount, institution_id, currency_code, requested_tutor_id, expires_at)
    values (v_m, e_m, v_p, now() + interval '6 days', 1, 'pending', 'initiated', 'sgc_' || gen_random_uuid(), '1A', 1, 200, s1, 'ZAR', tA, now() + interval '48 hours') returning id into q1;
    t := pg_temp.wb(v_p);
    r := r || pg_temp.has('E2', 'a new booking is refused at the money hold, in words that do not say why', pg_temp.own(format('select public.wallet_hold_for_request(%L, %L, 200)', q1, v_p)), 'ERR: This tutor cannot be booked right now.%');
    r := r || pg_temp.chk('E3', 'nothing held, no ledger line, the request unsent', (pg_temp.wb(v_p) = t)::text || ' ' || (select count(*)::text from public.wallet_ledger where idempotency_key = 'hold:' || q1)
      || ' ' || (select payment_status::text from public.session_requests where id = q1), 'true 0 initiated');
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'wallet_payments_enabled';
    update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'free_sessions_enabled';
    r := r || pg_temp.has('E4', 'the same through the family''s own send button', pg_temp.run_as(v_p, format('select public.send_request_wallet(%L)::text', q1)), 'ERR: This tutor cannot be booked right now.%');
    r := r || pg_temp.chk('E5', '... and still nothing held', (pg_temp.wb(v_p) = t)::text, 'true');
    r := r || pg_temp.chk('E6', 'the booked lessons are not cancelled by the withdrawal: flagged in the officer''s list',
      (select string_agg(status::text, ' ' order by scheduled_start desc) from public.sessions where id in (s_future, s_soon, s_started, s_running))
      || ' upcoming ' || (select jsonb_array_length(x -> 'upcoming')::text from jsonb_array_elements(pg_temp.js(pg_temp.run_as(v_off, 'select public.admin_safeguarding_withdrawals()::text'))) x where x ->> 'tutor_id' = tA::text),
      'scheduled scheduled scheduled in_progress upcoming 2');

    -- ============================== H. held lessons (PM line 200 (a)) ==============================
    insert into public.video_rooms (session_id, code, expires_at, host_id) values (s_future, 'SGCTEST3', now() + interval '2 hours', tA), (s_running, 'SGCTEST4', now() + interval '2 hours', tA),
      (s_started, 'SGCTEST5', now() + interval '2 hours', tA);
    r := r || pg_temp.has('H1', 'a held lesson has no room for the learner', pg_temp.own(format('select public.video_room_enter(%L, %L, null)', (select id from public.video_rooms where code = 'SGCTEST3'), v_m)), 'ERR: room_closed%');
    r := r || pg_temp.has('H2', '... nor for the tutor', pg_temp.own(format('select public.video_room_enter(%L, %L, null)', (select id from public.video_rooms where code = 'SGCTEST3'), tA)), 'ERR: room_closed%');
    r := r || pg_temp.chk('H3', 'a lesson under way is not cut off: both rooms open', pg_temp.own(format('select public.video_room_enter(%L, %L, null)', (select id from public.video_rooms where code = 'SGCTEST4'), v_m))
      || ' ' || pg_temp.own(format('select public.video_room_enter(%L, %L, null)', (select id from public.video_rooms where code = 'SGCTEST5'), tA)), 'done done');
    n := public.safeguarding_flag_affected_lessons(v_w);
    r := r || pg_temp.chk('H4', 'two lessons still to come are told about, once', n::text || ' ' || public.safeguarding_flag_affected_lessons(v_w)::text, '2 0');
    r := r || pg_temp.has('H5', 'the person who booked is told in neutral words, with what they can do', (select body from public.notifications where profile_id = v_p and type = 'safeguarding_lesson' and related_session_id = s_future),
      'Your lesson with Ann Madeup on % cannot go ahead as booked. You can cancel it for a full refund and book another tutor. If nothing changes, it is cancelled and refunded in full at its start time.');
    r := r || pg_temp.chk('H6', '... and nothing about consent, screening or checks reaches the family', (select count(*)::text from public.notifications where profile_id in (v_p, v_m) and (body || ' ' || title) ~* '(consent|screen|safeguard|check|police)'), '0');
    r := r || pg_temp.chk('H7', 'the list counts the held lessons and keeps the values apart', (select concat_ws(' ', x ->> 'affected_lessons', x #>> '{dimensions,consent_status}', x #>> '{dimensions,screening_status}', x #>> '{dimensions,processing_basis}',
        x #>> '{dimensions,processing_permission}', x #>> '{dimensions,teaching_eligibility}', jsonb_array_length(x -> 'approved_bases')::text)
        from jsonb_array_elements(pg_temp.js(pg_temp.run_as(v_off, 'select public.admin_safeguarding_withdrawals()::text'))) x where x ->> 'tutor_id' = tA::text), '2 WITHDRAWN COMPLETED REVIEW_REQUIRED NOT_PERMITTED RESTRICTED 0');
    -- a lesson later today, made after the rule's terms were accepted: cancelling on the day would normally forfeit the money
    insert into public.policy_acceptances (profile_id, accepted_by_profile_id, document, version, accepted_at, method)
      select v_p, v_p, 'terms', (select setting_value #>> '{}' from public.system_settings where setting_key = 'same_day_cancel_since_terms_version'), now() - interval '1 day', 'reaccept_prompt'
    on conflict do nothing;
    select request, session into r_today, s_today from pg_temp.lesson(tA, v_p, v_m, e_m, now() + interval '5 minutes', 130, 'scheduled', s1);
    r := r || pg_temp.chk('H8', 'the same-day rule covers this booking', public.late_cancel_rule_applies(r_today)::text, 'true');
    r := r || pg_temp.chk('H9', '... but the family''s terms for a held lesson say nothing is kept', pg_temp.run_as(v_p, format('select concat_ws('' '', rule_applies, no_refund_now) from public.my_cancel_terms(array[%L::uuid])', s_today)), 'f f');
    t := pg_temp.wb(v_p);
    r := r || pg_temp.chk('H10', 'they cancel it on the day without any confirmation', pg_temp.run_as(v_p, format('select public.cancel_session(%L)::text', s_today)), '');
    r := r || pg_temp.chk('H11', 'the full price is back, no late-cancel record', (split_part(pg_temp.wb(v_p), '/', 1)::int - split_part(t, '/', 1)::int)::text || ' ' || (select count(*)::text from public.late_cancellations where session_id = s_today), '130 0');

    -- ============================== L. at the start time ==============================
    t := pg_temp.wb(v_p);
    j := public.safeguarding_stop_blocked_lessons();
    r := r || pg_temp.chk('L1', 'one lesson is due and is stopped', (j ->> 'stopped') || ' ' || (j ->> 'errors'), '1 0');
    r := r || pg_temp.chk('L2', 'it is cancelled, refunded in full, the request says so, the room is closed',
      (select status::text from public.sessions where id = s_soon) || ' ' || (select status::text || '/' || payment_status::text from public.session_requests where id = r_soon)
      || ' ' || (split_part(pg_temp.wb(v_p), '/', 1)::int - split_part(t, '/', 1)::int)::text || ' ' || (split_part(t, '/', 2)::int - split_part(pg_temp.wb(v_p), '/', 2)::int)::text
      || ' ' || (select (ended_at is not null)::text from public.video_rooms where session_id = s_soon), 'cancelled_by_tutor cancelled/wallet_refunded 160 0 true');
    r := r || pg_temp.chk('L3', 'the lesson under way and the one whose start came before the withdrawal are left alone; the later one too',
      (select status::text from public.sessions where id = s_running) || ' ' || (select status::text from public.sessions where id = s_started) || ' ' || (select status::text from public.sessions where id = s_future), 'in_progress scheduled scheduled');
    r := r || pg_temp.has('L4', 'the family is told the money is back and not why', (select body from public.notifications where profile_id = v_p and type = 'session_cancelled' and related_session_id = s_soon), 'Tutorlage cancelled this lesson:%back in your credit.');
    r := r || pg_temp.chk('L5', '... no word about consent or screening to the family', (select count(*)::text from public.notifications where profile_id in (v_p, v_m) and (body ilike '%consent%' or body ilike '%screen%' or title ilike '%consent%')), '0');
    r := r || pg_temp.chk('L9', 'no rating, level or strike: reviews, level and late-cancel records are as they were', (pg_temp.keep(tA) = keep0)::text || ' ' || (select count(*)::text from public.late_cancellations where tutor_id = tA), 'true 0');
    r := r || pg_temp.chk('L6', 'the event and the count in the list', (select count(*)::text from public.safeguarding_consent_events where withdrawal_id = v_w and event = 'LESSON_STOPPED'), '1');
    j := public.safeguarding_stop_blocked_lessons();
    r := r || pg_temp.chk('L7', 'run again: nothing more, no second refund', (j ->> 'stopped') || ' ' || (select count(*)::text from public.wallet_ledger where idempotency_key = 'refund:' || s_soon), '0 1');
    r := r || pg_temp.chk('L8', 'the job is scheduled every minute', (select schedule from cron.job where jobname = 'safeguarding-blocked-lessons'), '* * * * *');

    -- ============================== B. the officer's basis ==============================
    r := r || pg_temp.has('B1', 'a tutor cannot record a basis', pg_temp.run_as(tA, format('select public.admin_record_safeguarding_basis(%L, ''OTHER_LAWFUL_BASIS'', ''I say it is fine'')::text', v_w)), 'ERR: not allowed%');
    r := r || pg_temp.has('B2', 'nor a support agent', pg_temp.run_as(v_sup, format('select public.admin_record_safeguarding_basis(%L, ''OTHER_LAWFUL_BASIS'', ''a long enough reason'')::text', v_w)), 'ERR: not allowed%');
    r := r || pg_temp.has('B3', 'a reason is required', pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_basis(%L, ''NONE'', ''ok'')::text', v_w)), 'ERR: Write the reason%');
    r := r || pg_temp.has('B4', 'and a basis from the list', pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_basis(%L, ''CONSENT'', ''a long enough reason'')::text', v_w)), 'ERR: Choose the basis%');
    t := pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_basis(%L, ''NONE'', ''No other basis applies to this tutor.'')::text', v_w));
    r := r || pg_temp.chk('B5', 'basis NONE: still blocked', pg_temp.state(tA), 'WITHDRAWN/NONE/true');
    r := r || pg_temp.has('B6', 'nothing is approved: no basis that would lift the restriction can be recorded', pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_basis(%L, ''STATUTORY_OBLIGATION'', ''The screening is required by law for this work.'')::text', v_w)), 'ERR: Choose the basis. Only an approved basis%');
    r := r || pg_temp.chk('B7', 'the table of approved bases is empty and closed to every API role', (select count(*)::text from public.safeguarding_processing_bases) || ' '
      || (select count(*)::text from unnest(array['anon', 'authenticated', 'service_role']) x cross join unnest(array['select', 'insert', 'update', 'delete']) as q(priv) where has_table_privilege(x, 'public.safeguarding_processing_bases', q.priv)), '0 0');
    -- a made-up approval, inside this proof only, to show the field works when one is approved
    insert into public.safeguarding_processing_bases (code, label, approved_at, approved_by, reference) values ('PROOF_ONLY_BASIS', 'A basis that exists only in this proof', now(), 'proof', 'proof');
    t := pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_basis(%L, ''PROOF_ONLY_BASIS'', ''Only to show the field works in this proof.'')::text', v_w));
    r := r || pg_temp.chk('B8', 'with an approved basis recorded: permissions are what they were', pg_temp.state(tA) || ' ' || pg_temp.can(tA), 'WITHDRAWN/PROOF_ONLY_BASIS/false D/true/true/true/true/true/ok');
    r := r || pg_temp.chk('B9', 'each recording is kept with its reason, and the tutor is told',
      (select string_agg(detail ->> 'basis', ',' order by seq) from public.safeguarding_consent_events where withdrawal_id = v_w and event = 'BASIS_RECORDED') || ' ' || pg_temp.nn(tA, 'safeguarding_consent'), 'NONE,PROOF_ONLY_BASIS 4');
    r := r || pg_temp.chk('B10', 'the decisions are the four there were: withdrawal and basis write none', (select count(*)::text || ' ' || string_agg(distinct decision, ',') from public.safeguarding_verification_decisions where tutor_id = tA), '4 VERIFIED');
    delete from public.safeguarding_processing_bases where code = 'PROOF_ONLY_BASIS';
    r := r || pg_temp.chk('B11', 'the approval gone again: restricted', public.safeguarding_consent_blocks(tA)::text, 'true');

    -- ============================== U. a finding and a restriction are not cleared ==============================
    insert into public.safeguarding_verification_decisions (tutor_id, check_type, decision, applicable_policy_version) values (tB, 'NRSO', 'RESTRICTED', (public.safeguarding_current_policy()).version);
    insert into public.safety_hold_events (profile_id, event, reason, admin_id, admin_label) values (tB, 'placed', 'test only', v_super, 'Sue Super');
    r := r || pg_temp.chk('U1', 'tB, withdrawn with a restriction and a hold: state F', split_part(pg_temp.can(tB), '/', 1), 'F');
    j := pg_temp.accept(tB);
    r := r || pg_temp.chk('U2', 'giving consent again lifts neither', (j ->> 'version') || ' ' || split_part(pg_temp.can(tB), '/', 1) || ' '
      || (select decision from public.safeguarding_verification_decisions where tutor_id = tB order by seq desc limit 1), '1 F RESTRICTED');

    -- ============================== R. given again ==============================
    update public.safeguarding_cases set current_status = 'INFORMATION_RECEIVED' where id = v_case;
    t := pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_basis(%L, ''NONE'', ''Set back to none for the next step.'')::text', v_w));
    j := pg_temp.accept(tA);
    r := r || pg_temp.chk('R9', 'eligible on the checks on record: the family is told the held lesson can go ahead, and its room opens',
      (select count(*)::text from public.notifications where profile_id = v_p and related_session_id = s_future and title = 'Your lesson can go ahead as booked') || ' ' || public.safeguarding_lesson_blocked(s_future)::text, '1 false');
    r := r || pg_temp.chk('R1', 'the form is OFF, and tA can still give consent again', j ->> 'version', '1');
    r := r || pg_temp.chk('R2', 'granted again; the old row stays withdrawn; the withdrawal is closed', pg_temp.state(tA) || ' '
      || (select count(*)::text || '/' || count(withdrawn_at)::text from public.safeguarding_authorisations where tutor_id = tA) || ' '
      || (select (restored_at is not null)::text from public.safeguarding_consent_withdrawals where id = v_w), 'GRANTED/CONSENT/false 2/1 true');
    r := r || pg_temp.chk('R3', 'checks are not repeated: the same four decisions, state D, may be booked', (select count(*)::text from public.safeguarding_verification_decisions where tutor_id = tA) || ' ' || pg_temp.can(tA), '4 D/true/true/true/true/true/ok');
    r := r || pg_temp.has('R4', 'a basis cannot be recorded on a closed withdrawal', pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_basis(%L, ''NONE'', ''a long enough reason'')::text', v_w)), 'ERR: This withdrawal is no longer open%');
    r := r || pg_temp.chk('R5', 'the history reads in order', (select string_agg(event, ' ' order by seq) from public.safeguarding_consent_events where withdrawal_id = v_w),
      'WITHDRAWN LESSON_AFFECTED LESSON_AFFECTED LESSON_STOPPED BASIS_RECORDED BASIS_RECORDED BASIS_RECORDED RESTORED');
    r := r || pg_temp.has('R6', 'and can be withdrawn again, this time recorded by an officer for a tutor who wrote in', pg_temp.run_as(v_off, format('select public.admin_record_safeguarding_withdrawal(%L, ''Email from the tutor on 14 December'')::text', tA)), '%-%-%-%-%');
    r := r || pg_temp.chk('R7', '... as CONTACTED_TUTORLAGE', (select method || ' ' || (recorded_by = v_off)::text from public.safeguarding_consent_withdrawals where tutor_id = tA and restored_at is null), 'CONTACTED_TUTORLAGE true');
    r := r || pg_temp.chk('R10', 'withdrawn while ON: the tutor''s bell is the CEO''s message, word for word', (select count(*)::text from public.notifications where profile_id = tA and type = 'safeguarding_consent'
        and body = E'Your screening consent has been withdrawn. Tutorlage cannot currently complete or rely upon all verification requirements necessary for your tutoring services. Your ability to accept new bookings has therefore been restricted.\n\nYour account, qualifications, pricing level and legitimately earned payments are unaffected.\n\nYou may provide renewed authorisation if you wish to resume the applicable verification process.'), '1');
    -- a tutor with a restriction on record: consent given again restores the consent and nothing else
    delete from public.safeguarding_processing_bases;
    r := r || pg_temp.chk('R11', 'consent again with a restriction: no teaching permission comes back with it', (select concat_ws(' ', public.safeguarding_dimensions(tB) ->> 'consent_status', public.safeguarding_dimensions(tB) ->> 'teaching_eligibility')), 'GRANTED RESTRICTED');
    r := r || pg_temp.has('R8', 'a tutor cannot use the officer''s function', pg_temp.run_as(tB, format('select public.admin_record_safeguarding_withdrawal(%L, ''a long enough note'')::text', tB)), 'ERR: not allowed%');

    -- ============================== K. what withdrawal never touches ==============================
    r := r || pg_temp.chk('K1', 'account, qualifications, level, verification, subjects, hours, documents, decisions, payouts, reviews: unchanged for tA', (pg_temp.keep(tA) = keep0)::text, 'true');
    r := r || pg_temp.chk('K2', 'level and approval read as before', (select current_sub_tier_id || ' ' || is_verified::text from public.tutor_profiles where id = tA), '1A true');

    -- ============================== S. who may do what ==============================
    r := r || pg_temp.chk('S1', 'no API role reads or writes the two tables', (select count(*)::text from unnest(array['public.safeguarding_consent_withdrawals', 'public.safeguarding_consent_events']) as k(rel)
        cross join unnest(array['anon', 'authenticated', 'service_role']) x cross join unnest(array['select', 'insert', 'update', 'delete']) as q(priv) where has_table_privilege(x, k.rel, q.priv)), '0');
    r := r || pg_temp.chk('S2', 'internal functions are closed to every API role', (select count(*)::text from unnest(array['public.safeguarding_consent_state(uuid)', 'public.safeguarding_consent_blocks(uuid)',
        'public.safeguarding_withdraw_consent(uuid,uuid,text,text)', 'public.safeguarding_stop_lesson(uuid,uuid)', 'public.safeguarding_stop_blocked_lessons()', 'public.safeguarding_case_consent_guard()',
        'public.safeguarding_delete_records_if_due(uuid)', 'public.safeguarding_lesson_blocked(uuid)', 'public.safeguarding_flag_affected_lessons(uuid)', 'public.safeguarding_dimensions(uuid)']) f cross join unnest(array['anon', 'authenticated', 'service_role']) x where has_function_privilege(x, f, 'execute')), '0');
    r := r || pg_temp.chk('S3', 'the signed-out cannot call any of the new doors', (select count(*)::text from unnest(array['public.my_safeguarding_consent()', 'public.withdraw_my_safeguarding_consent()',
        'public.admin_safeguarding_withdrawals()', 'public.admin_record_safeguarding_basis(uuid,text,text)', 'public.admin_record_safeguarding_withdrawal(uuid,text)']) f where has_function_privilege('anon', f, 'execute')), '0');
    r := r || pg_temp.has('S4', 'a tutor cannot read the officers'' list', pg_temp.run_as(tA, 'select public.admin_safeguarding_withdrawals()::text'), 'ERR: not allowed%');
    r := r || pg_temp.has('S5', 'nor a support agent', pg_temp.run_as(v_sup, 'select public.admin_safeguarding_withdrawals()::text'), 'ERR: not allowed%');
    r := r || pg_temp.has('S6', 'the history cannot be changed or deleted, even by the owner', pg_temp.own('update public.safeguarding_consent_events set actor = null') || ' | ' || pg_temp.own('delete from public.safeguarding_consent_events'),
      'ERR: %never changed% | ERR: %never deleted%');
    r := r || pg_temp.has('S7', 'a withdrawal cannot be rewritten or deleted', pg_temp.own('update public.safeguarding_consent_withdrawals set withdrawn_at = now() - interval ''1 day'' where restored_at is null') || ' | '
      || pg_temp.own('delete from public.safeguarding_consent_withdrawals'), 'ERR: a withdrawal keeps what happened% | ERR: %never deleted%');
    r := r || pg_temp.chk('S8', 'the officer''s list carries no finding, decision or ID number', (select (string_agg(k, ',' order by k)) from jsonb_object_keys((pg_temp.js(pg_temp.run_as(v_off, 'select public.admin_safeguarding_withdrawals()::text'))) -> 0) k),
      'affected_lessons,already_submitted,approved_bases,basis,basis_reason,basis_recorded_at,basis_recorded_by,case_status,dimensions,id,method,method_note,reference,restored_at,stopped_lessons,tutor_id,tutor_name,upcoming,withdrawn_at');
  exception when others then
    r := r || E'ABORT before the end: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%' or l like 'ABORT%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'SAFEGUARDING CONSENT PROOF (rolled back): % lines, % FAIL/ABORT\n%', nlines, nfail, r;
end $$;
