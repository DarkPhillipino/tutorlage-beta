-- ROLLED BACK ONLY. Test of migration 20261128190000_monthly_plans.sql (PM lines 91 to 94 and 96, 28 Nov 2026). Run it with scripts/run-rolled-back-test.mjs, or
-- begin; <migration if not yet applied> <this file> rollback; The last line raises so everything is undone. Never run bare on production. Made-up people only.
-- Every line ends "ok" or "FAIL".
do $$
declare
  r text := ''; z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '40 years')::date::text; minor text := (current_date - interval '12 years')::date::text;
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); tc uuid := gen_random_uuid(); td uuid := gen_random_uuid(); te uuid := gen_random_uuid(); pa uuid := gen_random_uuid(); ch uuid := gen_random_uuid(); ln uuid := gen_random_uuid();
  p2 uuid := gen_random_uuid(); ch2 uuid := gen_random_uuid(); p3 uuid := gen_random_uuid(); ch3 uuid := gen_random_uuid(); sa uuid := gen_random_uuid(); fm uuid := gen_random_uuid();
  e_ch uuid; e_ch2 uuid; e_ch3 uuid; e_ln uuid; code_a text; code_b text; code_id uuid; t text; j jsonb; k jsonb; s uuid; s2 uuid; q uuid; q2 uuid; t0 timestamptz; v_ms integer; v_from date;
  v_ref text := 'zzplan_' || replace(gen_random_uuid()::text, '-', ''); v_ref2 text := 'zzplan_' || replace(gen_random_uuid()::text, '-', '');
  w4 timestamptz[]; w4b timestamptz[]; w8 timestamptz[]; w28 timestamptz[]; u10 timestamptz[]; w2 timestamptz[]; c6 timestamptz[]; bad timestamptz[]; vp timestamptz[];
