-- ROLLED BACK ONLY. Test of migration 20261128190000_monthly_plans.sql (PM line 91, 28 Nov 2026). Run it with scripts/run-rolled-back-test.mjs, or
-- begin; <migration if not yet applied> <this file> rollback; The last line raises so everything is undone. Never run bare on production. Made-up people only.
-- Every line ends "ok" or "FAIL".
do $$
declare
  r text := ''; z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '40 years')::date::text; minor text := (current_date - interval '12 years')::date::text;
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); tc uuid := gen_random_uuid(); pa uuid := gen_random_uuid(); ch uuid := gen_random_uuid(); ln uuid := gen_random_uuid(); p2 uuid := gen_random_uuid(); ch2 uuid := gen_random_uuid(); p3 uuid := gen_random_uuid(); ch3 uuid := gen_random_uuid();
  e_ch uuid; e_ch2 uuid; e_ch3 uuid; e_ln uuid; code_a text; code_id uuid; t text; j jsonb; s uuid; q uuid; v_plan uuid; v_before integer; v_after integer; t0 timestamptz; v_ms integer;
  v_ref text := 'zzplan_' || replace(gen_random_uuid()::text, '-', ''); v_ref2 text := 'zzplan_' || replace(gen_random_uuid()::text, '-', ''); v_ref3 text := 'zzplan_' || replace(gen_random_uuid()::text, '-', '');
  w8 timestamptz[]; w4 timestamptz[]; w4b timestamptz[]; w12 timestamptz[]; bad timestamptz[]; v_agree text;
