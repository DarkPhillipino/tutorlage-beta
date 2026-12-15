-- ROLLED BACK ONLY. Test of migration 20261213100000_commission_in_cents.sql (PM line 128 F2). Run after every earlier file. The last line raises so everything is undone.
-- Never run bare on production. Made-up people only. Every line ends "ok" or "FAIL".
do $$
declare
  r text := ''; z uuid := '00000000-0000-0000-0000-000000000000'; adult text := (current_date - interval '40 years')::date::text;
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); tc uuid := gen_random_uuid(); fm uuid := gen_random_uuid();
  pa uuid := gen_random_uuid(); pb uuid := gen_random_uuid(); pc uuid := gen_random_uuid();
  e_a uuid; e_b uuid; e_c uuid;
  suf text := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6)); kmost text; kfull text;
  t text; j jsonb; q uuid; q_off uuid; s0 uuid; s1 uuid; s2 uuid; s3 uuid; s4 uuid; s5 uuid; s6 uuid; s7 uuid; v_n integer; v_x numeric; v_sum numeric; v_bad integer; i integer; k1 uuid := gen_random_uuid(); k2 uuid := gen_random_uuid();
  v_totals jsonb; v_wallet integer;
  nfail int; nlines int;
begin
  begin
  execute $mk$ create function pg_temp.chk(p_label text, p_got text, p_want text) returns text language sql as $f$
    select p_label || ': ' || case when p_got is not distinct from p_want then 'ok' else 'FAIL got ' || coalesce(p_got, 'null') || ' (want ' || coalesce(p_want, 'null') || ')' end || E'\n' $f$ $mk$;
  execute $mk$ create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
    declare v text;
    begin
      if p_u is null then perform set_config('request.jwt.claims', '', true); set local role anon;
      else perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated', 'iat', extract(epoch from now())::bigint)::text, true); set local role authenticated; end if;
      begin execute p_sql into v; reset role; return coalesce(v, 'null');
      exception when others then reset role; return 'ERR: ' || sqlerrm; end;
    end $f$ $mk$;
  execute $mk$ create function pg_temp.js(p_t text) returns jsonb language sql as $f$ select case when p_t like 'ERR%' or p_t in ('null', '') then null else p_t::jsonb end $f$ $mk$;
  execute $mk$ create function pg_temp.at_sa(p_days int, p_time text) returns timestamptz language sql as $f$
    select (((now() at time zone 'Africa/Johannesburg')::date + p_days) + p_time::time) at time zone 'Africa/Johannesburg' $f$ $mk$;
  execute $mk$ create function pg_temp.book(p_payer uuid, p_tutor uuid, p_enr uuid, p_start timestamptz, p_rand integer) returns uuid language sql as $f$
    select (pg_temp.js(pg_temp.run_as(p_payer, format('select public.confirm_page_booking(%L, %L, %L, %L, %L, 1, %L, %s)::text', p_payer, p_enr, p_tutor, '2C', p_start,
      'zzci_' || replace(gen_random_uuid()::text, '-', ''), p_rand))) ->> 'session_id')::uuid $f$ $mk$;
  -- finishing a lesson recalculates the made-up tutor's level (they have no hours), so it is put back to 2C for the next booking
  execute $mk$ create function pg_temp.done(p_s uuid, p_hours int) returns void language sql as $f$
    update public.sessions set scheduled_start = now() - make_interval(hours => p_hours), status = 'completed', completed_at = now() where id = p_s;
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C' where id = (select tutor_id from public.sessions where id = p_s) $f$ $mk$;
  execute $mk$ create function pg_temp.bal(p_u uuid) returns text language sql as $f$
    select coalesce((select w.available_rand || '/' || w.held_rand from public.wallets w where w.profile_id = p_u), '0/0') $f$ $mk$;
  execute $mk$ create function pg_temp.carry(p_u uuid) returns integer language sql as $f$
    select coalesce((select c.carry_cents from public.tutor_cents c where c.profile_id = p_u), 0) $f$ $mk$;
  -- everything the tutor holds, to the cent: wallet (available and held) plus what is carried
  execute $mk$ create function pg_temp.exact(p_u uuid) returns numeric language sql as $f$
    select round(coalesce((select w.available_rand + w.held_rand from public.wallets w where w.profile_id = p_u), 0) + pg_temp.carry(p_u)::numeric / 100, 2) $f$ $mk$;
  execute $mk$ create function pg_temp.ses(p_s uuid) returns text language sql as $f$
    select concat_ws('/', s.gross_amount, s.tutor_payout_amount, q.commission_amount, q.in_cents) from public.sessions s join public.session_requests q on q.resulting_session_id = s.id where s.id = p_s $f$ $mk$;
  execute $mk$ create function pg_temp.fee(p_s uuid) returns text language sql as $f$
    select coalesce((select concat_ws('/', f.amount_rand, coalesce(f.amount_exact::text, '-'), f.returned_rand, f.state) from public.tutor_code_fees f join public.session_requests q on q.id = f.request_id where q.resulting_session_id = p_s), 'none') $f$ $mk$;
  execute $mk$ create function pg_temp.refund(p_by uuid, p_s uuid, p_amount int, p_take boolean, p_key uuid) returns text language sql as $f$
    select pg_temp.run_as(p_by, format('select public.admin_refund_to_wallet(%L, %s, %L, %L, %L)::text', p_s, p_amount, 'zz problem reported', p_take, p_key)) $f$ $mk$;
  execute $mk$ create function pg_temp.sameday(p_payer uuid, p_s uuid) returns text language plpgsql as $f$
    begin
      update public.sessions set scheduled_start = now() + interval '2 hours' where id = p_s;
      return pg_temp.run_as(p_payer, format('select (select 1 from (select public.cancel_session(%L, null, true)) y)::text', p_s));
    end $f$ $mk$;

  -- people ------------------------------------------------------------------------------------------------------------------------------------------------
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select x.id, z, 'authenticated', 'authenticated', 'cents.' || x.id || '@example.invalid', jsonb_build_object('role', x.role, 'first_name', x.first, 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
    from (values (ta, 'tutor', 'Odette'), (tb, 'tutor', 'Bram'), (tc, 'tutor', 'Carl'), (pa, 'student', 'Ana'), (pb, 'student', 'Ben'), (pc, 'student', 'Cat')) x(id, role, first);
  update profiles set date_of_birth = adult::date where id in (ta, tb, tc, pa, pb, pc);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (fm, z, 'authenticated', 'authenticated', 'cents.fm.' || fm || '@example.invalid', jsonb_build_object('first_name', 'Fin', 'surname', 'Manager', 'date_of_birth', adult), '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values (fm, 'Fin', 'Manager', 'cents.fm.' || fm || '@example.invalid', '', 'finance_manager', true);
  update profiles set created_at = now() - interval '60 days', promo_code_id = null where id in (pa, pb, pc);
  update tutor_profiles set is_verified = true, current_tier_id = 2, current_sub_tier_id = '2C', credential_floor_sub_tier_id = null, institution_id = null where id in (ta, tb, tc);
  insert into tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on) select x, 'police_clearance', 'fixture/p-' || x, 'verified', (now() - interval '3 months')::date from unnest(array[ta, tb, tc]) x;
  perform pg_temp.seed_verified_mark(x, 'Zorology') from unnest(array[ta, tb, tc]) x;
  insert into tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status) select x, 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified' from unnest(array[ta, tb, tc]) x;
  insert into tutor_availability (tutor_id, day_of_week, start_time, end_time) select x, d, '06:00'::time, '21:00'::time from unnest(array[ta, tb, tc]) x, generate_series(0, 6) d;
  insert into tutor_public_profile (tutor_id, is_public) select x, true from unnest(array[ta, tb, tc]) x on conflict (tutor_id) do update set is_public = true, withdrawn_at = null;
  delete from policy_acceptances where profile_id in (ta, tb, tc);
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, method) select x, x, 'terms', v, 'signup_checkbox' from unnest(array[ta, tb, tc]) x, unnest(array['2026-11-28', '2026-12-04']) v;
  update system_settings set setting_value = '"2026-11-28"'::jsonb where setting_key = 'current_terms_version';
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, accepted_at, method) select x, x, 'terms', '2026-11-29', now() - interval '1 hour', 'reaccept_prompt' from unnest(array[pa, pb, pc]) x;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pa, 'Zorology', 'Grade 10') returning id into e_a;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pb, 'Zorology', 'Grade 10') returning id into e_b;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pc, 'Zorology', 'Grade 10') returning id into e_c;
  update system_settings set setting_value = 'true'::jsonb where setting_key in ('wallet_payments_enabled', 'tutor_codes_open');
  delete from system_settings where setting_key = 'travel_rate_rand_per_km';
  update sub_tier_definitions set max_allowed_rate = 280, commission_rate_pct = 19 where id = '2C';
  perform public.wallet_post(x, 'topup', 5000, 0, 'ci-top:' || x, null, 'test top-up') from unnest(array[pa, pb, pc]) x;
  r := r || E'(2C: price R280, our 19% = R53.20, the tutor R226.80)\n';

  -- A. OFF: every figure as before --------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('A1 the setting is off', (select setting_value::text from system_settings where setting_key = 'commission_in_cents_enabled'), 'false');
  s0 := pg_temp.book(pa, ta, e_a, pg_temp.at_sa(3, '08:00'), 280);
  r := r || pg_temp.chk('A2 booked: whole rand commission and share, not in cents', pg_temp.ses(s0), '280.00/227.00/53.00/f');
  perform pg_temp.done(s0, 30);
  r := r || pg_temp.chk('A3 credited as before: R227, nothing carried, no cents line', concat_ws(' ', pg_temp.bal(ta), pg_temp.carry(ta), (select count(*) from tutor_cents_ledger where profile_id = ta),
        (select body from notifications where profile_id = ta and type = 'wallet_session_credit' order by created_at desc limit 1)), '227/0 0 0 R227 for a completed session was added to your earnings.');
  r := r || pg_temp.chk('A4 the tutor''s exact screen has nothing to show', pg_temp.run_as(ta, 'select public.my_tutor_cents()::text'), 'null');
  t := pg_temp.run_as(ta, 'select public.my_discount_codes()::text');
  r := r || pg_temp.chk('A5 the code sum is as before', concat_ws(' ', pg_temp.js(t) ->> 'share_rand', pg_temp.js(pg_temp.run_as(ta, 'select public.tutor_code_preview(90)::text')) ->> 'you_pay'), '227 25');
  -- a request made while off, waiting
  q_off := pg_temp.run_as(pc, format('insert into public.session_requests (student_id, requested_by_profile_id, requested_tutor_id, enrollment_id, requested_start, duration_hours, paystack_reference, min_sub_tier_id, in_cents) values (%L, %L, %L, %L, %L, 1, %L, ''2C'', true) returning id::text', pc, pc, tb, e_c, pg_temp.at_sa(4, '08:00'), 'zzci_' || replace(gen_random_uuid()::text, '-', '')))::uuid;
  r := r || pg_temp.chk('A6 nobody using the app can ask for cents', (select in_cents::text from session_requests where id = q_off), 'false');
  t := pg_temp.run_as(pc, format('select public.send_request_wallet(%L)::text', q_off));
  r := r || pg_temp.chk('A7 what the tutor is shown for it: no exact figure', pg_temp.run_as(tb, format('select coalesce(exact_share::text, ''none'') from public.available_requests_for_tutor() where id = %L', q_off)), 'none');

  -- B. ON: the share to the cent, carried beside the whole-rand wallet ---------------------------------------------------------------------------------------
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'commission_in_cents_enabled';
  t := pg_temp.run_as(tb, format('select public.accept_session_request(%L)::text', q_off));
  perform public.claim_session_request(q_off, tb);
  r := r || pg_temp.chk('B1 a request made while off keeps whole rand when accepted after', (select pg_temp.ses(resulting_session_id) from session_requests where id = q_off), '280.00/227.00/53.00/f');
  q := pg_temp.run_as(pc, format('insert into public.session_requests (student_id, requested_by_profile_id, requested_tutor_id, enrollment_id, requested_start, duration_hours, paystack_reference, min_sub_tier_id) values (%L, %L, %L, %L, %L, 1, %L, ''2C'') returning id::text', pc, pc, tb, e_c, pg_temp.at_sa(4, '10:00'), 'zzci_' || replace(gen_random_uuid()::text, '-', '')))::uuid;
  t := pg_temp.run_as(pc, format('select public.send_request_wallet(%L)::text', q));
  r := r || pg_temp.chk('B2 before accepting, the tutor sees the exact share', pg_temp.run_as(tb, format('select exact_share::text from public.available_requests_for_tutor() where id = %L', q)), '226.8');
  t := pg_temp.run_as(pc, format('update public.session_requests set in_cents = false where id = %L returning in_cents::text', q));
  r := r || pg_temp.chk('B3 nobody using the app can change it afterwards', (select in_cents::text from session_requests where id = q), 'true');
  s1 := pg_temp.book(pa, ta, e_a, pg_temp.at_sa(5, '08:00'), 280);
  r := r || pg_temp.chk('B4 booked: commission R53.20, share R226.80; the family pays the same whole rand', concat_ws(' ', pg_temp.ses(s1), pg_temp.bal(pa)), '280.00/226.80/53.20/t 4440/0');
  perform pg_temp.done(s1, 28);
  r := r || pg_temp.chk('B5 first lesson: R226 to the wallet, 80c carried', concat_ws(' ', pg_temp.bal(ta), pg_temp.carry(ta), pg_temp.exact(ta)), '453/0 80 453.80');
  r := r || pg_temp.chk('B6 the notice says the exact share and the carried cents', (select count(*)::text from notifications where profile_id = ta and type = 'wallet_session_credit' and body = 'R226.80 for a completed session was added to your earnings. Cents carried to next time: 80c.'), '1');
  update sessions set status = 'scheduled' where id = s1;
  update sessions set status = 'completed' where id = s1;
  r := r || pg_temp.chk('B7 completing it again pays nothing more', concat_ws(' ', pg_temp.exact(ta), (select count(*) from tutor_cents_ledger where session_id = s1)), '453.80 1');
  update tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C' where id = ta;
  s2 := pg_temp.book(pa, ta, e_a, pg_temp.at_sa(5, '10:00'), 280);
  perform pg_temp.done(s2, 26);
  r := r || pg_temp.chk('B8 second lesson: the carry completes a rand: R227 more, 60c carried', concat_ws(' ', pg_temp.bal(ta), pg_temp.carry(ta), pg_temp.exact(ta)), '680/0 60 680.60');
  j := pg_temp.js(pg_temp.run_as(ta, 'select public.my_tutor_cents()::text'));
  r := r || pg_temp.chk('B9 the tutor reads each lesson''s exact share and the carry', concat_ws(' ', j ->> 'carry_cents', jsonb_array_length(j -> 'lines'), j -> 'lines' -> 0 ->> 'amount', j -> 'lines' -> 0 ->> 'wallet_rand', j -> 'lines' -> 0 ->> 'carry_after', (j -> 'lines' -> 0 ->> 'lesson_start' is not null)), '60 2 226.80 227 60 t');
  r := r || pg_temp.chk('B10 another tutor sees only their own', pg_temp.run_as(tc, 'select public.my_tutor_cents()::text'), 'null');
  t := pg_temp.run_as(ta, 'select public.my_discount_codes()::text');
  j := pg_temp.js(pg_temp.run_as(ta, 'select public.tutor_code_preview(90)::text'));
  r := r || pg_temp.chk('B11 the code sum is to the cent: share R226.80; 90% off costs R25.20, R26 held', concat_ws(' ', pg_temp.js(t) ->> 'share_rand', j ->> 'you_pay', j ->> 'you_hold', j ->> 'you_receive'), '226.8 25.2 26 0');

  -- C. refunds take the exact share back ------------------------------------------------------------------------------------------------------------------
  j := pg_temp.js(pg_temp.refund(fm, s1, 140, true, k1));
  r := r || pg_temp.chk('C1 half refunded, taken back from the tutor: exactly R113.40 (R114 from the wallet, 60c comes back to the carry)', concat_ws(' ', j ->> 'tutor_reduced_rand', pg_temp.bal(ta), pg_temp.carry(ta), pg_temp.exact(ta)), '113.4 567/0 20 567.20');
  j := pg_temp.js(pg_temp.refund(fm, s1, 140, true, k1));
  r := r || pg_temp.chk('C2 the same click again: nothing more', concat_ws(' ', j ->> 'already', pg_temp.exact(ta)), 'true 567.20');
  j := pg_temp.js(pg_temp.refund(fm, s1, 140, true, k2));
  r := r || pg_temp.chk('C3 the rest: the other R113.40, so the whole share and not a cent more', concat_ws(' ', j ->> 'tutor_reduced_rand', pg_temp.exact(ta), (select -sum(amount) from tutor_cents_ledger where session_id = s1 and kind = 'refund_reversal')), '113.4 453.80 226.80');
  r := r || pg_temp.chk('C4 the finance list shows the exact share and what was taken back', pg_temp.run_as(fm, format('select concat_ws(''/'', price_rand, refunded_rand, tutor_share_rand, tutor_credited, tutor_reduced_rand) from public.admin_wallet_sessions(%L) where session_id = %L', pa, s1)), '280/280/226.8/t/226.8');
  -- the wallet cannot cover it
  t := pg_temp.exact(ta)::text;
  perform public.wallet_post(ta, 'adjustment', -(select available_rand from wallets where profile_id = ta), 0, 'ci-empty:' || ta, null, 'test');
  j := pg_temp.js(pg_temp.refund(fm, s2, 280, true, gen_random_uuid()));
  r := r || pg_temp.chk('C5 an empty wallet: the family is refunded, the shortfall is exact, the carry is untouched', concat_ws(' ', j ->> 'refunded_rand', j ->> 'tutor_reduced_rand', j ->> 'tutor_shortfall_rand', pg_temp.bal(ta), pg_temp.carry(ta)), '280 0 226.8 0/0 80');
  perform public.wallet_post(ta, 'topup', 1000, 0, 'ci-ta:' || ta, null, 'test');

  -- D. cancelled on the day: paid to the cent, taken back to the cent --------------------------------------------------------------------------------------
  s3 := pg_temp.book(pa, ta, e_a, pg_temp.at_sa(6, '08:00'), 280);
  t := pg_temp.sameday(pa, s3);
  r := r || pg_temp.chk('D1 the notice names the exact share', (select (body like '%Your share of R226.80 is added to your earnings%')::text from notifications where profile_id = ta and related_session_id = s3 and type = 'session_cancelled'), 'true');
  r := r || pg_temp.chk('D2 the tutor''s waiting amount is exact', (pg_temp.js(pg_temp.run_as(ta, 'select public.my_pending_late_shares()::text')) ->> 'rand'), '226.8');
  update late_cancellations set pay_due_at = now() - interval '1 minute' where session_id = s3;
  v_x := pg_temp.exact(ta);
  perform public.late_cancel_pay_due();
  r := r || pg_temp.chk('D3 paid exactly R226.80', concat_ws(' ', pg_temp.exact(ta) - v_x, (select tutor_paid_at is not null from late_cancellations where session_id = s3)), '226.80 t');
  t := pg_temp.run_as(fm, format('select public.admin_excuse_late_cancel(%L, ''death'', ''Proof seen by e-mail'', %L)::text', s3, gen_random_uuid()));
  r := r || pg_temp.chk('D4 excused afterwards: exactly R226.80 taken back', concat_ws(' ', pg_temp.js(t) ->> 'tutor_reduced_rand', pg_temp.exact(ta) - v_x,
        (select tutor_reduced_rand from late_cancellations where session_id = s3)), '226.8 0.00 226.8');
  r := r || pg_temp.chk('D5 the finance list of same-day cancellations shows it', pg_temp.run_as(fm, format('select concat_ws(''/'', tutor_share_rand, tutor_reduced_rand, tutor_shortfall_rand) from public.admin_late_cancellations() where session_id = %L', s3)), '226.80/226.8/0');

  -- E. a tutor's own code: the next whole rand is held, the change comes back through the carry ----------------------------------------------------------
  perform public.wallet_post(tc, 'topup', 500, 0, 'ci-tc:' || tc, null, 'test');
  kmost := 'ZZM' || suf; kfull := 'ZZF' || suf;
  t := pg_temp.run_as(tc, format('select public.create_discount_code(%L, 90, 10)::text', kmost));
  t := pg_temp.run_as(pb, format('select public.join_tutor_code(%L, null)::text', kmost));
  r := r || pg_temp.chk('E1 before booking, the family is told the tutor can cover it', (pg_temp.js(pg_temp.run_as(pb, format('select public.my_lesson_discount(%L, 280)::text', tc))) ->> 'tutor_covered'), 'true');
  s4 := pg_temp.book(pb, tc, e_b, pg_temp.at_sa(3, '12:00'), 28);
  r := r || pg_temp.chk('E2 booked at 90%: R26 held and taken, 80c back to the carry: exactly R25.20', concat_ws(' ', pg_temp.ses(s4), pg_temp.fee(s4), pg_temp.bal(tc), pg_temp.carry(tc), pg_temp.exact(tc)),
        '28.00/0.00/53.20/t 26/25.20/0/charged 474/0 80 474.80');
  perform pg_temp.done(s4, 24);
  j := pg_temp.js(pg_temp.refund(fm, s4, 14, false, gen_random_uuid()));
  r := r || pg_temp.chk('E3 half refunded: half the exact fee back', concat_ws(' ', j ->> 'tutor_fee_returned_rand', pg_temp.fee(s4), pg_temp.exact(tc)), '12.6 26/25.20/12.6/charged 487.40');
  j := pg_temp.js(pg_temp.refund(fm, s4, 14, false, gen_random_uuid()));
  r := r || pg_temp.chk('E4 the rest: the whole fee, never more', concat_ws(' ', j ->> 'tutor_fee_returned_rand', pg_temp.fee(s4), pg_temp.exact(tc)), '12.6 26/25.20/25.2/returned 500.00');
  s5 := pg_temp.book(pb, tc, e_b, pg_temp.at_sa(4, '12:00'), 28);
  t := pg_temp.run_as(tc, format('select public.cancel_session(%L, null)::text', s5));
  r := r || pg_temp.chk('E5 cancelled by the tutor: exactly the fee back', concat_ws(' ', pg_temp.fee(s5), pg_temp.exact(tc)), '26/25.20/25.2/returned 500.00');
  -- held, never charged
  q := pg_temp.run_as(pb, format('insert into public.session_requests (student_id, requested_by_profile_id, requested_tutor_id, enrollment_id, requested_start, duration_hours, paystack_reference, min_sub_tier_id) values (%L, %L, %L, %L, %L, 1, %L, ''2C'') returning id::text', pb, pb, tc, e_b, pg_temp.at_sa(5, '12:00'), 'zzci_' || replace(gen_random_uuid()::text, '-', '')))::uuid;
  t := pg_temp.run_as(pb, format('select public.send_request_wallet(%L)::text', q));
  t := concat_ws(' ', pg_temp.bal(tc), (select concat_ws('/', amount_rand, amount_exact, state) from tutor_code_fees where request_id = q));
  perform pg_temp.run_as(tc, format('select public.decline_session_request(%L)::text', q));
  r := r || pg_temp.chk('E6 held R26 for a waiting request; declined: all R26 released, nothing carried changed', concat_ws(' | ', t, pg_temp.bal(tc), pg_temp.exact(tc), (select state from tutor_code_fees where request_id = q)),
        '474/26 26/25.20/held | 500/0 | 500.00 | released');
  -- a lesson the family pays nothing for, and the finance button
  t := pg_temp.run_as(tc, format('select public.create_discount_code(%L, 100, 10)::text', kfull));
  update tutor_discount_joins set percent_off = 100 where family_id = pb and tutor_id = tc;
  s6 := pg_temp.book(pb, tc, e_b, pg_temp.at_sa(6, '12:00'), 0);
  perform pg_temp.done(s6, 20);
  r := r || pg_temp.chk('E7 free to the family: the fee is exactly R53.20, no share', concat_ws(' ', pg_temp.fee(s6), pg_temp.exact(tc)), '54/53.20/0/charged 446.80');
  k1 := gen_random_uuid();
  j := pg_temp.js(pg_temp.run_as(fm, format('select public.admin_return_code_fee(%L, %L, %L)::text', s6, 'zz the tutor was not at fault', k1)));
  t := pg_temp.js(pg_temp.run_as(fm, format('select public.admin_return_code_fee(%L, %L, %L)::text', s6, 'zz the tutor was not at fault', k1))) ->> 'already';
  r := r || pg_temp.chk('E8 finance returns exactly R53.20, once', concat_ws(' ', j ->> 'returned_rand', t, pg_temp.fee(s6), pg_temp.exact(tc)), '53.2 true 54/53.20/53.2/returned 500.00');

  -- F. the card path -----------------------------------------------------------------------------------------------------------------------------------------
  insert into session_requests (student_id, enrollment_id, requested_by_profile_id, requested_start, duration_hours, status, payment_status, paystack_reference, min_sub_tier_id, tier_id, charged_amount, requested_tutor_id, currency_code)
  values (pa, e_a, pa, pg_temp.at_sa(8, '08:00'), 1, 'pending', 'paid', 'zzci_card_' || gen_random_uuid(), '2C', 2, 280, ta, 'ZAR') returning id into q;
  perform public.claim_session_request(q, ta);
  select resulting_session_id into s7 from session_requests where id = q;
  r := r || pg_temp.chk('F1 a card request in cents: commission R53.20', pg_temp.ses(s7), '280.00/226.80/53.20/t');
  v_x := pg_temp.exact(ta);
  perform pg_temp.done(s7, 18);
  r := r || pg_temp.chk('F2 credited exactly R226.80 (before, a card share with cents could not be credited)', concat_ws(' ', pg_temp.exact(ta) - v_x, public.wallet_credit_card_session(s7)), '226.80 0');

  -- G. the check, the totals, and what a tutor cannot do ------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('G1 balances and carried cents add up', concat_ws(' ', public.wallet_check_balances() ->> 'mismatch_count', public.wallet_check_balances() ->> 'cents_mismatch_count'), '0 0');
  v_totals := public.wallet_booking_totals(jsonb_build_object('total_rand', 1000));
  r := r || pg_temp.chk('G2 the money held for others includes every carried cent', ((v_totals ->> 'held_for_others_rand')::numeric - 1000 - (v_totals ->> 'booked_tutor_share_rand')::numeric - (v_totals ->> 'late_cancel_tutor_share_rand')::numeric
        - coalesce((select sum(amount_rand) from lesson_travel where paid_at is null and returned_at is null), 0) = (v_totals ->> 'tutor_carry_rand')::numeric and (v_totals ->> 'tutor_carry_rand')::numeric = (select sum(carry_cents) from tutor_cents)::numeric / 100)::text, 'true');
  r := r || pg_temp.chk('G3 the app cannot read or write the tables, or post cents', concat_ws(' | ',
        left(pg_temp.run_as(ta, 'select count(*)::text from public.tutor_cents'), 22), left(pg_temp.run_as(ta, 'select count(*)::text from public.tutor_cents_ledger'), 22),
        left(pg_temp.run_as(ta, format('select public.tutor_cents_post(%L, ''refund'', 100, ''zz'')::text', ta)), 22), left(pg_temp.run_as(null, 'select public.my_tutor_cents()::text'), 22)),
        'ERR: permission denied | ERR: permission denied | ERR: permission denied | ERR: permission denied');
  begin update tutor_cents set carry_cents = 5 where profile_id = ta; t := 'changed'; exception when others then t := 'refused'; end;
  begin update tutor_cents_ledger set amount = amount + 1 where profile_id = ta; t := t || ' changed'; exception when others then t := t || ' refused'; end;
  begin delete from tutor_cents_ledger where profile_id = ta; t := t || ' deleted'; exception when others then t := t || ' refused'; end;
  begin insert into tutor_cents_ledger (profile_id, kind, amount, whole_rand, carry_before, carry_after, idempotency_key) values (ta, 'refund', 0.50, 0, 10, 70, 'zz-bad'); t := t || ' added'; exception when others then t := t || ' refused'; end;
  r := r || pg_temp.chk('G4 even the owner cannot change the carry or a line, delete one, or add one that does not add up', t, 'refused refused refused refused');
  begin perform public.tutor_cents_post(ta, 'refund', 1.005, 'zz-three'); t := 'posted'; exception when others then t := 'refused'; end;
  begin perform public.tutor_cents_post(ta, 'refund_reversal', 1, 'zz-sign'); t := t || ' posted'; exception when others then t := t || ' refused'; end;
  v_n := public.tutor_cents_post(ta, 'refund', 0.07, 'zz-once');
  v_x := pg_temp.exact(ta);
  v_n := public.tutor_cents_post(ta, 'refund', 0.07, 'zz-once');
  begin perform public.tutor_cents_post(ta, 'refund', 0.08, 'zz-once'); t := t || ' posted'; exception when others then t := t || ' refused'; end;
  r := r || pg_temp.chk('G5 only amounts to the cent with the right sign; the same key changes nothing; a reused key is refused', concat_ws(' ', t, (pg_temp.exact(ta) = v_x)), 'refused refused refused t');

  -- H. every whole rand R50 to R1200 at 2C's 19%: wallet plus carry is always the exact sum -----------------------------------------------------------------
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values (gen_random_uuid(), z, 'authenticated', 'authenticated', 'cents.sweep.' || suf || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Sweep', 'date_of_birth', adult), '{}') returning id into q;
  v_sum := 0; v_bad := 0;
  for i in 50..1200 loop
    v_x := i - round(i * 19.0 / 100, 2);
    perform public.tutor_cents_post(q, 'session_credit', v_x, 'sweep:' || q || ':' || i);
    v_sum := v_sum + v_x;
    if pg_temp.exact(q) <> v_sum then v_bad := v_bad + 1; end if;
    if i % 7 = 0 then
      perform public.tutor_cents_post(q, 'refund_reversal', -round(v_x / 3, 2), 'sweepback:' || q || ':' || i);
      v_sum := v_sum - round(v_x / 3, 2);
      if pg_temp.exact(q) <> v_sum then v_bad := v_bad + 1; end if;
    end if;
  end loop;
  r := r || pg_temp.chk('H1 1151 shares and 164 takings: wallet plus carry equals the exact sum after every one', concat_ws(' ', v_bad, pg_temp.exact(q) = v_sum, pg_temp.carry(q) between 0 and 99), '0 t t');
  r := r || pg_temp.chk('H2 the lines add up to the same, and the check agrees', concat_ws(' ', (select sum(amount) from tutor_cents_ledger where profile_id = q) = v_sum, public.wallet_check_balances() ->> 'mismatch_count'), 't 0');

  -- I. closing an account rounds the carry up to R1 --------------------------------------------------------------------------------------------------------
  v_wallet := coalesce((select available_rand from wallets where profile_id = tb), 0);
  s7 := pg_temp.book(pa, tb, e_a, pg_temp.at_sa(9, '08:00'), 280);
  perform pg_temp.done(s7, 16);
  v_x := pg_temp.exact(tb);
  r := r || pg_temp.chk('I1 before closing: 80c carried', concat_ws(' ', pg_temp.carry(tb), (select available_rand from wallets where profile_id = tb) - v_wallet), '80 226');
  j := pg_temp.js(pg_temp.run_as(tb, 'select public.preview_account_closure()::text'));
  r := r || pg_temp.chk('I2 the closing screen counts the rounded-up rand', concat_ws(' ', (j -> 'accounts' -> 0 ->> 'payout_owed')::numeric >= ceil(v_x), (j -> 'accounts' -> 0 -> 'wallet' ->> 'available_rand')::int = ceil(v_x)::int), 't t');
  t := pg_temp.run_as(tb, 'select public.request_account_closure(''CLOSE'')::text');
  r := r || pg_temp.chk('I3 closed: R1 added, nothing carried, one line says so', concat_ws(' ', t not like 'ERR%', pg_temp.carry(tb), pg_temp.exact(tb) - v_x,
        (select concat_ws('/', kind, amount, whole_rand) from tutor_cents_ledger where profile_id = tb order by seq desc limit 1)), 't 0 0.20 closing_round_up/0.20/1');
  perform public.tutor_cents_post(tb, 'refund', 3.30, 'zz-after-close');
  r := r || pg_temp.chk('I4 money arriving after closing is rounded up at once', concat_ws(' ', pg_temp.carry(tb), public.wallet_check_balances() ->> 'mismatch_count'), '0 0');

  -- J. switched off again: a lesson booked in cents keeps its figures, a new one is whole ---------------------------------------------------------------
  update tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C' where id = ta;
  t := pg_temp.run_as(pa, format('select public.confirm_page_booking(%L, %L, %L, %L, %L, 1, %L, %s)::text', pa, e_a, ta, '2C', pg_temp.at_sa(10, '08:00'), 'zzci_' || replace(gen_random_uuid()::text, '-', ''), 280));
  s1 := (pg_temp.js(t) ->> 'session_id')::uuid;
  r := r || pg_temp.chk('J0 booked', coalesce(case when s1 is null then t end, 'booked'), 'booked');
  update system_settings set setting_value = 'false'::jsonb where setting_key = 'commission_in_cents_enabled';
  s2 := pg_temp.book(pa, ta, e_a, pg_temp.at_sa(10, '10:00'), 280);
  v_x := pg_temp.exact(ta);
  perform pg_temp.done(s1, 14);
  perform pg_temp.done(s2, 12);
  r := r || pg_temp.chk('J1 the cents lesson pays R226.80, the new one R227', concat_ws(' ', pg_temp.ses(s1), pg_temp.ses(s2), pg_temp.exact(ta) - v_x), '280.00/226.80/53.20/t 280.00/227.00/53.00/f 453.80');

  -- K. closed doors -------------------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('K1 the helpers are closed to the app; the lists kept their rights', concat_ws(' ',
        has_function_privilege('authenticated', 'public.tutor_cents_round_up(uuid)', 'execute'), has_function_privilege('authenticated', 'public.request_commission_rand(uuid,integer,numeric,integer)', 'execute'),
        has_function_privilege('authenticated', 'public.tutor_fee_refund_share(uuid,integer,integer,uuid)', 'execute'), has_function_privilege('anon', 'public.admin_wallet_sessions(uuid)', 'execute'),
        has_function_privilege('anon', 'public.available_requests_for_tutor()', 'execute'), has_function_privilege('anon', 'public.admin_late_cancellations()', 'execute'),
        has_function_privilege('authenticated', 'public.admin_wallet_sessions(uuid)', 'execute'), has_function_privilege('authenticated', 'public.available_requests_for_tutor()', 'execute'),
        has_function_privilege('authenticated', 'public.admin_late_cancellations()', 'execute'), has_function_privilege('authenticated', 'public.my_tutor_cents()', 'execute')), 'f f f f f f t t t t');
  exception when others then r := r || 'UNEXPECTED: FAIL ' || sqlstate || ' ' || sqlerrm || E'\n';
  end;
  select count(*) into nfail from regexp_matches(r, ': FAIL|FAIL ', 'g');
  select count(*) into nlines from regexp_matches(r, E': (ok|FAIL)', 'g');
  raise exception E'COMMISSION IN CENTS TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
