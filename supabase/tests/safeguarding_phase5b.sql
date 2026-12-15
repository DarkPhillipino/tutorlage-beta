-- Rolled-back proof of SAFEGUARDING PHASE 5b and 5c (15 Dec 2026): migrations 20261227120000 (eligibility) and 20261227130000 (incidents).
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/safeguarding_phase5b.sql <every migration after dev's last, enum files left out>
-- Fixtures are made-up people (example.invalid) and a made-up subject and school. Groups:
--   O enforcement OFF: nothing changes   E the booking rule   L a booked lesson of a tutor who is not eligible   P the public page
--   I the concern report and the queue   R the rating hold   X who may call what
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

    -- ============================== O. enforcement OFF: as before ==============================
    r := r || pg_temp.chk('O1', 'the rule says eligible, whoever asks', public.safeguarding_booking_eligibility(v_x, v_m, tB) ->> 'eligible', 'true');
    r := r || pg_temp.chk('O2', 'a request naming the unscreened tutor is accepted', pg_temp.own(format(
      'insert into public.session_requests (student_id, enrollment_id, requested_by_profile_id, requested_start, duration_hours, status, payment_status, paystack_reference, min_sub_tier_id, tier_id, charged_amount, institution_id, currency_code, requested_tutor_id, expires_at)
       values (%L, %L, %L, now() + interval ''3 days'', 1, ''pending'', ''initiated'', ''sg5_o'', ''1A'', 1, 200, %L, ''ZAR'', %L, now() + interval ''2 days'')', v_m, e_m, v_p, s1, tB)), 'done');
    r := r || pg_temp.chk('O3', 'the public page is unchanged: no mark, requests open', (public.public_tutor_page(v_codeB) ? 'safeguarding')::text || ' ' || (public.public_tutor_page(v_codeB) ->> 'taking_requests'), 'false true');
    select request, session into r_soon, s_soon from pg_temp.lesson(tB, v_p, v_m, e_m, now() + interval '40 seconds', 160, 'scheduled', s1);
    r := r || pg_temp.chk('O4', 'its lesson is not held and the job does nothing', public.safeguarding_lesson_held(s_soon)::text || ' ' || public.safeguarding_hold_ineligible_lessons()::text, 'false {"told": 0, "errors": 0, "stopped": 0}');
    r := r || pg_temp.chk('O5', 'nothing is written down', (select count(*)::text from public.booking_eligibility_decisions where tutor_id in (tA, tB)), '0');

    -- ============================== E. the booking rule, enforcement ON ==============================
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'safeguarding_enforcement_on';
    r := r || pg_temp.chk('E1', 'the screened tutor is eligible for the child', public.safeguarding_booking_eligibility(v_p, v_m, tA) ->> 'eligible', 'true');
    r := r || pg_temp.chk('E2', 'the unscreened one is not, with a reason code', public.safeguarding_booking_eligibility(v_p, v_m, tB) -> 'reason_codes' ->> 0, 'TUTOR_SCREENING_INCOMPLETE');
    r := r || pg_temp.chk('E3', 'a stranger may not book for the child', public.safeguarding_booking_eligibility(v_x, v_m, tA) -> 'reason_codes' ->> 0, 'RECIPIENT_AUTHORISATION_REQUIRED');
    r := r || pg_temp.has('E4', 'a request naming the unscreened tutor is refused in the CEO''s words', pg_temp.own(format(
      'insert into public.session_requests (student_id, enrollment_id, requested_by_profile_id, requested_start, duration_hours, status, payment_status, paystack_reference, min_sub_tier_id, tier_id, charged_amount, institution_id, currency_code, requested_tutor_id, expires_at)
       values (%L, %L, %L, now() + interval ''4 days'', 1, ''pending'', ''initiated'', ''sg5_e'', ''1A'', 1, 200, %L, ''ZAR'', %L, now() + interval ''2 days'')', v_m, e_m, v_p, s1, tB)),
      'ERR: This tutor has not completed the safeguarding checks required to teach the selected recipient.%');
    insert into public.session_requests (student_id, enrollment_id, requested_by_profile_id, requested_start, duration_hours, status, payment_status, paystack_reference,
           min_sub_tier_id, tier_id, charged_amount, institution_id, currency_code, requested_tutor_id, expires_at)
    values (v_m, e_m, v_p, now() + interval '5 days', 1, 'pending', 'initiated', 'sg5_a', '1A', 1, 200, s1, 'ZAR', tA, now() + interval '2 days') returning id into q;
    r := r || pg_temp.chk('E5', 'naming the screened tutor works and is written down', (select stage || ' ' || eligible::text from public.booking_eligibility_decisions where request_id = q), 'request true');
    r := r || pg_temp.has('E6', 'the request''s learner cannot be swapped to a stranger', pg_temp.own(format('update public.session_requests set student_id = %L where id = %L', v_x, q)), 'ERR: We need to verify%');

    -- ============================== L. booked lessons ==============================
    select request, session into r_later, s_later from pg_temp.lesson(tB, v_p, v_m, e_m, now() + interval '3 days', 180, 'scheduled', s1);
    select request, session into r_run, s_run from pg_temp.lesson(tB, v_p, v_m, e_m, now() - interval '10 minutes', 140, 'in_progress', s1);
    select request, session into r_ok, s_ok from pg_temp.lesson(tA, v_p, v_m, e_m, now() + interval '2 days', 150, 'scheduled', s1);
    r := r || pg_temp.chk('L1', 'a confirmed booking leaves evidence, eligible or not', (select string_agg(eligible::text, ' ' order by id) from public.booking_eligibility_decisions where stage = 'confirmation' and session_id in (s_later, s_ok)), 'false true');
    r := r || pg_temp.has('L2', 'its learner cannot be swapped while the tutor is not eligible', pg_temp.own(format('update public.sessions set student_id = %L where id = %L', v_x, s_later)), 'ERR:%');
    r := r || pg_temp.chk('L3', 'held: the unscreened tutor''s lessons; not the screened one''s',
      concat_ws(' ', public.safeguarding_lesson_held(s_soon), public.safeguarding_lesson_held(s_later), public.safeguarding_lesson_held(s_run), public.safeguarding_lesson_held(s_ok)), 't t t f');
    insert into public.video_rooms (session_id, code, expires_at, host_id) values (s_later, 'SG5TEST2', now() + interval '2 hours', tB), (s_run, 'SG5TEST3', now() + interval '2 hours', tB);
    r := r || pg_temp.has('L4', 'no room for the learner', pg_temp.own(format('select public.video_room_enter(%L, %L, null)', (select id from public.video_rooms where code = 'SG5TEST2'), v_m)), 'ERR: room_closed%');
    r := r || pg_temp.has('L5', 'none can be opened', pg_temp.own(format('select public.open_video_session_room(%L, %L, ''SG5TEST4'', false)', s_soon, tB)), 'ERR: room_closed%');
    r := r || pg_temp.has('L6', 'a lesson under way ends at the next heartbeat', pg_temp.own(format('select public.heartbeat_video_room(%L, %L, null)', (select id from public.video_rooms where code = 'SG5TEST3'), tB)), 'ERR: room_closed%');
    r := r || pg_temp.chk('L7', 'the family''s cancel terms keep nothing', pg_temp.run_as(v_p, format('select concat_ws('' '', rule_applies, no_refund_now) from public.my_cancel_terms(array[%L::uuid])', s_soon)), 'f f');
    t := pg_temp.wb(v_p);
    j := public.safeguarding_hold_ineligible_lessons();
    r := r || pg_temp.chk('L8', 'the job tells about the two still to come and stops the one that is due', j::text, '{"told": 2, "errors": 0, "stopped": 1}');
    r := r || pg_temp.chk('L9', 'cancelled, refunded in full, room closed',
      (select status::text from public.sessions where id = s_soon) || ' ' || (select payment_status::text from public.session_requests where id = r_soon)
      || ' ' || (split_part(pg_temp.wb(v_p), '/', 1)::int - split_part(t, '/', 1)::int)::text, 'cancelled_by_tutor wallet_refunded 160');
    r := r || pg_temp.chk('L10', 'no word about checks or screening reaches the family', (select count(*)::text from public.notifications where profile_id in (v_p, v_m) and (body || ' ' || title) ~* '(consent|screen|safeguard|police|check)'), '0');
    r := r || pg_temp.chk('L11', 'no consent event is written for it', (select count(*)::text from public.safeguarding_consent_events where tutor_id = tB), '0');
    r := r || pg_temp.chk('L12', 'run again: nothing more, no second refund', public.safeguarding_hold_ineligible_lessons()::text || ' ' || (select count(*)::text from public.wallet_ledger where idempotency_key = 'refund:' || s_soon), '{"told": 0, "errors": 0, "stopped": 0} 1');
    r := r || pg_temp.chk('L13', 'the lesson under way is not cancelled by the job; the later one waits for its time',
      (select status::text from public.sessions where id = s_run) || ' ' || (select status::text from public.sessions where id = s_later), 'in_progress scheduled');
    r := r || pg_temp.chk('L14', 'the job runs every minute', (select schedule from cron.job where jobname = 'safeguarding-held-lessons'), '* * * * *');

    -- ============================== P. the public page ==============================
    r := r || pg_temp.chk('P1', 'unscreened: marked pending, no requests', (public.public_tutor_page(v_codeB) ->> 'safeguarding') || ' ' || (public.public_tutor_page(v_codeB) ->> 'taking_requests'), 'pending false');
    r := r || pg_temp.chk('P2', 'screened: marked complete, requests open', (public.public_tutor_page(v_codeA) ->> 'safeguarding') || ' ' || (public.public_tutor_page(v_codeA) ->> 'taking_requests'), 'complete true');
    r := r || pg_temp.chk('P3', 'no direct contact for the unscreened tutor', public.tutor_contact_allowed(tB)::text, 'false');

    -- ============================== I. the concern report ==============================
    update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'safeguarding_enforcement_on';
    select request, session into r_done, s_done from pg_temp.lesson(tA, v_p, v_m, e_m, now() - interval '30 minutes', 170, 'scheduled', s1);
    insert into public.video_rooms (session_id, code, expires_at, host_id) values (s_done, 'SG5TEST5', now() + interval '2 hours', tA);
    r := r || pg_temp.has('I1', 'the learner cannot report', pg_temp.run_as(v_m, format('select public.report_lesson_recipient_concern(%L, ''other'')::text', s_done)), 'ERR: not_allowed%');
    r := r || pg_temp.has('I2', 'another tutor cannot', pg_temp.run_as(tB, format('select public.report_lesson_recipient_concern(%L, ''other'')::text', s_done)), 'ERR: not_allowed%');
    r := r || pg_temp.has('I3', 'the type is from the list', pg_temp.run_as(tA, format('select public.report_lesson_recipient_concern(%L, ''rude'')::text', s_done)), 'ERR: Choose what%');
    r := r || pg_temp.has('I4', 'not days before the lesson', pg_temp.run_as(tA, format('select public.report_lesson_recipient_concern(%L, ''other'')::text', s_ok)), 'ERR: A concern is reported around%');
    t := pg_temp.run_as(tA, format('select public.report_lesson_recipient_concern(%L, ''different_person'', ''Someone else is on camera'')::text', s_done));
    select id into v_inc from public.safeguarding_incidents where session_id = s_done;
    r := r || pg_temp.chk('I5', 'the tutor reports; the incident is open', (t = v_inc::text)::text, 'true');
    r := r || pg_temp.chk('I6', 'the room is closed and the lesson end noted', (select (ended_at is not null)::text from public.video_rooms where session_id = s_done) || ' ' || (select (lesson_ended_at is not null)::text from public.safeguarding_incidents where id = v_inc), 'true true');
    r := r || pg_temp.chk('I7', 'the lesson itself is not cancelled and no money moves', (select status::text from public.sessions where id = s_done), 'scheduled');
    r := r || pg_temp.chk('I8', 'admins are told, without names or free text', (select count(*)::text || ' ' || count(*) filter (where body ilike '%camera%' or body ilike '%Ann%') from public.notifications where profile_id = v_off and type = 'safeguarding_incident'), '1 0');
    t := pg_temp.run_as(tA, format('select public.report_lesson_recipient_concern(%L, ''other'', ''Still there'')::text', s_done));
    r := r || pg_temp.chk('I9', 'reporting again adds to the same incident', (select count(*)::text from public.safeguarding_incidents where session_id = s_done) || ' ' || (select count(*)::text from public.safeguarding_incident_events where incident_id = v_inc), '1 2');
    r := r || pg_temp.has('I10', 'support cannot read the queue', pg_temp.run_as(v_sup, 'select public.admin_safeguarding_incidents()::text'), 'ERR: not_allowed%');
    r := r || pg_temp.has('I10b', 'the screening representative cannot read the queue', pg_temp.run_as(v_rep, 'select public.admin_safeguarding_incidents()::text'), 'ERR: not_allowed%');
    r := r || pg_temp.chk('I11', 'the officer reads it', pg_temp.run_as(v_off, format('select (select concat_ws('' '', x ->> ''status'', x ->> ''tutor'', x ->> ''recipient'') from jsonb_array_elements(public.admin_safeguarding_incidents()) x where x ->> ''id'' = %L)', v_inc)), 'OPEN Ann Madeup Mia');
    r := r || pg_temp.has('I12', 'a note is required', pg_temp.run_as(v_off, format('select public.admin_update_safeguarding_incident(%L, ''UNDER_REVIEW'', ''ok'')::text', v_inc)), 'ERR: invalid_field: note%');

    update public.sessions set scheduled_start = now() - interval '5 days' where id = s_done;
    r := r || pg_temp.has('I13', 'while it is open the tutor cannot mark it complete', pg_temp.run_as(tA, format('select public.complete_session(%L)::text', s_done)), 'ERR: This lesson is being reviewed%');
    n := public.auto_complete_sessions();
    r := r || pg_temp.chk('I14', 'nor is it completed automatically', (select status::text from public.sessions where id = s_done), 'scheduled');

    -- ============================== R. the rating waits ==============================
    update public.sessions set status = 'completed', completed_at = now() where id = s_done;
    insert into public.session_admin_confirmations (session_id, confirmed_by, note) values (s_done, v_off, 'fixture: held');
    insert into public.reviews (session_id, tutor_id, student_id, rating, comment) values (s_done, tA, v_m, 2, 'fixture') returning id into v_rev;
    r := r || pg_temp.chk('R1', 'held: the rating does not count', public.review_is_valid_rated(v_rev)::text, 'false');
    t := pg_temp.run_as(v_off, format('select public.admin_update_safeguarding_incident(%L, ''UNDER_REVIEW'', ''Looking at the report'')::text', v_inc));
    r := r || pg_temp.chk('R2', 'still held while under review', public.review_is_valid_rated(v_rev)::text, 'false');
    t := pg_temp.run_as(v_off, format('select public.admin_update_safeguarding_incident(%L, ''RESOLVED'', ''The learner was the right person.'', true)::text', v_inc));
    r := r || pg_temp.chk('R4', 'once resolved, nothing holds completion', public.safeguarding_incident_open(s_done)::text, 'false');
    r := r || pg_temp.chk('R3', 'resolved with the rating let in', public.review_is_valid_rated(v_rev)::text || ' ' || (select status || ' ' || rating_held::text from public.safeguarding_incidents where id = v_inc), 'true RESOLVED false');

    -- ============================== X. who may call what ==============================
    r := r || pg_temp.chk('X1', 'a signed-out visitor can call none of them',
      (select count(*)::text from unnest(array['public.report_lesson_recipient_concern(uuid, text, text)', 'public.admin_safeguarding_incidents()',
        'public.admin_update_safeguarding_incident(uuid, text, text, boolean)', 'public.safeguarding_booking_eligibility(uuid, uuid, uuid)',
        'public.safeguarding_hold_ineligible_lessons()']) f where has_function_privilege('anon', f, 'execute')), '0');
    r := r || pg_temp.chk('X2', 'the inner helpers are not callable by a signed-in account',
      (select count(*)::text from unnest(array['public.safeguarding_public_bookable(uuid)', 'public.safeguarding_booking_eligibility(uuid, uuid, uuid)',
        'public.evaluate_booking_eligibility(uuid, uuid, uuid, text, uuid, uuid)', 'public.safeguarding_lesson_ineligible(uuid)', 'public.safeguarding_lesson_held(uuid)',
        'public.safeguarding_hold_ineligible_lessons()', 'public.safeguarding_public_mark(uuid)']) f where has_function_privilege('authenticated', f, 'execute')), '0');
    r := r || pg_temp.chk('X3', 'no browser role reads the new tables',
      (select count(*)::text from unnest(array['booking_eligibility_decisions', 'safeguarding_incidents', 'safeguarding_incident_events']) x
        where has_table_privilege('authenticated', 'public.' || x, 'select') or has_table_privilege('anon', 'public.' || x, 'select')
           or not (select relrowsecurity from pg_class where oid = ('public.' || x)::regclass)), '0');
    r := r || pg_temp.chk('X4', 'nor has the server key any right on them',
      (select count(*)::text from information_schema.role_table_grants where table_schema = 'public' and grantee = 'service_role'
          and (table_name in ('booking_eligibility_decisions', 'safeguarding_incidents', 'safeguarding_incident_events', 'tutor_course_progress')
               or table_name like 'safeguarding\_course%' or table_name like 'safeguarding\_assessment%')), '0');
  exception when others then
    r := r || 'ABORT: ' || sqlerrm || E'\n';
  end;
  nlines := (select count(*) from regexp_split_to_table(r, E'\n') l where l <> '');
  nfail := (select count(*) from regexp_split_to_table(r, E'\n') l where l like '% FAIL%' or l like 'ABORT%');
  raise exception E'REPORT % lines, % FAIL/ABORT\n%', nlines, nfail, r;
end;
$$;
