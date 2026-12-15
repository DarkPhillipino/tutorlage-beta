-- ROLLED BACK ONLY. Test of migration 20261213110000_price_slider.sql (PM line 128 F2, the slider). Run after every earlier file. The last line raises so
-- everything is undone. Never run bare on production. Made-up people only. Every line ends "ok" or "FAIL".
do $$
declare
  r text := ''; z uuid := '00000000-0000-0000-0000-000000000000'; adult text := (current_date - interval '40 years')::date::text; minor text := (current_date - interval '12 years')::date::text;
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); tw uuid; fm uuid := gen_random_uuid(); pa uuid := gen_random_uuid(); ch uuid := gen_random_uuid(); p2 uuid := gen_random_uuid(); ch2 uuid := gen_random_uuid();
  pw uuid; chw uuid; e_ch uuid; e_ch2 uuid; e_w uuid; code_a text; code_id uuid; t text; t2 text; j jsonb; q uuid; q2 uuid; s uuid; v_from date; w4 timestamptz[];
  v_com numeric; v_prev numeric; v_pct numeric; v_prev_pct numeric; v_sum numeric; v_bad integer; v_fall integer; v_up integer; v_pctup integer; v_wrong integer; v_all text; i integer;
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
      begin execute p_sql into v; reset role; perform set_config('request.jwt.claims', '', true); return coalesce(v, 'null');
      exception when others then reset role; perform set_config('request.jwt.claims', '', true); return 'ERR: ' || sqlerrm; end;
    end $f$ $mk$;
  execute $mk$ create function pg_temp.js(p_t text) returns jsonb language sql as $f$ select case when p_t like 'ERR%' or p_t in ('null', '') then null else p_t::jsonb end $f$ $mk$;
  execute $mk$ create function pg_temp.at_sa(p_days int, p_time text) returns timestamptz language sql as $f$
    select (((now() at time zone 'Africa/Johannesburg')::date + p_days) + p_time::time) at time zone 'Africa/Johannesburg' $f$ $mk$;
  execute $mk$ create function pg_temp.book(p_payer uuid, p_learner uuid, p_tutor uuid, p_enr uuid, p_start timestamptz, p_rand int, p_hours numeric default 1, p_level text default '2C') returns text language sql as $f$
    select pg_temp.run_as(p_payer, format('select public.confirm_page_booking(%L, %L, %L, %L, %L, %s, %L, %s)::text', p_learner, p_enr, p_tutor, p_level, p_start, p_hours,
      'zzsl_' || replace(gen_random_uuid()::text, '-', ''), p_rand)) $f$ $mk$;
  execute $mk$ create function pg_temp.sid(p_t text) returns uuid language sql as $f$ select (pg_temp.js(p_t) ->> 'session_id')::uuid $f$ $mk$;
  -- gross / share / percentage stored on the lesson / our commission / own price / in cents
  execute $mk$ create function pg_temp.ses(p_s uuid) returns text language sql as $f$
    select concat_ws(' ', s.gross_amount, s.tutor_payout_amount, s.platform_commission_pct, q.commission_amount, q.own_price, q.in_cents)
      from public.sessions s join public.session_requests q on q.resulting_session_id = s.id where s.id = p_s $f$ $mk$;
  execute $mk$ create function pg_temp.page(p_code text) returns text language sql as $f$ select trim_scale((public.public_tutor_page(p_code) ->> 'price')::numeric)::text $f$ $mk$;
  execute $mk$ create function pg_temp.setp(p_u uuid, p_price text) returns text language sql as $f$ select pg_temp.run_as(p_u, 'select public.set_my_price(' || p_price || ') ->> ''chosen''') $f$ $mk$;
  execute $mk$ create function pg_temp.carry(p_u uuid) returns integer language sql as $f$ select coalesce((select c.carry_cents from public.tutor_cents c where c.profile_id = p_u), 0) $f$ $mk$;
  execute $mk$ create function pg_temp.exact(p_u uuid) returns numeric language sql as $f$
    select round(coalesce((select w.available_rand + w.held_rand from public.wallets w where w.profile_id = p_u), 0) + pg_temp.carry(p_u)::numeric / 100, 2) $f$ $mk$;
  -- finishing a lesson recalculates the made-up tutor's level (they have no hours), so it is put back to 2C afterwards
  execute $mk$ create function pg_temp.done(p_s uuid, p_hours int) returns void language sql as $f$
    update public.sessions set scheduled_start = now() - make_interval(hours => p_hours), status = 'completed', completed_at = now() where id = p_s;
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C' where id = (select tutor_id from public.sessions where id = p_s) $f$ $mk$;
  execute $mk$ create function pg_temp.ask(p_payer uuid, p_learner uuid, p_tutor uuid, p_enr uuid, p_start timestamptz, p_extra_cols text default '', p_extra_vals text default '') returns text language sql as $f$
    select pg_temp.run_as(p_payer, format('insert into public.session_requests (student_id, requested_by_profile_id, requested_tutor_id, enrollment_id, requested_start, duration_hours, paystack_reference, min_sub_tier_id%s) values (%L, %L, %L, %L, %L, 1, %L, ''2C''%s) returning id::text',
      p_extra_cols, p_learner, p_payer, p_tutor, p_enr, p_start, 'zzsl_' || replace(gen_random_uuid()::text, '-', ''), p_extra_vals)) $f$ $mk$;

  -- people ------------------------------------------------------------------------------------------------------------------------------------------------
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select x.id, z, 'authenticated', 'authenticated', 'slide.' || x.id || '@example.invalid', jsonb_build_object('role', x.role, 'first_name', x.first, 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
    from (values (ta, 'tutor', 'Odette'), (tb, 'tutor', 'Bram'), (pa, 'parent', 'Pat'), (p2, 'parent', 'Quin')) as x(id, role, first);
  update profiles set date_of_birth = adult::date where id in (ta, tb, pa, p2);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (ch, z, 'authenticated', 'authenticated', 'slide.c.' || ch || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Cy', 'date_of_birth', minor), jsonb_build_object('created_by_guardian', pa, 'relationship', 'mother')),
    (ch2, z, 'authenticated', 'authenticated', 'slide.d.' || ch2 || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Di', 'date_of_birth', minor), jsonb_build_object('created_by_guardian', p2, 'relationship', 'mother')),
    (fm, z, 'authenticated', 'authenticated', 'slide.fm.' || fm || '@example.invalid', jsonb_build_object('first_name', 'Fin', 'surname', 'Manager', 'date_of_birth', adult), '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values (fm, 'Fin', 'Manager', 'slide.fm.' || fm || '@example.invalid', '', 'finance_manager', true);
  update profiles set created_at = now() - interval '60 days', promo_code_id = null where id in (pa, p2);
  update tutor_profiles set is_verified = true, current_tier_id = 2, current_sub_tier_id = '2C', credential_floor_sub_tier_id = null, institution_id = null where id in (ta, tb);
  insert into tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on) select x, 'police_clearance', 'fixture/p-' || x, 'verified', (now() - interval '3 months')::date from unnest(array[ta, tb]) x;
  perform pg_temp.seed_verified_mark(x, 'Zorology') from unnest(array[ta, tb]) x;
  insert into tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status) select x, 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified' from unnest(array[ta, tb]) x;
  insert into tutor_availability (tutor_id, day_of_week, start_time, end_time) select x, d, '06:00'::time, '21:00'::time from unnest(array[ta, tb]) x, generate_series(0, 6) d;
  insert into tutor_public_profile (tutor_id, is_public) select x, true from unnest(array[ta, tb]) x on conflict (tutor_id) do update set is_public = true, withdrawn_at = null;
  delete from policy_acceptances where profile_id in (ta, tb);
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, method) select x, x, 'terms', v, 'signup_checkbox' from unnest(array[ta, tb]) x, unnest(array['2026-11-28', '2026-12-04']) v;
  update system_settings set setting_value = '"2026-11-28"'::jsonb where setting_key = 'current_terms_version';
  update system_settings set setting_value = '"2026-12-04"'::jsonb where setting_key = 'tutor_price_since_terms_version';   -- F3: the tutors below accepted this version
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, accepted_at, method) select x, x, 'terms', '2026-11-29', now() - interval '1 hour', 'reaccept_prompt' from unnest(array[pa, p2]) x;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch, 'Zorology', 'Grade 10') returning id into e_ch;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch2, 'Zorology', 'Grade 10') returning id into e_ch2;
  update system_settings set setting_value = 'true'::jsonb where setting_key in ('wallet_payments_enabled', 'tutor_codes_open');
  update system_settings set setting_value = '0'::jsonb where setting_key = 'tutor_price_change_days';   -- the 30-day limit has its own test
  delete from system_settings where setting_key = 'travel_rate_rand_per_km';
  -- the level table as it stands (ladder F); the figures below are worked from it
  r := r || pg_temp.chk('P0 the level table is ladder F', (select string_agg(trim_scale(p.price) || ':' || trim_scale(p.rand), ' ' order by p.price) from public.price_slider_points() p),
    '50:15 80:22.4 110:28.6 150:36 180:40.5 230:47.725 280:53.2 350:61.25 400:66 460:71.3 530:76.85 600:82.5 650:86.125 720:91.8 800:98 1200:120');
  perform public.wallet_post(x, 'topup', 9000, 0, 'sl-top:' || x, null, 'test top-up') from unnest(array[pa, p2]) x;
  insert into promo_codes (code, label, percent_off, uses_per_account, active, owner_tutor_id) select 'ZZSL' || substr(upper(replace(ta::text, '-', '')), 1, 8), 'zz test', 15, 3, true, ta
    where not exists (select 1 from promo_codes c where c.owner_tutor_id = ta);
  update promo_codes set active = true, percent_off = 15, uses_per_account = 3, valid_from = now() - interval '1 day', valid_until = null, max_families = null where owner_tutor_id = ta;
  select id into code_id from promo_codes where owner_tutor_id = ta limit 1;
  select a.address into code_a from tutor_page_addresses a where a.tutor_id = ta limit 1;
  if code_a is null then
    insert into tutor_page_addresses (address, tutor_id) values ((select c.code from promo_codes c where c.id = code_id), ta) returning address into code_a;
  end if;
  r := r || E'(2C: price R280, our 19% = R53.20, the tutor R226.80. R255 sits halfway to R230: our R50.4625, charged R50.46, the tutor R204.54)\n';

  -- A. the rule ---------------------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('A1 at a level price our rand is that level''s', concat_ws(' ', trim_scale(public.price_slider_rand(280)), trim_scale(public.price_slider_rand(230)), trim_scale(public.price_slider_rand(50)), trim_scale(public.price_slider_rand(1200))), '53.2 47.725 15 120');
  r := r || pg_temp.chk('A2 halfway between two level prices, halfway between their rands (not between their percentages)', trim_scale(public.price_slider_rand(255))::text, '50.4625');
  r := r || pg_temp.chk('A3 outside the level prices there is no point; an hourly price is kept inside them', concat_ws(' ', coalesce(public.price_slider_rand(49)::text, '-'), coalesce(public.price_slider_rand(1201)::text, '-'),
        trim_scale(public.price_slider_hour(49)), trim_scale(public.price_slider_hour(5000)), coalesce(public.price_slider_hour(null)::text, '-'), coalesce(public.price_slider_commission(100, null, 1)::text, '-')), '- - 50 1200 - -');

  -- B. off: nothing changes ------------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('B1 both settings start off', (select string_agg(setting_value::text, ' ' order by setting_key) from system_settings where setting_key in ('commission_in_cents_enabled', 'tutor_price_slider_enabled')), 'false false');
  r := r || pg_temp.chk('B2 switched off: not open, refused, and the page shows the level price', concat_ws(' | ', pg_temp.run_as(ta, 'select public.my_price_options()::text'), pg_temp.setp(ta, '255'), pg_temp.page(code_a)),
    '{"open": false} | ERR: Setting your own price is not open | 280');
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'tutor_price_slider_enabled';
  r := r || pg_temp.chk('B3 the slider setting alone opens nothing: commission in cents must be on too', concat_ws(' | ', pg_temp.run_as(ta, 'select public.my_price_options()::text'), pg_temp.setp(ta, '255')),
    '{"open": false} | ERR: Setting your own price is not open');
  insert into tutor_chosen_prices (tutor_id, price_rand) values (ta, 255);
  t := pg_temp.book(pa, ch, ta, e_ch, pg_temp.at_sa(3, '09:00'), 280);
  r := r || pg_temp.chk('B4 so a saved price changes nothing: booked at the level price, whole rand as before', coalesce(pg_temp.ses(pg_temp.sid(t)), left(t, 200)), '280.00 227.00 19.00 53.00 f f');
  delete from tutor_chosen_prices where tutor_id = ta;

  -- C. on ------------------------------------------------------------------------------------------------------------------------------------------------------
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'commission_in_cents_enabled';
  j := pg_temp.js(pg_temp.run_as(ta, 'select public.my_price_options()::text'));
  r := r || pg_temp.chk('C1 both on: from the lowest level price to the tutor''s own, nothing chosen, our rand at each point', concat_ws(' ', j ->> 'open', j ->> 'level', j ->> 'min', j ->> 'max', j ->> 'chosen' is null, jsonb_array_length(j -> 'points'), j -> 'points' -> -1 ->> 'price', j -> 'points' -> -1 ->> 'rand'),
    'true 2C 50 280 t 7 280 53.2');
  r := r || pg_temp.chk('C2 above the level, below the lowest, a family: refused', concat_ws(' | ', pg_temp.setp(ta, '281'), pg_temp.setp(ta, '49'), pg_temp.setp(pa, '100')),
    'ERR: Choose a price from R50 to R280 | ERR: Choose a price from R50 to R280 | ERR: Setting your own price is not open');
  r := r || pg_temp.chk('C3 asking for the level price when it is already the price writes nothing', concat_ws(' ', pg_temp.setp(ta, 'null'), (select count(*) from tutor_chosen_prices where tutor_id = ta)), 'null 0');
  t := pg_temp.setp(ta, '255');   -- a statement of its own: the page reads what was there when its statement began
  r := r || pg_temp.chk('C4 R255 saved; the page and the plan screen show it', concat_ws(' ', t, pg_temp.page(code_a), pg_temp.js(pg_temp.run_as(ta, 'select public.my_plan_settings()::text')) ->> 'price_rand'), '255 255 255');
  r := r || pg_temp.chk('C5 the old price is refused at confirm', (pg_temp.book(pa, ch, ta, e_ch, pg_temp.at_sa(4, '09:00'), 280) like '%price has changed%')::text, 'true');
  t := pg_temp.book(pa, ch, ta, e_ch, pg_temp.at_sa(4, '09:00'), 255);
  s := pg_temp.sid(t);
  r := r || pg_temp.chk('C6 booked at R255: our R50.46 (19.79% on the lesson), the tutor R204.54, to the cent', coalesce(pg_temp.ses(s), left(t, 200)), '255.00 204.54 19.79 50.46 t t');
  perform pg_temp.done(s, 30);
  r := r || pg_temp.chk('C7 completed: R204 to the wallet, 54c carried; exactly the share', concat_ws(' ', pg_temp.exact(ta), pg_temp.carry(ta), (select w.available_rand from wallets w where w.profile_id = ta)), '204.54 54 204');
  t := pg_temp.book(pa, ch, ta, e_ch, pg_temp.at_sa(4, '11:00'), 383, 1.5);
  r := r || pg_temp.chk('C8 an hour and a half: R383, our R75.75 (1.5 x R50.46 but for the rounded rand), the tutor R307.25', coalesce(pg_temp.ses(pg_temp.sid(t)), left(t, 200)),
    '383.00 307.25 19.78 75.75 t t');
  update profiles set promo_code_id = code_id where id = p2;
  t := pg_temp.book(p2, ch2, ta, e_ch2, pg_temp.at_sa(5, '09:00'), 217);
  r := r || pg_temp.chk('C9 with our 15% code: the family pays R217, the tutor still R204.54 (the discount comes out of our share)', concat_ws(' ', (select concat_ws(' ', x.gross_amount, x.tutor_payout_amount, q.commission_amount) from sessions x join session_requests q on q.resulting_session_id = x.id where x.id = pg_temp.sid(t))), '217.00 204.54 50.46');
  t := pg_temp.setp(ta, 'null');
  r := r || pg_temp.chk('C10 back to the level price: the row stays with an empty price; the page shows R280; booked lessons keep theirs', concat_ws(' ', (select concat_ws('/', count(*), count(price_rand)) from tutor_chosen_prices where tutor_id = ta), pg_temp.page(code_a),
        (select string_agg(distinct x.gross_amount::text, ',' order by x.gross_amount::text) from sessions x where x.booked_by_profile_id = pa)), '1/0 280 255.00,280.00,383.00');
  t := pg_temp.setp(ta, '280');
  t := pg_temp.book(pa, ch, ta, e_ch, pg_temp.at_sa(6, '09:00'), 280);
  r := r || pg_temp.chk('C11 a chosen price equal to the level price is the level price: the level''s rate, in cents', coalesce(pg_temp.ses(pg_temp.sid(t)), left(t, 200)), '280.00 226.80 19.00 53.20 f t');
  t := pg_temp.setp(ta, '255');

  -- D. requests, the queue, and nobody can write the mark ------------------------------------------------------------------------------------------------------
  q := pg_temp.ask(pa, ch, tb, e_ch, pg_temp.at_sa(7, '09:00'), ', own_price', ', true')::uuid;
  r := r || pg_temp.chk('D1 a request by price level: the level price, and a mark sent by the app is thrown away', (select concat_ws(' ', charged_amount, own_price) from session_requests where id = q), '280.00 f');
  q2 := pg_temp.ask(pa, ch, ta, e_ch, pg_temp.at_sa(7, '11:00'), ', via_tutor_page', ', true')::uuid;
  r := r || pg_temp.chk('D2 a request from the tutor''s page: their price, marked', (select concat_ws(' ', charged_amount, own_price, in_cents) from session_requests where id = q2), '255.00 t t');
  t := pg_temp.run_as(pa, format('update public.session_requests set own_price = false where id = %L returning own_price::text', q2));
  t2 := pg_temp.run_as(pa, format('update public.session_requests set own_price = true where id = %L returning own_price::text', q));
  r := r || pg_temp.chk('D3 the family cannot change the mark either way', concat_ws(' ', (select own_price::text from session_requests where id = q2), (select own_price::text from session_requests where id = q)), 'true false');
  t := pg_temp.run_as(pa, format('select public.send_request_wallet(%L)::text', q2));
  r := r || pg_temp.chk('D4 the tutor sees the exact share and the percentage of this lesson before accepting', pg_temp.run_as(ta, format('select concat_ws('' '', trim_scale(exact_share), level_commission_pct) from public.available_requests_for_tutor() where id = %L', q2)), '204.54 19.79');
  -- sent again after a decline, with the slider switched off in between: still the tutor's price and its commission
  perform pg_temp.run_as(ta, format('select public.decline_session_request(%L)::text', q2));
  update system_settings set setting_value = 'false'::jsonb where setting_key = 'tutor_price_slider_enabled';
  t := pg_temp.run_as(pa, format('select public.resend_request_to_anyone(%L)::text', q2));
  q := case when t not like 'ERR%' then t::uuid end;
  r := r || pg_temp.chk('D5 sent again to anyone while the slider is off: the same price, still marked', coalesce((select concat_ws(' ', charged_amount, own_price, in_cents, requested_tutor_id is null) from session_requests where id = q), left(t, 200)), '255.00 t t t');
  r := r || pg_temp.chk('D6 another tutor of the level sees its exact share', pg_temp.run_as(tb, format('select trim_scale(exact_share)::text from public.available_requests_for_tutor() where id = %L', q)), '204.54');
  perform public.claim_session_request(q, tb);
  r := r || pg_temp.chk('D7 accepted: commission from the price', (select pg_temp.ses(resulting_session_id) from session_requests where id = q), '255.00 204.54 19.79 50.46 t t');
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'tutor_price_slider_enabled';
  -- the old card paths
  insert into session_requests (student_id, enrollment_id, requested_by_profile_id, requested_start, duration_hours, status, payment_status, paystack_reference, min_sub_tier_id, tier_id, charged_amount, requested_tutor_id, currency_code)
  values (ch, e_ch, pa, pg_temp.at_sa(8, '09:00'), 1, 'pending', 'paid', 'zzsl_card_' || gen_random_uuid(), '2C', 2, 255, ta, 'ZAR') returning id into q;
  perform public.claim_session_request(q, ta);
  r := r || pg_temp.chk('D8 a card request at that price: commission R50.46, share R204.54', (select pg_temp.ses(resulting_session_id) from session_requests where id = q), '255.00 204.54 19.79 50.46 t t');
  insert into session_requests (student_id, enrollment_id, requested_by_profile_id, requested_start, duration_hours, status, payment_status, paystack_reference, min_sub_tier_id, tier_id, charged_amount, requested_tutor_id, currency_code)
  values (ch, e_ch, pa, pg_temp.at_sa(8, '11:00'), 1, 'pending', 'paid', 'zzsl_card2_' || gen_random_uuid(), '2C', 2, 255, ta, 'ZAR') returning id into q;
  t := pg_temp.run_as(ta, 'select null::text');
  perform set_config('request.jwt.claims', json_build_object('sub', ta, 'role', 'authenticated')::text, true);
  begin s := public.accept_session_request(q); t := (select concat_ws(' ', gross_amount, tutor_payout_amount, platform_commission_pct) from sessions where id = s); exception when others then t := 'ERR: ' || sqlerrm; end;
  perform set_config('request.jwt.claims', '', true);
  r := r || pg_temp.chk('D9 the oldest acceptance (server only) takes the same share', t, '255.00 204.54 19.79');

  -- E. monthly plans, custom packages, and the tutor's own codes -----------------------------------------------------------------------------------------------
  perform pg_temp.run_as(ta, 'select public.set_my_plan_settings(true, array[7,7,7,7])::text');
  v_from := public.plan_first_day();
  w4 := array[pg_temp.at_sa(9, '11:00'), pg_temp.at_sa(16, '11:00'), pg_temp.at_sa(23, '11:00'), pg_temp.at_sa(28, '11:00')];
  t := pg_temp.run_as(pa, format('select public.confirm_lesson_plan(%L, %L, %L, %L, %L, %L::timestamptz[], %L::integer[], %L, %L, %L::jsonb, null)::text', ch, e_ch, ta, '2C', v_from, w4, array[255,255,255,255],
        'zzplan_' || replace(gen_random_uuid()::text, '-', ''), public.plan_agreement_for(ta), '{}'));
  r := r || pg_temp.chk('E1 a monthly plan of four at the tutor''s price, each lesson to the cent', coalesce((select concat_ws(' ', count(*), string_agg(distinct concat_ws('/', x.gross_amount, x.tutor_payout_amount), ','))
        from sessions x where x.booked_by_profile_id = pa and x.scheduled_start = any (w4)), '') || case when t like 'ERR%' then ' ' || left(t, 200) else '' end, '4 255.00/204.54');
  w4 := array[pg_temp.at_sa(10, '13:00'), pg_temp.at_sa(17, '13:00')];
  t := pg_temp.run_as(p2, format('select public.request_custom_plan(%L, %L, %L, %L, %L, %L::timestamptz[], 511, %L, %L, null)::text', ch2, e_ch2, ta, '2C', v_from, w4, 'zzcust_' || replace(gen_random_uuid()::text, '-', ''), null));
  t2 := pg_temp.run_as(p2, format('select public.request_custom_plan(%L, %L, %L, %L, %L, %L::timestamptz[], 510, %L, %L, null)::text', ch2, e_ch2, ta, '2C', v_from, w4, 'zzcust_' || replace(gen_random_uuid()::text, '-', ''), null));
  r := r || pg_temp.chk('E2 a custom package is capped at the tutor''s price: R511 refused, R510 asked', concat_ws(' | ', (t like '%price has changed%')::text, coalesce(pg_temp.js(t2) ->> 'asked', left(t2, 160))), 'true | true');
  j := pg_temp.js(pg_temp.run_as(ta, 'select public.my_discount_codes()::text'));
  r := r || pg_temp.chk('E3 the tutor''s own code screen works from their price', concat_ws(' ', j ->> 'price_rand', j ->> 'share_rand'), '255 204.54');
  j := pg_temp.js(pg_temp.run_as(ta, 'select public.tutor_code_preview(90)::text'));
  r := r || pg_temp.chk('E4 and so does the sum: 90% off R255', concat_ws(' ', j ->> 'family_pays', j ->> 'discount_rand', j ->> 'you_pay', j ->> 'you_hold', j ->> 'you_receive'), '26 229 24.46 25 0');
  -- a family joined with the tutor's own code books at the tutor's price: the fee is worked from the same commission
  t := pg_temp.setp(tb, '255');
  perform public.wallet_post(tb, 'topup', 500, 0, 'sl-tb:' || tb, null, 'test');
  t := left(pg_temp.run_as(tb, format('select public.create_discount_code(%L, 90, 3)::text', 'ZZB' || substr(upper(replace(tb::text, '-', '')), 1, 6))), 60);
  update profiles set promo_code_id = null where id = p2;
  t := t || ' | ' || pg_temp.run_as(p2, format('select public.join_tutor_code(%L, null)::text', 'ZZB' || substr(upper(replace(tb::text, '-', '')), 1, 6)));
  t2 := pg_temp.book(p2, ch2, tb, e_ch2, pg_temp.at_sa(11, '15:00'), 26);
  s := pg_temp.sid(t2);
  r := r || pg_temp.chk('E5 a lesson at the tutor''s price with their 90% code: commission R50.46, the family pays R26, the tutor owes R24.46 (R25 held)',
    coalesce((select concat_ws(' ', x.gross_amount, x.tutor_payout_amount, q.commission_amount, f.amount_rand, f.amount_exact) from sessions x join session_requests q on q.resulting_session_id = x.id left join tutor_code_fees f on f.request_id = q.id where x.id = s), left(t || ' || ' || t2, 600)),
    '26.00 0.00 50.46 25 24.46');

  -- F. every whole rand R50 to R1200, with the real commission functions (PM line 140) -----------------------------------------------------------------------
  -- one request per price at level 4D, written by the database itself, so the mark and the commission are the app's own
  pw := gen_random_uuid(); chw := p2; tw := gen_random_uuid();
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values (tw, z, 'authenticated', 'authenticated', 'slide.sweep.' || tw || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Sweep', 'date_of_birth', adult), '{}');
  v_prev := 0; v_prev_pct := 100; v_sum := 0; v_bad := 0; v_fall := 0; v_up := 0; v_pctup := 0; v_wrong := 0; v_all := '';
  for i in 50..1200 loop
    insert into session_requests (student_id, enrollment_id, requested_by_profile_id, requested_start, duration_hours, status, payment_status, paystack_reference, min_sub_tier_id, tier_id, charged_amount, currency_code)
    values (ch, e_ch, pa, pg_temp.at_sa(40, '09:00'), 1, 'pending', 'initiated', 'zzsl_sweep_' || i || '_' || tw, '4D', 4, i, 'ZAR') returning id into q;
    v_com := public.request_commission_rand(q, 4, i, 0);
    v_pct := public.request_commission_pct(q, 4);
    if v_com + (i - v_com) <> i or v_com <> round(v_com, 2) or v_com <= 0 or v_com >= i then v_wrong := v_wrong + 1; end if;
    if v_com <= v_prev then v_fall := v_fall + 1; end if;                                   -- our rand rises with every rand
    if i > 50 and v_com * (i - 1) > v_prev * i then v_up := v_up + 1; end if;               -- our share of the price, to the cent, never rises
    if i > 50 and (v_pct > v_prev_pct or public.price_slider_rand(i) * (i - 1) > public.price_slider_rand(i - 1) * i) then v_pctup := v_pctup + 1; end if;
    perform public.tutor_cents_post(tw, 'session_credit', i - v_com, 'slsweep:' || tw || ':' || i);
    v_sum := v_sum + (i - v_com);
    if pg_temp.exact(tw) <> v_sum then v_bad := v_bad + 1; end if;
    v_prev := v_com; v_prev_pct := v_pct;
    v_all := v_all || i || ':' || to_char(v_com, 'FM999990.00') || ',';
  end loop;
  r := r || pg_temp.chk('F1 1151 prices: commission plus share is the price, to the cent', concat_ws(' ', (select count(*) from session_requests where paystack_reference like 'zzsl_sweep_%' and (own_price or charged_amount = 1200)), v_wrong), '1151 0');
  r := r || pg_temp.chk('F2 our rand rises with every extra rand', v_fall::text, '0');
  r := r || pg_temp.chk('F3 our share of the price never rises (in cents, in the stored percentage and unrounded)', concat_ws(' ', v_up, v_pctup), '0 0');
  r := r || pg_temp.chk('F4 wallet rand x 100 plus carried cents is the exact sum after every one', concat_ws(' ', v_bad, pg_temp.exact(tw) = v_sum, (select w.available_rand * 100 + c.carry_cents from wallets w join tutor_cents c on c.profile_id = w.profile_id where w.profile_id = tw) = (v_sum * 100)), '0 t t');
  r := r || pg_temp.chk('F5 samples', concat_ws(' ', substring(v_all from '(?:^|,)50:([0-9.]+)'), substring(v_all from ',255:([0-9.]+)'), substring(v_all from ',280:([0-9.]+)'), substring(v_all from ',801:([0-9.]+)'), substring(v_all from ',1200:([0-9.]+)')), '15.00 50.46 53.20 98.06 120.00');
  r := r || '(the 1151 commissions, as price:rand, md5 ' || md5(v_all) || E')\n';
  -- longer and shorter lessons: our rand still rises with every rand of hourly price
  v_fall := 0;
  foreach v_pct in array array[0.5, 1.5, 3] loop
    v_prev := 0;
    for i in 50..280 loop
      v_com := round(public.price_slider_commission(round(i * v_pct), round(i * v_pct), v_pct), 2);
      if v_com < v_prev then v_fall := v_fall + 1; end if;
      v_prev := v_com;
    end loop;
  end loop;
  r := r || pg_temp.chk('F6 half hours, an hour and a half and three hours: our rand never falls as the hourly price rises', v_fall::text, '0');

  -- G. level changes, the switch, closed doors -------------------------------------------------------------------------------------------------------------------
  update tutor_profiles set current_sub_tier_id = '1A', current_tier_id = 1 where id = ta;
  r := r || pg_temp.chk('G1 moved to a level cheaper than the chosen price: the level price counts', concat_ws(' ', pg_temp.page(code_a), pg_temp.run_as(ta, 'select public.my_price_options()::text')), '50 {"open": false}');
  update tutor_profiles set current_sub_tier_id = '2C', current_tier_id = 2 where id = ta;
  update system_settings set setting_value = 'false'::jsonb where setting_key = 'tutor_price_slider_enabled';
  r := r || pg_temp.chk('G2 switched off again: level price, and booked lessons stay as booked', concat_ws(' ', pg_temp.page(code_a), (select count(*) from sessions x where x.booked_by_profile_id = pa and x.gross_amount = 255) >= 5), '280 t');
  r := r || pg_temp.chk('G3 balances and carried cents add up', concat_ws(' ', public.wallet_check_balances() ->> 'mismatch_count', public.wallet_check_balances() ->> 'cents_mismatch_count'), '0 0');
  r := r || pg_temp.chk('G4 the table and the helpers are closed to the app', concat_ws(' ',
        has_table_privilege('authenticated', 'public.tutor_chosen_prices', 'select'), has_table_privilege('anon', 'public.tutor_chosen_prices', 'select'), has_table_privilege('authenticated', 'public.tutor_chosen_prices', 'insert'),
        has_function_privilege('authenticated', 'public.price_slider_rand(numeric)', 'execute'), has_function_privilege('authenticated', 'public.price_slider_commission(numeric,numeric,numeric)', 'execute'),
        has_function_privilege('anon', 'public.my_price_options()', 'execute'), has_function_privilege('anon', 'public.set_my_price(integer)', 'execute'), has_function_privilege('anon', 'public.tutor_chosen_price(uuid,text)', 'execute'),
        has_function_privilege('authenticated', 'public.set_my_price(integer)', 'execute'), has_function_privilege('anon', 'public.public_tutor_page(text)', 'execute'), has_function_privilege('authenticated', 'public.accept_session_request(uuid)', 'execute')),
        'f f f f f f f f t t f');

  exception when others then
    r := r || 'UNEXPECTED: FAIL ' || sqlstate || ' ' || sqlerrm || E'\n';
  end;
  select count(*) into nfail from regexp_matches(r, ': FAIL|FAIL ', 'g');
  select count(*) into nlines from regexp_matches(r, E': (ok|FAIL)', 'g');
  raise exception E'TUTOR PRICE SLIDER TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
