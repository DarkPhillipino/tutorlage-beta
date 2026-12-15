-- ROLLED BACK ONLY. Test of migration 20261217100000_tutor_price_terms.sql (PM line 128 F3). Run after every earlier file. The last line raises so everything is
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
  execute $mk$ create function pg_temp.try(p_sql text) returns text language plpgsql as $f$
    declare v text;
    begin execute p_sql into v; return coalesce(v, 'null'); exception when others then return 'ERR: ' || sqlerrm; end $f$ $mk$;
  -- what the Teaching page is told: open, and whether there is a Terms line to accept
  execute $mk$ create function pg_temp.mine(p_u uuid) returns text language sql as $f$
    select pg_temp.run_as(p_u, 'select concat_ws('' '', j ->> ''open'', coalesce(j ->> ''needs_terms'', ''-'')) from (select public.my_price_options() j) y') $f$ $mk$;
  execute $mk$ create function pg_temp.chosen(p_tutor uuid) returns text language sql as $f$ select coalesce(public.tutor_chosen_price(p_tutor, '2C')::text, 'null') $f$ $mk$;
  execute $mk$ create function pg_temp.seen(p_tutor uuid, p_q uuid) returns text language sql as $f$
    select pg_temp.run_as(p_tutor, format('select count(*)::text from public.available_requests_for_tutor() where id = %L', p_q)) $f$ $mk$;

  update system_settings set setting_value = '"2026-12-04"'::jsonb where setting_key = 'current_terms_version';
  delete from policy_acceptances where profile_id = tb and version = '2026-12-04';   -- Bram accepted the Terms of 28 Nov only; Odette also those of 4 Dec

  -- A. as made: the setting is empty, so no price can be set and none can be named, whatever else is on ---------------------------------------------------------
  r := r || pg_temp.chk('A1 the setting is empty as made', (select setting_value::text from system_settings where setting_key = 'tutor_price_since_terms_version'), '""');
  perform pg_temp.sw('commission_in_cents_enabled', true);
  perform pg_temp.sw('tutor_price_slider_enabled', true);
  perform pg_temp.sw('price_on_requests_enabled', true);
  perform pg_temp.sw('family_price_enabled', true);
  insert into tutor_chosen_prices (tutor_id, price_rand) values (ta, 230), (tb, 250);
  r := r || pg_temp.chk('A2 all the F2 and F4 switches on, setting empty: the slider is closed, with no line to accept', concat_ws(' | ', pg_temp.mine(ta), pg_temp.mine(tb), pg_temp.run_as(ta, 'select public.set_my_price(230) ->> ''chosen''')),
        'false false | false false | ERR: Setting your own price is not open');
  r := r || pg_temp.chk('A3 a price already stored does not count', concat_ws(' | ', pg_temp.chosen(ta), pg_temp.chosen(tb)), 'null | null');
  perform pg_temp.clear();
  r := r || pg_temp.chk('A4 a request to the tutor costs the level price', pg_temp.asked(pg_temp.ask(pa, ch, ta, e1, 3)), '280 - f t');
  r := r || pg_temp.chk('A5 a family cannot name a price, and the request screen is closed', concat_ws(' | ', pg_temp.ask(pa, ch, null, e1, 4, '120'), pg_temp.opts(pa, null), pg_temp.opts(pa, ta)), 'ERR: Naming your own price is not open | closed | closed');
  delete from tutor_chosen_prices where tutor_id in (ta, tb);

  -- B. the setting filled in: only a tutor who accepted that version -------------------------------------------------------------------------------------------
  update system_settings set setting_value = '"2026-12-04"'::jsonb where setting_key = 'tutor_price_since_terms_version';
  r := r || pg_temp.chk('B1 Odette accepted it: open, nothing to accept. Bram did not: closed, with the line to accept', concat_ws(' | ', pg_temp.mine(ta), pg_temp.mine(tb)), 'true - | false true');
  r := r || pg_temp.chk('B2 Bram is told to accept first; Odette sets a price', concat_ws(' | ', pg_temp.run_as(tb, 'select public.set_my_price(250) ->> ''chosen'''), pg_temp.run_as(ta, 'select public.set_my_price(230) ->> ''chosen''')),
        'ERR: Accept the current Terms of Service first, then set your price. | 230');
  insert into tutor_chosen_prices (tutor_id, price_rand) values (tb, 250);   -- as if chosen before the Terms changed
  perform pg_temp.clear();
  r := r || pg_temp.chk('B3 a stored price counts only for the tutor who accepted: their page and a request to them', concat_ws(' | ', pg_temp.chosen(ta), pg_temp.chosen(tb), pg_temp.asked(pg_temp.ask(pa, ch, ta, e1, 5)), pg_temp.asked(pg_temp.ask(pa, ch, tb, e1, 6))),
        '230 | null | 230 - t t | 280 - f t');
  t := pg_temp.run_as(tb, 'select public.accept_current_policies()::text');
  r := r || pg_temp.chk('B4 Bram accepts on the Teaching page (the usual acceptance): his price opens and counts', concat_ws(' | ', pg_temp.mine(tb), pg_temp.chosen(tb), pg_temp.run_as(tb, 'select public.set_my_price(240) ->> ''chosen''')), 'true - | 250 | 240');
  update system_settings set setting_value = '"2026-12-05"'::jsonb where setting_key = 'tutor_price_since_terms_version';
  r := r || pg_temp.chk('B5 a later version asked for: both go back to the level price and are asked again; their choices are kept', concat_ws(' | ', pg_temp.mine(ta), pg_temp.mine(tb), pg_temp.chosen(ta), pg_temp.chosen(tb),
        (select string_agg(price_rand::text, ',' order by price_rand) from tutor_chosen_prices where tutor_id in (ta, tb))), 'false true | false true | null | null | 230,240');
  update system_settings set setting_value = '"2026-12-04"'::jsonb where setting_key = 'tutor_price_since_terms_version';
  r := r || pg_temp.chk('B6 back to the version they accepted: the choices count again', concat_ws(' | ', pg_temp.chosen(ta), pg_temp.chosen(tb)), '230 | 240');
  perform pg_temp.sw('tutor_price_slider_enabled', false);
  r := r || pg_temp.chk('B7 the slider switch off: closed, no line, nothing counts', concat_ws(' | ', pg_temp.mine(ta), pg_temp.chosen(ta)), 'false - | null');
  perform pg_temp.sw('tutor_price_slider_enabled', true);

  -- C. a price the family names: a tutor who has not accepted is not offered it, shown it or allowed to take it ---------------------------------------------------
  delete from policy_acceptances where profile_id = tb and version >= '2026-12-04';   -- Bram has not accepted this version
  perform pg_temp.clear();
  r := r || pg_temp.chk('C1 the request screen: to anyone R50 to R280; to Odette up to her price; to Bram nothing to name', concat_ws(' | ', pg_temp.opts(pa, null), pg_temp.opts(pa, ta), pg_temp.opts(pa, tb)), '- true 50 280 | 230 true 50 230 | closed');
  r := r || pg_temp.chk('C2 naming to Bram is refused; to Odette it works', concat_ws(' | ', pg_temp.ask(pa, ch, tb, e1, 7, '120'), pg_temp.asked(pg_temp.ask(pa, ch, ta, e1, 7, '120'))),
        'ERR: Name a price from R280 to R280 an hour | 120 120 t t');
  perform pg_temp.clear();
  q := pg_temp.id(pg_temp.ask(pa, ch, null, e1, 8, '120'));
  q2 := pg_temp.id(pg_temp.ask(pa, ch, null, e1, 9));
  t := pg_temp.send(pa, q);
  t2 := pg_temp.send(pa, q2);
  r := r || pg_temp.chk('C3 to anyone: the named request is held; Odette sees both requests, Bram only the one with no named price', concat_ws(' | ', t, t2, pg_temp.seen(ta, q), pg_temp.seen(ta, q2), pg_temp.seen(tb, q), pg_temp.seen(tb, q2)), '120 0 | 280 0 | 1 | 1 | 0 | 1');
  r := r || pg_temp.chk('C4 Bram cannot take it either (the claim step), and it stays waiting', concat_ws(' | ', pg_temp.try(format('select public.claim_session_request(%L, %L)::text', q, tb)), (select status from session_requests where id = q)),
        'ERR: This request has a price the family named. Accept the current Terms of Service first, then accept it. | pending');
  -- the older accepting step (not open to the app, so asked here with Bram's sign-in, as the database sees it), on a second named request that is marked paid
  v_card := pg_temp.id(pg_temp.ask(pa, ch, null, e1, 15, '110'));
  update session_requests set payment_status = 'paid' where id = v_card;
  perform set_config('request.jwt.claims', json_build_object('sub', tb, 'role', 'authenticated')::text, true);
  t := pg_temp.try(format('select public.accept_session_request(%L)::text', v_card));
  perform set_config('request.jwt.claims', '', true);
  r := r || pg_temp.chk('C5 nor by the older accepting step', t, 'ERR: This request has a price the family named. Accept the current Terms of Service first, then accept it.');
  t := pg_temp.try(format('select public.claim_session_request(%L, %L) ->> ''mode''', q, ta));   -- a statement of its own: the next one reads what it did
  r := r || pg_temp.chk('C6 Odette takes it, and the commission follows the named price', concat_ws(' | ', t,
        (select concat_ws(' ', s.gross_amount, s.platform_commission_pct, y.commission_amount) from sessions s join session_requests y on y.resulting_session_id = s.id where y.id = q)), 'already_paid | 120.00 25.38 30.45');
  t := pg_temp.run_as(tb, 'select public.accept_current_policies()::text');
  r := r || pg_temp.chk('C7 a request with no named price is open to Bram as before; once he accepts, the acceptance is recorded once', concat_ws(' | ', pg_temp.seen(tb, q2),
        (select count(*)::text from policy_acceptances where profile_id = tb and document = 'terms' and version >= '2026-12-04')), '1 | 1');

  -- D. the setting emptied again: nothing counts, and a request already waiting with a named price is shown to nobody -------------------------------------------
  perform pg_temp.clear();
  q3 := pg_temp.id(pg_temp.ask(pa, ch, null, e1, 10, '100'));
  t := pg_temp.send(pa, q3);
  r := r || pg_temp.chk('D1 with the setting filled in, both tutors see it', concat_ws(' | ', pg_temp.seen(ta, q3), pg_temp.seen(tb, q3)), '1 | 1');
  update system_settings set setting_value = '""'::jsonb where setting_key = 'tutor_price_since_terms_version';
  r := r || pg_temp.chk('D2 emptied: no price counts, nobody can set one, naming is refused, the waiting named request is shown to nobody', concat_ws(' | ', pg_temp.chosen(ta), pg_temp.mine(ta), pg_temp.ask(pa, ch, null, e1, 11, '100'),
        pg_temp.seen(ta, q3), pg_temp.seen(tb, q3)), 'null | false false | ERR: Naming your own price is not open | 0 | 0');

  -- E. closed doors --------------------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('E1 the two new questions are closed to signed-out and signed-in people', (select string_agg(has_function_privilege(w, f, 'execute')::int::text, '') from unnest(array['public.tutor_price_terms_set()', 'public.tutor_price_terms_ok(uuid)']) f,
        unnest(array['anon', 'authenticated']) w), '0000');
  r := r || pg_temp.chk('E2 the chosen price is still asked with the family''s rights, and nothing else opened', (select string_agg(has_function_privilege('authenticated', f, 'execute')::int::text, '') from unnest(array['public.tutor_chosen_price(uuid,text)', 'public.my_price_options()', 'public.family_price_on()']) f), '111');

  exception when others then
    r := r || 'UNEXPECTED: FAIL ' || sqlstate || ' ' || sqlerrm || E'\n';
  end;
  select count(*) into nfail from regexp_matches(r, ': FAIL|FAIL ', 'g');
  select count(*) into nlines from regexp_matches(r, E': (ok|FAIL)', 'g');
  raise exception E'TUTOR PRICE TERMS TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
