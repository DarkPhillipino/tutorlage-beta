-- ROLLED BACK ONLY. Test of migration 20261201120000_plan_travel.sql (PM lines 95 and 98, 28 Nov 2026). Run it with scripts/run-rolled-back-test.mjs with the
-- monthly plans migration and this one. The last line raises so everything is undone. Never run bare on production. Made-up people only.
-- Every line ends "ok" or "FAIL".
do $$
declare
  r text := ''; z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '40 years')::date::text; minor text := (current_date - interval '12 years')::date::text;
  ta uuid := gen_random_uuid(); pa uuid := gen_random_uuid(); p2 uuid := gen_random_uuid(); ch uuid := gen_random_uuid(); chb uuid := gen_random_uuid(); ch2 uuid := gen_random_uuid();
  sa uuid := gen_random_uuid(); fm uuid := gen_random_uuid();
  e_ch uuid; e_chb uuid; e_ch2 uuid; code_a text; t text; j jsonb; q uuid; v_plan uuid; v_share integer; a0 integer; a1 integer; base_held integer;
  s1 uuid; s2 uuid; s3 uuid; s4 uuid; sx uuid; sy uuid;
  w4 timestamptz[]; wa timestamptz[]; wb timestamptz[]; wc timestamptz[]; wd timestamptz[]; we timestamptz[];
  v_ref text := 'zztravel_' || replace(gen_random_uuid()::text, '-', '');
  visit text := '{"mode": "in_person", "place": "12 Test Road", "contact": "parent"}';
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
  create function pg_temp.weekly(p_day int, p_time text) returns timestamptz[] language sql as $f$
    select array_agg(pg_temp.at_sa(p_day + 7 * k, p_time) order by k) from generate_series(0, 3) k $f$;
  -- confirm four lessons; p_choices without a distance gets it added
  create function pg_temp.plan(p_payer uuid, p_learner uuid, p_tutor uuid, p_enr uuid, p_starts timestamptz[], p_choices text, p_km text default null, p_request uuid default null, p_ref text default null)
    returns text language plpgsql as $f$
    declare v_from date := public.plan_first_day(); c jsonb := p_choices::jsonb;
    begin
      if p_km is not null then c := c || jsonb_build_object('distance_km', p_km); end if;
      return pg_temp.run_as(p_payer, format('select public.confirm_lesson_plan(%L, %L, %L, ''2C'', %L, %L::timestamptz[], %L::integer[], %L, ''2026-11-28b'', %L::jsonb, %L)::text', p_learner, p_enr, p_tutor,
        v_from, p_starts, array[280, 280, 280, 280], coalesce(p_ref, 'zzplan_' || replace(gen_random_uuid()::text, '-', '')), c, p_request));
    end $f$;
  create function pg_temp.ask(p_payer uuid, p_learner uuid, p_tutor uuid, p_enr uuid, p_starts timestamptz[], p_km numeric) returns text language plpgsql as $f$
    declare v_from date := public.plan_first_day();
    begin
      return pg_temp.run_as(p_payer, format('select public.request_visit_plan(%L, %L, %L, ''2C'', %L, %L::timestamptz[], 1120, %L, ''12 Test Road'', %L)::text', p_learner, p_enr, p_tutor, v_from, p_starts,
        'zzask_' || replace(gen_random_uuid()::text, '-', ''), p_km));
    end $f$;
  create function pg_temp.money(p uuid) returns text language sql as $f$ select coalesce((select available_rand || '/' || held_rand from public.wallets where profile_id = p), '0/0') $f$;
  create function pg_temp.avail(p uuid) returns integer language sql as $f$ select coalesce((select available_rand from public.wallets where profile_id = p), 0) $f$;
  create function pg_temp.visits(p uuid) returns text language sql as $f$
    select count(*) || ' visits R' || coalesce(sum(amount_rand), 0) || ', paid ' || count(paid_at) || ', back ' || count(returned_at) from public.lesson_travel where payer_id = p $f$;
  create function pg_temp.lesson(p_plan uuid, p_seq int) returns uuid language sql as $f$ select session_id from public.lesson_plan_lessons where plan_id = p_plan and seq = p_seq $f$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select x.id, z, 'authenticated', 'authenticated', 'travel.' || x.id || '@example.invalid', jsonb_build_object('role', x.role, 'first_name', x.first, 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
    from (values (ta, 'tutor', 'Odette'), (pa, 'parent', 'Pat'), (p2, 'parent', 'Quin')) as x(id, role, first);
  update profiles set date_of_birth = adult::date where id in (ta, pa, p2);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (ch, z, 'authenticated', 'authenticated', 'travel.c.' || ch || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Cy', 'date_of_birth', minor), jsonb_build_object('created_by_guardian', pa, 'relationship', 'mother')),
    (chb, z, 'authenticated', 'authenticated', 'travel.d.' || chb || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Di', 'date_of_birth', minor), jsonb_build_object('created_by_guardian', pa, 'relationship', 'mother')),
    (ch2, z, 'authenticated', 'authenticated', 'travel.e.' || ch2 || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Ed', 'date_of_birth', minor), jsonb_build_object('created_by_guardian', p2, 'relationship', 'mother')),
    (sa, z, 'authenticated', 'authenticated', 'travel.sa.' || sa || '@example.invalid', jsonb_build_object('first_name', 'Sue', 'surname', 'Super', 'date_of_birth', adult), '{}'),
    (fm, z, 'authenticated', 'authenticated', 'travel.fm.' || fm || '@example.invalid', jsonb_build_object('first_name', 'Fin', 'surname', 'Manager', 'date_of_birth', adult), '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
    (sa, 'Sue', 'Super', 'travel.sa.' || sa || '@example.invalid', '', 'super_admin', true), (fm, 'Fin', 'Manager', 'travel.fm.' || fm || '@example.invalid', '', 'finance_manager', true);
  update profiles set created_at = now() - interval '60 days', promo_code_id = null where id in (pa, p2);
  update tutor_profiles set is_verified = true, current_tier_id = 2, current_sub_tier_id = '2C', credential_floor_sub_tier_id = null, institution_id = null where id = ta;
  insert into tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on) values (ta, 'police_clearance', 'fixture/p-' || ta, 'verified', (now() - interval '3 months')::date);
  perform pg_temp.seed_verified_mark(ta, 'Zorology');
  insert into tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status) values (ta, 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified');
  insert into tutor_availability (tutor_id, day_of_week, start_time, end_time) select ta, d, '07:00'::time, '20:00'::time from generate_series(0, 6) d;
  insert into tutor_public_profile (tutor_id, is_public) values (ta, true) on conflict (tutor_id) do update set is_public = true, withdrawn_at = null;
  insert into promo_codes (code, label, percent_off, uses_per_account, active, owner_tutor_id)
    select 'ZZTR' || substr(replace(ta::text, '-', ''), 1, 8), 'zz test', 15, 3, true, ta where not exists (select 1 from promo_codes c where c.owner_tutor_id = ta);
  update promo_codes set active = true, valid_from = now() - interval '1 day', valid_until = null, max_families = null where owner_tutor_id = ta;
  select code into code_a from promo_codes where owner_tutor_id = ta limit 1;
  update system_settings set setting_value = '"2026-11-29"'::jsonb where setting_key = 'current_terms_version';
  delete from policy_acceptances where profile_id in (ta, pa, p2);
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, method) select x, x, 'terms', '2026-11-29', 'signup_checkbox' from unnest(array[ta, pa, p2]) x;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch, 'Zorology', 'Grade 10') returning id into e_ch;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (chb, 'Zorology', 'Grade 10') returning id into e_chb;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch2, 'Zorology', 'Grade 10') returning id into e_ch2;
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'wallet_payments_enabled';
  perform public.wallet_post(x.p, 'topup', x.a, 0, 'travel-top:' || x.p, null, 'test top-up') from (values (pa, 9000), (p2, 1120)) x(p, a);
  perform pg_temp.run_as(ta, 'select public.set_my_plan_settings(true, array[7,7,7,7])::text');
  perform pg_temp.run_as(sa, format('select public.admin_set_tutor_contact_approval(%L, true)::text', ta));

  w4 := pg_temp.weekly(2, '08:00'); wa := pg_temp.weekly(3, '10:00'); wb := pg_temp.weekly(4, '16:00'); wc := pg_temp.weekly(4, '17:00');
  wd := pg_temp.weekly(5, '12:00'); we := pg_temp.weekly(6, '12:00');

  -- A. THE RULE
  j := pg_temp.js(pg_temp.run_as(pa, format('select public.tutor_plan_offer(%L)::text', code_a)));
  r := r || pg_temp.chk('A1 the family''s page is told the rate, the free distance and the limit', concat_ws(' ', j #>> '{travel,rate}', j #>> '{travel,free_km}', j #>> '{travel,max_km}', j #>> '{travel,limit_km}', j ->> 'contact_allowed'), '4.95 10 25 25 true');
  r := r || pg_temp.chk('A2 per visit: 10 km free; 10.5, 14, 15 and 25 km', concat_ws(' ', public.travel_per_visit(10), public.travel_per_visit(10.5), public.travel_per_visit(14), public.travel_per_visit(15), public.travel_per_visit(25)), '0 5 40 50 149');
  t := pg_temp.run_as(ta, 'select (public.set_my_travel_limit(15) -> ''travel'' ->> ''limit_km'')');
  r := r || pg_temp.chk('A3 a tutor sets a shorter limit', t || ' ' || (pg_temp.js(pg_temp.run_as(pa, format('select public.tutor_plan_offer(%L)::text', code_a))) #>> '{travel,limit_km}'), '15 15');
  r := r || pg_temp.chk('A4 and it is held to', pg_temp.plan(pa, ch, ta, e_ch, w4, visit, '16'), 'ERR: Odette teaches in person up to 15 km each way by road. Further away, choose online.');
  r := r || pg_temp.chk('A5 not beyond the platform''s limit; a parent cannot set it', concat_ws(' | ', pg_temp.run_as(ta, 'select public.set_my_travel_limit(26)::text'), pg_temp.run_as(pa, 'select public.set_my_travel_limit(5)::text')), 'ERR: Choose from 0 to 25 km each way. | ERR: Only a tutor sets this');
  perform pg_temp.run_as(ta, 'select public.set_my_travel_limit(null)::text');
  r := r || pg_temp.chk('A6 the plan switch survived the limit changes', (select is_on::text || ' ' || week_limits::text from tutor_plan_settings where tutor_id = ta), 'true {7,7,7,7}');

  -- B. REFUSED, NOTHING KEPT
  r := r || pg_temp.chk('B1 in person without a distance', pg_temp.plan(pa, ch, ta, e_ch, w4, visit), 'ERR: Say how far it is, in km each way by road (for example 14 or 14.5).');
  r := r || pg_temp.chk('B2 words instead of a number, two decimals, below nothing', concat_ws(' | ', pg_temp.plan(pa, ch, ta, e_ch, w4, visit, '14 km'), pg_temp.plan(pa, ch, ta, e_ch, w4, visit, '14.25'), pg_temp.plan(pa, ch, ta, e_ch, w4, visit, '-3')),
    'ERR: Say how far it is, in km each way by road (for example 14 or 14.5). | ERR: Say how far it is, in km each way by road (for example 14 or 14.5). | ERR: Say how far it is, in km each way by road (for example 14 or 14.5).');
  r := r || pg_temp.chk('B3 with travel, a direct confirm is refused: the tutor agrees first', pg_temp.plan(pa, ch, ta, e_ch, w4, visit, '14'), 'ERR: Odette must agree the travel first. Press Ask Odette, then confirm once it is accepted.');
  r := r || pg_temp.chk('B4 further than 25 km', pg_temp.plan(pa, ch, ta, e_ch, w4, visit, '25.5'), 'ERR: Odette teaches in person up to 25 km each way by road. Further away, choose online.');
  r := r || pg_temp.chk('B5 online with a distance', pg_temp.plan(pa, ch, ta, e_ch, w4, '{"mode": "online", "contact": "parent"}', '4'), 'ERR: Choose online or in person again.');
  r := r || pg_temp.chk('B6 nothing was kept', pg_temp.money(pa) || ' ' || (select count(*) from sessions where tutor_id = ta) || ' ' || pg_temp.visits(pa), '9000/0 0 0 visits R0, paid 0, back 0');

  -- C. WITHIN THE FREE DISTANCE: booked at once, nothing added
  t := pg_temp.plan(pa, ch, ta, e_ch, w4, visit, '8');
  r := r || pg_temp.chk('C1 8 km: booked, lessons only', coalesce(pg_temp.js(t) ->> 'paid_rand', t) || ' ' || coalesce(pg_temp.js(t) ->> 'travel_rand', '-') || ' ' || pg_temp.money(pa) || ' ' || pg_temp.visits(pa), '1120 0 7880/0 0 visits R0, paid 0, back 0');
  r := r || pg_temp.chk('C2 the plan records the distance', (select distance_km || '/' || travel_per_visit || '/' || travel_rand from lesson_plans where payer_id = pa), '8.0/0/0');

  -- D. A REQUEST WITH TRAVEL
  r := r || pg_temp.chk('D1 an in-person request without a distance is refused', pg_temp.run_as(pa, format('select public.request_custom_plan(%L, %L, %L, ''2C'', %L, %L::timestamptz[], 1120, %L, ''in_person'', ''12 Test Road'')::text', ch, e_ch, ta, public.plan_first_day(), wa, 'zzno_' || replace(gen_random_uuid()::text, '-', ''))),
    'ERR: Say how far it is, in km each way by road (for example 14 or 14.5).');
  t := pg_temp.ask(p2, ch2, ta, e_ch2, wa, 14);
  r := r || pg_temp.chk('D2 credit for the lessons but not the travel: refused with the shortfall, no request', t || ' | ' || (select count(*) from lesson_plan_requests where payer_id = p2), 'ERR: Your credit has R1120. The lessons cost R1120 and the travel R160. Add R160 or more. | 0');
  t := pg_temp.ask(pa, ch, ta, e_ch, wa, 14);
  q := (pg_temp.js(t) ->> 'request_id')::uuid;
  r := r || pg_temp.chk('D3 asked: R40 a visit, R160, nothing booked or charged', coalesce(pg_temp.js(t) ->> 'travel_per_visit', t) || ' ' || coalesce(pg_temp.js(t) ->> 'travel_rand', '-') || ' ' || pg_temp.money(pa), '40 160 7880/0');
  j := pg_temp.js(pg_temp.run_as(ta, 'select public.my_plan_settings()::text')) -> 'requests' -> 0;
  r := r || pg_temp.chk('D4 the tutor sees the distance and the travel before answering', concat_ws(' ', j ->> 'distance_km', j ->> 'travel_per_visit', j ->> 'travel_rand', j ->> 'place'), '14.0 40 160 12 Test Road');
  r := r || pg_temp.chk('D5 not accepted yet: no confirm', (pg_temp.plan(pa, ch, ta, e_ch, wa, visit, '14', q) like '%not waiting for your confirmation%')::text, 'true');
  perform pg_temp.run_as(ta, format('select public.answer_plan_request(%L, true)::text', q));
  r := r || pg_temp.chk('D6 another distance than agreed, or none', concat_ws(' | ', pg_temp.plan(pa, ch, ta, e_ch, wa, visit, '15', q), pg_temp.plan(pa, ch, ta, e_ch, wa, visit, null, q)),
    'ERR: That is not the travel Odette agreed. Cancel the request and ask again. | ERR: Say how far it is, in km each way by road (for example 14 or 14.5).');
  update system_settings set setting_value = '5.5'::jsonb where setting_key = 'travel_rate_rand_per_km';
  r := r || pg_temp.chk('D7 the rate changed after the yes: ask again', pg_temp.plan(pa, ch, ta, e_ch, wa, visit, '14', q), 'ERR: That is not the travel Odette agreed. Cancel the request and ask again.');
  update system_settings set setting_value = '4.95'::jsonb where setting_key = 'travel_rate_rand_per_km';
  base_held := (public.wallet_booking_totals('{"total_rand": 0}'::jsonb) ->> 'held_for_others_rand')::integer;
  t := pg_temp.plan(pa, ch, ta, e_ch, wa, visit, '14', q, v_ref);
  v_plan := (pg_temp.js(t) ->> 'plan_id')::uuid;
  r := r || pg_temp.chk('D8 confirmed: lessons R1120 and travel R160 from credit', coalesce(pg_temp.js(t) ->> 'paid_rand', t) || ' ' || coalesce(pg_temp.js(t) ->> 'travel_rand', '-') || ' ' || pg_temp.money(pa) || ' | ' || pg_temp.visits(pa), '1120 160 6600/0 | 4 visits R160, paid 0, back 0');
  select tutor_payout_amount::integer into v_share from sessions where id = pg_temp.lesson(v_plan, 1);
  r := r || pg_temp.chk('D9 the money waiting for the tutor includes the travel', ((public.wallet_booking_totals('{"total_rand": 0}'::jsonb) ->> 'held_for_others_rand')::integer - base_held)::text, (4 * v_share + 160)::text);
  r := r || pg_temp.chk('D10 the travel lines name no lesson, so lesson sums are untouched', (select count(*) || ' ' || count(session_id) || ' ' || count(request_id) from wallet_ledger where idempotency_key ~ '^travel(hold|charge):' and profile_id = pa), '8 0 0');
  r := r || pg_temp.chk('D11 the tutor''s bell says what is paid', (select (count(*) filter (where body like '%Travel of R160 is paid to you visit by visit.%'))::text from notifications where profile_id = ta and type = 'session_booked'), '1');
  t := pg_temp.plan(pa, ch, ta, e_ch, wa, visit, '14', q, v_ref);
  r := r || pg_temp.chk('D12 a double tap charges nothing more', coalesce(pg_temp.js(t) ->> 'already', t) || ' ' || pg_temp.money(pa) || ' ' || pg_temp.visits(pa), 'true 6600/0 4 visits R160, paid 0, back 0');

  -- E. THE MONEY MOVES WITH THE LESSON
  s1 := pg_temp.lesson(v_plan, 1); s2 := pg_temp.lesson(v_plan, 2); s3 := pg_temp.lesson(v_plan, 3); s4 := pg_temp.lesson(v_plan, 4);
  a0 := pg_temp.avail(ta);
  update sessions set status = 'completed', completed_at = now() where id = s1;
  r := r || pg_temp.chk('E1 completed: the tutor gets the share and R40 travel, no commission on it', (pg_temp.avail(ta) - a0)::text || ' ' || pg_temp.visits(pa), (v_share + 40)::text || ' 4 visits R160, paid 1, back 0');
  r := r || pg_temp.chk('E2 told', (select count(*)::text from notifications where profile_id = ta and title = 'Travel added to your earnings' and body like 'R40 travel for your visit on %'), '1');
  r := r || pg_temp.chk('E3 the family sees lesson and travel together before cancelling', pg_temp.run_as(pa, format('select (select price_rand from public.my_cancel_terms(array[%L]::uuid[]))::text', s2)), '320');
  a0 := pg_temp.avail(pa);
  perform pg_temp.run_as(pa, format('select public.cancel_session(%L, null)::text', s2));
  r := r || pg_temp.chk('E4 cancelled by the family before the day: lesson and travel back', (pg_temp.avail(pa) - a0)::text || ' ' || pg_temp.visits(pa), '320 4 visits R160, paid 1, back 1');
  a0 := pg_temp.avail(pa); a1 := pg_temp.avail(ta);
  perform pg_temp.run_as(ta, format('select public.cancel_session(%L, null)::text', s3));
  r := r || pg_temp.chk('E5 cancelled by the tutor: the same', (pg_temp.avail(pa) - a0)::text || '/' || (pg_temp.avail(ta) - a1)::text || ' ' || pg_temp.visits(pa), '320/0 4 visits R160, paid 1, back 2');
  r := r || pg_temp.chk('E6 told', (select count(*)::text from notifications where profile_id = pa and title = 'Travel is back in your credit'), '2');
  update sessions set scheduled_start = now() + interval '1 minute' where id = s4;
  a0 := pg_temp.avail(pa); a1 := pg_temp.avail(ta);
  t := pg_temp.run_as(pa, format('select public.cancel_session(%L, null, true)::text', s4));
  r := r || pg_temp.chk('E7 cancelled by the family on the day: nothing back, and told the travel goes to the tutor', (pg_temp.avail(pa) - a0)::text || '/' || (pg_temp.avail(ta) - a1)::text || ' ' || (select count(*) from notifications where profile_id = pa and title = 'The travel goes to the tutor' and body like '%R40 travel%') || ' ' || pg_temp.visits(pa), '0/0 1 4 visits R160, paid 1, back 2');
  update late_cancellations set pay_due_at = now() - interval '1 minute' where session_id = s4;
  perform public.late_cancel_pay_due();
  r := r || pg_temp.chk('E8 when the late share is paid, so is the travel', (pg_temp.avail(ta) - a1)::text || ' ' || pg_temp.visits(pa), (v_share + 40)::text || ' 4 visits R160, paid 2, back 2');
  a0 := pg_temp.avail(pa); a1 := pg_temp.avail(ta);
  t := pg_temp.run_as(fm, format('select public.admin_excuse_late_cancel(%L, ''hospitalisation'', ''admission letter seen'', %L)::text', s4, gen_random_uuid()));
  r := r || pg_temp.chk('E9 a serious event proved afterwards: lesson and travel back to the family, both taken back from the tutor', (pg_temp.avail(pa) - a0)::text || '/' || (pg_temp.avail(ta) - a1)::text || ' ' || pg_temp.visits(pa), '320/' || (-(v_share + 40))::text || ' 4 visits R160, paid 2, back 3');
  a0 := pg_temp.avail(pa); a1 := pg_temp.avail(ta);
  perform pg_temp.run_as(fm, format('select public.admin_refund_to_wallet(%L, 100, ''part of the lesson given back'', false, %L)::text', s1, gen_random_uuid()));
  r := r || pg_temp.chk('E10 a part refund of a finished lesson leaves the travel with the tutor', (pg_temp.avail(pa) - a0)::text || '/' || (pg_temp.avail(ta) - a1)::text || ' ' || pg_temp.visits(pa), '100/0 4 visits R160, paid 2, back 3');
  a0 := pg_temp.avail(pa); a1 := pg_temp.avail(ta);
  perform pg_temp.run_as(fm, format('select public.admin_refund_to_wallet(%L, 180, ''the tutor did not come'', true, %L)::text', s1, gen_random_uuid()));
  r := r || pg_temp.chk('E11 the rest given back, so the whole price: travel returns too', (pg_temp.avail(pa) - a0)::text || '/' || (a1 - pg_temp.avail(ta) >= 40)::text || ' ' || pg_temp.visits(pa), '220/true 4 visits R160, paid 2, back 4');
  r := r || pg_temp.chk('E12 no travel posting failed', (select count(*)::text from notifications where type = 'wallet_credit_failed' and created_at = now()), '0');

  -- F. ONCE A VISIT: two children of one parent, one after the other at one place
  -- the finished lessons recalculated the made-up tutor's level from their records: put it back
  update tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C' where id = ta;
  t := pg_temp.ask(pa, ch, ta, e_ch, wb, 20);
  q := (pg_temp.js(t) ->> 'request_id')::uuid;
  perform pg_temp.run_as(ta, format('select public.answer_plan_request(%L, true)::text', q));
  a0 := pg_temp.avail(pa);
  t := pg_temp.plan(pa, ch, ta, e_ch, wb, visit, '20', q);
  sx := pg_temp.lesson((pg_temp.js(t) ->> 'plan_id')::uuid, 1);
  r := r || pg_temp.chk('F1 first child: R99 a visit', coalesce(pg_temp.js(t) ->> 'travel_rand', t) || ' ' || (a0 - pg_temp.avail(pa))::text, '396 1516');
  t := pg_temp.ask(pa, chb, ta, e_chb, wc, 20);
  q := (pg_temp.js(t) ->> 'request_id')::uuid;
  r := r || pg_temp.chk('F2 second child straight after: no travel to agree', coalesce(pg_temp.js(t) ->> 'travel_rand', t), '0');
  perform pg_temp.run_as(ta, format('select public.answer_plan_request(%L, true)::text', q));
  a0 := pg_temp.avail(pa);
  t := pg_temp.plan(pa, chb, ta, e_chb, wc, visit, '20', q);
  sy := pg_temp.lesson((pg_temp.js(t) ->> 'plan_id')::uuid, 1);
  r := r || pg_temp.chk('F3 booked with the lessons only', coalesce(pg_temp.js(t) ->> 'travel_rand', t) || ' ' || (a0 - pg_temp.avail(pa))::text || ' ' || (select count(*) from lesson_travel_lessons l join lesson_travel v on v.id = l.travel_id where v.payer_id = pa and v.amount_rand = 99), '0 1120 8');
  r := r || pg_temp.chk('F4 while the other lesson stays, cancelling one costs no travel either way', pg_temp.run_as(pa, format('select (select price_rand from public.my_cancel_terms(array[%L]::uuid[]))::text', sx)), '280');
  a0 := pg_temp.avail(pa);
  perform pg_temp.run_as(pa, format('select public.cancel_session(%L, null)::text', sx));
  r := r || pg_temp.chk('F5 first cancelled: only the lesson back, the visit still happens', (pg_temp.avail(pa) - a0)::text || ' ' || (select count(*) from lesson_travel where payer_id = pa and amount_rand = 99 and returned_at is not null), '280 0');
  a0 := pg_temp.avail(pa);
  perform pg_temp.run_as(pa, format('select public.cancel_session(%L, null)::text', sy));
  r := r || pg_temp.chk('F6 second cancelled too: the visit''s R99 comes back once', (pg_temp.avail(pa) - a0)::text || ' ' || (select count(*) from lesson_travel where payer_id = pa and amount_rand = 99 and returned_at is not null), '379 1');
  t := pg_temp.ask(pa, chb, ta, e_chb, wd, 20);
  r := r || pg_temp.chk('F7 another day is another visit', coalesce(pg_temp.js(t) ->> 'travel_rand', t), '396');
  r := r || pg_temp.chk('F8 two hours later, or another place, is another visit; 30 minutes after is not', concat_ws(' ',
    public.travel_visit_for(pa, ta, '12 Test Road', wb[2] + interval '3 hours', wb[2] + interval '4 hours') is null,
    public.travel_visit_for(pa, ta, '14 Other Road', wb[2] + interval '1 hour', wb[2] + interval '2 hours') is null,
    public.travel_visit_for(pa, ta, '12  test road.', wc[2] + interval '90 minutes', wc[2] + interval '150 minutes') is null,
    public.travel_visit_for(p2, ta, '12 Test Road', wb[2] + interval '1 hour', wb[2] + interval '2 hours') is null), 't t f t');

  -- G. CHARGING SWITCHED OFF
  delete from system_settings where setting_key = 'travel_rate_rand_per_km';
  j := pg_temp.js(pg_temp.run_as(pa, format('select public.tutor_plan_offer(%L)::text', code_a)));
  t := pg_temp.plan(pa, ch, ta, e_ch, we, visit);
  r := r || pg_temp.chk('G1 no rate: no distance asked, nothing added', coalesce(j ->> 'travel', 'null') || ' ' || coalesce(pg_temp.js(t) ->> 'travel_rand', t), 'null 0');
  r := r || pg_temp.chk('G2 a distance sent anyway is refused, never charged', (pg_temp.plan(pa, chb, ta, e_chb, wd, visit, '20') like 'ERR: Choose online or in person again.%')::text, 'true');

  -- H. RIGHTS
  r := r || pg_temp.chk('H1 signed-out visitors can call none of the new functions', (select count(*) || '/' || count(*) filter (where has_function_privilege('anon', p.oid, 'execute')) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
      and p.proname in ('travel_setting', 'plan_travel_terms', 'travel_per_visit', 'travel_place_key', 'travel_visit_for', 'plan_travel_total', 'plan_travel_problem', 'plan_request_travel', 'charge_plan_travel', 'settle_lesson_travel', 'notify_late_travel', 'lesson_travel_at_stake', 'request_visit_plan', 'set_my_travel_limit')), '14/0');
  r := r || pg_temp.chk('H2 signed-in people can call only the two for them', (select string_agg(p.proname, ',' order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and has_function_privilege('authenticated', p.oid, 'execute')
      and p.proname in ('travel_setting', 'plan_travel_terms', 'travel_per_visit', 'travel_place_key', 'travel_visit_for', 'plan_travel_total', 'plan_travel_problem', 'plan_request_travel', 'charge_plan_travel', 'settle_lesson_travel', 'notify_late_travel', 'lesson_travel_at_stake', 'request_visit_plan', 'set_my_travel_limit')), 'request_visit_plan,set_my_travel_limit');
  r := r || pg_temp.chk('H3 the two tables are closed to the app', concat_ws('/',
      (select bool_or(has_table_privilege(who, tab, priv))::text from unnest(array['anon', 'authenticated']) who, unnest(array['public.lesson_travel', 'public.lesson_travel_lessons']) tab, unnest(array['select', 'insert', 'update', 'delete']) priv),
      (select bool_and(relrowsecurity)::text from pg_class where oid in ('public.lesson_travel'::regclass, 'public.lesson_travel_lessons'::regclass))), 'false/true');
  r := r || pg_temp.chk('H4 nobody calls the charging step by hand', (pg_temp.run_as(pa, format('select public.charge_plan_travel(%L)::text', v_plan)) like 'ERR: permission denied%')::text, 'true');
  raise exception E'REPORT plan_travel\n%', r;
end $$;