begin
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'tutor_personal_codes_auto';  -- RELEASE 3 auto codes: off for new tutors since 20261210120000; this suite is about tutors who have one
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
  create function pg_temp.js(p_t text) returns jsonb language sql as $f$ select case when p_t like 'ERR%' or p_t in ('null', '') then null else p_t::jsonb end $f$;
  create function pg_temp.at_sa(p_days int, p_time text) returns timestamptz language sql as $f$
    select (((now() at time zone 'Africa/Johannesburg')::date + p_days) + p_time::time) at time zone 'Africa/Johannesburg' $f$;
  -- a weekly pattern: for each (days ahead, time) four weeks running, in order of time
  create function pg_temp.weekly(p_days int[], p_times text[]) returns timestamptz[] language sql as $f$
    select array_agg(pg_temp.at_sa(p_days[i] + 7 * k, p_times[i]) order by pg_temp.at_sa(p_days[i] + 7 * k, p_times[i]))
      from generate_subscripts(p_days, 1) i, generate_series(0, 3) k $f$;
  create function pg_temp.on_days(p_days int[], p_time text) returns timestamptz[] language sql as $f$
    select array_agg(pg_temp.at_sa(d, p_time) order by d) from unnest(p_days) d $f$;
  create function pg_temp.flat(p_n int, p_rand int) returns int[] language sql as $f$ select array_fill(p_rand, array[p_n]) $f$;
  create function pg_temp.plan(p_payer uuid, p_learner uuid, p_tutor uuid, p_enr uuid, p_starts timestamptz[], p_prices int[], p_ref text default null, p_choices jsonb default '{}',
                               p_request uuid default null, p_agree text default '2026-11-28-online', p_level text default '2C', p_from date default null) returns text language plpgsql as $f$
    declare v_from date := coalesce(p_from, public.plan_first_day());
    begin
      return pg_temp.run_as(p_payer, format('select public.confirm_lesson_plan(%L, %L, %L, %L, %L, %L::timestamptz[], %L::integer[], %L, %L, %L::jsonb, %L)::text', p_learner, p_enr, p_tutor, p_level, v_from,
        p_starts, p_prices, coalesce(p_ref, 'zzplan_' || replace(gen_random_uuid()::text, '-', '')), p_agree, p_choices, p_request));
    end $f$;
  create function pg_temp.ask(p_payer uuid, p_learner uuid, p_tutor uuid, p_enr uuid, p_starts timestamptz[], p_price int, p_ref text default null, p_mode text default null, p_place text default null) returns text language plpgsql as $f$
    declare v_from date := public.plan_first_day();
    begin
      return pg_temp.run_as(p_payer, format('select public.request_custom_plan(%L, %L, %L, ''2C'', %L, %L::timestamptz[], %L, %L, %L, %L)::text', p_learner, p_enr, p_tutor, v_from, p_starts, p_price,
        coalesce(p_ref, 'zzask_' || replace(gen_random_uuid()::text, '-', '')), p_mode, p_place));
    end $f$;
  -- wallet, requests, scheduled lessons, plans, live code uses
  create function pg_temp.state(p_payer uuid) returns text language sql as $f$
    select coalesce((select available_rand || '/' || held_rand from public.wallets where profile_id = p_payer), '0/0') || ' req ' || (select count(*) from public.session_requests where requested_by_profile_id = p_payer)
        || ' les ' || (select count(*) from public.sessions where booked_by_profile_id = p_payer and status = 'scheduled') || ' plans ' || (select count(*) from public.lesson_plans where payer_id = p_payer)
        || ' uses ' || (select count(*) from public.promo_code_uses where profile_id = p_payer and returned_at is null) $f$;
  -- the tutor's room: capacity of each week, the total, the sizes
  create function pg_temp.room(p_tutor uuid) returns text language plpgsql as $f$
    declare j jsonb := (pg_temp.run_as(p_tutor, 'select public.my_plan_settings()::text'))::jsonb;
    begin
      return (select string_agg(w ->> 'capacity', ',' order by w ->> 'from') from jsonb_array_elements(j -> 'weeks') w) || ' = ' || (j ->> 'capacity') || ' ' || (j -> 'sizes')::text;
    end $f$;
  create function pg_temp.limits(p_tutor uuid, p_on boolean, p_limits int[]) returns text language plpgsql as $f$
    begin return pg_temp.run_as(p_tutor, format('select public.set_my_plan_settings(%L, %L::integer[])::text', p_on, p_limits)); end $f$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select x.id, z, 'authenticated', 'authenticated', 'plan.' || x.id || '@example.invalid', jsonb_build_object('role', x.role, 'first_name', x.first, 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
    from (values (ta, 'tutor', 'Odette'), (tb, 'tutor', 'Bo'), (tc, 'tutor', 'Cleo'), (td, 'tutor', 'Dee'), (te, 'tutor', 'Eve'), (pa, 'parent', 'Pat'), (ln, 'student', 'Nia'), (p2, 'parent', 'Quin'), (p3, 'parent', 'Rae')) as x(id, role, first);
  update profiles set date_of_birth = adult::date where id in (ta, tb, tc, td, te, pa, ln, p2, p3);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (ch, z, 'authenticated', 'authenticated', 'plan.c.' || ch || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Cy', 'date_of_birth', minor), jsonb_build_object('created_by_guardian', pa, 'relationship', 'mother')),
    (ch2, z, 'authenticated', 'authenticated', 'plan.d.' || ch2 || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Di', 'date_of_birth', minor), jsonb_build_object('created_by_guardian', p2, 'relationship', 'mother')),
    (ch3, z, 'authenticated', 'authenticated', 'plan.e.' || ch3 || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Ed', 'date_of_birth', minor), jsonb_build_object('created_by_guardian', p3, 'relationship', 'father')),
    (sa, z, 'authenticated', 'authenticated', 'plan.sa.' || sa || '@example.invalid', jsonb_build_object('first_name', 'Sue', 'surname', 'Super', 'date_of_birth', adult), '{}'),
    (fm, z, 'authenticated', 'authenticated', 'plan.fm.' || fm || '@example.invalid', jsonb_build_object('first_name', 'Fin', 'surname', 'Manager', 'date_of_birth', adult), '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
    (sa, 'Sue', 'Super', 'plan.sa.' || sa || '@example.invalid', '', 'super_admin', true), (fm, 'Fin', 'Manager', 'plan.fm.' || fm || '@example.invalid', '', 'finance_manager', true);
  update profiles set created_at = now() - interval '60 days', promo_code_id = null where id in (pa, ln, p2, p3);
  update tutor_profiles set is_verified = true, current_tier_id = 2, current_sub_tier_id = '2C', credential_floor_sub_tier_id = null, institution_id = null where id in (ta, tb, tc, td, te);
  insert into tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on)
    select x, 'police_clearance', 'fixture/p-' || x, 'verified', (now() - interval '3 months')::date from unnest(array[ta, tb, tc, td, te]) x;
  perform pg_temp.seed_verified_mark(x, 'Zorology') from unnest(array[ta, tb, tc, td, te]) x;
  insert into tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status)
    select x, 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified' from unnest(array[ta, tb, tc, td, te]) x;
  insert into tutor_availability (tutor_id, day_of_week, start_time, end_time)
    select x, d, '07:00'::time, '20:00'::time from generate_series(0, 6) d, unnest(array[ta, tb, tc, td, te]) x;
  insert into tutor_public_profile (tutor_id, is_public) select x, true from unnest(array[ta, tb, tc, td, te]) x on conflict (tutor_id) do update set is_public = true, withdrawn_at = null;
  insert into promo_codes (code, label, percent_off, uses_per_account, active, owner_tutor_id)
    select 'ZZPL' || substr(replace(x::text, '-', ''), 1, 8), 'zz test', 15, 3, true, x from unnest(array[ta, tb, tc, td, te]) x where not exists (select 1 from promo_codes c where c.owner_tutor_id = x);
  update promo_codes set active = true, percent_off = 15, uses_per_account = 3, valid_from = now() - interval '1 day', valid_until = null, max_families = null where owner_tutor_id in (ta, tb, tc, td, te);
  select id, code into code_id, code_a from promo_codes where owner_tutor_id = ta limit 1;
  select code into code_b from promo_codes where owner_tutor_id = tb limit 1;
  delete from policy_acceptances where profile_id in (ta, tb, tc, td, te);
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, method)
    select x.p, x.p, 'terms', x.v, 'signup_checkbox' from (values (ta, '2026-11-28'), (tb, '2026-11-28'), (tc, '2026-11-15'), (td, '2026-11-28'), (te, '2026-11-28')) x(p, v);
  update system_settings set setting_value = '"2026-11-28"'::jsonb where setting_key = 'current_terms_version';
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch, 'Zorology', 'Grade 10') returning id into e_ch;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch2, 'Zorology', 'Grade 10') returning id into e_ch2;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch3, 'Zorology', 'Grade 10') returning id into e_ch3;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ln, 'Zorology', 'Grade 10') returning id into e_ln;
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'wallet_payments_enabled';   -- dev has credit payments switched off; undone with the rest
  perform public.wallet_post(x.p, 'topup', x.a, 0, 'plan-top:' || x.p, null, 'test top-up') from (values (pa, 9000), (ln, 100), (p2, 9000), (p3, 9000)) x(p, a);

  v_from := public.plan_first_day();
  w4 := pg_temp.weekly(array[3], array['10:00']);
  w8 := pg_temp.weekly(array[2, 5], array['16:00', '09:00']);
  w4b := pg_temp.weekly(array[4], array['11:00']);
  u10 := pg_temp.on_days(array[2, 3, 4, 9, 10, 11, 16, 17, 23, 24], '15:00');
  w28 := pg_temp.weekly(array[2, 3, 4, 5, 6, 7, 8], array['08:00', '08:00', '08:00', '08:00', '08:00', '08:00', '08:00']);

  -- travel charging has its own test (plan_travel.sql): here it is off, so no distance is asked
  delete from system_settings where setting_key = 'travel_rate_rand_per_km';

  -- A. THE TUTOR'S SWITCH AND ROOM
  t := pg_temp.run_as(ta, 'select (public.my_plan_settings() - ''weeks'' - ''requests'' - ''plans'' - ''is_tutor'' - ''travel'' - ''agreement_version'' - ''agreed_version'' - ''price_rand'')::text');
  r := r || pg_temp.chk('A1 off by default, 3 a week prefilled, so room for 12: 4, 8 and 12', t, '{"on": false, "sizes": [4, 8, 12], "page_on": true, "capacity": 12, "week_limits": [3, 3, 3, 3], "contact_allowed": false, "books_on_confirm": true}');
  r := r || pg_temp.chk('A2 the public page offers none while off', public.public_tutor_page(code_a) ->> 'plans', 'false');
  t := pg_temp.plan(pa, ch, ta, e_ch, w4, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('A3 off: a plan is refused', (t like '%does not offer monthly plans%')::text || ' ' || pg_temp.state(pa), 'true 9000/0 req 0 les 0 plans 0 uses 0');
  r := r || pg_temp.chk('A4 a tutor whose page does not book on confirm cannot switch plans on', (pg_temp.limits(tc, true, array[3,3,3,3]) like 'ERR: Monthly plans need a page where families book without asking you first.%')::text, 'true');
  r := r || pg_temp.chk('A5 but can always switch off', (pg_temp.js(pg_temp.limits(tc, false, array[3,3,3,3])) ->> 'on'), 'false');
  r := r || pg_temp.chk('A6 four numbers from 0 to 7', concat_ws(' | ', pg_temp.limits(ta, true, array[3,3,3]), pg_temp.limits(ta, true, array[3,3,3,8]), pg_temp.limits(ta, true, array[3,null,3,3])),
    'ERR: Give the most lessons for each of the 4 weeks, from 0 to 7. | ERR: Give the most lessons for each of the 4 weeks, from 0 to 7. | ERR: Give the most lessons for each of the 4 weeks, from 0 to 7.');
  r := r || pg_temp.chk('A7 a parent cannot offer plans', pg_temp.limits(pa, true, array[3,3,3,3]), 'ERR: Only a tutor offers monthly plans');
  perform pg_temp.limits(ta, true, array[3,3,2,2]);
  r := r || pg_temp.chk('A8 weeks of 3, 3, 2, 2: room 10, sizes 4, 8 and 10, nothing above', pg_temp.room(ta), '3,3,2,2 = 10 [4, 8, 10]');
  j := pg_temp.js(pg_temp.run_as(pa, format('select public.tutor_plan_offer(%L)::text', code_a)));
  r := r || pg_temp.chk('A9 the family''s page: the same sizes, four weeks from two days ahead, online agreement, no contact choice', concat_ws(' ', public.public_tutor_page(code_a) ->> 'plans', j ->> 'on', (j -> 'sizes')::text, j ->> 'capacity',
    (j ->> 'from')::date - (now() at time zone 'Africa/Johannesburg')::date, jsonb_array_length(j -> 'weeks'), j ->> 'agreement_version', j ->> 'contact_allowed'), 'true true [4, 8, 10] 10 2 4 2026-11-28-online false');

  -- B. REFUSALS: nothing is kept
  t := pg_temp.plan(pa, ch, ta, e_ch, pg_temp.weekly(array[2,4,6], array['08:00','08:00','08:00']), pg_temp.flat(12, 280));
  r := r || pg_temp.chk('B1 twelve, more than the room: refused', (t like 'ERR: There is room for 2 lessons in the week of %')::text || ' ' || pg_temp.state(pa), 'true 9000/0 req 0 les 0 plans 0 uses 0');
  bad := pg_temp.on_days(array[2, 3, 4, 5], '10:00');
  t := pg_temp.plan(pa, ch, ta, e_ch, bad, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('B2 four lessons in a week with room for three: refused', (t like 'ERR: There is room for 3 lessons in the week of %')::text || ' ' || pg_temp.state(pa), 'true 9000/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.plan(pa, ch, ta, e_ch, pg_temp.on_days(array[2, 9, 16], '10:00'), pg_temp.flat(3, 280));
  r := r || pg_temp.chk('B3 a number that is not a size: refused', (t like '%does not offer a plan of 3 lessons%')::text || ' ' || pg_temp.state(pa), 'true 9000/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.plan(ln, ln, ta, e_ln, w4, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('B4 too little credit for the whole plan: refused with the shortfall, nothing held', t || ' | ' || pg_temp.state(ln), 'ERR: Your credit has R100. These 4 lessons cost R1120. Add R1020 or more. | 100/0 req 0 les 0 plans 0 uses 0');
  perform public.wallet_post(ln, 'topup', 700, 0, 'plan-top2:' || ln, null, 'test top-up');
  t := pg_temp.plan(ln, ln, ta, e_ln, w4, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('B5 enough for two lessons only: still nothing', (t like '%Add R320 or more.')::text || ' ' || pg_temp.state(ln), 'true 800/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.plan(pa, ch, ta, e_ch, w4, pg_temp.flat(4, 280), null, '{}', null, '2026-11-28b');
  r := r || pg_temp.chk('B6 another version of the agreement: refused', (t like '%agreement has changed%')::text || ' ' || pg_temp.state(pa), 'true 9000/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.plan(pa, ch, ta, e_ch, w4, array[280, 280, 252, 280]);
  r := r || pg_temp.chk('B7 one price different from the real one (third lesson): refused, the first two undone', (t like '%price has changed%')::text || ' ' || pg_temp.state(pa), 'true 9000/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.plan(pa, ch, ta, e_ch, w4, pg_temp.flat(4, 50), null, '{}', null, '2026-11-28-online', '1A');
  r := r || pg_temp.chk('B8 a cheaper price level: refused', (t like '%changed%')::text || ' ' || pg_temp.state(pa), 'true 9000/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.plan(pa, ch2, ta, e_ch2, w4, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('B9 another family''s child: refused', (t like 'ERR:%')::text || ' ' || pg_temp.state(pa), 'true 9000/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.plan(ch, ch, ta, e_ch, w4, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('B10 a learner under 18: refused', (t like 'ERR:%')::text || ' ' || pg_temp.state(ch), 'true 0/0 req 0 les 0 plans 0 uses 0');
  t := pg_temp.plan(pa, ch, ta, e_ch, w4, pg_temp.flat(4, 280), null, '{"mode": "in_person", "place": "12 Test Road"}');
  r := r || pg_temp.chk('B11 a tutor who is not approved: no in-person choice', (t like 'ERR: Lessons with this tutor are online%')::text || ' ' || pg_temp.state(pa), 'true 9000/0 req 0 les 0 plans 0 uses 0');
  bad := pg_temp.weekly(array[3], array['10:00']); bad[4] := bad[4] + interval '7 days';
  r := r || pg_temp.chk('B12 a fifth week: refused', (pg_temp.plan(pa, ch, ta, e_ch, bad, pg_temp.flat(4, 280)) like 'ERR: All the lessons of a plan fall within its 4 weeks.%')::text, 'true');
  bad := pg_temp.weekly(array[1], array['10:00']);
  r := r || pg_temp.chk('B13 before the four weeks begin: refused', (pg_temp.plan(pa, ch, ta, e_ch, bad, pg_temp.flat(4, 280)) like 'ERR: All the lessons of a plan fall within its 4 weeks.%')::text, 'true');
  r := r || pg_temp.chk('B14 four weeks the page never showed: refused', pg_temp.plan(pa, ch, ta, e_ch, pg_temp.weekly(array[6], array['10:00']), pg_temp.flat(4, 280), null, '{}', null, '2026-11-28-online', '2C', v_from + 3), 'ERR: Reload this page and choose your times again.');
  bad := array[pg_temp.at_sa(2, '08:00'), pg_temp.at_sa(2, '10:00'), pg_temp.at_sa(9, '08:00'), pg_temp.at_sa(16, '08:00')];
  r := r || pg_temp.chk('B15 two lessons on one day: refused', (pg_temp.plan(pa, ch, ta, e_ch, bad, pg_temp.flat(4, 280)) like 'ERR: A plan has at most one lesson a day.%')::text, 'true');
  r := r || pg_temp.chk('B16 dates out of order, a list of lists, a list not from 1, a missing price', concat_ws(' | ',
    pg_temp.plan(pa, ch, ta, e_ch, array[w4[2], w4[1], w4[3], w4[4]], pg_temp.flat(4, 280)),
    pg_temp.run_as(pa, format('select public.confirm_lesson_plan(%L, %L, %L, ''2C'', %L, %L::timestamptz[], %L::integer[], %L, ''2026-11-28-online'')::text', ch, e_ch, ta, v_from, format('{{"%s","%s"},{"%s","%s"}}', w4[1], w4[2], w4[3], w4[4]), pg_temp.flat(4, 280), 'zzodd_' || replace(gen_random_uuid()::text, '-', ''))),
    pg_temp.run_as(pa, format('select public.confirm_lesson_plan(%L, %L, %L, ''2C'', %L, %L::timestamptz[], %L::integer[], %L, ''2026-11-28-online'')::text', ch, e_ch, ta, v_from, '[0:3]=' || w4::text, pg_temp.flat(4, 280), 'zzodd_' || replace(gen_random_uuid()::text, '-', ''))),
    pg_temp.plan(pa, ch, ta, e_ch, w4, array[280, 280, null, 280])) || ' | ' || pg_temp.state(pa),
    'ERR: Choose your lessons again. | ERR: Choose your lessons again. | ERR: Choose your lessons again. | ERR: Choose your lessons again. | 9000/0 req 0 les 0 plans 0 uses 0');
  r := r || pg_temp.chk('B17 outside the working hours: refused, naming the date', (pg_temp.plan(pa, ch, ta, e_ch, pg_temp.weekly(array[3], array['21:00']), pg_temp.flat(4, 280)) like 'ERR: %, 21:00: %available at that time%')::text || ' ' || pg_temp.state(pa), 'true 9000/0 req 0 les 0 plans 0 uses 0');

  -- C. A CLASH: another family has one lesson in the third week; the whole plan is refused and that date is named
  t := pg_temp.run_as(p3, format('select public.confirm_page_booking(%L, %L, %L, ''2C'', %L, 1, %L, 280)::text', ch3, e_ch3, ta, w4[3] + interval '30 minutes', 'zzone_' || replace(gen_random_uuid()::text, '-', '')));
  r := r || pg_temp.chk('C1 a single booking by another family counts against that week''s room', (t like '%"booked": true%')::text || ' ' || pg_temp.room(ta), 'true 3,3,1,2 = 9 [4, 8, 9]');
  perform pg_temp.limits(ta, true, array[3,3,3,3]);
  t := pg_temp.plan(pa, ch, ta, e_ch, w4, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('C2 clash: the whole plan refused, the clashing date named', (t like 'ERR: ' || to_char(w4[3] at time zone 'Africa/Johannesburg', 'FMDay FMDD FMMonth, HH24:MI') || ': %available at that time%')::text || ' ' || pg_temp.state(pa), 'true 9000/0 req 0 les 0 plans 0 uses 0');
  r := r || pg_temp.chk('C3 and no notice of a refused plan reached anyone', (select count(*)::text from notifications where profile_id = pa and type in ('request_accepted', 'session_booked')) || '/' || (select count(*)::text from notifications where profile_id = ta and type = 'session_booked'), '0/1');
  select resulting_session_id into s from session_requests where requested_by_profile_id = p3;
  perform pg_temp.run_as(p3, format('select public.cancel_session(%L, null)::text', s));
  delete from notifications where profile_id in (ta, p3, ch3);
  perform pg_temp.limits(ta, true, array[3,3,2,2]);

  -- D. ALL OR NONE, BOOKED
  t0 := clock_timestamp();
  t := pg_temp.plan(pa, ch, ta, e_ch, w8, pg_temp.flat(8, 280), v_ref);
  v_ms := (extract(epoch from clock_timestamp() - t0) * 1000)::int;
  j := pg_temp.js(t);
  r := r || pg_temp.chk('D1 eight lessons booked by one confirm', coalesce(j ->> 'booked', t) || ' ' || coalesce(j ->> 'paid_rand', '-') || ' ' || coalesce(jsonb_array_length(j -> 'lessons')::text, '-') || ' | ' || pg_temp.state(pa), 'true 2240 8 | 6760/0 req 8 les 8 plans 1 uses 0');
  r := r || pg_temp.chk('D2 on exactly the dates chosen, in order', (select string_agg((l ->> 'start')::timestamptz::text, ',' order by n) from jsonb_array_elements(j -> 'lessons') with ordinality x(l, n)), (select string_agg(x::text, ',' order by n) from unnest(w8) with ordinality y(x, n)));
  r := r || pg_temp.chk('D3 each an ordinary lesson: scheduled, the tutor''s pay as usual, paid from credit, from the page', (select count(*) || ' ' || bool_and(x.status = 'scheduled' and x.tutor_id = ta and x.student_id = ch and x.gross_amount = 280 and x.tutor_payout_amount = 280 - round(280 * x.platform_commission_pct / 100) and x.wallet_paid and q3.status = 'accepted' and q3.payment_status = 'wallet_paid' and q3.via_tutor_page and q3.resulting_session_id = x.id)::text
    from sessions x join session_requests q3 on q3.resulting_session_id = x.id where x.booked_by_profile_id = pa), '8 true');
  r := r || pg_temp.chk('D4 the record: account, learner, size, price, agreement version and time, no choices for a tutor not approved', (select concat_ws('/', payer_id = pa, student_id = ch, tutor_id = ta, lessons, custom, subject_name, grade_level, level_id, total_rand, discount_rand, agreement_version, agreed_at is not null, plan_from = v_from, first_start = w8[1], last_start = w8[8], reference = v_ref, mode is null and place is null and contact_choice is null and contact_detail is null) from lesson_plans where payer_id = pa), 't/t/t/8/f/Zorology/Grade 10/2C/2240/0/2026-11-28-online/t/t/t/t/t/t');
  r := r || pg_temp.chk('D5 the tutor gets ONE bell for the plan, with every date', (select count(*) || '/' || count(*) filter (where type = 'session_booked' and title = 'A monthly plan was booked from your page' and body like 'Booked: Cy (Zorology), 8 lessons: %, % (SAST). You do not need to accept them.%') from notifications where profile_id = ta and type in ('session_booked', 'request_for_you', 'request_accepted')), '1/1');
  r := r || pg_temp.chk('D6 the family gets ONE bell, and so does the learner', (select count(*) || '/' || count(*) filter (where title = 'Your 8 lessons are booked' and body like 'Your monthly plan with Odette (Zorology) is booked: % (SAST). R2240 was taken from your credit.%') from notifications where profile_id = pa and type in ('request_accepted', 'session_booked')) || ' ' || (select count(*)::text from notifications where profile_id = ch and type = 'request_accepted'), '1/1 1');
  t := pg_temp.plan(pa, ch, ta, e_ch, w8, pg_temp.flat(8, 280), v_ref);
  r := r || pg_temp.chk('D7 a double tap: the same plan answered, nothing more booked or charged', coalesce(pg_temp.js(t) ->> 'already', t) || ' ' || (pg_temp.js(t) ->> 'plan_id' = j ->> 'plan_id')::text || ' | ' || pg_temp.state(pa), 'true true | 6760/0 req 8 les 8 plans 1 uses 0');
  r := r || pg_temp.chk('D8 the booked lessons come off the room: 1, 1, 0, 0 left, so one package of 2', pg_temp.room(ta), '1,1,0,0 = 2 [2]');
  t := pg_temp.plan(p2, ch2, ta, e_ch2, w4b, pg_temp.flat(4, 280));
  r := r || pg_temp.chk('D9 the next family cannot book more than is left', (t like 'ERR: There is room for %')::text || ' ' || pg_temp.state(p2), 'true 9000/0 req 0 les 0 plans 0 uses 0');
  w2 := pg_temp.on_days(array[3, 10], '16:00');
  t := pg_temp.plan(p2, ch2, ta, e_ch2, w2, pg_temp.flat(2, 280));
  r := r || pg_temp.chk('D10 a package of exactly the room left', coalesce(pg_temp.js(t) ->> 'paid_rand', t) || ' ' || pg_temp.state(p2) || ' ' || pg_temp.room(ta), '560 8440/0 req 2 les 2 plans 1 uses 0 0,0,0,0 = 0 []');
  t := pg_temp.plan(p3, ch3, ta, e_ch3, pg_temp.on_days(array[4], '16:00'), pg_temp.flat(1, 280));
  r := r || pg_temp.chk('D11 full: nothing can be booked', (t like 'ERR:%')::text || ' ' || pg_temp.state(p3), 'true 9000/0 req 1 les 0 plans 0 uses 0');
  r := r || pg_temp.chk('D12 the parts cannot be called on their own', pg_temp.run_as(pa, format('select public.start_lesson_plan(%L, %L, %L, ''2C'', %L, %L::timestamptz[], %L::integer[], %L, ''2026-11-28-online'', ''{}'', null)::text', ch, e_ch, ta, v_from, w4, pg_temp.flat(4, 280), v_ref2))
    || ' / ' || pg_temp.run_as(pa, format('select public.finish_lesson_plan(%L, ''{}''::uuid[])::text', j ->> 'plan_id')), 'ERR: Not allowed / ERR: Not allowed');
  r := r || pg_temp.chk('D13 another account does not get this plan''s answer', pg_temp.run_as(p2, format('select public.lesson_plan_result(%L)::text', v_ref)), 'null');
  -- uneven weeks, 3, 3, 2, 2: ten lessons
  perform pg_temp.limits(td, true, array[3,3,2,2]);
  r := r || pg_temp.chk('D14 uneven weeks: room for ten', pg_temp.room(td), '3,3,2,2 = 10 [4, 8, 10]');
  t := pg_temp.plan(p3, ch3, td, e_ch3, u10, pg_temp.flat(10, 280));
  r := r || pg_temp.chk('D15 ten lessons in weeks of 3, 3, 2 and 2, one confirm', coalesce(pg_temp.js(t) ->> 'paid_rand', t) || ' ' || pg_temp.state(p3) || ' ' || pg_temp.room(td), '2800 6200/0 req 11 les 10 plans 1 uses 0 0,0,0,0 = 0 []');

  -- E. CODE USES: three discounted lessons inside one plan, and a cancelled one gives its use back
  perform pg_temp.limits(ta, true, array[7,7,7,7]);
  update profiles set promo_code_id = code_id where id = p2;
  t := pg_temp.plan(p2, ch2, ta, e_ch2, w4b, pg_temp.flat(4, 238));
  r := r || pg_temp.chk('E1 a code family offering the discount on all four: refused, no use taken', (t like '%price has changed%')::text || ' ' || pg_temp.state(p2), 'true 8440/0 req 2 les 2 plans 1 uses 0');
  t := pg_temp.plan(p2, ch2, ta, e_ch2, w4b, array[238, 238, 238, 280], v_ref2);
  j := pg_temp.js(t);
  r := r || pg_temp.chk('E2 the first three lessons at the code price, the fourth at the level price', coalesce(j ->> 'paid_rand', t) || ' ' || coalesce(j ->> 'discount_rand', '-') || ' | ' || pg_temp.state(p2), '994 126 | 7446/0 req 6 les 6 plans 2 uses 3');
  r := r || pg_temp.chk('E3 numbered in date order; the tutor is paid the same for all four', (select string_agg(u.lesson_number || ':' || (r2.requested_start = w4b[u.lesson_number])::text, ',' order by u.lesson_number) from promo_code_uses u join session_requests r2 on r2.id = u.request_id where u.profile_id = p2) || ' ' || (select count(distinct tutor_payout_amount)::text from sessions where booked_by_profile_id = p2), '1:true,2:true,3:true 1');
  select l.session_id into s from lesson_plan_lessons l join lesson_plans p on p.id = l.plan_id where p.reference = v_ref2 and l.seq = 2;
  t := pg_temp.run_as(p2, format('select public.cancel_session(%L, null)::text', s));
  r := r || pg_temp.chk('E4 the family cancels a discounted lesson: R238 back, its use back, the rest stay', (t not like 'ERR%')::text || ' ' || pg_temp.state(p2), 'true 7684/0 req 6 les 5 plans 2 uses 2');
  r := r || pg_temp.chk('E5 and the next lesson carries the discount again', pg_temp.run_as(p2, 'select (public.my_promo_quote(280) ->> ''pay_rand'') || '' '' || (public.my_promo_quote(280) ->> ''lesson_number'')'), '238 3');
  select l.session_id into s from lesson_plan_lessons l join lesson_plans p on p.id = l.plan_id where p.reference = v_ref2 and l.seq = 4;
  t := pg_temp.run_as(ta, format('select public.cancel_session(%L, null)::text', s));
  r := r || pg_temp.chk('E6 the tutor cancels a full-price lesson: R280 back', (t not like 'ERR%')::text || ' ' || pg_temp.state(p2), 'true 7964/0 req 6 les 4 plans 2 uses 2');
  t := pg_temp.plan(p2, ch2, ta, e_ch2, pg_temp.weekly(array[7], array['14:00']), array[238, 280, 280, 280]);
  r := r || pg_temp.chk('E7 a plan with one code use left: one lesson at the code price', coalesce(pg_temp.js(t) ->> 'paid_rand', t) || ' ' || pg_temp.state(p2), '1078 6886/0 req 10 les 8 plans 3 uses 3');

  -- F. AN ADULT LEARNER, AND THE LARGEST PLAN
  perform public.wallet_post(ln, 'topup', 320, 0, 'plan-top3:' || ln, null, 'test top-up');
  t := pg_temp.plan(ln, ln, ta, e_ln, pg_temp.weekly(array[6], array['18:00']), pg_temp.flat(4, 280));
  r := r || pg_temp.chk('F1 an adult learner books a plan with exactly enough credit', coalesce(pg_temp.js(t) ->> 'paid_rand', t) || ' ' || pg_temp.state(ln) || ' ' || (select count(*)::text from notifications where profile_id = ln and type = 'request_accepted'), '1120 0/0 req 4 les 4 plans 1 uses 0 1');
  perform public.wallet_post(pa, 'topup', 2000, 0, 'plan-top4:' || pa, null, 'test top-up');
  perform pg_temp.limits(te, true, array[7,7,7,7]);
  r := r || pg_temp.chk('F2 every day free and 7 a week: 4, 8, 12 and the room of 28', pg_temp.room(te), '7,7,7,7 = 28 [4, 8, 12, 28]');
  t0 := clock_timestamp();
  t := pg_temp.plan(pa, ch, te, e_ch, w28, pg_temp.flat(28, 280));
  v_ms := greatest(v_ms, (extract(epoch from clock_timestamp() - t0) * 1000)::int);
  r := r || pg_temp.chk('F3 twenty-eight lessons by one confirm', coalesce(pg_temp.js(t) ->> 'paid_rand', t) || ' ' || (select count(*)::text from sessions where booked_by_profile_id = pa and tutor_id = te), '7840 28');
  perform pg_temp.limits(tb, true, array[7,7,7,7]);
  r := r || pg_temp.chk('F4 well inside the 8 second limit of the app''s database calls (under 4000 ms)', (v_ms < 4000)::text, 'true');
  r := r || '   (slowest plan confirm in this run: ' || v_ms || ' ms)' || E'\n';

  -- G. A CUSTOM PACKAGE: asked, answered, then confirmed by the family
  perform public.wallet_post(pa, 'topup', 9000, 0, 'plan-top5:' || pa, null, 'test top-up');
  c6 := pg_temp.on_days(array[2, 4, 9, 11, 18, 25], '12:00');
  delete from notifications where profile_id in (ta, pa, ch);
  t := pg_temp.state(pa);
  r := r || pg_temp.chk('G1 more than the room cannot be asked for', (pg_temp.ask(pa, ch, td, e_ch, pg_temp.on_days(array[5], '12:00'), 280) like 'ERR: There is room for 0 lessons in the week of %')::text, 'true');
  r := r || pg_temp.chk('G2 a time that is taken cannot be asked for, and is named', (pg_temp.ask(pa, ch, ta, e_ch, array[w4b[1]], 280) like 'ERR: %, 11:00: Odette isn''t available at that time.%')::text, 'true');
  -- room again for the custom packages (the learner's own plan is kept for the renewal checks)
  update sessions set status = 'cancelled_by_tutor' where tutor_id = ta and booked_by_profile_id <> ln;
  t := pg_temp.state(pa);
  r := r || pg_temp.chk('G3 asking needs the credit too', pg_temp.ask(ln, ln, ta, e_ln, c6, 1680), 'ERR: Your credit has R0. These 6 lessons cost R1680. Add R1680 or more.');
  k := pg_temp.js(pg_temp.ask(pa, ch, ta, e_ch, c6, 1680, 'zzask_reference_one'));
  q := (k ->> 'request_id')::uuid;
  r := r || pg_temp.chk('G4 asked: nothing booked, held or charged', coalesce(k ->> 'asked', '-') || ' ' || (pg_temp.state(pa) = t)::text || ' ' || (select status || '/' || cardinality(starts) || '/' || price_rand || '/' || (expires_at <= now() + interval '48 hours')::text from lesson_plan_requests where id = q), 'true true asked/6/1680/true');
  r := r || pg_temp.chk('G5 the tutor is told, and nothing says it is booked', (select count(*) || '/' || count(*) filter (where title = 'A custom package request' and body like 'Cy (Zorology) asks for 6 lessons: % (SAST). Open Teach to accept or decline. Nothing is booked yet.') from notifications where profile_id = ta and type = 'plan_request'), '1/1');
  r := r || pg_temp.chk('G6 a second tap asks once', (pg_temp.js(pg_temp.ask(pa, ch, ta, e_ch, c6, 1680, 'zzask_reference_one')) ->> 'already') || ' ' || (select count(*)::text from lesson_plan_requests where payer_id = pa), 'true 1');
  r := r || pg_temp.chk('G7 one waiting request at a time', (pg_temp.ask(pa, ch, ta, e_ch, pg_temp.on_days(array[5], '12:00'), 280) like 'ERR: You already have a custom package waiting with Odette.%')::text, 'true');
  r := r || pg_temp.chk('G8 it cannot be confirmed before the tutor says yes', pg_temp.plan(pa, ch, ta, e_ch, c6, pg_temp.flat(6, 280), null, '{}', q), 'ERR: That custom package is not waiting for your confirmation. Reload this page.');
  r := r || pg_temp.chk('G9 only that tutor can answer', pg_temp.run_as(tb, format('select public.answer_plan_request(%L, true)::text', q)), 'ERR: That request is not yours, or does not exist.');
  r := r || pg_temp.chk('G10 the tutor''s list and the family''s list', (pg_temp.js(pg_temp.run_as(ta, 'select public.my_plan_settings()::text')) -> 'requests' -> 0 ->> 'learner') || ' ' || (pg_temp.js(pg_temp.run_as(pa, format('select public.tutor_plan_offer(%L)::text', code_a))) -> 'requests' -> 0 ->> 'status'), 'Cy asked');
  t := pg_temp.run_as(ta, format('select public.answer_plan_request(%L, false)::text', q));
  r := r || pg_temp.chk('G11 declined: told, nothing booked', (t not like 'ERR%')::text || ' ' || (select status from lesson_plan_requests where id = q) || ' ' || (select count(*)::text from notifications where profile_id = pa and title = 'Odette cannot take your custom package' and body like 'Nothing was booked or charged.%'), 'true declined 1');
  r := r || pg_temp.chk('G12 a declined one cannot be confirmed', (pg_temp.plan(pa, ch, ta, e_ch, c6, pg_temp.flat(6, 280), null, '{}', q) like 'ERR: That custom package is not waiting%')::text, 'true');
  q := (pg_temp.js(pg_temp.ask(pa, ch, ta, e_ch, c6, 1680)) ->> 'request_id')::uuid;
  t := pg_temp.state(pa);
  perform pg_temp.run_as(ta, format('select public.answer_plan_request(%L, true)::text', q));
  r := r || pg_temp.chk('G13 accepted: the family is told to confirm; still nothing booked or charged', (select status from lesson_plan_requests where id = q) || ' ' || (pg_temp.state(pa) = t)::text || ' ' || (select count(*)::text from notifications where profile_id = pa and title = 'Odette accepted your custom package' and body like '%tutorlage.com/t/' || code_a || '%Nothing is booked or charged until you do.'), 'accepted true 1');
  r := r || pg_temp.chk('G14 confirming other dates than accepted: refused', (pg_temp.plan(pa, ch, ta, e_ch, pg_temp.on_days(array[2, 4, 9, 11, 18, 26], '12:00'), pg_temp.flat(6, 280), null, '{}', q) like 'ERR: That is not what Odette accepted.%')::text || ' ' || (pg_temp.state(pa) = t)::text, 'true true');
  r := r || pg_temp.chk('G15 another account cannot confirm it', (pg_temp.plan(p2, ch2, ta, e_ch2, c6, pg_temp.flat(6, 280), null, '{}', q) like 'ERR:%')::text, 'true');
  k := pg_temp.js(pg_temp.plan(pa, ch, ta, e_ch, c6, pg_temp.flat(6, 280), null, '{}', q));
  r := r || pg_temp.chk('G16 the family confirms: all six booked together', coalesce(k ->> 'paid_rand', '-') || ' ' || (select status || '/' || (plan_id = (k ->> 'plan_id')::uuid)::text from lesson_plan_requests where id = q) || ' ' || (select custom::text || '/' || lessons from lesson_plans where id = (k ->> 'plan_id')::uuid), '1680 booked/true true/6');
  r := r || pg_temp.chk('G17 the tutor''s bell says it is the accepted package', (select count(*)::text from notifications where profile_id = ta and type = 'session_booked' and body like '%This is the custom package you accepted.'), '1');
  r := r || pg_temp.chk('G18 it cannot be used twice', (pg_temp.plan(pa, ch, ta, e_ch, c6, pg_temp.flat(6, 280), null, '{}', q) like 'ERR: That custom package is not waiting%')::text, 'true');
  -- a slot taken between asking and answering
  c6 := pg_temp.on_days(array[3, 10, 17], '13:00');
  q := (pg_temp.js(pg_temp.ask(p2, ch2, ta, e_ch2, c6, 840)) ->> 'request_id')::uuid;
  perform pg_temp.run_as(p3, format('select public.confirm_page_booking(%L, %L, %L, ''2C'', %L, 1, %L, 280)::text', ch3, e_ch3, ta, c6[2], 'zzone_' || replace(gen_random_uuid()::text, '-', '')));
  r := r || pg_temp.chk('G19 the tutor cannot accept once a time is taken', (pg_temp.run_as(ta, format('select public.answer_plan_request(%L, true)::text', q)) like 'ERR: You cannot accept: %13:00 is no longer open.%')::text || ' ' || (select status from lesson_plan_requests where id = q), 'true asked');
  perform pg_temp.run_as(p2, format('select public.cancel_plan_request(%L)::text', q));
  r := r || pg_temp.chk('G20 the family cancels its request; the tutor is told', (select status from lesson_plan_requests where id = q) || ' ' || (select count(*)::text from notifications where profile_id = ta and title = 'A custom package request was cancelled'), 'cancelled 1');
  q2 := (pg_temp.js(pg_temp.ask(p2, ch2, ta, e_ch2, pg_temp.on_days(array[4], '13:00'), 280)) ->> 'request_id')::uuid;
  update lesson_plan_requests set expires_at = now() - interval '1 minute' where id = q2;
  r := r || pg_temp.chk('G21 a request that ran out reads "expired" and cannot be answered', (pg_temp.js(pg_temp.run_as(p2, format('select public.tutor_plan_offer(%L)::text', code_a))) -> 'requests' -> 0 ->> 'status') || ' ' || pg_temp.run_as(ta, format('select public.answer_plan_request(%L, true)::text', q2)), 'expired ERR: That request can no longer be answered.');
  perform public.send_lesson_plan_renewal_notices();
  r := r || pg_temp.chk('G22 the daily job closes it and tells the family', (select status from lesson_plan_requests where id = q2) || ' ' || (select count(*)::text from notifications where profile_id = p2 and title = 'Your custom package request ran out'), 'expired 1');

  -- H. DIRECT CONTACT AND IN PERSON
  r := r || pg_temp.chk('H1 only a super admin approves', concat_ws(' | ', pg_temp.run_as(tb, format('select public.admin_set_tutor_contact_approval(%L, true)::text', tb)), pg_temp.run_as(fm, format('select public.admin_set_tutor_contact_approval(%L, true)::text', tb)), (select count(*)::text from tutor_contact_approvals where tutor_id = tb)), 'ERR: Super admins only | ERR: Super admins only | 0');
  -- the Terms of 29 Nov carry contact and in person; an older current version offers nothing
  update system_settings set setting_value = '"2026-11-28"'::jsonb where setting_key = 'current_terms_version';
  t := pg_temp.run_as(sa, format('select public.admin_set_tutor_contact_approval(%L, true)::text', tb));
  r := r || pg_temp.chk('H2 approved, but not offered while the current Terms are older than 2026-11-29', (pg_temp.js(t) ->> 'approved') || ' ' || (pg_temp.js(t) ->> 'offered') || ' ' || (select (changed_by = sa)::text from tutor_contact_approvals where tutor_id = tb), 'true false true');
  update system_settings set setting_value = '"2026-11-29"'::jsonb where setting_key = 'current_terms_version';
  j := pg_temp.js(pg_temp.run_as(pa, format('select public.tutor_plan_offer(%L)::text', code_b)));
  r := r || pg_temp.chk('H3 with those Terms current: offered, with the nine-point agreement', (j ->> 'contact_allowed') || ' ' || (j ->> 'agreement_version') || ' ' || (pg_temp.js(pg_temp.run_as(pa, format('select public.tutor_plan_offer(%L)::text', code_a))) ->> 'contact_allowed'), 'true 2026-11-28b false');
  vp := pg_temp.on_days(array[2, 9, 16, 23], '18:00');
  perform public.wallet_post(p2, 'topup', 3000, 0, 'plan-top6:' || p2, null, 'test top-up');
  t := pg_temp.state(p2);
  r := r || pg_temp.chk('H4 the old agreement is refused', (pg_temp.plan(p2, ch2, tb, e_ch2, vp, pg_temp.flat(4, 280), null, '{"mode": "online", "contact": "parent"}') like '%agreement has changed%')::text, 'true');
  r := r || pg_temp.chk('H5 neither online nor in person chosen: refused', pg_temp.plan(p2, ch2, tb, e_ch2, vp, array[238,280,280,280], null, '{"contact": "parent"}', null, '2026-11-28b'), 'ERR: Choose online or in person.');
  r := r || pg_temp.chk('H6 in person without a place: refused', pg_temp.plan(p2, ch2, tb, e_ch2, vp, array[238,280,280,280], null, '{"mode": "in_person", "place": " ", "contact": "parent"}', null, '2026-11-28b'), 'ERR: Say where the in-person lessons will be.');
  r := r || pg_temp.chk('H7 a parent who chose no contact option: refused', pg_temp.plan(p2, ch2, tb, e_ch2, vp, array[238,280,280,280], null, '{"mode": "online"}', null, '2026-11-28b'), 'ERR: Choose how the tutor may contact the learner.');
  r := r || pg_temp.chk('H8 direct contact without a number or app: refused', pg_temp.plan(p2, ch2, tb, e_ch2, vp, array[238,280,280,280], null, '{"mode": "online", "contact": "direct"}', null, '2026-11-28b') || ' ' || (pg_temp.state(p2) = t)::text, 'ERR: Give the number or app the tutor may use. true');
  update profiles set promo_code_id = null where id = p2;
  k := pg_temp.js(pg_temp.plan(p2, ch2, tb, e_ch2, vp, pg_temp.flat(4, 280), null, '{"mode": "in_person", "place": "  12 Test Road, Kempton Park ", "contact": "direct", "contact_detail": "WhatsApp 082 000 0000"}', null, '2026-11-28b'));
  r := r || pg_temp.chk('H9 in person, direct contact: booked at the level price and recorded with the agreement', coalesce(k ->> 'paid_rand', '-') || ' ' || (select concat_ws('/', agreement_version, mode, place, contact_choice, contact_detail) from lesson_plans where id = (k ->> 'plan_id')::uuid), '1120 2026-11-28b/in_person/12 Test Road, Kempton Park/direct/WhatsApp 082 000 0000');
  r := r || pg_temp.chk('H10 the bells say in person and direct, never the place or the number', (select count(*) || '/' || count(*) filter (where body like '%IN PERSON%direct contact%' and body not like '%Test Road%' and body not like '%082%') from notifications where profile_id = tb and type = 'session_booked' and body like 'Booked: Di%') || ' ' || (select count(*)::text from notifications where profile_id = p2 and type = 'request_accepted' and body like '%The lessons are in person.%'), '1/1 1');
  j := pg_temp.js(pg_temp.run_as(tb, 'select public.my_plan_settings()::text'));
  r := r || pg_temp.chk('H11 the tutor reads the place and the number under Teach', (select concat_ws('/', x ->> 'mode', x ->> 'place', x ->> 'contact', x ->> 'contact_detail') from jsonb_array_elements(j -> 'plans') x where x ->> 'learner' = 'Di'), 'in_person/12 Test Road, Kempton Park/direct/WhatsApp 082 000 0000');
  r := r || pg_temp.chk('H12 only the parent who booked can change the choice', pg_temp.run_as(pa, format('select public.set_plan_contact(%L, ''parent'')::text', k ->> 'plan_id')), 'ERR: That plan is not yours, or has no contact choice.');
  t := pg_temp.run_as(p2, format('select public.set_plan_contact(%L, ''parent'')::text', k ->> 'plan_id'));
  j := pg_temp.js(pg_temp.run_as(tb, 'select public.my_plan_settings()::text'));
  r := r || pg_temp.chk('H13 changed to "through the parent": the number is gone and the tutor is told', (t not like 'ERR%')::text || ' ' || (select concat_ws('/', contact_choice, coalesce(contact_detail, 'none'), contact_changed_at is not null) from lesson_plans where id = (k ->> 'plan_id')::uuid) || ' ' || (select coalesce(x ->> 'contact_detail', 'none') from jsonb_array_elements(j -> 'plans') x where x ->> 'learner' = 'Di') || ' ' || (select count(*)::text from notifications where profile_id = tb and title = 'A parent changed the contact choice' and body like '%Do not contact the learner directly.'), 'true parent/none/t none 1');
  perform pg_temp.run_as(p2, format('select public.set_plan_contact(%L, ''direct'', ''WhatsApp 083 111 1111'')::text', k ->> 'plan_id'));
  perform pg_temp.run_as(sa, format('select public.admin_set_tutor_contact_approval(%L, false)::text', tb));
  j := pg_temp.js(pg_temp.run_as(tb, 'select public.my_plan_settings()::text'));
  r := r || pg_temp.chk('H14 approval withdrawn: the tutor no longer sees the number, and direct cannot be chosen', (select coalesce(x ->> 'contact_detail', 'none') from jsonb_array_elements(j -> 'plans') x where x ->> 'learner' = 'Di') || ' ' || pg_temp.run_as(p2, format('select public.set_plan_contact(%L, ''direct'', ''x y z'')::text', k ->> 'plan_id')), 'none ERR: Direct contact is not offered with this tutor now.');
  perform pg_temp.run_as(sa, format('select public.admin_set_tutor_contact_approval(%L, true)::text', tb));
  perform public.wallet_post(ln, 'topup', 1120, 0, 'plan-top7:' || ln, null, 'test top-up');
  t := pg_temp.plan(ln, ln, tb, e_ln, pg_temp.on_days(array[3, 10, 17, 24], '19:00'), pg_temp.flat(4, 280), null, '{"mode": "online", "contact": "parent"}', null, '2026-11-28b');
  r := r || pg_temp.chk('H15 an adult learner has no contact choice to make: one sent is refused', t, 'ERR: Reload this page and try again.');
  t := pg_temp.plan(ln, ln, tb, e_ln, pg_temp.on_days(array[3, 10, 17, 24], '19:00'), pg_temp.flat(4, 280), null, '{"mode": "online"}', null, '2026-11-28b');
  r := r || pg_temp.chk('H15b and chooses where', coalesce(pg_temp.js(t) ->> 'paid_rand', t) || ' ' || coalesce((select mode || '/' || coalesce(contact_choice, 'none') from lesson_plans where payer_id = ln and tutor_id = tb), '-'), '1120 online/none');
  q := (pg_temp.js(pg_temp.ask(pa, ch, tb, e_ch, pg_temp.on_days(array[5, 12], '19:00'), 560, null, 'in_person', 'Test Library')) ->> 'request_id')::uuid;
  r := r || pg_temp.chk('H16 a custom request in person: the tutor sees the place before answering, not in the bell', (select x ->> 'place' from jsonb_array_elements(pg_temp.js(pg_temp.run_as(tb, 'select public.my_plan_settings()::text')) -> 'requests') x) || ' ' || (select count(*)::text from notifications where profile_id = tb and type = 'plan_request' and body like '%In person: the place is under Teach.%' and body not like '%Library%'), 'Test Library 1');
  perform pg_temp.run_as(tb, format('select public.answer_plan_request(%L, true)::text', q));
  r := r || pg_temp.chk('H17 confirming another place than accepted: refused', (pg_temp.plan(pa, ch, tb, e_ch, pg_temp.on_days(array[5, 12], '19:00'), pg_temp.flat(2, 280), null, '{"mode": "in_person", "place": "Elsewhere", "contact": "parent"}', q, '2026-11-28b') like 'ERR: That is not what Bo accepted.%')::text, 'true');
  r := r || pg_temp.chk('H18 confirmed with the accepted place and the contact choice made now', coalesce(pg_temp.js(pg_temp.plan(pa, ch, tb, e_ch, pg_temp.on_days(array[5, 12], '19:00'), pg_temp.flat(2, 280), null, '{"mode": "in_person", "place": "Test Library", "contact": "parent"}', q, '2026-11-28b')) ->> 'paid_rand', '-'), '560');
  -- the "tutor has not joined" notice must not be written for a lesson agreed to be in person
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'notice_tutor_not_joined';
  select l.session_id into s from lesson_plan_lessons l join lesson_plans p on p.id = l.plan_id where p.payer_id = p2 and p.mode = 'in_person' and l.seq = 1;
  select l.session_id into s2 from lesson_plan_lessons l join lesson_plans p on p.id = l.plan_id where p.payer_id = ln and p.mode = 'online' and l.seq = 1;
  update sessions set scheduled_start = now() - interval '10 minutes' where id in (s, s2);
  perform public.notify_tutor_not_joined();
  r := r || pg_temp.chk('H19 an in-person lesson is not reported as "tutor not joined"; an online one still is', (select count(*) filter (where related_session_id = s) || '/' || (count(*) filter (where related_session_id = s2) > 0)::text from notifications where type = 'tutor_not_joined'), '0/true');
  delete from system_settings where setting_key = 'direct_contact_since_terms_version';
  r := r || pg_temp.chk('H20 deleting the setting switches contact and in person off', (pg_temp.js(pg_temp.run_as(pa, format('select public.tutor_plan_offer(%L)::text', code_b))) ->> 'contact_allowed') || ' ' || (pg_temp.js(pg_temp.run_as(pa, format('select public.tutor_plan_offer(%L)::text', code_b))) ->> 'agreement_version'), 'false 2026-11-28-online');

  -- I. THE TUTOR SWITCHES OFF, OR THE PAGE STOPS BOOKING ON CONFIRM
  t := pg_temp.state(p2);
  perform pg_temp.limits(tb, false, array[7,7,7,7]);
  r := r || pg_temp.chk('I1 switched off: not offered, booked lessons stay', (public.public_tutor_page(code_b) ->> 'plans') || ' ' || (pg_temp.js(pg_temp.run_as(pa, format('select public.tutor_plan_offer(%L)::text', code_b))) -> 'sizes')::text || ' ' || (pg_temp.state(p2) = t)::text, 'false [] true');
  r := r || pg_temp.chk('I2 and nothing can be booked or asked', concat_ws(' ', pg_temp.plan(pa, ch, tb, e_ch, w4, pg_temp.flat(4, 280)) like '%does not offer monthly plans%', pg_temp.ask(pa, ch, tb, e_ch, w4, 1120) like '%does not offer monthly plans%'), 't t');
  delete from policy_acceptances where profile_id = td;
  r := r || pg_temp.chk('I3 a page that no longer books on confirm offers no plan and refuses one', (select public.public_tutor_page(code) ->> 'plans' from promo_codes where owner_tutor_id = td limit 1) || ' ' || (pg_temp.plan(pa, ch, td, e_ch, w4, pg_temp.flat(4, 280)) like '%cannot be booked from this page%')::text, 'false true');

  -- J. THE RENEWAL NOTICE
  delete from notifications where type = 'lesson_plan_renewal';
  update lesson_plans set reminded_at = now() where payer_id not in (p3, ln);
  update lesson_plans set reminded_at = now() where payer_id = ln and tutor_id = tb;
  perform pg_temp.limits(td, false, array[3,3,2,2]);
  r := r || pg_temp.chk('J1 more than a week before the last lesson: nothing', public.send_lesson_plan_renewal_notices()::text, '0');
  update sessions x set scheduled_start = x.scheduled_start - (l2.last_start - (now() + interval '6 days')) from lesson_plan_lessons l join lesson_plans l2 on l2.id = l.plan_id where l2.payer_id = ln and l2.tutor_id = ta and x.id = l.session_id;
  r := r || pg_temp.chk('J2 a week before the last lesson: one notice', public.send_lesson_plan_renewal_notices()::text, '1');
  r := r || pg_temp.chk('J3 to the account that booked, with the tutor''s page', (select count(*) || '/' || count(*) filter (where profile_id = ln and title = 'Book your next 4 weeks' and body like 'The last lesson of your plan with Odette is on % (SAST). A plan does not renew by itself:%tutorlage.com/t/' || code_a || '.') from notifications where type = 'lesson_plan_renewal'), '1/1');
  r := r || pg_temp.chk('J4 never twice', public.send_lesson_plan_renewal_notices()::text, '0');
  update sessions x set scheduled_start = x.scheduled_start - (l2.last_start - (now() + interval '5 days')) from lesson_plan_lessons l join lesson_plans l2 on l2.id = l.plan_id where l2.payer_id = p3 and x.id = l.session_id;
  r := r || pg_temp.chk('J5 plans switched off by the tutor: nothing', public.send_lesson_plan_renewal_notices()::text, '0');
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, method) values (td, td, 'terms', '2026-11-28', 'signup_checkbox');
  perform pg_temp.limits(td, true, array[3,3,2,2]);
  update sessions x set status = 'cancelled_by_student' from lesson_plan_lessons l join lesson_plans l2 on l2.id = l.plan_id where l2.payer_id = p3 and x.id = l.session_id;
  r := r || pg_temp.chk('J6 a plan with every lesson cancelled: nothing', public.send_lesson_plan_renewal_notices()::text, '0');
  update sessions x set status = 'scheduled' from lesson_plan_lessons l join lesson_plans l2 on l2.id = l.plan_id where l2.payer_id = p3 and x.id = l.session_id;
  r := r || pg_temp.chk('J7 offered again with lessons still to come: the notice goes', public.send_lesson_plan_renewal_notices()::text, '1');
  r := r || pg_temp.chk('J8 the daily job', (select schedule || ' ' || command from cron.job where jobname = 'lesson-plan-renewal'), '15 5 * * * select public.send_lesson_plan_renewal_notices();');

  -- K. RIGHTS
  r := r || pg_temp.chk('K1 signed-out visitors can call none of it', (select count(*) || '/' || count(*) filter (where has_function_privilege('anon', p.oid, 'execute')) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
      and p.proname in ('my_plan_settings', 'set_my_plan_settings', 'answer_plan_request', 'tutor_plan_offer', 'lesson_plan_result', 'start_lesson_plan', 'finish_lesson_plan', 'confirm_lesson_plan', 'request_custom_plan', 'cancel_plan_request', 'set_plan_contact', 'admin_set_tutor_contact_approval', 'send_lesson_plan_renewal_notices', 'tutor_plan_on', 'tutor_contact_allowed', 'plan_first_day', 'tutor_plan_weeks', 'plan_sizes_for', 'lesson_plan_dates_problem', 'lesson_plan_choices_problem')), '20/0');
  r := r || pg_temp.chk('K2 signed-in people cannot call the internal parts or the job', (select count(*) || '/' || count(*) filter (where has_function_privilege('authenticated', p.oid, 'execute')) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
      and p.proname in ('send_lesson_plan_renewal_notices', 'tutor_plan_on', 'tutor_contact_allowed', 'plan_first_day', 'tutor_plan_weeks', 'plan_sizes_for', 'lesson_plan_dates_problem', 'lesson_plan_choices_problem')), '8/0');
  r := r || pg_temp.chk('K3 the tables are closed to the app', concat_ws('/',
      (select bool_or(has_table_privilege(who, tab, priv))::text from unnest(array['anon', 'authenticated']) who, unnest(array['public.lesson_plans', 'public.lesson_plan_lessons', 'public.tutor_plan_settings', 'public.tutor_contact_approvals', 'public.lesson_plan_requests']) tab, unnest(array['select', 'insert', 'update', 'delete']) priv),
      (select bool_and(relrowsecurity)::text from pg_class where oid in ('public.lesson_plans'::regclass, 'public.lesson_plan_lessons'::regclass, 'public.tutor_plan_settings'::regclass, 'public.tutor_contact_approvals'::regclass, 'public.lesson_plan_requests'::regclass))), 'false/true');
  r := r || pg_temp.chk('K4 the public page still answers signed-out visitors', pg_temp.run_as(null, format('select public.public_tutor_page(%L) ->> ''plans''', code_a)), 'true');
  raise exception E'REPORT monthly_plans\n%', r;
end $$;
