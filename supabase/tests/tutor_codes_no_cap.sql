-- ROLLED BACK ONLY. Test of migration 20261210150000_tutor_codes_no_cap.sql (PM line 127). Run after every earlier file. The last line raises so everything is undone.
-- Never run bare on production. Made-up people only. Every line ends "ok" or "FAIL".
do $$
declare
  r text := ''; z uuid := '00000000-0000-0000-0000-000000000000'; adult text := (current_date - interval '40 years')::date::text;
  ta uuid := gen_random_uuid(); fm uuid := gen_random_uuid();
  pa uuid := gen_random_uuid(); pb uuid := gen_random_uuid(); pc uuid := gen_random_uuid(); pd uuid := gen_random_uuid(); pe uuid := gen_random_uuid(); pf uuid := gen_random_uuid();
  e_a uuid; e_b uuid; e_c uuid; e_d uuid; e_e uuid; e_f uuid;
  suf text := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6)); kfull text; kmost text; ksome text;
  t text; j jsonb; s uuid; s2 uuid; q uuid; v_price int := 280; v_pct numeric; v_comm int; v_share int; n int; h0 numeric; w4 timestamptz[]; v_since timestamptz := clock_timestamp();
  nfail int; nlines int;
begin
  begin
  execute $mk$ create function pg_temp.chk(p_label text, p_got text, p_want text) returns text language sql as $f$
    select p_label || ': ' || case when p_got is not distinct from p_want then 'ok' else 'FAIL got ' || coalesce(p_got, 'null') || ' (want ' || coalesce(p_want, 'null') || ')' end || E'\n' $f$ $mk$;
  execute $mk$ create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
    declare v text;
    begin
      if p_u is null then perform set_config('request.jwt.claims', '', true); set local role anon;
      else perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true); set local role authenticated; end if;
      begin execute p_sql into v; reset role; return coalesce(v, 'null');
      exception when others then reset role; return 'ERR: ' || sqlerrm; end;
    end $f$ $mk$;
  execute $mk$ create function pg_temp.js(p_t text) returns jsonb language sql as $f$ select case when p_t like 'ERR%' or p_t in ('null', '') then null else p_t::jsonb end $f$ $mk$;
  execute $mk$ create function pg_temp.at_sa(p_days int, p_time text) returns timestamptz language sql as $f$
    select (((now() at time zone 'Africa/Johannesburg')::date + p_days) + p_time::time) at time zone 'Africa/Johannesburg' $f$ $mk$;
  execute $mk$ create function pg_temp.book(p_payer uuid, p_tutor uuid, p_enr uuid, p_start timestamptz, p_rand integer) returns text language sql as $f$
    select pg_temp.run_as(p_payer, format('select public.confirm_page_booking(%L, %L, %L, %L, %L, 1, %L, %s)::text', p_payer, p_enr, p_tutor, '2C', p_start,
      'zznc_' || replace(gen_random_uuid()::text, '-', ''), p_rand)) $f$ $mk$;
  execute $mk$ create function pg_temp.join_(p_u uuid, p_code text) returns text language plpgsql as $f$
    declare j jsonb := pg_temp.js(pg_temp.run_as(p_u, format('select public.join_tutor_code(%L, null)::text', p_code)));
    begin return concat_ws('/', j ->> 'joined', j ->> 'reason', j ->> 'percent', j ->> 'lessons'); end $f$ $mk$;
  execute $mk$ create function pg_temp.ask(p_payer uuid, p_tutor uuid, p_enr uuid, p_start timestamptz) returns uuid language sql as $f$
    select pg_temp.run_as(p_payer, format('insert into public.session_requests (student_id, requested_by_profile_id, requested_tutor_id, enrollment_id, requested_start, duration_hours, paystack_reference, min_sub_tier_id) values (%L, %L, %L, %L, %L, 1, %L, ''2C'') returning id::text',
      p_payer, p_payer, p_tutor, p_enr, p_start, 'zzncq_' || replace(gen_random_uuid()::text, '-', '')))::uuid $f$ $mk$;
  -- a lesson's money: paid by the family / to the tutor / the tutor's own discount
  execute $mk$ create function pg_temp.money(p_s uuid) returns text language sql as $f$
    select concat_ws('/', gross_amount::int, tutor_payout_amount::int, promo_discount_rand, tutor_discount_rand) from public.sessions where id = p_s $f$ $mk$;
  -- the tutor's fee for a lesson: amount and state
  execute $mk$ create function pg_temp.fee(p_s uuid) returns text language sql as $f$
    select coalesce((select f.amount_rand || '/' || f.state from public.tutor_code_fees f join public.session_requests q on q.id = f.request_id where q.resulting_session_id = p_s), 'none') $f$ $mk$;
  execute $mk$ create function pg_temp.bal(p_u uuid) returns text language sql as $f$
    select coalesce((select w.available_rand || '/' || w.held_rand from public.wallets w where w.profile_id = p_u), '0/0') $f$ $mk$;
  execute $mk$ create function pg_temp.uses(p_family uuid) returns text language sql as $f$
    select count(*) filter (where u.returned_at is null) || ' used, ' || count(*) filter (where u.returned_at is not null) || ' returned'
      from public.tutor_discount_uses u join public.tutor_discount_joins j on j.id = u.join_id where j.family_id = p_family $f$ $mk$;

  -- people ------------------------------------------------------------------------------------------------------------------------------------------------
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select x.id, z, 'authenticated', 'authenticated', 'nocap.' || x.id || '@example.invalid', jsonb_build_object('role', x.role, 'first_name', x.first, 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
    from (values (ta, 'tutor', 'Odette'), (pa, 'student', 'Ana'), (pb, 'student', 'Ben'), (pc, 'student', 'Cat'), (pd, 'student', 'Dan'), (pe, 'student', 'Eve'), (pf, 'student', 'Fay')) x(id, role, first);
  update profiles set date_of_birth = adult::date where id in (ta, pa, pb, pc, pd, pe, pf);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (fm, z, 'authenticated', 'authenticated', 'nocap.fm.' || fm || '@example.invalid', jsonb_build_object('first_name', 'Fin', 'surname', 'Manager', 'date_of_birth', adult), '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values (fm, 'Fin', 'Manager', 'nocap.fm.' || fm || '@example.invalid', '', 'finance_manager', true);
  update profiles set created_at = now() - interval '60 days', promo_code_id = null where id in (pa, pb, pc, pd, pe, pf);
  update tutor_profiles set is_verified = true, current_tier_id = 2, current_sub_tier_id = '2C', credential_floor_sub_tier_id = null, institution_id = null where id = ta;
  insert into tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on) values (ta, 'police_clearance', 'fixture/p-' || ta, 'verified', (now() - interval '3 months')::date);
  perform pg_temp.seed_verified_mark(ta, 'Zorology');
  insert into tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status) values (ta, 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified');
  insert into tutor_availability (tutor_id, day_of_week, start_time, end_time) select ta, d, '06:00'::time, '21:00'::time from generate_series(0, 6) d;
  insert into tutor_public_profile (tutor_id, is_public) values (ta, true) on conflict (tutor_id) do update set is_public = true, withdrawn_at = null;
  delete from policy_acceptances where profile_id = ta;
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, method) values (ta, ta, 'terms', '2026-11-28', 'signup_checkbox');
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, method) values (ta, ta, 'terms', '2026-12-04', 'reaccept_prompt');
  update system_settings set setting_value = '"2026-11-28"'::jsonb where setting_key = 'current_terms_version';
  -- the same-day cancellation rule applies to accounts that accepted it
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, accepted_at, method) select x, x, 'terms', '2026-11-29', now() - interval '1 hour', 'reaccept_prompt' from unnest(array[pa, pb]) x;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pa, 'Zorology', 'Grade 10') returning id into e_a;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pb, 'Zorology', 'Grade 10') returning id into e_b;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pc, 'Zorology', 'Grade 10') returning id into e_c;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pd, 'Zorology', 'Grade 10') returning id into e_d;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pe, 'Zorology', 'Grade 10') returning id into e_e;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pf, 'Zorology', 'Grade 10') returning id into e_f;
  update system_settings set setting_value = 'true'::jsonb where setting_key in ('wallet_payments_enabled', 'tutor_codes_open');
  delete from system_settings where setting_key = 'travel_rate_rand_per_km';
  perform public.wallet_post(x, 'topup', 3000, 0, 'nc-top:' || x, null, 'test top-up') from unnest(array[pa, pb, pc, pd, pe, pf]) x;
  select commission_rate_pct into v_pct from sub_tier_definitions where id = '2C';
  update sub_tier_definitions set max_allowed_rate = v_price where id = '2C';
  v_comm := round(v_price * v_pct / 100)::int; v_share := v_price - v_comm;
  r := r || format(E'(2C: price R%s, commission %s%% = R%s, tutor share R%s)\n', v_price, trim_scale(v_pct), v_comm, v_share);
  kfull := 'ZZF' || suf; kmost := 'ZZM' || suf; ksome := 'ZZS' || suf;

  -- T. the Terms come before a code (PM line 130; 20261210160000) -------------------------------------------------------------------------------------------
  delete from policy_acceptances where profile_id = ta and version = '2026-12-04';  -- only the older Terms accepted
  r := r || pg_temp.chk('T1 without this release''s Terms: the tutor is told, and no code is made',
        concat_ws(' | ', pg_temp.js(pg_temp.run_as(ta, 'select public.my_discount_codes()::text')) ->> 'terms_ok', pg_temp.run_as(ta, format('select public.create_discount_code(%L, 50, 2)::text', kfull)), (select count(*) from tutor_discount_codes where tutor_id = ta)),
        'false | ERR: Accept the current Terms of Service first, then make your code. | 0');
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, method) values (ta, ta, 'terms', '2026-12-05', 'reaccept_prompt');  -- a later version counts too
  r := r || pg_temp.chk('T2 a later version accepted counts', pg_temp.js(pg_temp.run_as(ta, 'select public.my_discount_codes()::text')) ->> 'terms_ok', 'true');
  r := r || pg_temp.chk('T3 the helper is closed to the app; the patch helper is gone', concat_ws(' ', has_function_privilege('authenticated', 'public.tutor_codes_terms_ok(uuid)', 'execute'), has_function_privilege('anon', 'public.tutor_codes_terms_ok(uuid)', 'execute'), to_regprocedure('public.codes_terms_patch(regprocedure,text,text)') is null), 'f f t');

  -- A. the limits ------------------------------------------------------------------------------------------------------------------------------------------
  j := pg_temp.js(pg_temp.run_as(ta, 'select public.my_discount_codes()::text'));
  r := r || pg_temp.chk('A1 no cap as delivered: up to 100 percent and 1000 lessons, buttons from the setting; the tutor sees their balance',
        concat_ws(' ', j ->> 'percents', j ->> 'max_percent', j ->> 'max_lessons', j ->> 'balance_rand'), '[10, 25, 50, 100] 100 1000 0');
  r := r || pg_temp.chk('A2 outside the limits: refused', concat_ws(' | ', pg_temp.run_as(ta, format('select public.create_discount_code(%L, 101, 2)::text', kfull)),
        pg_temp.run_as(ta, format('select public.create_discount_code(%L, 0, 2)::text', kfull)), pg_temp.run_as(ta, format('select public.create_discount_code(%L, 50, 1001)::text', kfull))),
        'ERR: Choose a discount from 1 to 100 percent. | ERR: Choose a discount from 1 to 100 percent. | ERR: Choose 1 to 1000 lessons.');
  t := pg_temp.run_as(ta, format('select public.create_discount_code(%L, 100, 10)::text', kfull)); t := pg_temp.run_as(ta, format('select public.create_discount_code(%L, 90, 3)::text', kmost));
  t := pg_temp.run_as(ta, format('select public.create_discount_code(%L, 7, 40)::text', ksome));
  r := r || pg_temp.chk('A3 any whole size, any number of lessons', (select string_agg(percent_off || 'x' || lessons, ' ' order by percent_off) from tutor_discount_codes where tutor_id = ta), '7x40 90x3 100x10');
  r := r || pg_temp.chk('A4 what the tutor owes is shown before saving (50, 90, 100 percent)',
        (select string_agg(concat_ws('/', p ->> 'family_pays', p ->> 'you_receive', p ->> 'you_pay'), ' ' order by o) from unnest(array[50, 90, 100]) with ordinality x(size, o), lateral (select pg_temp.js(pg_temp.run_as(ta, format('select public.tutor_code_preview(%s)::text', x.size))) as p) y),
        concat_ws(' ', concat_ws('/', 140, v_share - 140, 0), concat_ws('/', 28, 0, v_comm - 28), concat_ws('/', 0, 0, v_comm)));
  r := r || pg_temp.chk('A5 no preview outside the limits, for a family, or for a visitor', concat_ws(' | ', pg_temp.run_as(ta, 'select public.tutor_code_preview(101)::text'), pg_temp.run_as(pa, 'select public.tutor_code_preview(50)::text'), left(pg_temp.run_as(null, 'select public.tutor_code_preview(50)::text'), 22)), 'null | null | ERR: permission denied');

  -- B. the tutor holds nothing: the booking does not go through --------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('B1 a family joins the 100% code', pg_temp.join_(pa, kfull), 'true/100/10');
  r := r || pg_temp.chk('B2 the tutor is told money is needed, with the amount', coalesce((select (body like '%needs R' || v_comm || ' from your credit%' and body like '%you have R0.%')::text from notifications where profile_id = ta and type = 'tutor_code_fee_short' order by created_at desc limit 1), 'no notice'), 'true');
  j := pg_temp.js(pg_temp.run_as(pa, format('select public.my_lesson_discount(%L, %s)::text', ta, v_price)));
  r := r || pg_temp.chk('B3 the family sees the price and that it cannot go through yet', concat_ws('/', j ->> 'percent', j ->> 'discount_rand', j ->> 'pay_rand', j ->> 'tutor_covered'), concat_ws('/', 100, v_price, 0, 'false'));
  t := pg_temp.book(pa, ta, e_a, pg_temp.at_sa(3, '10:00'), 0);
  r := r || pg_temp.chk('B4 refused in plain words', t, 'ERR: Odette''s discount cannot be used for this booking yet: Odette has to add money first. Nothing was booked and nothing was taken from your credit.');
  r := r || pg_temp.chk('B5 and nothing is left behind', concat_ws(' ', pg_temp.uses(pa), pg_temp.bal(pa), pg_temp.bal(ta), (select count(*) from session_requests where requested_by_profile_id = pa), (select count(*) from sessions where booked_by_profile_id = pa)), '0 used, 0 returned 3000/0 0/0 0 0');
  perform public.wallet_post(ta, 'topup', v_comm - 1, 0, 'nc-t1:' || ta, null, 'test');
  r := r || pg_temp.chk('B6 one rand short is still short', left(pg_temp.book(pa, ta, e_a, pg_temp.at_sa(3, '10:00'), 0), 30), 'ERR: Odette''s discount cannot ');

  -- C. nothing to pay: booked when the commission is secured --------------------------------------------------------------------------------------------------
  perform public.wallet_post(ta, 'topup', 301, 0, 'nc-t2:' || ta, null, 'test');  -- the tutor now holds R(commission + 300)
  r := r || pg_temp.chk('C1 now shown as able to go through', pg_temp.js(pg_temp.run_as(pa, format('select public.my_lesson_discount(%L, %s)::text', ta, v_price))) ->> 'tutor_covered', 'true');
  t := pg_temp.book(pa, ta, e_a, pg_temp.at_sa(3, '10:00'), 0);
  s := (pg_temp.js(t) ->> 'session_id')::uuid;
  r := r || pg_temp.chk('C2 booked: the family pays nothing, no share for the tutor', coalesce(pg_temp.money(s), t), concat_ws('/', 0, 0, v_price, v_price));
  r := r || pg_temp.chk('C3 our commission is taken from the tutor at once', concat_ws(' ', pg_temp.fee(s), pg_temp.bal(ta), (select commission_amount::int from session_requests where resulting_session_id = s)), concat_ws(' ', v_comm || '/charged', '300/0', v_comm));
  r := r || pg_temp.chk('C4 nothing moved on the family''s credit', concat_ws(' ', pg_temp.bal(pa), (select count(*) from wallet_ledger where profile_id = pa and kind <> 'topup'), (select wallet_hold_rand || '/' || payment_status from session_requests where resulting_session_id = s)), '3000/0 0 0/wallet_paid');
  r := r || pg_temp.chk('C5 the family is told so, and no notice says free or R0', concat_ws(' ', (select count(*) > 0 from notifications where related_session_id = s and profile_id = pa and body like '%Nothing was taken from your credit.%'),
        (select count(*) from notifications where created_at >= v_since and profile_id in (ta, pa) and (body ~* '\mfree\M' or title ~* '\mfree\M' or body ~ 'R0\M'  and type <> 'tutor_code_fee_short'))), 't 0');

  -- D. completed: not counted ---------------------------------------------------------------------------------------------------------------------------------
  select coalesce(total_completed_hours, 0) into h0 from tutor_profiles where id = ta;
  update sessions set scheduled_start = now() - interval '3 hours', status = 'completed', completed_at = now() where id = s;
  perform public.fn_recalculate_tutor_tier(ta);
  r := r || pg_temp.chk('D1 completed with no credit and no failure notice', concat_ws(' ', (select count(*) from wallet_ledger where idempotency_key = 'credit:' || s), (select count(*) from notifications where type = 'wallet_credit_failed' and body like '%' || s || '%')), '0 0');
  r := r || pg_temp.chk('D2 the hour does not count towards the level', (select (coalesce(total_completed_hours, 0) = h0)::text from tutor_profiles where id = ta), 'true');
  insert into reviews (session_id, tutor_id, student_id, rating, comment) values (s, ta, pa, 5, 'zz lovely');
  perform public.fn_recalculate_tutor_tier(ta);
  r := r || pg_temp.chk('D3 nor does its review count towards the rating', (select concat_ws('/', coalesce(total_reviews_count, 0), trim_scale(coalesce(avg_rating, 0))) from tutor_profiles where id = ta), '0/0');
  r := r || pg_temp.chk('D4 the public list does not show it as a rating; the tutor reads it', concat_ws(' ', pg_temp.run_as(null, format('select count(*)::text from public.public_tutor_reviews(%L)', ta)), pg_temp.run_as(pb, format('select count(*)::text from public.public_tutor_reviews(%L)', ta)), pg_temp.run_as(ta, format('select count(*)::text from public.public_tutor_reviews(%L)', ta))), '0 0 1');
  update tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C' where id = ta;

  -- E. cancelled by the tutor: the fee comes back --------------------------------------------------------------------------------------------------------------
  t := pg_temp.book(pa, ta, e_a, pg_temp.at_sa(4, '10:00'), 0); s := (pg_temp.js(t) ->> 'session_id')::uuid;
  t := pg_temp.run_as(ta, format('select public.cancel_session(%L, null)::text', s));
  r := r || pg_temp.chk('E1 cancelled without error: use back, fee back', concat_ws(' ', t not like 'ERR%', pg_temp.uses(pa), pg_temp.fee(s), pg_temp.bal(ta), pg_temp.bal(pa)), concat_ws(' ', 't', '1 used, 1 returned', v_comm || '/returned', '300/0', '3000/0'));
  r := r || pg_temp.chk('E2 the family is not told money came back', (select (count(*) filter (where body like '%Nothing had been taken from your credit.%') > 0 and count(*) filter (where body like '%back in your credit%') = 0)::text from notifications where related_session_id = s and profile_id = pa), 'true');

  -- F. the family pays part: the tutor owes the rest ------------------------------------------------------------------------------------------------------------
  t := pg_temp.join_(pb, kmost);
  t := pg_temp.book(pb, ta, e_b, pg_temp.at_sa(5, '10:00'), 28); s := (pg_temp.js(t) ->> 'session_id')::uuid;
  r := r || pg_temp.chk('F1 90%: the family pays R28; the tutor owes the commission less that', coalesce(concat_ws(' ', pg_temp.money(s), pg_temp.fee(s), pg_temp.bal(ta), pg_temp.bal(pb)), t),
        concat_ws(' ', concat_ws('/', 28, 0, 252, 252), (v_comm - 28) || '/charged', (300 - (v_comm - 28)) || '/0', '2972/0'));
  update sessions set scheduled_start = now() + interval '2 hours' where id = s;
  t := pg_temp.run_as(pb, format('select (select 1 from (select public.cancel_session(%L, null, true)) y)::text', s));
  r := r || pg_temp.chk('F2 cancelled on the day: the fee stays, the use is spent, no share', concat_ws(' ', pg_temp.fee(s), pg_temp.uses(pb), (select trim_scale(price_rand) || '/' || trim_scale(tutor_share_rand) from late_cancellations where session_id = s)), concat_ws(' ', (v_comm - 28) || '/charged', '1 used, 0 returned', '28/0'));
  update late_cancellations set pay_due_at = now() - interval '1 minute' where session_id = s;
  n := public.late_cancel_pay_due();
  r := r || pg_temp.chk('F3 the pay job settles it with no credit and no failure', (select concat_ws(' ', tutor_paid_at is not null, pay_failed_at is null, (select count(*) from wallet_ledger where idempotency_key = 'credit:' || s)) from late_cancellations where session_id = s), 't t 0');
  t := pg_temp.run_as(fm, format('select public.admin_excuse_late_cancel(%L, ''hospitalisation'', ''Proof seen by e-mail'', %L)::text', s, gen_random_uuid()));
  r := r || pg_temp.chk('F4 refunded for something serious: family R28 back, tutor''s fee back, use back', concat_ws(' ', t not like 'ERR%', pg_temp.bal(pb), pg_temp.fee(s), pg_temp.bal(ta), pg_temp.uses(pb)), concat_ws(' ', 't', '3000/0', (v_comm - 28) || '/returned', '300/0', '0 used, 1 returned'));

  -- G. nothing to pay, cancelled on the day, then excused -------------------------------------------------------------------------------------------------------
  t := pg_temp.book(pa, ta, e_a, pg_temp.at_sa(6, '10:00'), 0); s := (pg_temp.js(t) ->> 'session_id')::uuid;
  update sessions set scheduled_start = now() + interval '2 hours' where id = s;
  t := pg_temp.run_as(pa, format('select (select 1 from (select public.cancel_session(%L, null, true)) y)::text', s));
  r := r || pg_temp.chk('G1 cancelled on the day with nothing paid: recorded, fee stays', coalesce(concat_ws(' ', (select trim_scale(price_rand) || '/' || trim_scale(tutor_share_rand) from late_cancellations where session_id = s), pg_temp.fee(s)), t), concat_ws(' ', '0/0', v_comm || '/charged'));
  r := r || pg_temp.chk('G2 the words', (select (count(*) filter (where profile_id = pa and body like '%counts as one of your discounted lessons%') = 1 and count(*) filter (where profile_id = ta and body like '%no share is due%') = 1 and count(*) filter (where body ~ 'R0\M') = 0)::text from notifications where related_session_id = s and type = 'session_cancelled'), 'true');
  update late_cancellations set pay_due_at = now() - interval '1 minute' where session_id = s;
  n := public.late_cancel_pay_due();
  t := pg_temp.run_as(fm, format('select public.admin_excuse_late_cancel(%L, ''death'', ''Proof seen by e-mail'', %L)::text', s, gen_random_uuid()));
  r := r || pg_temp.chk('G3 excused: fee and use back, no error', coalesce(concat_ws(' ', t not like 'ERR%', pg_temp.fee(s), pg_temp.bal(ta), pg_temp.uses(pa)), t), concat_ws(' ', 't', v_comm || '/returned', '300/0', '1 used, 2 returned'));

  -- H. a request addressed to the tutor ------------------------------------------------------------------------------------------------------------------------
  t := pg_temp.join_(pc, kfull);
  q := pg_temp.ask(pc, ta, e_c, pg_temp.at_sa(7, '10:00'));
  j := pg_temp.js(pg_temp.run_as(pc, format('select public.send_request_wallet(%L)::text', q)));
  r := r || pg_temp.chk('H1 sent with nothing held from the family; the tutor''s fee is held', concat_ws(' ', j ->> 'held_rand', pg_temp.bal(pc), pg_temp.bal(ta), (select state from tutor_code_fees where request_id = q)), concat_ws(' ', 0, '3000/0', (300 - v_comm) || '/' || v_comm, 'held'));
  j := public.claim_session_request(q, ta); s := (j ->> 'session_id')::uuid;
  r := r || pg_temp.chk('H2 accepted: booked, fee charged', concat_ws(' ', pg_temp.money(s), pg_temp.fee(s), pg_temp.bal(ta)), concat_ws(' ', concat_ws('/', 0, 0, v_price, v_price), v_comm || '/charged', (300 - v_comm) || '/0'));
  q := pg_temp.ask(pc, ta, e_c, pg_temp.at_sa(8, '10:00')); t := pg_temp.run_as(pc, format('select public.send_request_wallet(%L)::text', q));
  t := pg_temp.run_as(ta, format('select (select 1 from (select public.decline_session_request(%L)) y)::text', q));
  r := r || pg_temp.chk('H3 declined: the held fee is released, the family told nothing had been taken', concat_ws(' ', (select state from tutor_code_fees where request_id = q), pg_temp.bal(ta), (select count(*) from notifications where profile_id = pc and type = 'request_declined' and body like '%Nothing had been taken from your credit.%')),
        concat_ws(' ', 'released', (300 - v_comm) || '/0', 1));
  q := pg_temp.ask(pc, ta, e_c, pg_temp.at_sa(9, '10:00')); t := pg_temp.run_as(pc, format('select public.send_request_wallet(%L)::text', q));
  update session_requests set expires_at = now() - interval '1 minute' where id = q;
  perform public.expire_stale_paid_requests();
  r := r || pg_temp.chk('H4 unanswered: released too', concat_ws(' ', (select status || '/' || (select state from tutor_code_fees where request_id = q) from session_requests where id = q), pg_temp.bal(ta), (select count(*) from notifications where profile_id = pc and type = 'request_expired' and body like '%Nothing had been taken from your credit.%')),
        concat_ws(' ', 'expired/released', (300 - v_comm) || '/0', 1));
  -- a request the tutor cannot cover is refused when it is sent
  update wallets set available_rand = available_rand where false;
  t := pg_temp.run_as(ta, 'select 1::text');
  n := 300 - v_comm;
  perform public.wallet_post(ta, 'adjustment', -(n - 10), 0, 'nc-drain:' || ta, null, 'test');
  q := pg_temp.ask(pc, ta, e_c, pg_temp.at_sa(10, '10:00')); t := pg_temp.run_as(pc, format('select public.send_request_wallet(%L)::text', q));
  r := r || pg_temp.chk('H5 a request the tutor cannot cover does not go through', concat_ws(' ', t like '%has to add money first%', (select payment_status from session_requests where id = q), pg_temp.bal(ta), (select count(*) from tutor_code_fees where request_id = q)), 't initiated 10/0 0');

  -- I. where the share covers the discount, the tutor owes nothing --------------------------------------------------------------------------------------------
  t := pg_temp.join_(pd, ksome);
  n := public.promo_paid_rand(v_price, 7);
  t := pg_temp.book(pd, ta, e_d, pg_temp.at_sa(11, '10:00'), n); s := (pg_temp.js(t) ->> 'session_id')::uuid;
  r := r || pg_temp.chk('I1 7%: paid from the family''s credit, no fee, the share carries the discount', coalesce(concat_ws(' ', pg_temp.money(s), pg_temp.fee(s), pg_temp.bal(ta)), t),
        concat_ws(' ', concat_ws('/', n, v_share - (v_price - n), v_price - n, v_price - n), 'none', '10/0'));
  update sessions set scheduled_start = now() - interval '3 hours', status = 'completed', completed_at = now() where id = s;
  perform public.fn_recalculate_tutor_tier(ta);
  r := r || pg_temp.chk('I2 a paid discounted lesson counts as usual', (select (coalesce(total_completed_hours, 0) = h0 + 1)::text from tutor_profiles where id = ta), 'true');
  update tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C' where id = ta;

  -- J. a monthly plan with nothing to pay ------------------------------------------------------------------------------------------------------------------------
  perform public.wallet_post(ta, 'topup', 2000, 0, 'nc-t3:' || ta, null, 'test');
  t := pg_temp.run_as(ta, format('select public.set_my_plan_settings(true, %L::integer[])::text', array[3, 3, 3, 3]));
  t := pg_temp.join_(pe, kfull);
  w4 := array(select pg_temp.at_sa(12 + 7 * w, '16:00') from generate_series(0, 2) w) || pg_temp.at_sa(27, '16:00');
  w4 := array(select x from unnest(w4) x order by x);
  t := pg_temp.run_as(pe, format('select public.confirm_lesson_plan(%L, %L, %L, ''2C'', %L, %L::timestamptz[], %L::integer[], %L, ''2026-11-28-online'', ''{}''::jsonb, null)::text', pe, e_e, ta, public.plan_first_day(), w4,
        array[0, 0, 0, 0], 'zzncp_' || replace(gen_random_uuid()::text, '-', '')));
  r := r || pg_temp.chk('J1 a plan of 4 with nothing to pay books, and takes four fees', coalesce((select concat_ws(' ', p.total_rand, p.discount_rand, (select count(*) from lesson_plan_lessons l where l.plan_id = p.id), (select sum(f.amount_rand) from tutor_code_fees f join session_requests q2 on q2.id = f.request_id where q2.requested_by_profile_id = pe and f.state = 'charged')) from lesson_plans p where p.payer_id = pe), t),
        concat_ws(' ', 0, 4 * v_price, 4, 4 * v_comm));
  r := r || pg_temp.chk('J2 and says nothing was taken', (select (count(*) filter (where body like '%Nothing was taken from your credit.%') >= 1 and count(*) filter (where body ~ 'R0\M') = 0)::text from notifications where profile_id = pe), 'true');
  perform public.wallet_post(ta, 'adjustment', -(select available_rand - (2 * v_comm) from wallets where profile_id = ta), 0, 'nc-drain2:' || ta, null, 'test');
  t := pg_temp.join_(pf, kfull);
  t := pg_temp.run_as(ta, format('select public.set_my_plan_settings(true, %L::integer[])::text', array[6, 6, 6, 6]));  -- room for a second plan in the same weeks
  w4 := array(select pg_temp.at_sa(12 + 7 * w, '18:00') from generate_series(0, 2) w) || pg_temp.at_sa(27, '18:00');
  w4 := array(select x from unnest(w4) x order by x);
  t := pg_temp.run_as(pf, format('select public.confirm_lesson_plan(%L, %L, %L, ''2C'', %L, %L::timestamptz[], %L::integer[], %L, ''2026-11-28-online'', ''{}''::jsonb, null)::text', pf, e_f, ta, public.plan_first_day(), w4,
        array[0, 0, 0, 0], 'zzncp2_' || replace(gen_random_uuid()::text, '-', '')));
  r := r || pg_temp.chk('J3 money for only two of the four: the whole plan does not go through', concat_ws(' ', t like '%has to add money first%', (select count(*) from lesson_plans where payer_id = pf), (select count(*) from sessions where booked_by_profile_id = pf), pg_temp.bal(ta), pg_temp.uses(pf)),
        concat_ws(' ', 't', 0, 0, (2 * v_comm) || '/0', '0 used, 0 returned'));

  -- K. a lower cap set later; rights ---------------------------------------------------------------------------------------------------------------------------
  update system_settings set setting_value = '20'::jsonb where setting_key = 'tutor_code_max_percent';
  delete from tutor_discount_joins where family_id = pf;  -- a family that has joined nothing
  r := r || pg_temp.chk('K1 a cap set again closes larger codes to new families, joined families keep theirs',
        concat_ws(' ', (select string_agg(c ->> 'state', ',' order by (c ->> 'percent')::int) from jsonb_array_elements(pg_temp.js(pg_temp.run_as(ta, 'select public.my_discount_codes()::text')) -> 'codes') c), pg_temp.join_(pf, kmost), pg_temp.js(pg_temp.run_as(pa, format('select public.my_lesson_discount(%L, %s)::text', ta, v_price))) ->> 'percent'),
        'open,closed,closed false/closed 100');
  select id into q from tutor_discount_codes where code = ksome;
  t := pg_temp.run_as(ta, format('select public.change_discount_code(%L, ''off'')::text', q));
  delete from policy_acceptances where profile_id = ta and version >= '2026-12-04';
  r := r || pg_temp.chk('T4 reopening needs them too; switching off never does', concat_ws(' | ', t not like 'ERR%', pg_temp.run_as(ta, format('select public.change_discount_code(%L, ''renew'')::text', q)), (select active from tutor_discount_codes where id = q)),
        't | ERR: Accept the current Terms of Service first, then open your code again. | f');
  r := r || pg_temp.chk('T5 a family still joins a code made before, and keeps it', pg_temp.js(pg_temp.run_as(pa, format('select public.my_lesson_discount(%L, %s)::text', ta, v_price))) ->> 'percent', '100');
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, method) values (ta, ta, 'terms', '2026-12-04', 'reaccept_prompt');
  update system_settings set setting_value = '100'::jsonb where setting_key = 'tutor_code_max_percent';
  t := pg_temp.run_as(ta, format('select public.change_discount_code(%L, ''renew'')::text', q));
  r := r || pg_temp.chk('T6 accepted: reopened', concat_ws(' | ', t not like 'ERR%', (select active from tutor_discount_codes where id = q)), 't | t');
  r := r || pg_temp.chk('K2 the new table is closed to browsers', (select count(*)::text from unnest(array['select', 'insert', 'update', 'delete']) p where has_table_privilege('authenticated', 'public.tutor_code_fees', p) or has_table_privilege('anon', 'public.tutor_code_fees', p)), '0');
  r := r || pg_temp.chk('K3 the money helpers are closed to browsers', (select count(*)::text from unnest(array['tutor_fee_charge(uuid)', 'tutor_fee_return(uuid)', 'tutor_code_owes(integer,integer,numeric)', 'tutor_code_tell_short(uuid,integer,integer)']) f where has_function_privilege('authenticated', 'public.' || f, 'execute') or has_function_privilege('anon', 'public.' || f, 'execute')), '0');
  r := r || pg_temp.chk('K4 the patch helper is gone', (to_regprocedure('public.no_cap_patch(regprocedure,text,text,integer)') is null)::text, 'true');
  r := r || pg_temp.chk('K5 no failure notice to finance in the whole run', (select count(*)::text from notifications where type in ('wallet_credit_failed', 'wallet_release_failed') and created_at >= v_since), '0');
  r := r || pg_temp.chk('K6 every held fee is settled or still waiting on an open request', (select count(*)::text from tutor_code_fees f join session_requests q2 on q2.id = f.request_id where f.tutor_id = ta and f.state = 'held' and q2.status <> 'pending'), '0');
  r := r || pg_temp.chk('K7 the tutor''s held money matches the fees still held', (select (w.held_rand = coalesce((select sum(amount_rand) from tutor_code_fees f where f.tutor_id = ta and f.state = 'held'), 0))::text from wallets w where w.profile_id = ta), 'true');

  exception when others then
    r := r || 'UNEXPECTED ERROR FAIL: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'TUTOR CODES NO CAP TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
