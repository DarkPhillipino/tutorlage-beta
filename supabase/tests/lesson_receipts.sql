-- ROLLED BACK ONLY. Test of migration 20261215100000_lesson_receipts.sql (PM line 128 F5). Run after every earlier file. The last line raises so everything is
-- undone. Never run bare on production. Made-up people only. Every line ends "ok" or "FAIL".
do $$
declare
  r text := ''; z uuid := '00000000-0000-0000-0000-000000000000'; adult text := (current_date - interval '40 years')::date::text; minor text := (current_date - interval '12 years')::date::text;
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); fm uuid := gen_random_uuid(); pa uuid := gen_random_uuid(); pb uuid := gen_random_uuid(); pc uuid := gen_random_uuid(); pp uuid := gen_random_uuid(); pd uuid := gen_random_uuid(); ch uuid := gen_random_uuid(); ux uuid := gen_random_uuid();
  e_a uuid; e_b uuid; e_c uuid; e_d uuid; e_ch uuid; s0 uuid; s1 uuid; s2 uuid; s3 uuid; s4 uuid; s5 uuid; s6 uuid; s7 uuid; s8 uuid; s9 uuid; sb uuid; q uuid;
  suf text := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6)); kfull text; kmost text;
  t text; j jsonb; v_comm int; v_addr1 text := E'12 Sample Street\nHatfield\nPretoria 0083'; v_all text := '';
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
  execute $mk$ create function pg_temp.book(p_payer uuid, p_learner uuid, p_tutor uuid, p_enr uuid, p_days int, p_rand int) returns uuid language sql as $f$
    select (pg_temp.js(pg_temp.run_as(p_payer, format('select public.confirm_page_booking(%L, %L, %L, %L, %L, 1, %L, %s)::text', p_learner, p_enr, p_tutor, '2C', pg_temp.at_sa(p_days, '10:00'),
      'zzrc_' || replace(gen_random_uuid()::text, '-', ''), p_rand))) ->> 'session_id')::uuid $f$ $mk$;
  execute $mk$ create function pg_temp.done(p_s uuid, p_hours int) returns void language sql as $f$
    update public.sessions set scheduled_start = now() - make_interval(hours => p_hours), status = 'completed', completed_at = now() where id = p_s;
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C' where id = (select tutor_id from public.sessions where id = p_s) $f$ $mk$;
  -- the record kept for a lesson: name / address on one line / whether an address was filled in later
  execute $mk$ create function pg_temp.rec(p_s uuid) returns text language sql as $f$
    select coalesce((select concat_ws(' / ', x.tutor_name, coalesce(replace(x.tutor_address, E'\n', ', '), 'no address'), case when x.address_added_at is not null then 'added later' end)
                       from public.lesson_receipts x where x.session_id = p_s), 'none') $f$ $mk$;
  execute $mk$ create function pg_temp.receipt(p_u uuid, p_s uuid) returns jsonb language sql as $f$ select pg_temp.js(pg_temp.run_as(p_u, format('select public.lesson_receipt(%L)::text', p_s))) $f$ $mk$;
  -- price / ours off / tutor's off / paid / how / back to credit / back to card / waiting / fee / fee given up / fee back to tutor / status
  execute $mk$ create function pg_temp.fig(p_j jsonb) returns text language sql as $f$
    select case when p_j is null then 'none' else concat_ws(' ', p_j ->> 'price', p_j ->> 'our_discount', p_j ->> 'tutor_discount', p_j ->> 'paid', p_j ->> 'paid_with', p_j ->> 'refunded_to_credit', p_j ->> 'refunded_to_card',
      p_j ->> 'card_refund_waiting', p_j ->> 'fee', p_j ->> 'fee_given_up', p_j ->> 'fee_returned_to_tutor', p_j ->> 'status') end $f$ $mk$;
  execute $mk$ create function pg_temp.lines(p_u uuid, p_s uuid[]) returns text language sql as $f$
    select pg_temp.run_as(p_u, format('select coalesce(string_agg(concat_ws(''/'', l.tutor_name, trim_scale(l.fee_rand), l.fee_given_up), '' + '' order by l.fee_rand, l.session_id), ''no lines'') from public.my_lesson_receipt_lines(%L::uuid[]) l', p_s)) $f$ $mk$;

  -- people ------------------------------------------------------------------------------------------------------------------------------------------------
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select x.id, z, 'authenticated', 'authenticated', 'receipts.' || x.id || '@example.invalid', jsonb_build_object('role', x.role, 'first_name', x.first, 'surname', 'Zz', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
    from (values (ta, 'tutor', 'Odette'), (tb, 'tutor', 'Bram'), (pa, 'student', 'Ana'), (pb, 'student', 'Ben'), (pc, 'student', 'Cat'), (pp, 'parent', 'Pat'), (pd, 'student', 'Dee'), (ux, 'student', 'Ux')) x(id, role, first);
  update profiles set date_of_birth = adult::date where id in (ta, tb, pa, pb, pc, pp, pd, ux);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (ch, z, 'authenticated', 'authenticated', 'receipts.c.' || ch || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Cy', 'date_of_birth', minor), jsonb_build_object('created_by_guardian', pp, 'relationship', 'mother')),
    (fm, z, 'authenticated', 'authenticated', 'receipts.fm.' || fm || '@example.invalid', jsonb_build_object('first_name', 'Fin', 'surname', 'Manager', 'date_of_birth', adult), '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values (fm, 'Fin', 'Manager', 'receipts.fm.' || fm || '@example.invalid', '', 'finance_manager', true);
  update profiles set created_at = now() - interval '60 days', promo_code_id = null where id in (pa, pb, pc, pp, pd);
  update profiles set full_name = 'Odette Zulu' where id = ta;
  update profiles set full_name = 'Bram Botha' where id = tb;
  update tutor_profiles set is_verified = true, current_tier_id = 2, current_sub_tier_id = '2C', credential_floor_sub_tier_id = null, institution_id = null where id in (ta, tb);
  insert into tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on) select x, 'police_clearance', 'fixture/p-' || x, 'verified', (now() - interval '3 months')::date from unnest(array[ta, tb]) x;
  perform pg_temp.seed_verified_mark(x, 'Zorology') from unnest(array[ta, tb]) x;
  insert into tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status) select x, 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified' from unnest(array[ta, tb]) x;
  insert into tutor_availability (tutor_id, day_of_week, start_time, end_time) select x, d, '06:00'::time, '21:00'::time from unnest(array[ta, tb]) x, generate_series(0, 6) d;
  insert into tutor_public_profile (tutor_id, is_public) select x, true from unnest(array[ta, tb]) x on conflict (tutor_id) do update set is_public = true, withdrawn_at = null;
  delete from policy_acceptances where profile_id in (ta, tb);
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, method) select x, x, 'terms', v, 'signup_checkbox' from unnest(array[ta, tb]) x, unnest(array['2026-11-28', '2026-12-04']) v;
  update system_settings set setting_value = '"2026-11-28"'::jsonb where setting_key = 'current_terms_version';
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, accepted_at, method) select x, x, 'terms', '2026-11-29', now() - interval '1 hour', 'reaccept_prompt' from unnest(array[pa, pb, pc, pp, pd]) x;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pa, 'Zorology', 'Grade 10') returning id into e_a;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pb, 'Zorology', 'Grade 10') returning id into e_b;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pc, 'Zorology', 'Grade 10') returning id into e_c;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pd, 'Zorology', 'Grade 10') returning id into e_d;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch, 'Zorology', 'Grade 10') returning id into e_ch;
  update system_settings set setting_value = 'true'::jsonb where setting_key in ('wallet_payments_enabled', 'tutor_codes_open');
  delete from system_settings where setting_key = 'travel_rate_rand_per_km';
  perform public.wallet_post(x, 'topup', 6000, 0, 'rc-top:' || x, null, 'test top-up') from unnest(array[pa, pb, pc, pp, pd]) x;
  perform public.wallet_post(x, 'topup', 2000, 0, 'rc-t:' || x, null, 'test') from unnest(array[ta, tb]) x;
  update sub_tier_definitions set max_allowed_rate = 280 where id = '2C';
  select round(280 * commission_rate_pct / 100)::int into v_comm from sub_tier_definitions where id = '2C';
  r := r || format(E'(2C: price R280, our fee R%s)\n', v_comm);

  -- A. switched off: nothing asked, recorded or shown --------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('A1 the switch is off as made', (select setting_value::text from system_settings where setting_key = 'lesson_receipts_enabled'), 'false');
  r := r || pg_temp.chk('A2 the Teaching page is told nothing is asked, and saving is refused', concat_ws(' | ', pg_temp.run_as(ta, 'select public.my_receipt_details()::text'),
        pg_temp.run_as(ta, 'select public.set_my_receipt_details(''Odette Zulu'', ''12 Sample Street, Pretoria 0083'')::text')), '{"open": false} | ERR: Receipt details are not being asked for');
  s0 := pg_temp.book(pa, pa, ta, e_a, 3, 280);
  r := r || pg_temp.chk('A3 a lesson booked while off: no record, no line, no receipt', concat_ws(' | ', (s0 is not null)::text, pg_temp.rec(s0), pg_temp.lines(pa, array[s0]), coalesce(pg_temp.receipt(pa, s0)::text, 'null')), 'true | none | no lines | null');

  -- B. switched on -----------------------------------------------------------------------------------------------------------------------------------------
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'lesson_receipts_enabled';
  r := r || pg_temp.chk('B1 a tutor is asked', pg_temp.run_as(ta, 'select concat_ws('' | '', j ->> ''open'', j ->> ''name'' is null, j ->> ''address'' is null, j ->> ''account_name'') from (select public.my_receipt_details() j) y'), 'true | t | t | Odette Zulu');
  r := r || pg_temp.chk('B2 nobody but a tutor', concat_ws(' | ', pg_temp.run_as(pa, 'select public.my_receipt_details()::text'), pg_temp.run_as(pa, 'select public.set_my_receipt_details(''Ana Zz'', ''12 Sample Street, Pretoria 0083'')::text'),
        pg_temp.run_as(null, 'select public.my_receipt_details()::text') like 'ERR%'), '{"open": false} | ERR: Receipt details are not being asked for | t');
  r := r || pg_temp.chk('B3 a name and a full address are required', concat_ws(' | ', pg_temp.run_as(ta, 'select public.set_my_receipt_details('' A '', ''12 Sample Street, Pretoria 0083'')::text'),
        pg_temp.run_as(ta, 'select public.set_my_receipt_details(''Odette Zulu'', ''  short   '')::text'), pg_temp.run_as(ta, format('select public.set_my_receipt_details(%L, %L)::text', 'Odette Zulu', repeat('a', 301))),
        pg_temp.run_as(ta, format('select public.set_my_receipt_details(%L, %L)::text', 'Ode' || chr(7) || 'tte', '12 Sample Street, Pretoria 0083')), (select count(*) from tutor_receipt_details where tutor_id = ta)),
        'ERR: Give your name and surname (up to 120 characters) | ERR: Give your home address in full: street, area, town and postal code (10 to 300 characters) | ERR: Give your home address in full: street, area, town and postal code (10 to 300 characters) | ERR: Give your name and surname (up to 120 characters) | 0');

  s1 := pg_temp.book(pa, pa, ta, e_a, 4, 280);
  r := r || pg_temp.chk('B4 booked before the tutor saved anything: the account name, no address', pg_temp.rec(s1), 'Odette Zulu / no address');
  j := pg_temp.receipt(pa, s1);
  r := r || pg_temp.chk('B5 the payer''s receipt', pg_temp.fig(j), format('280 0 0 280 credit 0 0 false %s false 0 booked', v_comm));
  r := r || pg_temp.chk('B6 with the tutor, the subject, a number and the hours', concat_ws(' | ', j ->> 'tutor_name', j ->> 'subject', j ->> 'hours', (j ->> 'number') ~ '^TL-[0-9A-F]{10}$'), 'Odette Zulu | Zorology | 1 | t');
  r := r || pg_temp.chk('B7 the line, for the payer and for the tutor', concat_ws(' | ', pg_temp.lines(pa, array[s1]), pg_temp.lines(ta, array[s1])), format('Odette Zulu/%s/f | Odette Zulu/%s/f', v_comm, v_comm));
  r := r || pg_temp.chk('B8 the tutor opens the same receipt', pg_temp.fig(pg_temp.receipt(ta, s1)), pg_temp.fig(j));
  r := r || pg_temp.chk('B9 nobody else gets a line or a receipt, signed out is refused', concat_ws(' | ', pg_temp.lines(ux, array[s1]), pg_temp.lines(tb, array[s1]), coalesce(pg_temp.receipt(ux, s1)::text, 'null'), coalesce(pg_temp.receipt(tb, s1)::text, 'null'),
        pg_temp.run_as(null, format('select public.lesson_receipt(%L)::text', s1)) like 'ERR%'), 'no lines | no lines | null | null | t');

  j := pg_temp.js(pg_temp.run_as(ta, format('select public.set_my_receipt_details(%L, %L)::text', '  Odette   N  Zulu ', E'  12  Sample Street \r\n\r\n  Hatfield\r Pretoria 0083  ')));
  r := r || pg_temp.chk('B10 saved, tidied', concat_ws(' | ', j ->> 'name', j ->> 'address'), 'Odette N Zulu | ' || v_addr1);
  r := r || pg_temp.chk('B11 the empty address is filled, the name stays as it was then', pg_temp.rec(s1), 'Odette Zulu / 12 Sample Street, Hatfield, Pretoria 0083 / added later');
  s2 := pg_temp.book(pa, pa, ta, e_a, 5, 280);
  r := r || pg_temp.chk('B12 a new lesson keeps the saved name and address', pg_temp.rec(s2), 'Odette N Zulu / 12 Sample Street, Hatfield, Pretoria 0083');
  t := pg_temp.run_as(ta, 'select public.set_my_receipt_details(''Odette N Zulu'', ''99 New Road, Arcadia, Pretoria 0007'')::text');
  r := r || pg_temp.chk('B13 a move changes no earlier record', concat_ws(' | ', pg_temp.rec(s1), pg_temp.rec(s2)),
        'Odette Zulu / 12 Sample Street, Hatfield, Pretoria 0083 / added later | Odette N Zulu / 12 Sample Street, Hatfield, Pretoria 0083');

  begin update lesson_receipts set tutor_name = 'Other' where session_id = s2; t := 'changed'; exception when others then t := sqlerrm; end;
  r := r || pg_temp.chk('B14 a record cannot be changed', t, 'Receipt records can only be added to');
  begin update lesson_receipts set tutor_address = 'Somewhere else 1234' where session_id = s2; t := 'changed'; exception when others then t := sqlerrm; end;
  r := r || pg_temp.chk('B15 nor a filled address', t, 'Receipt records can only be added to');
  begin delete from lesson_receipts where session_id = s2; t := 'deleted'; exception when others then t := sqlerrm; end;
  r := r || pg_temp.chk('B16 nor deleted on its own', t, 'Receipt records can only be added to');
  begin truncate lesson_receipts; t := 'emptied'; exception when others then t := sqlerrm; end;
  r := r || pg_temp.chk('B17 nor the table emptied', t, 'Receipt records can only be added to');
  r := r || pg_temp.chk('B18 app users cannot read either table or the inner functions', concat_ws(' ', pg_temp.run_as(ta, 'select count(*)::text from public.lesson_receipts') like 'ERR: permission denied%',
        pg_temp.run_as(ta, 'select count(*)::text from public.tutor_receipt_details') like 'ERR: permission denied%', pg_temp.run_as(pa, format('select public.lesson_receipt_data(%L)::text', s1)) like 'ERR: permission denied%',
        pg_temp.run_as(pa, 'select public.lesson_receipts_on()::text') like 'ERR: permission denied%'), 't t t t');
  r := r || pg_temp.chk('B19 the tutor reads back their own details', pg_temp.run_as(ta, 'select concat_ws('' | '', j ->> ''name'', j ->> ''address'') from (select public.my_receipt_details() j) y'), 'Odette N Zulu | 99 New Road, Arcadia, Pretoria 0007');
  s3 := pg_temp.book(pp, ch, ta, e_ch, 6, 280);
  r := r || pg_temp.chk('B20 a parent pays for a child: the parent sees it, the child does not', concat_ws(' | ', pg_temp.lines(pp, array[s3]), pg_temp.lines(ch, array[s3]), coalesce(pg_temp.receipt(ch, s3)::text, 'null'),
        pg_temp.lines(pp, array[s1, s2, s3])), format('Odette N Zulu/%s/f | no lines | null | Odette N Zulu/%s/f', v_comm, v_comm));

  -- a card booking, paid before it is accepted
  insert into session_requests (student_id, enrollment_id, requested_by_profile_id, requested_tutor_id, requested_start, duration_hours, status, payment_status, paystack_reference, min_sub_tier_id, tier_id, charged_amount, currency_code)
  values (pc, e_c, pc, ta, pg_temp.at_sa(7, '10:00'), 1, 'pending', 'paid', 'zzrc_card_' || suf, '2C', 2, 280, 'ZAR') returning id into q;
  begin s4 := (public.claim_session_request(q, ta) ->> 'session_id')::uuid; t := ''; exception when others then t := sqlerrm; end;
  r := r || pg_temp.chk('B21 a card booking keeps the same record and receipt', concat_ws(' | ', t, pg_temp.rec(s4), pg_temp.fig(pg_temp.receipt(pc, s4))),
        ' | Odette N Zulu / 99 New Road, Arcadia, Pretoria 0007 | 280 0 0 280 card 0 0 false 53.2 false 0 booked');   -- card bookings are worked to the cent

  -- C. discounts -------------------------------------------------------------------------------------------------------------------------------------------
  kfull := 'ZZF' || suf; kmost := 'ZZM' || suf;
  t := pg_temp.run_as(ta, format('select public.create_discount_code(%L, 100, 10)::text', kfull));
  t := pg_temp.run_as(ta, format('select public.create_discount_code(%L, 90, 10)::text', kmost));
  t := pg_temp.run_as(pb, format('select public.join_tutor_code(%L, null)::text', kfull));
  s5 := pg_temp.book(pb, pb, ta, e_b, 8, 0);
  r := r || pg_temp.chk('C1 nothing paid but the tutor charged our fee: a receipt', pg_temp.fig(pg_temp.receipt(pb, s5)), format('280 0 280 0 credit 0 0 false %s false 0 booked', v_comm));
  t := pg_temp.run_as(pd, format('select public.join_tutor_code(%L, null)::text', kmost));
  s6 := pg_temp.book(pd, pd, ta, e_d, 9, 28);
  r := r || pg_temp.chk('C2 most of it off by the tutor''s code', pg_temp.fig(pg_temp.receipt(pd, s6)), format('280 0 252 28 credit 0 0 false %s false 0 booked', v_comm));
  -- lessons written straight in: our own discount, whole and part (the figures only)
  insert into sessions (student_id, tutor_id, duration_hours, hourly_rate_charged, platform_commission_pct, gross_amount, tutor_payout_amount, scheduled_start, booked_by_profile_id, currency_code, status, wallet_paid, promo_discount_rand)
  values (pa, ta, 1, 0, 19, 0, 280 - v_comm, pg_temp.at_sa(10, '10:00'), pa, 'ZAR', 'scheduled', true, 280) returning id into s7;
  r := r || pg_temp.chk('C3 nothing paid and no fee charged to the tutor: no receipt, no line (the record is still kept)', concat_ws(' | ', coalesce(pg_temp.receipt(pa, s7)::text, 'null'), pg_temp.lines(pa, array[s7]), pg_temp.rec(s7) <> 'none'), 'null | no lines | t');
  insert into sessions (student_id, tutor_id, duration_hours, hourly_rate_charged, platform_commission_pct, gross_amount, tutor_payout_amount, scheduled_start, booked_by_profile_id, currency_code, status, wallet_paid, promo_discount_rand)
  values (pa, ta, 1, 238, 19, 238, 280 - v_comm, pg_temp.at_sa(11, '10:00'), pa, 'ZAR', 'scheduled', true, 42) returning id into s8;
  r := r || pg_temp.chk('C4 part off by us (no request behind it: the fee is the price less the tutor''s share)', pg_temp.fig(pg_temp.receipt(pa, s8)), format('280 42 0 238 credit 0 0 false %s false 0 booked', v_comm));
  insert into sessions (student_id, tutor_id, duration_hours, hourly_rate_charged, platform_commission_pct, gross_amount, tutor_payout_amount, scheduled_start, booked_by_profile_id, currency_code, status, free_session)
  values (pa, ta, 1, 0, 0, 0, 0, pg_temp.at_sa(12, '10:00'), pa, 'ZAR', 'scheduled', true) returning id into s9;
  r := r || pg_temp.chk('C5 a lesson of the no-charge mode keeps no record', pg_temp.rec(s9), 'none');

  -- D. money going back ------------------------------------------------------------------------------------------------------------------------------------
  t := pg_temp.run_as(pa, format('select public.cancel_session(%L, null)::text', s1));
  r := r || pg_temp.chk('D1 cancelled ahead of the day and refunded: we keep no fee', pg_temp.fig(pg_temp.receipt(pa, s1)), '280 0 0 280 credit 280 0 false 0 true 0 cancelled');
  r := r || pg_temp.chk('D2 and the line says so', pg_temp.lines(pa, array[s1]), 'Odette Zulu/0/t');
  perform pg_temp.done(s2, 3);
  t := pg_temp.run_as(fm, format('select public.admin_refund_to_wallet(%L, 100, %L, false, %L)::text', s2, 'zz problem reported', gen_random_uuid()));
  r := r || pg_temp.chk('D3 a part refund on a finished lesson is its own line', pg_temp.fig(pg_temp.receipt(pa, s2)), format('280 0 0 280 credit 100 0 false %s false 0 completed', v_comm));
  update sessions set scheduled_start = now() + interval '1 minute' where id = s3;
  update session_requests set requested_start = now() + interval '1 minute' where resulting_session_id = s3;
  t := pg_temp.run_as(pp, format('select public.cancel_session(%L, null, true)::text', s3));
  r := r || pg_temp.chk('D4 cancelled on the day, not refunded: the fee stands', concat_ws(' | ', t not like 'ERR%', pg_temp.fig(pg_temp.receipt(pp, s3))), format('t | 280 0 0 280 credit 0 0 false %s false 0 cancelled', v_comm));
  t := pg_temp.run_as(fm, format('select public.admin_excuse_late_cancel(%L, ''death'', ''Proof seen by e-mail'', %L)::text', s3, gen_random_uuid()));
  r := r || pg_temp.chk('D5 excused and refunded later: no fee', concat_ws(' | ', t not like 'ERR%', pg_temp.fig(pg_temp.receipt(pp, s3))), 't | 280 0 0 280 credit 280 0 false 0 true 0 cancelled');
  perform pg_temp.done(s6, 2);
  t := pg_temp.run_as(fm, format('select public.admin_refund_to_wallet(%L, 14, %L, false, %L)::text', s6, 'zz problem reported', gen_random_uuid()));
  j := pg_temp.receipt(pd, s6);
  r := r || pg_temp.chk('D6 the part of our fee given back to the tutor is shown', concat_ws(' ', j ->> 'refunded_to_credit', j ->> 'fee', ((j ->> 'fee_returned_to_tutor')::numeric > 0),
        (j ->> 'fee_returned_to_tutor')::numeric = (select returned_rand from tutor_code_fees f join session_requests y on y.id = f.request_id where y.resulting_session_id = s6)), format('14 %s t t', v_comm));
  update sessions set status = 'cancelled_by_student' where id = s4;
  update session_requests set status = 'cancelled', payment_status = 'refund_pending' where resulting_session_id = s4;
  r := r || pg_temp.chk('D7 a card refund still on its way', pg_temp.fig(pg_temp.receipt(pc, s4)), '280 0 0 280 card 0 280 true 0 true 0 cancelled');
  update session_requests set payment_status = 'refunded' where resulting_session_id = s4;
  r := r || pg_temp.chk('D8 and once it is there', pg_temp.fig(pg_temp.receipt(pc, s4)), '280 0 0 280 card 0 280 false 0 true 0 cancelled');
  select coalesce(string_agg(x.d, ' '), '') into v_all from (select coalesce(public.lesson_receipt_data(l.session_id)::text, '') || coalesce(l.tutor_name, '') as d from lesson_receipts l where l.tutor_id = ta) x;
  r := r || pg_temp.chk('D9 no receipt says "free", shows an address or a VAT number, or calls itself a tax invoice', concat_ws(' ', length(v_all) > 500, v_all ilike '%free%', v_all ilike '%sample street%' or v_all ilike '%new road%' or v_all ilike '%"address"%', v_all ilike '%vat%', v_all ilike '%invoice%'), 't f f f f');

  -- E. switched off again -----------------------------------------------------------------------------------------------------------------------------------
  update system_settings set setting_value = 'false'::jsonb where setting_key = 'lesson_receipts_enabled';
  r := r || pg_temp.chk('E1 off again: nothing shown to the payer or the tutor; finance still reads a receipt', concat_ws(' | ', pg_temp.lines(pa, array[s2]), coalesce(pg_temp.receipt(pa, s2)::text, 'null'), coalesce(pg_temp.receipt(ta, s2)::text, 'null'), pg_temp.receipt(fm, s2) ->> 'paid'),
        'no lines | null | null | 280');
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'lesson_receipts_enabled';

  -- F. a tutor closes their account ------------------------------------------------------------------------------------------------------------------------
  t := pg_temp.run_as(tb, 'select public.set_my_receipt_details(''Bram Botha'', ''7 Leaving Lane, Menlyn, Pretoria 0181'')::text');
  sb := pg_temp.book(pa, pa, tb, e_a, 13, 280);
  perform pg_temp.done(sb, 30);
  t := pg_temp.run_as(tb, 'select public.request_account_closure(''CLOSE'')::text');
  update account_closures set due_at = now() - interval '1 minute' where profile_id = tb;
  j := public.run_account_closures();
  r := r || pg_temp.chk('F1 the account is closed and the saved name and address are gone', concat_ws(' | ', t not like 'ERR%', (select count(*) from account_deletion_records where profile_id = tb), (select count(*) from tutor_receipt_details where tutor_id = tb),
        (select deleted ->> 'receipt_details' from account_deletion_records where profile_id = tb)), 't | 1 | 0 | 1');
  r := r || pg_temp.chk('F2 the lesson record stays with the money records', pg_temp.rec(sb), 'Bram Botha / 7 Leaving Lane, Menlyn, Pretoria 0181');
  r := r || pg_temp.chk('F3 the payer still opens the receipt', pg_temp.receipt(pa, sb) ->> 'tutor_name', 'Bram Botha');

  -- G. seven years on --------------------------------------------------------------------------------------------------------------------------------------
  update sessions set scheduled_start = now() - interval '10 years', completed_at = now() - interval '10 years', created_at = now() - interval '10 years' where id = sb;
  delete from session_requests where resulting_session_id = sb;
  begin j := public.retention_run_money_records(); t := ''; exception when others then t := sqlerrm; end;
  r := r || pg_temp.chk('G1 the money-records job runs with the new link and takes the record with its lesson', concat_ws(' | ', t, (j -> 'deleted' ->> 'lesson_receipts')::int >= 1, (select count(*) from sessions where id = sb), pg_temp.rec(sb), pg_temp.rec(s2) <> 'none'),
        ' | t | 0 | none | t');
  begin j := public.retention_run_money_records(); t := ''; exception when others then t := sqlerrm; end;
  r := r || pg_temp.chk('G2 with no receipt among what is due, the job''s answer is as before', concat_ws(' | ', t, j -> 'deleted' ? 'lesson_receipts'), ' | f');

  -- H. closed doors ----------------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('H1 signed-out people run none of it', (select string_agg(has_function_privilege('anon', f, 'execute')::int::text, '') from unnest(array['public.my_receipt_details()', 'public.set_my_receipt_details(text,text)',
        'public.my_lesson_receipt_lines(uuid[])', 'public.lesson_receipt(uuid)', 'public.lesson_receipt_data(uuid)', 'public.lesson_receipts_on()']) f), '000000');
  r := r || pg_temp.chk('H2 both tables guarded by row security with no rules', (select concat_ws(' ', count(*) filter (where c.relrowsecurity), (select count(*) from pg_policy p where p.polrelid in ('public.lesson_receipts'::regclass, 'public.tutor_receipt_details'::regclass)))
        from pg_class c where c.oid in ('public.lesson_receipts'::regclass, 'public.tutor_receipt_details'::regclass)), '2 0');

  exception when others then
    r := r || 'UNEXPECTED: FAIL ' || sqlstate || ' ' || sqlerrm || E'\n';
  end;
  select count(*) into nfail from regexp_matches(r, ': FAIL|FAIL ', 'g');
  select count(*) into nlines from regexp_matches(r, E': (ok|FAIL)', 'g');
  raise exception E'LESSON RECEIPTS TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