begin
  create function pg_temp.chk(p_label text, p_got text, p_want text) returns text language sql as $f$
    select p_label || ': ' || case when p_got is not distinct from p_want then 'ok' else 'FAIL got ' || coalesce(p_got, 'null') || ' (want ' || coalesce(p_want, 'null') || ')' end || E'\n' $f$;
  create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
    declare v text;
    begin
      if p_u is null then perform set_config('request.jwt.claims', '', true); set local role anon;
      else perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true); set local role authenticated; end if;
      begin execute p_sql into v; reset role; return coalesce(v, 'null');
      exception when others then reset role; return 'ERR: ' || sqlerrm; end;
    end $f$;
  create function pg_temp.at_sa(p_days int, p_time text) returns timestamptz language sql as $f$
    select (((now() at time zone 'Africa/Johannesburg')::date + p_days) + p_time::time) at time zone 'Africa/Johannesburg' $f$;
  -- the weekly pattern a family chooses: for each (days ahead, time) four weeks running, in order of time
  create function pg_temp.weekly(p_days int[], p_times text[]) returns timestamptz[] language sql as $f$
    select array_agg(pg_temp.at_sa(p_days[i] + 7 * k, p_times[i]) order by pg_temp.at_sa(p_days[i] + 7 * k, p_times[i]))
      from generate_subscripts(p_days, 1) i, generate_series(0, 3) k $f$;
  create function pg_temp.flat(p_n int, p_rand int) returns int[] language sql as $f$ select array_fill(p_rand, array[p_n]) $f$;
  create function pg_temp.plan(p_payer uuid, p_learner uuid, p_tutor uuid, p_enr uuid, p_starts timestamptz[], p_prices int[], p_ref text default null, p_agree text default '2026-11-28', p_level text default '2C') returns text language plpgsql as $f$
    begin
      return pg_temp.run_as(p_payer, format('select public.confirm_lesson_plan(%L, %L, %L, %L, %L::timestamptz[], %L::integer[], %L, %L)::text', p_learner, p_enr, p_tutor, p_level,
        p_starts, p_prices, coalesce(p_ref, 'zzplan_' || replace(gen_random_uuid()::text, '-', '')), p_agree));
    end $f$;
  -- wallet, requests, scheduled lessons, plans, live code uses
  create function pg_temp.state(p_payer uuid) returns text language sql as $f$
    select coalesce((select available_rand || '/' || held_rand from public.wallets where profile_id = p_payer), '0/0') || ' req ' || (select count(*) from public.session_requests where requested_by_profile_id = p_payer)
        || ' les ' || (select count(*) from public.sessions where booked_by_profile_id = p_payer and status = 'scheduled') || ' plans ' || (select count(*) from public.lesson_plans where payer_id = p_payer)
        || ' uses ' || (select count(*) from public.promo_code_uses where profile_id = p_payer and returned_at is null) $f$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select x.id, z, 'authenticated', 'authenticated', 'plan.' || x.id || '@example.invalid', jsonb_build_object('role', x.role, 'first_name', x.first, 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
    from (values (ta, 'tutor', 'Odette'), (tb, 'tutor', 'Bo'), (tc, 'tutor', 'Cleo'), (pa, 'parent', 'Pat'), (ln, 'student', 'Nia'), (p2, 'parent', 'Quin'), (p3, 'parent', 'Rae')) as x(id, role, first);
  update profiles set date_of_birth = adult::date where id in (ta, tb, tc, pa, ln, p2, p3);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (ch, z, 'authenticated', 'authenticated', 'plan.c.' || ch || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Cy', 'date_of_birth', minor), jsonb_build_object('created_by_guardian', pa, 'relationship', 'mother')),
    (ch2, z, 'authenticated', 'authenticated', 'plan.d.' || ch2 || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Di', 'date_of_birth', minor), jsonb_build_object('created_by_guardian', p2, 'relationship', 'mother')),
    (ch3, z, 'authenticated', 'authenticated', 'plan.e.' || ch3 || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Ed', 'date_of_birth', minor), jsonb_build_object('created_by_guardian', p3, 'relationship', 'father'));
  update profiles set created_at = now() - interval '60 days', promo_code_id = null where id in (pa, ln, p2, p3);
  update tutor_profiles set is_verified = true, current_tier_id = 2, current_sub_tier_id = '2C', credential_floor_sub_tier_id = null, institution_id = null where id in (ta, tb, tc);
  insert into tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on)
    select x, 'police_clearance', 'fixture/p-' || x, 'verified', (now() - interval '3 months')::date from unnest(array[ta, tb, tc]) x;
  insert into tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status)
    select x, 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified' from unnest(array[ta, tb, tc]) x;
  insert into tutor_availability (tutor_id, day_of_week, start_time, end_time)
    select x, d, '07:00'::time, '20:00'::time from generate_series(0, 6) d, unnest(array[ta, tb, tc]) x;
  insert into tutor_public_profile (tutor_id, is_public) select x, true from unnest(array[ta, tb, tc]) x on conflict (tutor_id) do update set is_public = true, withdrawn_at = null;
  insert into promo_codes (code, label, percent_off, uses_per_account, active, owner_tutor_id)
    select 'ZZPL' || substr(replace(x::text, '-', ''), 1, 8), 'zz test', 15, 3, true, x from unnest(array[ta, tb, tc]) x where not exists (select 1 from promo_codes c where c.owner_tutor_id = x);
  update promo_codes set active = true, percent_off = 15, uses_per_account = 3, valid_from = now() - interval '1 day', valid_until = null, max_families = null where owner_tutor_id in (ta, tb, tc);
  select id, code into code_id, code_a from promo_codes where owner_tutor_id = ta limit 1;
  delete from policy_acceptances where profile_id in (ta, tb, tc);
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, method)
    select x.p, x.p, 'terms', x.v, 'signup_checkbox' from (values (ta, '2026-11-28'), (tb, '2026-11-28'), (tc, '2026-11-15')) x(p, v);
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch, 'Zorology', 'Grade 10') returning id into e_ch;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch2, 'Zorology', 'Grade 10') returning id into e_ch2;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch3, 'Zorology', 'Grade 10') returning id into e_ch3;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ln, 'Zorology', 'Grade 10') returning id into e_ln;
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'wallet_payments_enabled';   -- dev has credit payments switched off; undone with the rest
  perform public.wallet_post(x.p, 'topup', x.a, 0, 'plan-top:' || x.p, null, 'test top-up') from (values (pa, 5000), (ln, 100), (p2, 6000), (p3, 9000)) x(p, a);

  w4 := pg_temp.weekly(array[3], array['10:00']);
  w8 := pg_temp.weekly(array[2, 5], array['16:00', '09:00']);
  w4b := pg_temp.weekly(array[4], array['11:00']);
  w12 := pg_temp.weekly(array[6, 7, 8], array['08:00', '13:30', '17:00']);

  -- THE TUTOR'S SWITCH
  r := r || pg_temp.chk('1 off by default: the tutor sees no sizes, the public page offers none',
    (pg_temp.run_as(ta, 'select (public.my_plan_settings() - ''is_tutor'')::text')) || ' ' || (public.public_tutor_page(code_a) -> 'plan_sizes')::text, '{"sizes": [], "page_on": true, "books_on_confirm": true} []');
  t := pg_temp.plan(pa, ch, ta, e_ch, w4, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('2 not switched on: refused, nothing kept', (t like '%does not offer a plan of 4 lessons%')::text || ' ' || pg_temp.state(pa), 'true 5000/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.run_as(tc, 'select public.set_my_plan_sizes(array[4])::text');
  r := r || pg_temp.chk('3 a tutor whose page does not book on confirm cannot switch plans on', (t like 'ERR: Monthly plans need a page where families book without asking you first.%')::text, 'true');
  r := r || pg_temp.chk('4 and is told why', pg_temp.run_as(tc, 'select (public.my_plan_settings() ->> ''books_on_confirm'')'), 'false');
  r := r || pg_temp.chk('5 only 4, 8 or 12', pg_temp.run_as(ta, 'select public.set_my_plan_sizes(array[5])::text'), 'ERR: A plan has 4, 8 or 12 lessons.');
  r := r || pg_temp.chk('6 a parent cannot offer plans', pg_temp.run_as(pa, 'select public.set_my_plan_sizes(array[4])::text'), 'ERR: Only a tutor offers monthly plans');
  t := pg_temp.run_as(ta, 'select public.set_my_plan_sizes(array[8, 4, 4])::text');
  r := r || pg_temp.chk('7 switched on: the sizes ticked, once each, on the public page and the booking page',
    ((t::jsonb) -> 'sizes')::text || (public.public_tutor_page(code_a) -> 'plan_sizes')::text || (pg_temp.run_as(pa, format('select (public.tutor_booking_page(%L) -> ''plan_sizes'')::text', code_a))), '[4, 8][4, 8][4, 8]');

  -- REFUSALS: nothing is kept
  t := pg_temp.plan(pa, ch, ta, e_ch, w12, pg_temp.flat(12, 280));
  r := r || pg_temp.chk('8 a size not offered: refused', (t like '%does not offer a plan of 12 lessons%')::text || ' ' || pg_temp.state(pa), 'true 5000/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.plan(ln, ln, ta, e_ln, w4, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('9 too little credit for the whole plan: refused with the shortfall, nothing held', t || ' | ' || pg_temp.state(ln), 'ERR: Your credit has R100. These 4 lessons cost R1120. Add R1020 or more. | 100/0 req 0 les 0 plans 0 uses 0');
  perform public.wallet_post(ln, 'topup', 700, 0, 'plan-top2:' || ln, null, 'test top-up');
  t := pg_temp.plan(ln, ln, ta, e_ln, w4, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('10 enough for two lessons only: still nothing', (t like '%Add R320 or more.')::text || ' ' || pg_temp.state(ln), 'true 800/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.plan(pa, ch, ta, e_ch, w4, pg_temp.flat(4, 280), null, '2026-01-01');
  r := r || pg_temp.chk('11 another version of the agreement: refused', (t like '%agreement has changed%')::text || ' ' || pg_temp.state(pa), 'true 5000/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.plan(pa, ch, ta, e_ch, w4, array[280, 280, 252, 280]);
  r := r || pg_temp.chk('12 one price different from the real one (third lesson): refused, the first two undone', (t like '%price has changed%')::text || ' ' || pg_temp.state(pa), 'true 5000/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.plan(pa, ch, ta, e_ch, w4, pg_temp.flat(4, 50), null, '2026-11-28', '1A');
  r := r || pg_temp.chk('13 a cheaper price level: refused', (t like '%changed%')::text || ' ' || pg_temp.state(pa), 'true 5000/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.plan(pa, ch2, ta, e_ch2, w4, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('14 another family''s child: refused', (t like 'ERR:%')::text || ' ' || pg_temp.state(pa), 'true 5000/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.plan(ch, ch, ta, e_ch, w4, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('15 a learner under 18: refused', (t like 'ERR:%')::text || ' ' || pg_temp.state(ch), 'true 0/0 req 0 les 0 plans 0 uses 0');

  -- THE DATES
  t := pg_temp.plan(pa, ch, ta, e_ch, w4[1:3], pg_temp.flat(3, 280));
  r := r || pg_temp.chk('16 three lessons: refused', t, 'ERR: Choose your lessons again.');
  bad := w4; bad[3] := bad[3] + interval '1 day';
  t := pg_temp.plan(pa, ch, ta, e_ch, bad, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('17 one week on another day (not a weekly pattern): refused', t, 'ERR: A plan repeats the same days and times for 4 weeks. Choose your times again.');
  bad := w4; bad[4] := bad[4] + interval '7 days';
  t := pg_temp.plan(pa, ch, ta, e_ch, bad, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('18 a fifth week: refused', t, 'ERR: All the lessons of a plan fall within 4 weeks. Choose your times again.');
  bad := pg_temp.weekly(array[10], array['10:00']);
  t := pg_temp.plan(pa, ch, ta, e_ch, bad, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('19 starting later than 8 days ahead: refused', (t like 'ERR: A plan starts within the next 8 days.%')::text, 'true');
  bad := pg_temp.weekly(array[3, 3], array['10:00', '12:00']);
  t := pg_temp.plan(pa, ch, ta, e_ch, bad, pg_temp.flat(8, 280));
  r := r || pg_temp.chk('20 two lessons on one day: refused', (t like 'ERR: A plan has at most one lesson a day.%')::text, 'true');
  bad := array[w4[2], w4[1], w4[3], w4[4]];
  t := pg_temp.plan(pa, ch, ta, e_ch, bad, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('21 dates out of order: refused', t, 'ERR: Choose your lessons again.');
  bad := pg_temp.weekly(array[0], array['23:30']);
  t := pg_temp.plan(pa, ch, ta, e_ch, bad, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('22 under 24 hours: refused', t, 'ERR: Choose times at least 24 hours from now.');
  bad := pg_temp.weekly(array[3], array['21:00']);
  t := pg_temp.plan(pa, ch, ta, e_ch, bad, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('23 outside the working hours: refused, naming the date', (t like 'ERR: ' || to_char(bad[1] at time zone 'Africa/Johannesburg', 'FMDay FMDD FMMonth, HH24:MI') || ': %available at that time%')::text || ' ' || pg_temp.state(pa), 'true 5000/0 req 0 les 0 plans 0 uses 0');

  t := pg_temp.run_as(pa, format('select public.confirm_lesson_plan(%L, %L, %L, ''2C'', %L::timestamptz[], %L::integer[], %L, ''2026-11-28'')::text', ch, e_ch, ta, '[0:3]=' || w4::text, pg_temp.flat(4, 280), 'zzodd_' || replace(gen_random_uuid()::text, '-', '')));
  r := r || pg_temp.chk('23a a list not counted from 1: refused', t || ' ' || pg_temp.state(pa), 'ERR: Choose your lessons again. 5000/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.run_as(pa, format('select public.confirm_lesson_plan(%L, %L, %L, ''2C'', %L::timestamptz[], %L::integer[], %L, ''2026-11-28'')::text', ch, e_ch, ta, format('{{"%s","%s"},{"%s","%s"}}', w4[1], w4[2], w4[3], w4[4]), pg_temp.flat(4, 280), 'zzodd_' || replace(gen_random_uuid()::text, '-', '')));
  r := r || pg_temp.chk('23b a list of lists: refused', t || ' ' || pg_temp.state(pa), 'ERR: Choose your lessons again. 5000/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.plan(pa, ch, ta, e_ch, w4, array[280, 280, null, 280]);
  r := r || pg_temp.chk('23c a price missing: refused', t || ' ' || pg_temp.state(pa), 'ERR: Choose your lessons again. 5000/0 req 0 les 0 plans 0 uses 0');

  -- A CLASH: another family has one lesson in the third week; the whole plan is refused and that date is named
  t := pg_temp.run_as(p3, format('select public.confirm_page_booking(%L, %L, %L, ''2C'', %L, 1, %L, 280)::text', ch3, e_ch3, ta, w4[3] + interval '30 minutes', 'zzone_' || replace(gen_random_uuid()::text, '-', '')));
  r := r || pg_temp.chk('24 a single booking by another family, week three', (t like '%"booked": true%')::text, 'true');
  t := pg_temp.plan(pa, ch, ta, e_ch, w4, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('25 clash: the whole plan refused, the clashing date named', (t like 'ERR: ' || to_char(w4[3] at time zone 'Africa/Johannesburg', 'FMDay FMDD FMMonth, HH24:MI') || ': %available at that time%')::text || ' ' || pg_temp.state(pa), 'true 5000/0 req 0 les 0 plans 0 uses 0');
  r := r || pg_temp.chk('26 and no notice of a refused plan reached anyone', (select count(*)::text from notifications where profile_id = pa and type in ('request_accepted', 'session_booked')) || '/' || (select count(*)::text from notifications where profile_id = ta and type = 'session_booked'), '0/1');
  select resulting_session_id into s from session_requests where requested_by_profile_id = p3;
  perform pg_temp.run_as(p3, format('select public.cancel_session(%L, null)::text', s));
  delete from notifications where profile_id in (ta, p3, ch3);

  -- ALL OR NONE, BOOKED
  t0 := clock_timestamp();
  t := pg_temp.plan(pa, ch, ta, e_ch, w8, pg_temp.flat(8, 280), v_ref);
  v_ms := (extract(epoch from clock_timestamp() - t0) * 1000)::int;
  j := case when t like 'ERR%' then null else t::jsonb end;
  r := r || pg_temp.chk('27 eight lessons booked by one confirm', coalesce(j ->> 'booked', t) || ' ' || coalesce(j ->> 'paid_rand', '-') || ' ' || coalesce(jsonb_array_length(j -> 'lessons')::text, '-') || ' | ' || pg_temp.state(pa), 'true 2240 8 | 2760/0 req 8 les 8 plans 1 uses 0');
  r := r || pg_temp.chk('28 on exactly the dates chosen, in order', (select string_agg((l ->> 'start')::timestamptz::text, ',' order by n) from jsonb_array_elements(j -> 'lessons') with ordinality x(l, n)), (select string_agg(x::text, ',' order by n) from unnest(w8) with ordinality y(x, n)));
  r := r || pg_temp.chk('29 each an ordinary lesson: scheduled, the tutor''s pay as usual, paid from credit, from the page', (select count(*) || ' ' || bool_and(x.status = 'scheduled' and x.tutor_id = ta and x.student_id = ch and x.gross_amount = 280 and x.tutor_payout_amount = 280 - round(280 * x.platform_commission_pct / 100) and x.wallet_paid and q2.status = 'accepted' and q2.payment_status = 'wallet_paid' and q2.via_tutor_page and q2.resulting_session_id = x.id)::text
    from sessions x join session_requests q2 on q2.resulting_session_id = x.id where x.booked_by_profile_id = pa), '8 true');
  r := r || pg_temp.chk('30 the record: account, learner, size, price, the agreement version and time', (select concat_ws('/', payer_id = pa, student_id = ch, tutor_id = ta, lessons, subject_name, grade_level, level_id, total_rand, discount_rand, agreement_version, agreed_at is not null, first_start = w8[1], last_start = w8[8], reference = v_ref) from lesson_plans where payer_id = pa), 't/t/t/8/Zorology/Grade 10/2C/2240/0/2026-11-28/t/t/t/t');
  r := r || pg_temp.chk('31 and its eight lessons', (select count(*) || '/' || count(distinct l.session_id) || '/' || sum(l.price_rand) from lesson_plan_lessons l join lesson_plans p on p.id = l.plan_id where p.payer_id = pa), '8/8/2240');
  r := r || pg_temp.chk('32 the tutor gets ONE bell for the plan, with every date', (select count(*) || '/' || count(*) filter (where type = 'session_booked' and title = 'A monthly plan was booked from your page' and body like 'Booked: Cy (Zorology), 8 lessons: %, % (SAST). You do not need to accept them.%' and array_length(string_to_array(body, ', '), 1) >= 8) from notifications where profile_id = ta and type in ('session_booked', 'request_for_you', 'request_accepted')), '1/1');
  r := r || pg_temp.chk('33 the family gets ONE bell, and so does the learner', (select count(*) || '/' || count(*) filter (where title = 'Your 8 lessons are booked' and body like 'Your monthly plan with Odette (Zorology) is booked: % (SAST). R2240 was taken from your credit.%') from notifications where profile_id = pa and type in ('request_accepted', 'session_booked')) || ' ' || (select count(*)::text from notifications where profile_id = ch and type = 'request_accepted'), '1/1 1');
  t := pg_temp.plan(pa, ch, ta, e_ch, w8, pg_temp.flat(8, 280), v_ref);
  r := r || pg_temp.chk('34 a double tap: the same plan answered, nothing more booked or charged', coalesce((case when t like 'ERR%' then null else t::jsonb end) ->> 'already', t) || ' ' || ((case when t like 'ERR%' then null else t::jsonb end) ->> 'plan_id' = j ->> 'plan_id')::text || ' | ' || pg_temp.state(pa), 'true true | 2760/0 req 8 les 8 plans 1 uses 0');
  t := pg_temp.plan(pa, ch, ta, e_ch, w8, pg_temp.flat(8, 280));
  r := r || pg_temp.chk('35 the same dates under a new reference: refused (taken), nothing more', (t like '%available at that time%')::text || ' | ' || pg_temp.state(pa), 'true | 2760/0 req 8 les 8 plans 1 uses 0');
  r := r || pg_temp.chk('36 the parts cannot be called on their own', pg_temp.run_as(pa, format('select public.start_lesson_plan(%L, %L, %L, ''2C'', %L::timestamptz[], %L::integer[], %L, ''2026-11-28'')::text', ch, e_ch, ta, w4, pg_temp.flat(4, 280), v_ref2))
    || ' / ' || pg_temp.run_as(pa, format('select public.finish_lesson_plan(%L, ''{}''::uuid[])::text', j ->> 'plan_id')) || ' | ' || pg_temp.state(pa), 'ERR: Not allowed / ERR: Not allowed | 2760/0 req 8 les 8 plans 1 uses 0');
  r := r || pg_temp.chk('37 another account does not get this plan''s answer', pg_temp.run_as(p2, format('select public.lesson_plan_result(%L)::text', v_ref)), 'null');

  -- CODE USES: three discounted lessons inside one plan, and a cancelled one gives its use back
  update profiles set promo_code_id = code_id where id = p2;
  t := pg_temp.plan(p2, ch2, ta, e_ch2, w4b, pg_temp.flat(4, 238));
  r := r || pg_temp.chk('38 a code family offering the discount on all four: refused, no use taken', (t like '%price has changed%')::text || ' ' || pg_temp.state(p2), 'true 6000/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.plan(p2, ch2, ta, e_ch2, w4b, array[238, 238, 238, 280], v_ref2);
  j := case when t like 'ERR%' then null else t::jsonb end;
  r := r || pg_temp.chk('39 the first three lessons at the code price, the fourth at the level price', coalesce(j ->> 'paid_rand', t) || ' ' || coalesce(j ->> 'discount_rand', '-') || ' | ' || pg_temp.state(p2), '994 126 | 5006/0 req 4 les 4 plans 1 uses 3');
  r := r || pg_temp.chk('40 numbered in date order; the tutor is paid the same for all four', (select string_agg(u.lesson_number || ':' || (r2.requested_start = w4b[u.lesson_number])::text, ',' order by u.lesson_number) from promo_code_uses u join session_requests r2 on r2.id = u.request_id where u.profile_id = p2) || ' ' || (select count(distinct tutor_payout_amount)::text from sessions where booked_by_profile_id = p2), '1:true,2:true,3:true 1');
  select l.session_id into s from lesson_plan_lessons l join lesson_plans p on p.id = l.plan_id where p.payer_id = p2 and l.seq = 2;
  t := pg_temp.run_as(p2, format('select public.cancel_session(%L, null)::text', s));
  r := r || pg_temp.chk('41 the family cancels a discounted lesson: R238 back, its use back, the rest stay', (t not like 'ERR%')::text || ' ' || pg_temp.state(p2), 'true 5244/0 req 4 les 3 plans 1 uses 2');
  r := r || pg_temp.chk('42 and the next lesson carries the discount again', pg_temp.run_as(p2, 'select (public.my_promo_quote(280) ->> ''pay_rand'') || '' '' || (public.my_promo_quote(280) ->> ''lesson_number'')'), '238 3');
  select l.session_id into s from lesson_plan_lessons l join lesson_plans p on p.id = l.plan_id where p.payer_id = p2 and l.seq = 4;
  t := pg_temp.run_as(ta, format('select public.cancel_session(%L, null)::text', s));
  r := r || pg_temp.chk('43 the tutor cancels a full-price lesson: R280 back', (t not like 'ERR%')::text || ' ' || pg_temp.state(p2), 'true 5524/0 req 4 les 2 plans 1 uses 2');
  t := pg_temp.plan(p2, ch2, ta, e_ch2, pg_temp.weekly(array[5], array['14:00']), array[238, 280, 280, 280]);
  r := r || pg_temp.chk('44 a plan with one code use left: one lesson at the code price', coalesce((case when t like 'ERR%' then null else t::jsonb end) ->> 'paid_rand', t) || ' ' || pg_temp.state(p2), '1078 4446/0 req 8 les 6 plans 2 uses 3');

  -- AN ADULT LEARNER, AND TWELVE LESSONS
  perform pg_temp.run_as(ta, 'select public.set_my_plan_sizes(array[4, 8, 12])::text');
  perform public.wallet_post(ln, 'topup', 320, 0, 'plan-top3:' || ln, null, 'test top-up');
  t := pg_temp.plan(ln, ln, ta, e_ln, pg_temp.weekly(array[3], array['18:00']), pg_temp.flat(4, 280));
  r := r || pg_temp.chk('45 an adult learner books a plan with exactly enough credit', coalesce((case when t like 'ERR%' then null else t::jsonb end) ->> 'paid_rand', t) || ' ' || pg_temp.state(ln) || ' ' || (select count(*)::text from notifications where profile_id = ln and type = 'request_accepted'), '1120 0/0 req 4 les 4 plans 1 uses 0 1');
  t0 := clock_timestamp();
  t := pg_temp.plan(p3, ch3, ta, e_ch3, w12, pg_temp.flat(12, 280), v_ref3);
  v_ms := greatest(v_ms, (extract(epoch from clock_timestamp() - t0) * 1000)::int);
  r := r || pg_temp.chk('46 twelve lessons by one confirm', coalesce((case when t like 'ERR%' then null else t::jsonb end) ->> 'paid_rand', t) || ' ' || pg_temp.state(p3), '3360 5640/0 req 13 les 12 plans 1 uses 0');
  r := r || pg_temp.chk('47 well inside the 8 second limit of the app''s database calls (under 4000 ms)', (v_ms < 4000)::text, 'true');
  r := r || '   (slowest plan confirm in this run: ' || v_ms || ' ms)' || E'\n';

  -- THE TUTOR SWITCHES OFF, OR THE PAGE STOPS BOOKING ON CONFIRM
  t := pg_temp.run_as(ta, 'select public.set_my_plan_sizes(''{}''::integer[])::text');
  r := r || pg_temp.chk('48 switched off: no sizes offered, booked lessons stay', (public.public_tutor_page(code_a) -> 'plan_sizes')::text || ' ' || pg_temp.state(p3), '[] 5640/0 req 13 les 12 plans 1 uses 0');
  t := pg_temp.plan(pa, ch, ta, e_ch, w4, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('49 and a plan is refused', (t like '%does not offer a plan%')::text, 'true');
  perform pg_temp.run_as(tb, 'select public.set_my_plan_sizes(array[4])::text');
  delete from policy_acceptances where profile_id = tb;
  t := pg_temp.plan(pa, ch, tb, e_ch, w4, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('50 a page that no longer books on confirm offers no plan and refuses one', (select (public.public_tutor_page(code) -> 'plan_sizes')::text from promo_codes where owner_tutor_id = tb limit 1) || ' ' || (t like '%cannot be booked from this page%')::text, '[] true');
  t := pg_temp.run_as(tb, 'select public.set_my_plan_sizes(''{}''::integer[])::text');
  r := r || pg_temp.chk('51 switching off is always allowed', ((case when t like 'ERR%' then null else t::jsonb end) -> 'sizes')::text, '[]');

  -- THE RENEWAL NOTICE
  perform pg_temp.run_as(ta, 'select public.set_my_plan_sizes(array[4, 8, 12])::text');
  delete from notifications where type = 'lesson_plan_renewal';
  update lesson_plans set reminded_at = now() where payer_id not in (pa, p2, p3, ln);   -- anything else on this database is left out of the count
  r := r || pg_temp.chk('52 more than a week before the last lesson: nothing', public.send_lesson_plan_renewal_notices()::text, '0');
  -- pa: the whole plan moved so that the last lesson is 6 days away
  update sessions x set scheduled_start = x.scheduled_start - (w8[8] - (now() + interval '6 days')) from lesson_plan_lessons l join lesson_plans p on p.id = l.plan_id where p.payer_id = pa and x.id = l.session_id;
  r := r || pg_temp.chk('53 a week before the last lesson: one notice', public.send_lesson_plan_renewal_notices()::text, '1');
  r := r || pg_temp.chk('54 to the account that booked, with the tutor''s page', (select count(*) || '/' || count(*) filter (where profile_id = pa and title = 'Book your next 4 weeks' and body like 'The last lesson of your plan with Odette is on % (SAST). A plan does not renew by itself:%tutorlage.com/t/' || code_a || '.') from notifications where type = 'lesson_plan_renewal'), '1/1');
  r := r || pg_temp.chk('55 never twice', public.send_lesson_plan_renewal_notices()::text, '0');
  -- ln: every lesson cancelled
  update sessions x set status = 'cancelled_by_student', scheduled_start = now() + interval '3 days' from lesson_plan_lessons l join lesson_plans p on p.id = l.plan_id where p.payer_id = ln and x.id = l.session_id;
  r := r || pg_temp.chk('56 a plan with every lesson cancelled: nothing', public.send_lesson_plan_renewal_notices()::text, '0');
  -- p3: due, but the tutor has switched plans off
  update sessions x set scheduled_start = x.scheduled_start - (w12[12] - (now() + interval '5 days')) from lesson_plan_lessons l join lesson_plans p on p.id = l.plan_id where p.payer_id = p3 and x.id = l.session_id;
  perform pg_temp.run_as(ta, 'select public.set_my_plan_sizes(''{}''::integer[])::text');
  r := r || pg_temp.chk('57 plans switched off by the tutor: nothing', public.send_lesson_plan_renewal_notices()::text, '0');
  perform pg_temp.run_as(ta, 'select public.set_my_plan_sizes(array[12])::text');
  r := r || pg_temp.chk('58 offered again: the notice goes', public.send_lesson_plan_renewal_notices()::text, '1');
  -- p2: the older plan is due, but a newer plan with the same tutor for the same learner exists
  update sessions x set scheduled_start = now() + interval '2 days' from lesson_plan_lessons l join lesson_plans p on p.id = l.plan_id where p.payer_id = p2 and p.reference = v_ref2 and x.id = l.session_id;
  update lesson_plans set last_start = last_start + interval '1 day' where payer_id = p2 and reference <> v_ref2;
  r := r || pg_temp.chk('59 the next plan already booked: nothing for the older one', public.send_lesson_plan_renewal_notices()::text, '0');
  r := r || pg_temp.chk('60 the daily job', (select schedule || ' ' || command from cron.job where jobname = 'lesson-plan-renewal'), '15 5 * * * select public.send_lesson_plan_renewal_notices();');

  -- RIGHTS
  r := r || pg_temp.chk('61 signed-out visitors can call none of it', concat_ws('/',
      has_function_privilege('anon', 'public.confirm_lesson_plan(uuid,uuid,uuid,text,timestamptz[],integer[],text,text)', 'execute'),
      has_function_privilege('anon', 'public.start_lesson_plan(uuid,uuid,uuid,text,timestamptz[],integer[],text,text)', 'execute'),
      has_function_privilege('anon', 'public.finish_lesson_plan(uuid,uuid[])', 'execute'),
      has_function_privilege('anon', 'public.lesson_plan_result(text)', 'execute'),
      has_function_privilege('anon', 'public.my_plan_settings()', 'execute'),
      has_function_privilege('anon', 'public.set_my_plan_sizes(integer[])', 'execute'),
      has_function_privilege('anon', 'public.send_lesson_plan_renewal_notices()', 'execute'),
      has_function_privilege('authenticated', 'public.send_lesson_plan_renewal_notices()', 'execute'),
      has_function_privilege('authenticated', 'public.tutor_plan_sizes(uuid)', 'execute')), 'f/f/f/f/f/f/f/f/f');
  r := r || pg_temp.chk('62 the tables are closed to the app', concat_ws('/',
      (select bool_or(has_table_privilege(who, tab, priv))::text from unnest(array['anon', 'authenticated']) who, unnest(array['public.lesson_plans', 'public.lesson_plan_lessons', 'public.tutor_plan_settings']) tab, unnest(array['select', 'insert', 'update', 'delete']) priv),
      (select bool_and(relrowsecurity)::text from pg_class where oid in ('public.lesson_plans'::regclass, 'public.lesson_plan_lessons'::regclass, 'public.tutor_plan_settings'::regclass))), 'false/true');
  r := r || pg_temp.chk('63 the public page still answers signed-out visitors, with the sizes', (pg_temp.run_as(null, format('select (public.public_tutor_page(%L) -> ''plan_sizes'')::text', code_a))), '[12]');
  raise exception E'REPORT monthly_plans\n%', r;
end $$;
