-- Rolled-back money proof of migration 20261128200000_same_day_cancel.sql (no refund for a family cancelling on the day of the lesson; CEO, 28 Nov 2026).
-- Run with the runner (the migration and every later one the database lacks first):
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/same_day_cancel.sql <migrations...>
-- Fixtures are made-up people (example.invalid), a made-up school and the subject "Zorology". Every line ends "ok" or "FAIL (want ...)".
-- "Today" lessons are moved a few hours ahead of now(), so do not run it in the last three hours of a South African day.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  minor text := (current_date - interval '10 years')::date::text;
  v_p uuid := gen_random_uuid();   -- a parent who accepted the new Terms
  v_m uuid := gen_random_uuid();   -- the parent's child, under 18
  v_q uuid := gen_random_uuid();   -- a parent who has not accepted them
  v_qm uuid := gen_random_uuid();  -- that parent's child
  v_a uuid := gen_random_uuid();   -- an adult learner who accepted
  v_k uuid := gen_random_uuid();   -- a parent with a promo code who accepted
  v_km uuid := gen_random_uuid();  -- that parent's child
  v_c1 uuid := gen_random_uuid();  -- closes the account (self)
  v_c2 uuid := gen_random_uuid();  -- closed by Tutorlage under the Terms
  v_c3 uuid := gen_random_uuid();  -- closed on request through support
  v_c4 uuid := gen_random_uuid();  -- books a tutor who then closes
  v_o uuid := gen_random_uuid();   -- a stranger
  v_t uuid := gen_random_uuid();   -- a verified tutor, level 1A, free every day
  v_t2 uuid := gen_random_uuid();  -- a second tutor, who closes the account
  a_fin uuid := gen_random_uuid(); a_sup uuid := gen_random_uuid(); a_spt uuid := gen_random_uuid();
  c_caps uuid; s1 uuid; e_m uuid; e_qm uuid; e_a uuid; e_km uuid; e_c1 uuid; e_c2 uuid; e_c3 uuid; e_c4 uuid;
  q1 uuid; q2 uuid; ses uuid; ses2 uuid; ses3 uuid; ses_paid uuid; ses_unpaid uuid; ses_card uuid; q_card uuid; k uuid; k2 uuid;
  share int; w0 text; t text; t2 text; j jsonb; n0 int; n1 int; nfail int; nlines int;
  v_slot int := 0;
