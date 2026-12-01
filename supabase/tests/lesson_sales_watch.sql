-- ROLLED BACK ONLY. Test of migration 20261212120000_lesson_sales_watch.sql (PM line 128, F12). The last line raises so everything is undone.
-- Never run bare on production. Made-up people and rows only; figures are compared with what was there before, so other rows do not matter. Every line ends "ok" or "FAIL".
do $$
declare
  r text := ''; z uuid := '00000000-0000-0000-0000-000000000000'; adult text := (current_date - interval '40 years')::date::text;
  ta uuid := gen_random_uuid(); pa uuid := gen_random_uuid(); fm uuid := gen_random_uuid(); sa uuid := gen_random_uuid(); om uuid := gen_random_uuid();
  today date := (now() at time zone 'Africa/Johannesburg')::date;
  s1 uuid; s2 uuid; s3 uuid; s4 uuid; s5 uuid; s6 uuid; s7 uuid; s8 uuid; s9 uuid; s10 uuid; v uuid;
  b jsonb; j jsonb; t text;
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
  execute $mk$ create function pg_temp.fig(p_u uuid) returns jsonb language sql as $f$
    select case when t like 'ERR%' then jsonb_build_object('error', t) else t::jsonb end from (select pg_temp.run_as(p_u, 'select public.admin_lesson_sales()::text') as t) x $f$ $mk$;
  execute $mk$ create function pg_temp.lesson(p_payer uuid, p_tutor uuid, p_status text, p_rand numeric, p_when timestamptz, p_wallet boolean, p_free boolean) returns uuid language sql as $f$
    insert into public.sessions (student_id, tutor_id, status, duration_hours, hourly_rate_charged, platform_commission_pct, gross_amount, tutor_payout_amount, scheduled_start, completed_at, currency_code, wallet_paid, free_session, booked_by_profile_id)
    values (p_payer, p_tutor, p_status::public.session_status, 1, p_rand, 19, p_rand, round(p_rand * 0.81, 2), p_when, case when p_status = 'completed' then p_when end, 'ZAR', p_wallet, p_free, p_payer) returning id $f$ $mk$;
  execute $mk$ create function pg_temp.card_request(p_payer uuid, p_session uuid, p_status text, p_refunded boolean) returns void language sql as $f$
    insert into public.session_requests (student_id, requested_by_profile_id, requested_start, duration_hours, status, payment_status, currency_code, charged_amount, paystack_reference, resulting_session_id, refunded_at)
    select p_payer, p_payer, s.scheduled_start, 1, 'accepted', p_status, 'ZAR', s.gross_amount, 'zzls_' || replace(gen_random_uuid()::text, '-', ''), s.id, case when p_refunded then now() end from public.sessions s where s.id = p_session $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select x.id, z, 'authenticated', 'authenticated', 'lsales.' || x.id || '@example.invalid', jsonb_build_object('role', x.role, 'first_name', x.first, 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
    from (values (ta, 'tutor', 'Odette'), (pa, 'student', 'Ana')) x(id, role, first);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select x, z, 'authenticated', 'authenticated', 'lsales.' || x || '@example.invalid', jsonb_build_object('first_name', 'Adm', 'surname', 'In', 'date_of_birth', adult), '{}' from unnest(array[fm, sa, om]) x;
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
    (fm, 'Fin', 'Manager', 'lsales.fm.' || fm || '@example.invalid', '', 'finance_manager', true),
    (sa, 'Super', 'Admin', 'lsales.sa.' || sa || '@example.invalid', '', 'super_admin', true);
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values (om, 'Ver', 'Officer', 'lsales.om.' || om || '@example.invalid', '', 'verification_officer', true);

  -- A. switched off, and who may ask
  r := r || pg_temp.chk('A1 off by default: a finance admin is told only that it is off', pg_temp.fig(fm)::text, '{"on": false}');
  r := r || pg_temp.chk('A2 a super admin too', pg_temp.fig(sa)::text, '{"on": false}');
  r := r || pg_temp.chk('A3 another kind of admin is refused', pg_temp.fig(om) ->> 'error', 'ERR: Finance admins only');
  r := r || pg_temp.chk('A4 a tutor and a learner are refused', concat_ws('/', pg_temp.fig(ta) ->> 'error', pg_temp.fig(pa) ->> 'error'), 'ERR: Finance admins only/ERR: Finance admins only');
  r := r || pg_temp.chk('A5 a visitor cannot call it', (pg_temp.run_as(null, 'select public.admin_lesson_sales()::text') like 'ERR: permission denied%')::text, 'true');

  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'lesson_sales_watch_enabled';
  b := pg_temp.fig(fm);
  r := r || pg_temp.chk('B1 on: the amount is R1.5 million, the date is the South African date', concat_ws('/', b ->> 'on', b ->> 'warning_rand', b ->> 'as_at'), 'true/1500000/' || today::text);

  -- B. what counts. Dated at noon so that no time zone moves a day.
  s1 := pg_temp.lesson(pa, ta, 'completed', 300, (today - 10 + time '12:00') at time zone 'Africa/Johannesburg', true, false);
  perform public.wallet_post(pa, 'refund', 50, 0, 'zzls-refund:' || s1, null, 'zz part refund', null, s1);
  s2 := pg_temp.lesson(pa, ta, 'completed', 200, (today - interval '11 months' + interval '12 hours') at time zone 'Africa/Johannesburg', true, false);
  s3 := pg_temp.lesson(pa, ta, 'completed', 1000, (today - interval '13 months' + interval '12 hours') at time zone 'Africa/Johannesburg', true, false);
  s4 := pg_temp.lesson(pa, ta, 'completed', 500, (today - 9 + time '12:00') at time zone 'Africa/Johannesburg', false, false);
  perform pg_temp.card_request(pa, s4, 'paid', false);
  s5 := pg_temp.lesson(pa, ta, 'completed', 600, (today - 8 + time '12:00') at time zone 'Africa/Johannesburg', false, false);
  perform pg_temp.card_request(pa, s5, 'paid', true);
  s6 := pg_temp.lesson(pa, ta, 'completed', 700, (today - 7 + time '12:00') at time zone 'Africa/Johannesburg', false, false);
  perform pg_temp.card_request(pa, s6, 'charge_failed', false);
  s7 := pg_temp.lesson(pa, ta, 'completed', 900, (today - 6 + time '12:00') at time zone 'Africa/Johannesburg', true, true);
  s8 := pg_temp.lesson(pa, ta, 'scheduled', 400, (today + 5 + time '12:00') at time zone 'Africa/Johannesburg', true, false);
  s9 := pg_temp.lesson(pa, ta, 'cancelled_by_student', 150, (today - 5 + time '12:00') at time zone 'Africa/Johannesburg', true, false);
  s10 := pg_temp.lesson(pa, ta, 'cancelled_by_student', 175, (today - 4 + time '12:00') at time zone 'Africa/Johannesburg', true, false);
  insert into public.late_cancellations (session_id, request_id, payer_id, tutor_id, cancelled_by, how, paid_by, lesson_start, price_rand, tutor_share_rand, pay_due_at, excused_at, excused_by, excuse_kind, excuse_note)
  values (s9, gen_random_uuid(), pa, ta, pa, 'family', 'credit', (today - 5 + time '12:00') at time zone 'Africa/Johannesburg', 150, 120, now(), null, null, null, null),
         (s10, gen_random_uuid(), pa, ta, pa, 'family', 'credit', (today - 4 + time '12:00') at time zone 'Africa/Johannesburg', 175, 140, now(), now(), fm, 'other_serious', 'zz proof seen');
  insert into public.lesson_travel (plan_id, payer_id, tutor_id, visit_day, place_key, amount_rand, paid_at, returned_at) values
    (gen_random_uuid(), pa, ta, today - 3, 'zz', 80, now(), null),
    (gen_random_uuid(), pa, ta, today + 4, 'zz', 60, null, null),
    (gen_random_uuid(), pa, ta, today - 2, 'zz', 90, null, now());
  j := pg_temp.fig(fm);
  r := r || pg_temp.chk('B2 the last 12 months gain: 300 less 50 back, 200 of 11 months ago, 500 by card, 150 kept on a same-day cancellation, 80 travel',
    ((j ->> 'last_12_months_rand')::numeric - (b ->> 'last_12_months_rand')::numeric)::text, (250 + 200 + 500 + 150 + 80)::numeric(12, 2)::text);
  r := r || pg_temp.chk('B3 of which by card: the paid one only (not the refunded or the failed one)', trim_scale((j ->> 'of_which_card_rand')::numeric - (b ->> 'of_which_card_rand')::numeric)::text, '500');
  r := r || pg_temp.chk('B4 paid and still to happen: the booked lesson and the travel not yet earned', trim_scale((j ->> 'booked_ahead_rand')::numeric - (b ->> 'booked_ahead_rand')::numeric)::text, '460');
  r := r || pg_temp.chk('B5 twelve months listed, newest first', concat_ws('/', jsonb_array_length(j -> 'months')::text, j -> 'months' -> 0 ->> 'month'), '12/' || to_char(today, 'YYYY-MM'));
  r := r || pg_temp.chk('B6 the highest 12 calendar months is never under what any one listed month holds', ((j ->> 'highest_12_months_rand')::numeric >= (select max((m ->> 'rand')::numeric) from jsonb_array_elements(j -> 'months') m))::text, 'true');
  r := r || pg_temp.chk('B7 far under the amount: no warning', coalesce(j ->> 'warning', 'none'), 'none');

  -- C. the warning
  update public.system_settings set setting_value = to_jsonb((j ->> 'last_12_months_rand')::numeric + (j ->> 'booked_ahead_rand')::numeric) where setting_key = 'lesson_sales_warning_rand';
  update public.system_settings set setting_value = to_jsonb((j ->> 'highest_12_months_rand')::numeric + (j ->> 'booked_ahead_rand')::numeric) where setting_key = 'lesson_sales_warning_rand' and (j ->> 'highest_12_months_rand')::numeric > (j ->> 'last_12_months_rand')::numeric;
  t := coalesce(pg_temp.fig(fm) ->> 'warning', 'none');
  r := r || pg_temp.chk('C1 reached only with what is booked ahead: expected (or none where an older year is higher)', (t in ('expected', 'none') and ((j ->> 'highest_12_months_rand')::numeric > (j ->> 'last_12_months_rand')::numeric or t = 'expected'))::text, 'true');
  update public.system_settings set setting_value = to_jsonb(greatest((j ->> 'last_12_months_rand')::numeric, (j ->> 'highest_12_months_rand')::numeric)) where setting_key = 'lesson_sales_warning_rand';
  r := r || pg_temp.chk('C2 at the amount exactly: reached', pg_temp.fig(fm) ->> 'warning', 'reached');
  update public.system_settings set setting_value = '1500000'::jsonb where setting_key = 'lesson_sales_warning_rand';
  v := pg_temp.lesson(pa, ta, 'completed', 2000000, (today - interval '15 months' + interval '12 hours') at time zone 'Africa/Johannesburg', true, false);
  j := pg_temp.fig(fm);
  r := r || pg_temp.chk('C3 sales of an earlier 12 months stay seen: reached, though the last 12 months are under', concat_ws('/', j ->> 'warning', ((j ->> 'highest_12_months_rand')::numeric >= 2000000)::text, ((j ->> 'last_12_months_rand')::numeric < 1500000)::text), 'reached/true/true');
  r := r || pg_temp.chk('C4 that highest 12 months ends before this month', ((j ->> 'highest_12_months_to') < to_char(today, 'YYYY-MM'))::text, 'true');
  r := r || pg_temp.chk('C5 reading changed nothing: the switch and the amount are as set', (select string_agg(setting_value::text, '/' order by setting_key) from public.system_settings where setting_key like 'lesson_sales_%'), '1500000/true');
  exception when others then
    r := r || E'ABORT before the end: FAIL ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'% lines, % FAIL\n%', nlines, nfail, r;
end $$;
