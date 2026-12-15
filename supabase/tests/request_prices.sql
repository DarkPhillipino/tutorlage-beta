-- ROLLED BACK ONLY. Test of migration 20261216100000_request_prices.sql (PM line 128 F4). Run after every earlier file. The last line raises so everything is
-- undone. Never run bare on production. Made-up people only. Every line ends "ok" or "FAIL".
do $$
declare
  r text := ''; z uuid := '00000000-0000-0000-0000-000000000000'; adult text := (current_date - interval '40 years')::date::text; minor text := (current_date - interval '12 years')::date::text;
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); pa uuid := gen_random_uuid(); ch uuid := gen_random_uuid(); p2 uuid := gen_random_uuid(); ch2 uuid := gen_random_uuid(); p3 uuid := gen_random_uuid(); ch3 uuid := gen_random_uuid();
  e1 uuid; e2 uuid; e3 uuid; t text; t2 text; j jsonb; q uuid; q2 uuid; q3 uuid; v_card uuid; k text := 'ZZR' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6));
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
  execute $mk$ create function pg_temp.at_sa(p_days int, p_time text) returns timestamptz language sql as $f$
    select (((now() at time zone 'Africa/Johannesburg')::date + p_days) + p_time::time) at time zone 'Africa/Johannesburg' $f$ $mk$;
  -- a request as the app sends it: to a tutor or to anyone, with or without a named price
  execute $mk$ create function pg_temp.ask(p_payer uuid, p_learner uuid, p_tutor uuid, p_enr uuid, p_days int, p_named text default null, p_hours numeric default 1, p_level text default '2C', p_page boolean default false) returns text language sql as $f$
    select pg_temp.run_as(p_payer, format('insert into public.session_requests (student_id, requested_by_profile_id, requested_tutor_id, enrollment_id, requested_start, duration_hours, paystack_reference, min_sub_tier_id%s%s) values (%L, %L, %L, %L, %L, %s, %L, %L%s%s) returning id::text',
      case when p_named is not null then ', family_price_rand' else '' end, case when p_page then ', via_tutor_page' else '' end,
      p_learner, p_payer, p_tutor, p_enr, pg_temp.at_sa(p_days, '10:00'), p_hours, 'zzrp_' || replace(gen_random_uuid()::text, '-', ''), p_level,
      case when p_named is not null then ', ' || p_named else '' end, case when p_page then ', true' else '' end)) $f$ $mk$;
  execute $mk$ create function pg_temp.id(p_t text) returns uuid language sql as $f$ select case when p_t not like 'ERR%' then p_t::uuid end $f$ $mk$;
  -- charged / named / own price / in cents
  execute $mk$ create function pg_temp.req(p_q uuid) returns text language sql as $f$
    select coalesce((select concat_ws(' ', trim_scale(r.charged_amount), coalesce(r.family_price_rand::text, '-'), r.own_price, r.in_cents) from public.session_requests r where r.id = p_q), 'no request') $f$ $mk$;
  execute $mk$ create function pg_temp.asked(p_t text) returns text language sql as $f$ select case when p_t like 'ERR%' then p_t else pg_temp.req(p_t::uuid) end $f$ $mk$;
  execute $mk$ create function pg_temp.opts(p_u uuid, p_tutor uuid, p_level text default '2C') returns text language sql as $f$
    select pg_temp.run_as(p_u, format('select case when j ->> ''open'' = ''true'' then concat_ws('' '', coalesce(j ->> ''tutor_price'', ''-''), j ->> ''named'', j ->> ''min'', j ->> ''max'') else ''closed'' end from (select public.request_price_options(%L, %L) j) y', p_level, p_tutor)) $f$ $mk$;
  execute $mk$ create function pg_temp.send(p_u uuid, p_q uuid) returns text language sql as $f$
    select pg_temp.run_as(p_u, format('select concat_ws('' '', j ->> ''held_rand'', j ->> ''discount_rand'') from (select public.send_request_wallet(%L) j) y', p_q)) $f$ $mk$;
  execute $mk$ create function pg_temp.named_for(p_tutor uuid, p_q uuid) returns text language sql as $f$
    select pg_temp.run_as(p_tutor, format('select coalesce((select price_rand::text from public.family_named_requests() where id = %L), ''not named'')', p_q)) $f$ $mk$;
  -- a family may have three requests waiting for one tutor: the unsent ones made by earlier lines are put away
  execute $mk$ create function pg_temp.clear() returns void language sql as $f$ delete from public.session_requests where paystack_reference like 'zzrp_%' and payment_status = 'initiated' $f$ $mk$;
  execute $mk$ create function pg_temp.sw(p_key text, p_on boolean) returns void language sql as $f$ update public.system_settings set setting_value = to_jsonb(p_on) where setting_key = p_key $f$ $mk$;

  -- people ------------------------------------------------------------------------------------------------------------------------------------------------
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select x.id, z, 'authenticated', 'authenticated', 'reqprice.' || x.id || '@example.invalid', jsonb_build_object('role', x.role, 'first_name', x.first, 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
    from (values (ta, 'tutor', 'Odette'), (tb, 'tutor', 'Bram'), (pa, 'parent', 'Pat'), (p2, 'parent', 'Quin'), (p3, 'parent', 'Rae')) as x(id, role, first);
  update profiles set date_of_birth = adult::date where id in (ta, tb, pa, p2, p3);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select x.id, z, 'authenticated', 'authenticated', 'reqprice.c.' || x.id || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', x.first, 'date_of_birth', minor), jsonb_build_object('created_by_guardian', x.parent, 'relationship', 'mother')
    from (values (ch, 'Cy', pa), (ch2, 'Di', p2), (ch3, 'Ed', p3)) as x(id, first, parent);
  update profiles set created_at = now() - interval '60 days', promo_code_id = null where id in (pa, p2, p3);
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
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, accepted_at, method) select x, x, 'terms', '2026-11-29', now() - interval '1 hour', 'reaccept_prompt' from unnest(array[pa, p2, p3]) x;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch, 'Zorology', 'Grade 10') returning id into e1;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch2, 'Zorology', 'Grade 10') returning id into e2;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch3, 'Zorology', 'Grade 10') returning id into e3;
  update system_settings set setting_value = 'true'::jsonb where setting_key in ('wallet_payments_enabled', 'tutor_codes_open');
  update system_settings set setting_value = '0'::jsonb where setting_key = 'tutor_price_change_days';
  delete from system_settings where setting_key = 'travel_rate_rand_per_km';
  perform public.wallet_post(x, 'topup', 9000, 0, 'rp-top:' || x, null, 'test top-up') from unnest(array[pa, p2, p3]) x;
  perform public.wallet_post(ta, 'topup', 500, 0, 'rp-t:' || ta, null, 'test');
  update sub_tier_definitions set max_allowed_rate = 280 where id = '2C';

  -- A. everything off: as today ------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('A1 both switches are off as made', (select string_agg(setting_value::text, ' ' order by setting_key) from system_settings where setting_key in ('price_on_requests_enabled', 'family_price_enabled')), 'false false');
  r := r || pg_temp.chk('A2 naming a price is refused and the screen is told closed', concat_ws(' | ', pg_temp.ask(pa, ch, null, e1, 3, '120'), pg_temp.opts(pa, null), pg_temp.opts(pa, ta)), 'ERR: Naming your own price is not open | closed | closed');
  -- the tutor has a price of their own (slider on), requests still off
  perform pg_temp.sw('commission_in_cents_enabled', true);
  perform pg_temp.sw('tutor_price_slider_enabled', true);
  t := pg_temp.run_as(ta, 'select public.set_my_price(230) ->> ''chosen''');
  r := r || pg_temp.chk('A3 slider on, request prices off: a request to the tutor costs the level price, their page their own', concat_ws(' | ', t, pg_temp.asked(pg_temp.ask(pa, ch, ta, e1, 4)), pg_temp.asked(pg_temp.ask(pa, ch, ta, e1, 5, null, 1, '2C', true))),
        '230 | 280 - f t | 230 - t t');
  r := r || pg_temp.chk('A4 naming still refused', concat_ws(' | ', pg_temp.ask(pa, ch, null, e1, 3, '120'), pg_temp.opts(pa, ta)), 'ERR: Naming your own price is not open | closed');
  -- the switches without the slider do nothing
  perform pg_temp.sw('price_on_requests_enabled', true);
  perform pg_temp.sw('family_price_enabled', true);
  perform pg_temp.sw('tutor_price_slider_enabled', false);
  r := r || pg_temp.chk('A5 both on but the slider off: as today', concat_ws(' | ', pg_temp.asked(pg_temp.ask(pa, ch, ta, e1, 6)), pg_temp.ask(pa, ch, null, e1, 3, '120'), pg_temp.opts(pa, ta)), '280 - f t | ERR: Naming your own price is not open | closed');
  perform pg_temp.sw('tutor_price_slider_enabled', true);
  perform pg_temp.sw('commission_in_cents_enabled', false);
  r := r || pg_temp.chk('A6 nor without commission to the cent', concat_ws(' | ', pg_temp.ask(pa, ch, null, e1, 3, '120'), pg_temp.opts(pa, ta)), 'ERR: Naming your own price is not open | closed');
  perform pg_temp.sw('commission_in_cents_enabled', true);

  -- B. the tutor's price on a request addressed to them ----------------------------------------------------------------------------------------------------
  perform pg_temp.sw('family_price_enabled', false);
  r := r || pg_temp.chk('B1 the request screen is told their price; to anyone or another tutor there is nothing to tell', concat_ws(' | ', pg_temp.opts(pa, ta), pg_temp.opts(pa, null), pg_temp.opts(pa, tb)), '230 false 50 230 | closed | closed');
  perform pg_temp.clear();
  r := r || pg_temp.chk('B2 a request to the tutor costs their price, for the length asked', concat_ws(' | ', pg_temp.asked(pg_temp.ask(pa, ch, ta, e1, 7)), pg_temp.asked(pg_temp.ask(pa, ch, ta, e1, 8, null, 1.5))), '230 - t t | 345 - t t');
  perform pg_temp.clear();
  q := pg_temp.id(pg_temp.ask(pa, ch, ta, e1, 11, null, 1, '2B'));   -- a statement of its own: asked once
  r := r || pg_temp.chk('B3 to another tutor, to anyone, or at another level: the level price', concat_ws(' | ', pg_temp.asked(pg_temp.ask(pa, ch, tb, e1, 9)), pg_temp.asked(pg_temp.ask(pa, ch, null, e1, 10)),
        (select concat_ws(' ', y.charged_amount = (select max_allowed_rate from sub_tier_definitions where id = '2B'), y.own_price) from session_requests y where y.id = q)), '280 - f t | 280 - f t | t f');
  r := r || pg_temp.chk('B4 naming is still closed', pg_temp.ask(pa, ch, null, e1, 3, '120'), 'ERR: Naming your own price is not open');

  -- C. a price the family names -----------------------------------------------------------------------------------------------------------------------------
  perform pg_temp.sw('family_price_enabled', true);
  r := r || pg_temp.chk('C1 the screen: to anyone R50 to the level price; to the tutor up to their price', concat_ws(' | ', pg_temp.opts(pa, null), pg_temp.opts(pa, ta), pg_temp.opts(pa, tb), pg_temp.opts(pa, null, '1A')), '- true 50 280 | 230 true 50 230 | - true 50 280 | closed');
  perform pg_temp.clear();
  q := pg_temp.id(pg_temp.ask(pa, ch, null, e1, 12, '120'));
  r := r || pg_temp.chk('C2 a named price is what the request costs, marked', pg_temp.req(q), '120 120 t t');
  r := r || pg_temp.chk('C3 outside the range is refused', concat_ws(' | ', pg_temp.ask(pa, ch, null, e1, 13, '49'), pg_temp.ask(pa, ch, null, e1, 13, '281'), pg_temp.ask(pa, ch, ta, e1, 13, '240')),
        'ERR: Name a price from R50 to R280 an hour | ERR: Name a price from R50 to R280 an hour | ERR: Name a price from R50 to R230 an hour');
  r := r || pg_temp.chk('C4 the lowest, and the price it would cost anyway (not kept as named)', concat_ws(' | ', pg_temp.asked(pg_temp.ask(pa, ch, null, e1, 14, '50')), pg_temp.asked(pg_temp.ask(pa, ch, null, e1, 15, '280')), pg_temp.asked(pg_temp.ask(pa, ch, ta, e1, 16, '230')), pg_temp.asked(pg_temp.ask(pa, ch, ta, e1, 17, '200', 2))),
        '50 50 t t | 280 - f t | 230 - t t | 400 200 t t');
  r := r || pg_temp.chk('C5 never on a booking from a tutor''s page', pg_temp.ask(pa, ch, ta, e1, 18, '100', 1, '2C', true), 'ERR: You can name a price only on a request that a tutor has to accept');
  t := pg_temp.run_as(pa, format('insert into public.session_requests (student_id, requested_by_profile_id, enrollment_id, requested_start, duration_hours, paystack_reference, tier_id, family_price_rand) values (%L, %L, %L, %L, 1, %L, 2, 100) returning id::text', ch, pa, e1, pg_temp.at_sa(18, '10:00'), 'zzrp_tier_' || replace(gen_random_uuid()::text, '-', '')));
  r := r || pg_temp.chk('C6 nor on a request without a level', t, 'ERR: You can name a price only on a request that a tutor has to accept');
  t := pg_temp.run_as(pa, format('update public.session_requests set family_price_rand = 60 where id = %L returning family_price_rand::text', q));
  r := r || pg_temp.chk('C7 the family cannot change it afterwards', pg_temp.req(q), '120 120 t t');

  -- D. the money: held, seen, accepted -----------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('D1 the named price is held from credit', pg_temp.send(pa, q), '120 0');
  r := r || pg_temp.chk('D2 a tutor of the level sees that the family named it, with the exact share', concat_ws(' | ', pg_temp.named_for(ta, q), pg_temp.named_for(tb, q),
        pg_temp.run_as(ta, format('select concat_ws('' '', trim_scale(charged_amount), trim_scale(exact_share), level_commission_pct) from public.available_requests_for_tutor() where id = %L', q))), '120 | 120 | 120 89.55 25.38');
  r := r || pg_temp.chk('D3 the family and signed-out people are told nothing by the tutors'' list', concat_ws(' | ', pg_temp.named_for(pa, q), pg_temp.named_for(null, q) like 'ERR%'), 'not named | t');
  perform public.claim_session_request(q, tb);
  r := r || pg_temp.chk('D4 accepted: the commission follows the named price, not the level', (select concat_ws(' ', s.gross_amount, s.tutor_payout_amount, s.platform_commission_pct, y.commission_amount) from sessions s join session_requests y on y.resulting_session_id = s.id where y.id = q), '120.00 89.55 25.38 30.45');
  q := pg_temp.id(pg_temp.ask(pa, ch, null, e1, 19, '150'));
  t := pg_temp.send(pa, q);
  r := r || pg_temp.chk('D5 a tutor who leaves it books nothing and pays nothing', concat_ws(' | ', t, (select concat_ws(' ', status, tutor_id is null, resulting_session_id is null) from session_requests where id = q)), '150 0 | pending t t');

  -- E. discount codes never come off a named price ------------------------------------------------------------------------------------------------------------
  t := pg_temp.run_as(ta, format('select public.create_discount_code(%L, 50, 3)::text', k));
  t := pg_temp.run_as(p2, format('select public.join_tutor_code(%L, null)::text', k));
  t := pg_temp.run_as(p3, format('select public.join_tutor_code(%L, null)::text', k));
  q2 := pg_temp.id(pg_temp.ask(p2, ch2, ta, e2, 20, '100'));
  r := r || pg_temp.chk('E1 a family with the tutor''s code that names a price: no discount, no fee from the tutor', concat_ws(' | ', pg_temp.send(p2, q2), (select tutor_discount_rand from session_requests where id = q2), (select count(*) from tutor_code_fees where request_id = q2)), '100 0 | 0 | 0');
  q3 := pg_temp.id(pg_temp.ask(p3, ch3, ta, e3, 21));
  r := r || pg_temp.chk('E2 the same without naming: the code comes off the tutor''s price', pg_temp.send(p3, q3), '115 115');

  perform pg_temp.clear();
  -- F. declined and sent again --------------------------------------------------------------------------------------------------------------------------------
  t := pg_temp.run_as(ta, format('select public.decline_session_request(%L)::text', q2));
  perform pg_temp.sw('family_price_enabled', false);
  perform pg_temp.sw('tutor_price_slider_enabled', false);
  t := pg_temp.run_as(p2, format('select public.resend_request_to_anyone(%L)::text', q2));
  q := pg_temp.id(t);
  r := r || pg_temp.chk('F1 a wallet request sent again to anyone, switches off since: the same named price, held again, no code', concat_ws(' | ', coalesce(pg_temp.req(q), left(t, 200)), (select concat_ws(' ', wallet_hold_rand, promo_discount_rand, requested_tutor_id is null) from session_requests where id = q)), '100 100 t t | 100 0 t');
  r := r || pg_temp.chk('F2 and tutors are still told the family named it', pg_temp.named_for(tb, q), '100');
  perform pg_temp.sw('family_price_enabled', true);
  perform pg_temp.sw('tutor_price_slider_enabled', true);
  insert into payment_cards (profile_id, authorization_code, paystack_email, reusable) values (pa, 'AUTH_rp_' || k, 'x@example.invalid', true) returning id into v_card;
  q2 := pg_temp.id(pg_temp.ask(pa, ch, ta, e1, 22, '90'));
  update session_requests set payment_status = 'card_verified', payment_card_id = v_card where id = q2;
  t := pg_temp.run_as(ta, format('select public.decline_session_request(%L)::text', q2));
  t := pg_temp.run_as(pa, format('select public.resend_request_to_anyone(%L)::text', q2));
  q := pg_temp.id(t);
  r := r || pg_temp.chk('F3 a card request sent again to anyone keeps it too', coalesce(pg_temp.req(q), left(t, 200)), '90 90 t t');
  q2 := pg_temp.id(pg_temp.ask(pa, ch, ta, e1, 23, '90'));
  t := pg_temp.send(pa, q2);
  t := pg_temp.run_as(pa, format('select public.resend_request_to_anyone(%L)::text', q2));
  r := r || pg_temp.chk('F4 opened to anyone while still waiting: the same request, the same price', concat_ws(' | ', t = q2::text, pg_temp.req(q2), (select requested_tutor_id is null from session_requests where id = q2)), 't | 90 90 t t | t');

  -- G. closed doors --------------------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('G1 signed-out people run none of it', (select string_agg(has_function_privilege('anon', f, 'execute')::int::text, '') from unnest(array['public.price_on_requests_on()', 'public.family_price_on()',
        'public.family_price_range(text,uuid)', 'public.request_price_options(text,uuid)', 'public.family_named_requests()', 'public.request_keep_family_price()']) f), '000000');
  r := r || pg_temp.chk('G2 the request screen needs a sign-in', (pg_temp.run_as(null, 'select public.request_price_options(''2C'')::text') like 'ERR%')::text, 'true');

  exception when others then
    r := r || 'UNEXPECTED: FAIL ' || sqlstate || ' ' || sqlerrm || E'\n';
  end;
  select count(*) into nfail from regexp_matches(r, ': FAIL|FAIL ', 'g');
  select count(*) into nlines from regexp_matches(r, E': (ok|FAIL)', 'g');
  raise exception E'REQUEST PRICES TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