begin
  begin
  execute $mk$
    create function pg_temp.chk(p_id text, p_label text, p_got text, p_want text) returns text language sql as $f$
      select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null')
             || case when p_got is not distinct from p_want then ' ok' else ' FAIL (want ' || coalesce(p_want, 'null') || ')' end || E'\n'
    $f$ $mk$;
  execute $mk$
    create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
    declare v text; d text;
    begin
      if p_u is null then
        perform set_config('request.jwt.claims', '', true);
        set local role anon;
      else
        perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated', 'iat', extract(epoch from now()))::text, true);
        set local role authenticated;
      end if;
      begin
        execute p_sql into v;
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return coalesce(v, 'null');
      exception when others then
        get stacked diagnostics d = pg_exception_detail;
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return 'ERR: ' || sqlerrm || case when coalesce(d, '') <> '' then ' [' || d || ']' else '' end;
      end;
    end $f$ $mk$;
  execute $mk$
    create function pg_temp.try_claim(p_q uuid, p_u uuid) returns text language plpgsql as $f$
    declare j jsonb;
    begin
      set local role service_role;
      begin
        select public.claim_session_request(p_q, p_u) into j;
        reset role;
        return 'accepted';
      exception when others then
        reset role;
        return sqlerrm;
      end;
    end $f$ $mk$;
  execute $mk$
    create function pg_temp.slot(n int) returns timestamptz language sql as $f$
      select ((date_trunc('week', now() at time zone 'Africa/Johannesburg') + interval '14 days')::date + (n / 6) + time '08:00' + (n % 6) * interval '2 hours') at time zone 'Africa/Johannesburg' $f$ $mk$;
  -- a request, sent from credit and accepted by the tutor: returns the session
  execute $mk$
    create function pg_temp.book(p_by uuid, p_stu uuid, p_enr uuid, p_slot int, p_tutor uuid, p_price numeric default 200) returns uuid language plpgsql as $f$
    declare v uuid; v_s uuid; v_sent text; v_claim text;
    begin
      insert into public.session_requests (student_id, enrollment_id, requested_by_profile_id, requested_start, duration_hours, status, payment_status, paystack_reference,
             min_sub_tier_id, tier_id, charged_amount, institution_id, requested_tutor_id, currency_code)
      values (p_stu, p_enr, p_by, pg_temp.slot(p_slot), 1, 'pending', 'initiated', 'sd_' || gen_random_uuid(), '1A', 1, p_price,
              (select id from public.schools_institutions where name = 'ZZ Same day test school'), null, 'ZAR')
      returning id into v;
      v_sent := pg_temp.run_as(p_by, format('select public.send_request_wallet(%L)::text', v));
      v_claim := pg_temp.try_claim(v, p_tutor);
      select resulting_session_id into v_s from public.session_requests where id = v;
      if v_s is null then
        raise exception 'fixture booking failed: send %, claim %', v_sent, v_claim;
      end if;
      return v_s;
    end $f$ $mk$;
  execute $mk$ create function pg_temp.today(p_s uuid, p_minutes int default 120) returns void language sql as $f$
      update public.sessions set scheduled_start = now() + make_interval(mins => p_minutes) where id = p_s $f$ $mk$;
  execute $mk$ create function pg_temp.wb(p uuid) returns text language sql as $f$
      select coalesce((select available_rand || '/' || held_rand from public.wallets where profile_id = p), '0/0') $f$ $mk$;
  execute $mk$ create function pg_temp.av(p uuid) returns int language sql as $f$
      select coalesce((select available_rand from public.wallets where profile_id = p), 0) $f$ $mk$;
  execute $mk$ create function pg_temp.nl(p_key text) returns int language sql as $f$
      select count(*)::int from public.wallet_ledger where idempotency_key = p_key $f$ $mk$;
  execute $mk$ create function pg_temp.nn(p_profile uuid, p_like text, p_s uuid default null) returns int language sql as $f$
      select count(*)::int from public.notifications where profile_id = p_profile and body like p_like and (p_s is null or related_session_id = p_s) $f$ $mk$;
  execute $mk$ create function pg_temp.state(p_s uuid) returns text language sql as $f$
      select s.status::text || ' ' || q.status::text || ' ' || q.payment_status from public.sessions s join public.session_requests q on q.resulting_session_id = s.id where s.id = p_s $f$ $mk$;
  execute $mk$ create function pg_temp.cancel(p_u uuid, p_s uuid, p_ok text default '') returns text language sql as $f$
      select pg_temp.run_as(p_u, format('select (select 1 from (select public.cancel_session(%L, null%s)) x)::text', p_s,
             case p_ok when 'ok' then ', true' else '' end)) $f$ $mk$;
  execute $mk$ create function pg_temp.terms(p_u uuid, p_s uuid) returns text language sql as $f$
      select pg_temp.run_as(p_u, format('select coalesce(string_agg(rule_applies || %L || no_refund_now || %L || trim_scale(price_rand), %L), %L) from public.my_cancel_terms(array[%L]::uuid[])',
             '/', '/', ',', 'none', p_s)) $f$ $mk$;
  execute $mk$ create function pg_temp.excuse(p_u uuid, p_s uuid, p_key uuid, p_kind text default 'hospitalisation', p_note text default 'Proof seen by e-mail on 28 Nov') returns text language sql as $f$
      select pg_temp.run_as(p_u, format('select concat_ws(%L, x->>%L, x->>%L, x->>%L, x->>%L) from (select public.admin_excuse_late_cancel(%L, %L, %L, %L) as x) s',
             '/', 'already', 'refunded_rand', 'tutor_reduced_rand', 'tutor_shortfall_rand', p_s, p_kind, p_note, p_key)) $f$ $mk$;
  execute $mk$ create function pg_temp.lc(p_s uuid) returns text language sql as $f$
      select coalesce((select how || ' ' || paid_by || ' ' || trim_scale(price_rand) || '/' || trim_scale(tutor_share_rand) || ' paid=' || (tutor_paid_at is not null) || ' excused=' || (excused_at is not null)
             from public.late_cancellations where session_id = p_s), 'none') $f$ $mk$;
  execute $mk$ create function pg_temp.due(p_s uuid) returns void language sql as $f$
      update public.late_cancellations set pay_due_at = now() - interval '1 minute' where session_id = p_s $f$ $mk$;
  execute $mk$ create function pg_temp.accept(p_u uuid, p_version text default '2026-11-29', p_offset interval default '-1 hour') returns void language sql as $f$
      insert into public.policy_acceptances (profile_id, accepted_by_profile_id, document, version, accepted_at, method)
      values (p_u, p_u, 'terms', p_version, now() + p_offset, 'reaccept_prompt') $f$ $mk$;

  -- ---- people, school, subject, hours ------------------------------------------------------------------------------------------------------------
  select id into c_caps from curricula where code = 'CAPS';
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 'sd.' || u || '@example.invalid', jsonb_build_object('role', rl, 'first_name', nm, 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (v_p, 'parent', 'Pat'), (v_q, 'parent', 'Quin'), (v_a, 'student', 'Ada'), (v_c1, 'student', 'Cleo'), (v_c2, 'student', 'Cyn'), (v_c3, 'student', 'Cora'), (v_c4, 'student', 'Cade'),
                   (v_o, 'student', 'Otto'), (v_t, 'tutor', 'Tess'), (v_t2, 'tutor', 'Tom')) x(u, rl, nm);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (a_fin, z, 'authenticated', 'authenticated', 'sd.a1.' || a_fin || '@example.invalid', '{}', '{}'),
    (a_sup, z, 'authenticated', 'authenticated', 'sd.a2.' || a_sup || '@example.invalid', '{}', '{}'),
    (a_spt, z, 'authenticated', 'authenticated', 'sd.a3.' || a_spt || '@example.invalid', '{}', '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
    (a_fin, 'Fin', 'Manager', 'sd.a1.' || a_fin || '@example.invalid', '', 'finance_manager', true),
    (a_sup, 'Sup', 'Admin', 'sd.a2.' || a_sup || '@example.invalid', '', 'super_admin', true),
    (a_spt, 'Spt', 'Agent', 'sd.a3.' || a_spt || '@example.invalid', '', 'support_agent', true);
  update system_settings set setting_value = 'false'::jsonb where setting_key = 'free_sessions_enabled';
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'wallet_payments_enabled';
  perform pg_temp.run_as(a_fin, $q$select public.admin_create_promo_code('ZZSAMEDAY', 'same day test', 10, 3, now() - interval '1 day', null, null, null)::text$q$);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (v_k, z, 'authenticated', 'authenticated', 'sd.k.' || v_k || '@example.invalid', jsonb_build_object('role', 'parent', 'first_name', 'Kim', 'date_of_birth', adult, 'phone_number', '081 234 5678', 'signup_code', 'ZZSAMEDAY'), '{}');
  update profiles set date_of_birth = adult::date where id in (v_p, v_q, v_a, v_k, v_c1, v_c2, v_c3, v_c4, v_o, v_t, v_t2);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 'sd.' || u || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Kid', 'date_of_birth', minor),
           jsonb_build_object('created_by_guardian', g, 'relationship', 'mother')
      from (values (v_m, v_p), (v_qm, v_q), (v_km, v_k)) x(u, g);
  update tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A', institution_id = null, is_verified = true where id in (v_t, v_t2);
  insert into tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on)
    select tt, 'police_clearance'::public.doc_type, 'fixture/police-' || tt, 'verified'::public.verification_status, (now() at time zone 'Africa/Johannesburg')::date from unnest(array[v_t, v_t2]) tt;
  insert into schools_institutions (name, curriculum, curriculum_id) values ('ZZ Same day test school', 'caps', c_caps) returning id into s1;
  perform pg_temp.seed_verified_mark(tt, 'Zorology') from unnest(array[v_t, v_t2]) tt;
  insert into tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status)
    select tt, 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified' from unnest(array[v_t, v_t2]) tt;
  insert into tutor_availability (tutor_id, day_of_week, start_time, end_time) select tt, d, '00:00', '24:00' from unnest(array[v_t, v_t2]) tt, generate_series(0, 6) d;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (v_m, 'Zorology', 'Grade 10') returning id into e_m;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (v_qm, 'Zorology', 'Grade 10') returning id into e_qm;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (v_km, 'Zorology', 'Grade 10') returning id into e_km;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (v_a, 'Zorology', 'Grade 12') returning id into e_a;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (v_c1, 'Zorology', 'Grade 12') returning id into e_c1;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (v_c2, 'Zorology', 'Grade 12') returning id into e_c2;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (v_c3, 'Zorology', 'Grade 12') returning id into e_c3;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (v_c4, 'Zorology', 'Grade 12') returning id into e_c4;
  perform public.wallet_post(u, 'topup', 3000, 0, 'sd-top:' || u, null, 'test top-up') from unnest(array[v_p, v_q, v_a, v_k, v_c1, v_c2, v_c3, v_c4]) u;
  perform pg_temp.accept(u) from unnest(array[v_p, v_a, v_k, v_c1, v_c2, v_c3, v_c4]) u;
  perform pg_temp.accept(v_q, '2026-11-28');           -- the version before the new rule
  r := r || 'S0 setup: parents, an adult learner, two tutors, three admins, a made-up school and subject' || E'\n';

  -- ---- the day starts at 00:00 South African time ----------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('K1', 'tomorrow 00:00 SAST is not yet the lesson day', public.lesson_day_reached((((now() at time zone 'Africa/Johannesburg')::date + 1)::timestamp) at time zone 'Africa/Johannesburg')::text, 'false');
  r := r || pg_temp.chk('K2', 'today 23:59 SAST is the lesson day', public.lesson_day_reached((((now() at time zone 'Africa/Johannesburg')::date + time '23:59')) at time zone 'Africa/Johannesburg')::text, 'true');
  r := r || pg_temp.chk('K3', 'today 00:00 SAST is the lesson day', public.lesson_day_reached((((now() at time zone 'Africa/Johannesburg')::date)::timestamp) at time zone 'Africa/Johannesburg')::text, 'true');

  -- ---- who the rule applies to ---------------------------------------------------------------------------------------------------------------------
  ses := pg_temp.book(v_q, v_qm, e_qm, 0, v_t);
  r := r || pg_temp.chk('R1', 'a family that accepted only the earlier version: the rule does not apply, even today', (select public.late_cancel_rule_applies(id)::text from session_requests where resulting_session_id = ses), 'false');
  perform pg_temp.today(ses);
  r := r || pg_temp.chk('R2', 'its screen says so', pg_temp.terms(v_q, ses), 'false/false/200');
  w0 := pg_temp.wb(v_q);
  r := r || pg_temp.chk('R3', 'it cancels today without any extra step and gets the full price back', pg_temp.cancel(v_q, ses) || ' / ' || pg_temp.state(ses) || ' / ' || (pg_temp.av(v_q) - split_part(w0, '/', 1)::int), '1 / cancelled_by_student cancelled wallet_refunded / 200');
  ses := pg_temp.book(v_q, v_qm, e_qm, 1, v_t);
  perform pg_temp.accept(v_q, '2026-11-29', '1 second');   -- accepted AFTER the request was made
  r := r || pg_temp.chk('R4', 'accepting after the booking does not change that booking', (select public.late_cancel_rule_applies(id)::text from session_requests where resulting_session_id = ses), 'false');
  perform pg_temp.today(ses);
  r := r || pg_temp.chk('R5', 'so today it is still refunded in full', pg_temp.cancel(v_q, ses) || ' / ' || pg_temp.state(ses), '1 / cancelled_by_student cancelled wallet_refunded');

  -- ---- before the day: full refund ------------------------------------------------------------------------------------------------------------------
  w0 := pg_temp.wb(v_p);
  ses := pg_temp.book(v_p, v_m, e_m, 2, v_t);
  r := r || pg_temp.chk('B1', 'two weeks ahead: the rule applies but nothing is lost now', pg_temp.terms(v_p, ses), 'true/false/200');
  r := r || pg_temp.chk('B2', 'cancelled: full price back', pg_temp.cancel(v_p, ses) || ' / ' || pg_temp.state(ses) || ' / ' || (pg_temp.wb(v_p) = w0)::text || ' / ' || pg_temp.lc(ses), '1 / cancelled_by_student cancelled wallet_refunded / true / none');
  ses := pg_temp.book(v_p, v_m, e_m, 3, v_t);
  update sessions set scheduled_start = (((now() at time zone 'Africa/Johannesburg')::date + 1)::timestamp) at time zone 'Africa/Johannesburg' where id = ses;
  r := r || pg_temp.chk('B3', 'a lesson at 00:00 tomorrow, cancelled today: full price back', pg_temp.cancel(v_p, ses) || ' / ' || pg_temp.state(ses) || ' / ' || (pg_temp.wb(v_p) = w0)::text, '1 / cancelled_by_student cancelled wallet_refunded / true');

  -- ---- on the day: no refund ------------------------------------------------------------------------------------------------------------------------
  w0 := pg_temp.wb(v_p);
  ses_paid := pg_temp.book(v_p, v_m, e_m, 4, v_t);
  perform pg_temp.today(ses_paid);
  select tutor_payout_amount::int into share from sessions where id = ses_paid;
  r := r || pg_temp.chk('C0', 'the tutor share of a R200 lesson is a whole number between 0 and 200', (share > 0 and share < 200)::text, 'true');
  r := r || pg_temp.chk('C1', 'the screen is told that cancelling now returns nothing', pg_temp.terms(v_p, ses_paid), 'true/true/200');
  t := pg_temp.cancel(v_p, ses_paid);
  r := r || pg_temp.chk('C2', 'without the confirmation (an old screen) nothing happens at all', (t like 'ERR: Cancelling on the day of the lesson gives no refund%[late_no_refund]')::text || ' / ' || pg_temp.state(ses_paid) || ' / ' || pg_temp.lc(ses_paid), 'true / scheduled accepted wallet_paid / none');
  t := pg_temp.wb(v_p);
  r := r || pg_temp.chk('C3', 'confirmed: cancelled', pg_temp.cancel(v_p, ses_paid, 'ok'), '1');
  r := r || pg_temp.chk('C4', 'the request keeps the money as paid; no refund line; the wallet did not move', pg_temp.state(ses_paid) || ' / ' || pg_temp.nl('refund:' || ses_paid) || ' / ' || (pg_temp.wb(v_p) = t)::text, 'cancelled_by_student cancelled wallet_paid / 0 / true');
  r := r || pg_temp.chk('C5', 'the family is out exactly the price', (split_part(w0, '/', 1)::int - pg_temp.av(v_p))::text, '200');
  r := r || pg_temp.chk('C6', 'it is recorded, the tutor not yet paid', pg_temp.lc(ses_paid), 'family credit 200/' || share || ' paid=false excused=false');
  r := r || pg_temp.chk('C7', 'the family is told no refund and how to send proof; the tutor is told the share comes', pg_temp.nn(v_p, '%R200 is not refunded%support@tutorlage.com%', ses_paid) || ' ' || pg_temp.nn(v_t, '%Your share of R' || share || ' is added%', ses_paid), '1 1');
  r := r || pg_temp.chk('C8', 'a second cancel is refused', (pg_temp.cancel(v_p, ses_paid, 'ok') like 'ERR: Only an upcoming session can be cancelled')::text, 'true');
  select pay_due_at >= (select scheduled_start + interval '49 hours' from sessions where id = ses_paid) into strict t from late_cancellations where session_id = ses_paid;
  r := r || pg_temp.chk('C9', 'the share is due 48 hours after the lesson would have ended', t, 'true');
  n0 := pg_temp.av(v_t);
  r := r || pg_temp.chk('C10', 'the job pays nothing before it is due', public.late_cancel_pay_due()::text || ' / ' || (pg_temp.av(v_t) - n0), '0 / 0');
  r := r || pg_temp.chk('C11', 'the tutor sees it as coming money', pg_temp.run_as(v_t, $q$select concat_ws('/', x->>'rand', x->>'lessons') from (select public.my_pending_late_shares() as x) s$q$), share || '/1');
  j := pg_temp.run_as(a_fin, 'select public.wallet_totals()::text')::jsonb;
  r := r || pg_temp.chk('C12', 'the finance totals count it as money owed to tutors', concat_ws(' ', j ->> 'late_cancel_lessons', j ->> 'late_cancel_tutor_share_rand',
                        ((j ->> 'held_for_others_rand')::int = (j ->> 'total_rand')::int + (j ->> 'booked_tutor_share_rand')::int + share)::text), '1 ' || share || ' true');
  perform pg_temp.due(ses_paid);
  insert into platform_disputes (session_id, raised_by_id, reason, description, currency_code) values (ses_paid, v_t, 'other', 'a report kept open for the test', 'ZAR') returning id into k;
  r := r || pg_temp.chk('C13', 'an open problem report holds the payment', public.late_cancel_pay_due()::text, '0');
  delete from platform_disputes where id = k;
  r := r || pg_temp.chk('C14', 'once due and clear, the tutor is paid the share once', public.late_cancel_pay_due()::text || ' ' || public.late_cancel_pay_due()::text || ' / ' || (pg_temp.av(v_t) - n0) || ' / ' || pg_temp.nl('credit:' || ses_paid) || ' / ' || pg_temp.lc(ses_paid),
                        '1 0 / ' || share || ' / 1 / family credit 200/' || share || ' paid=true excused=false');
  r := r || pg_temp.chk('C15', 'the tutor is told', pg_temp.nn(v_t, '%R' || share || ' was added to your earnings%cancelled on the day%')::text, '1');
  r := r || pg_temp.chk('C16', 'nobody signed in may run the job', (pg_temp.run_as(v_t, 'select public.late_cancel_pay_due()::text') like 'ERR: permission denied%')::text || ' ' || (pg_temp.run_as(a_fin, 'select public.late_cancel_pay_due()::text') like 'ERR: permission denied%')::text, 'true true');
  r := r || pg_temp.chk('C17', 'the record table and the private functions are closed to the app',
                        (pg_temp.run_as(v_p, 'select count(*)::text from public.late_cancellations') like 'ERR: permission denied%')::text || ' '
                        || (pg_temp.run_as(v_p, format('select public.record_late_cancel(%L, %L, null, null)::text', ses_paid, 'family')) like 'ERR: permission denied%')::text || ' '
                        || (pg_temp.run_as(v_p, format('select public.late_cancel_rule_applies(%L)::text', ses_paid)) like 'ERR: permission denied%')::text, 'true true true');

  -- ---- who else ------------------------------------------------------------------------------------------------------------------------------------
  w0 := pg_temp.wb(v_p);
  ses := pg_temp.book(v_p, v_m, e_m, 5, v_t);
  perform pg_temp.today(ses);
  r := r || pg_temp.chk('D1', 'the tutor cancels today: full refund, no record', pg_temp.cancel(v_t, ses) || ' / ' || pg_temp.state(ses) || ' / ' || (pg_temp.wb(v_p) = w0)::text || ' / ' || pg_temp.lc(ses), '1 / cancelled_by_tutor cancelled wallet_refunded / true / none');
  ses := pg_temp.book(v_p, v_m, e_m, 6, v_t);
  perform pg_temp.today(ses);
  r := r || pg_temp.chk('D2', 'a stranger cannot cancel it, and learns nothing about it', (pg_temp.cancel(v_o, ses, 'ok') like 'ERR: Only the learner%')::text || ' ' || pg_temp.terms(v_o, ses), 'true none');
  r := r || pg_temp.chk('D3', 'the tutor gets no "would you lose money" answer either', pg_temp.terms(v_t, ses), 'none');
  r := r || pg_temp.chk('D4', 'signed out is refused', (pg_temp.run_as(null, format('select public.cancel_session(%L, null, true)::text', ses)) like 'ERR: permission denied%')::text, 'true');
  r := r || pg_temp.chk('D5', 'a learner under 18 cannot give up the parent''s money, even confirming', (pg_temp.cancel(v_m, ses, 'ok') like 'ERR: Cancelling on the day of the lesson gives no refund, so only the person who booked it%')::text || ' / ' || pg_temp.state(ses), 'true / scheduled accepted wallet_paid');
  r := r || pg_temp.chk('D6', 'the parent can', pg_temp.cancel(v_p, ses, 'ok') || ' / ' || pg_temp.state(ses), '1 / cancelled_by_student cancelled wallet_paid');
  ses_unpaid := ses;
  ses := pg_temp.book(v_a, v_a, e_a, 7, v_t);
  perform pg_temp.today(ses);
  r := r || pg_temp.chk('D7', 'an adult learner cancelling today is not refunded', pg_temp.cancel(v_a, ses, 'ok') || ' / ' || pg_temp.state(ses), '1 / cancelled_by_student cancelled wallet_paid');
  ses2 := ses;
  -- a request nobody accepted, for today: money back, as before
  insert into session_requests (student_id, enrollment_id, requested_by_profile_id, requested_start, duration_hours, status, payment_status, paystack_reference, min_sub_tier_id, tier_id, charged_amount, institution_id, currency_code)
  values (v_m, e_m, v_p, now() + interval '3 hours', 1, 'pending', 'initiated', 'sd_w_' || gen_random_uuid(), '1A', 1, 200, s1, 'ZAR') returning id into q1;
  w0 := pg_temp.wb(v_p);
  perform pg_temp.run_as(v_p, format('select public.send_request_wallet(%L)::text', q1));
  r := r || pg_temp.chk('D8', 'a request for today that no tutor accepted, cancelled today: the held price is back', pg_temp.run_as(v_p, format('select (select 1 from (select public.cancel_waiting_request(%L)) x)::text', q1)) || ' / ' || (pg_temp.wb(v_p) = w0)::text, '1 / true');
  -- a free lesson: nothing to keep
  ses := pg_temp.book(v_p, v_m, e_m, 8, v_t);
  update session_requests set payment_status = 'free' where resulting_session_id = ses;
  perform pg_temp.today(ses);
  t := pg_temp.wb(v_p);
  r := r || pg_temp.chk('D9', 'a free lesson cancelled today: cancelled, no money line, no record', pg_temp.cancel(v_p, ses) || ' / ' || pg_temp.state(ses) || ' / ' || (pg_temp.wb(v_p) = t)::text || ' / ' || pg_temp.lc(ses), '1 / cancelled_by_student cancelled free / true / none');

  -- ---- the serious event -----------------------------------------------------------------------------------------------------------------------------
  k := gen_random_uuid();
  r := r || pg_temp.chk('H1', 'only a finance admin may refund (support agent, the family, the tutor, signed out)',
        pg_temp.excuse(a_spt, ses_paid, k) || ' | ' || pg_temp.excuse(v_p, ses_paid, k) || ' | ' || pg_temp.excuse(v_t, ses_paid, k) || ' | ' || (pg_temp.excuse(null, ses_paid, k) like 'ERR: permission denied%')::text,
        'ERR: Finance admins only | ERR: Finance admins only | ERR: Finance admins only | true');
  r := r || pg_temp.chk('H2', 'what happened and a note are required', pg_temp.excuse(a_fin, ses_paid, k, 'flu') || ' | ' || (pg_temp.excuse(a_fin, ses_paid, k, 'death', 'ok') like 'ERR: A written note is needed%')::text, 'ERR: Choose what happened | true');
  w0 := pg_temp.wb(v_p); n0 := pg_temp.av(v_t);
  r := r || pg_temp.chk('H3', 'after the tutor was paid: the family gets R200 back and the share is taken back', pg_temp.excuse(a_fin, ses_paid, k), 'false/200/' || share || '/0');
  r := r || pg_temp.chk('H4', 'the money moved exactly so', (pg_temp.av(v_p) - split_part(w0, '/', 1)::int) || ' / ' || (pg_temp.av(v_t) - n0) || ' / ' || pg_temp.state(ses_paid) || ' / ' || pg_temp.lc(ses_paid),
        '200 / -' || share || ' / cancelled_by_student cancelled wallet_refunded / family credit 200/' || share || ' paid=true excused=true');
  r := r || pg_temp.chk('H5', 'the same click twice refunds once', pg_temp.excuse(a_fin, ses_paid, k) || ' / ' || pg_temp.nl('refund:' || ses_paid) || ' / ' || (pg_temp.av(v_p) - split_part(w0, '/', 1)::int), 'true/200/' || share || '/0 / 1 / 200');
  r := r || pg_temp.chk('H6', 'a second try with a new key is refused', pg_temp.excuse(a_fin, ses_paid, gen_random_uuid()), 'ERR: This lesson has already been refunded');
  r := r || pg_temp.chk('H7', 'one audit call, both told', (select count(*) from admin_audit_logs where target_entity_id = ses_paid and metadata ->> 'kind' = 'late_cancel_excused') || ' ' || pg_temp.nn(v_p, 'R200 for the lesson on %is back in your credit.', ses_paid) || ' ' || pg_temp.nn(v_t, '%taken back from your earnings.', ses_paid), '1 1 1');
  w0 := pg_temp.wb(v_p); n0 := pg_temp.av(v_t);
  r := r || pg_temp.chk('H8', 'before the tutor was paid: refunded, nothing to take back', pg_temp.excuse(a_fin, ses_unpaid, gen_random_uuid(), 'death'), 'false/200/0/0');
  perform pg_temp.due(ses_unpaid);
  r := r || pg_temp.chk('H9', 'and the job never pays it', public.late_cancel_pay_due()::text || ' / ' || (pg_temp.av(v_t) - n0) || ' / ' || (pg_temp.av(v_p) - split_part(w0, '/', 1)::int), '0 / 0 / 200');
  -- the tutor has already moved the money out
  perform pg_temp.due(ses2);
  perform public.late_cancel_pay_due();
  perform public.wallet_post(v_t, 'adjustment', -pg_temp.av(v_t), 0, 'sd-drain:' || v_t, null, 'test: moved out');
  r := r || pg_temp.chk('H10', 'a share the tutor no longer holds is not taken below zero: reported to the admin', pg_temp.excuse(a_sup, ses2, gen_random_uuid()) || ' / ' || pg_temp.av(v_t), 'false/200/0/' || share || ' / 0');
  ses3 := pg_temp.book(v_p, v_m, e_m, 9, v_t);
  perform pg_temp.today(ses3);
  w0 := pg_temp.wb(v_p);
  r := r || pg_temp.chk('H11', 'a lesson still booked (the family wrote instead of pressing cancel): cancelled and refunded', pg_temp.excuse(a_fin, ses3, gen_random_uuid()) || ' / ' || pg_temp.state(ses3) || ' / ' || (pg_temp.av(v_p) - split_part(w0, '/', 1)::int),
        'false/200/0/0 / cancelled_by_student cancelled wallet_refunded / 200');
  r := r || pg_temp.chk('H12', 'recorded as the admin''s, the tutor told no share is paid', split_part(pg_temp.lc(ses3), ' ', 1) || ' ' || pg_temp.nn(v_t, '%No share is paid for it.', ses3), 'excused_by_admin 1');
  ses3 := pg_temp.book(v_p, v_m, e_m, 10, v_t);
  update sessions set scheduled_start = now() - interval '3 hours', status = 'completed', completed_at = now() where id = ses3;
  r := r || pg_temp.chk('H13', 'a finished lesson uses the wallet screen''s refund, not this one', (pg_temp.excuse(a_fin, ses3, gen_random_uuid()) like 'ERR: Only a lesson cancelled on the day, or one still booked%')::text, 'true');
  r := r || pg_temp.chk('H14', 'the list for the admin: four lessons, all refunded, names and subject filled',
        pg_temp.run_as(a_fin, 'select count(*) || ''/'' || count(excused_at) || ''/'' || count(*) filter (where payer_name is not null and tutor_name is not null and subject = ''Zorology'') from public.admin_late_cancellations()'),
        '4/4/4');
  r := r || pg_temp.chk('H15', 'and nobody else reads it', pg_temp.run_as(v_p, 'select count(*)::text from public.admin_late_cancellations()'), 'ERR: Finance admins only');

  -- ---- a promo code ------------------------------------------------------------------------------------------------------------------------------------
  ses := pg_temp.book(v_k, v_km, e_km, 11, v_t);
  select tutor_payout_amount::int into share from sessions where id = ses;
  select wallet_hold_rand || '/' || promo_discount_rand into t from session_requests where resulting_session_id = ses;
  r := r || pg_temp.chk('P1', 'a code family books R200 at 10 per cent off', t, '180/20');
  perform pg_temp.today(ses);
  w0 := pg_temp.wb(v_k);
  perform pg_temp.cancel(v_k, ses, 'ok');
  r := r || pg_temp.chk('P2', 'cancelled today: R180 kept, the use stays used', (pg_temp.wb(v_k) = w0)::text || ' / ' || (select count(*) from promo_code_uses where profile_id = v_k and returned_at is null) || ' / ' || pg_temp.lc(ses),
        'true / 1 / family credit 180/' || share || ' paid=false excused=false');
  perform pg_temp.due(ses);
  n0 := pg_temp.av(v_t);
  r := r || pg_temp.chk('P3', 'the tutor gets the full-price share all the same', public.late_cancel_pay_due()::text || ' / ' || (pg_temp.av(v_t) - n0), '1 / ' || share);
  t := pg_temp.excuse(a_fin, ses, gen_random_uuid());
  r := r || pg_temp.chk('P4', 'refunded for a serious event: R180 back and the use comes back', t || ' / ' || (select count(*) from promo_code_uses where profile_id = v_k and returned_at is null) || ' / ' || (pg_temp.av(v_k) - split_part(w0, '/', 1)::int),
        'false/180/' || share || '/0 / 0 / 180');

  -- ---- a card payment (not in use; no Paystack call may be made for a late cancel) --------------------------------------------------------------------------
  insert into sessions (student_id, tutor_id, booked_by_profile_id, duration_hours, scheduled_start, hourly_rate_charged, platform_commission_pct, gross_amount, tutor_payout_amount, status, currency_code)
  values (v_m, v_t, v_p, 1, now() + interval '2 hours', 200, 30, 200, 140, 'scheduled', 'ZAR') returning id into ses_card;
  insert into session_requests (student_id, requested_by_profile_id, requested_start, paystack_reference, charged_amount, commission_amount, status, payment_status, resulting_session_id, tutor_id, charge_reference)
  values (v_m, v_p, now() + interval '2 hours', 'sd_card_' || gen_random_uuid(), 200, 60, 'accepted', 'paid', ses_card, v_t, 'sd_chg') returning id into q_card;
  select coalesce(max(id), 0) into n0 from net.http_request_queue;
  r := r || pg_temp.chk('K10', 'card: cancelled today, confirmed', pg_temp.terms(v_p, ses_card) || ' ' || pg_temp.cancel(v_p, ses_card, 'ok') || ' / ' || pg_temp.state(ses_card), 'true/true/200 1 / cancelled_by_student cancelled paid');
  r := r || pg_temp.chk('K11', 'no refund was asked of Paystack', (select count(*)::text from net.http_request_queue where id > n0 and url = 'https://api.paystack.co/refund'), '0');
  perform pg_temp.due(ses_card);
  n0 := pg_temp.av(v_t);
  r := r || pg_temp.chk('K12', 'the tutor is paid the card share', public.late_cancel_pay_due()::text || ' / ' || (pg_temp.av(v_t) - n0) || ' / ' || pg_temp.lc(ses_card), '1 / 140 / family card 200/140 paid=true excused=false');

  -- ---- closing an account on the day -----------------------------------------------------------------------------------------------------------------------
  ses := pg_temp.book(v_c1, v_c1, e_c1, 12, v_t);
  ses2 := pg_temp.book(v_c1, v_c1, e_c1, 13, v_t);
  perform pg_temp.today(ses, 150);
  w0 := pg_temp.wb(v_c1);
  t := pg_temp.run_as(v_c1, $q$select public.request_account_closure('CLOSE')::text$q$);
  r := r || pg_temp.chk('X1', 'a family closes its own account on a lesson day', (t like '{%"sessions_cancelled": 2%')::text, 'true');
  r := r || pg_temp.chk('X2', 'today''s lesson is kept; the later one refunded', pg_temp.state(ses) || ' | ' || pg_temp.state(ses2) || ' | ' || (pg_temp.av(v_c1) - split_part(w0, '/', 1)::int) || ' | ' || split_part(pg_temp.lc(ses), ' ', 1),
        'cancelled_by_student cancelled wallet_paid | cancelled_by_student cancelled wallet_refunded | 200 | account_closure');
  ses := pg_temp.book(v_c2, v_c2, e_c2, 14, v_t);
  perform pg_temp.today(ses, 180);
  t := pg_temp.run_as(a_sup, format($q$select public.admin_close_account(%L, 'terms_17_2', null, null, null, null, 'Broke the rules in a test')::text$q$, v_c2));
  r := r || pg_temp.chk('X3', 'an account Tutorlage closes: today''s lesson is refunded', (t like 'ERR%')::text || ' ' || pg_temp.state(ses) || ' ' || pg_temp.lc(ses), 'false cancelled_by_student cancelled wallet_refunded none');
  ses := pg_temp.book(v_c3, v_c3, e_c3, 15, v_t);
  perform pg_temp.today(ses, 210);
  t := pg_temp.run_as(a_sup, format($q$select public.admin_close_account(%L, 'person_request', 'Cora', now(), 'phone call back', 'REF-SD')::text$q$, v_c3));
  r := r || pg_temp.chk('X4', 'closed at the family''s request through support: today''s lesson is kept', (t like 'ERR%')::text || ' ' || pg_temp.state(ses) || ' ' || split_part(pg_temp.lc(ses), ' ', 1), 'false cancelled_by_student cancelled wallet_paid account_closure');
  ses := pg_temp.book(v_c4, v_c4, e_c4, 16, v_t2);
  perform pg_temp.today(ses, 120);
  w0 := pg_temp.wb(v_c4);
  t := pg_temp.run_as(v_t2, $q$select public.request_account_closure('CLOSE')::text$q$);
  r := r || pg_temp.chk('X5', 'a tutor closing on the day: the family is refunded in full', (t like 'ERR%')::text || ' ' || pg_temp.state(ses) || ' ' || (pg_temp.av(v_c4) - split_part(w0, '/', 1)::int) || ' ' || pg_temp.lc(ses), 'false cancelled_by_tutor cancelled wallet_refunded 200 none');
  r := r || pg_temp.chk('X6', 'the closing e-mail no longer promises a refund for every lesson',
        (select count(*)::text from account_closure_tasks where profile_id = v_c1 and kind = 'email' and payload ->> 'text' like '%except any lesson the family cancelled by closing on the day%'), '1');

  -- ---- the books ------------------------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('Z1', 'every wallet still equals its ledger', (public.wallet_check_balances() ->> 'mismatch_count'), '0');
  r := r || pg_temp.chk('Z2', 'no lesson was paid out twice or both refunded and paid to the tutor without a take-back',
        (select count(*)::text from late_cancellations l where l.tutor_paid_at is not null and l.excused_at is not null and l.tutor_reduced_rand + l.tutor_shortfall_rand <> l.tutor_share_rand::int), '0');
  -- switching the rule off
  ses := pg_temp.book(v_p, v_m, e_m, 17, v_t);
  perform pg_temp.today(ses, 100);
  delete from system_settings where setting_key = 'same_day_cancel_since_terms_version';
  r := r || pg_temp.chk('Z3', 'with the setting deleted the rule is off: today is refunded again', pg_temp.terms(v_p, ses) || ' ' || pg_temp.cancel(v_p, ses) || ' ' || pg_temp.state(ses), 'false/false/200 1 cancelled_by_student cancelled wallet_refunded');

  exception when others then
    r := r || 'UNEXPECTED ERROR FAIL: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'SAME DAY CANCEL TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
