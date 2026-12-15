-- ROLLED BACK ONLY. Test of migration 20261210100000_tutor_discount_codes.sql (PM lines 123 and 124). The last line raises so everything is undone.
-- Never run bare on production. Made-up people only. Every line ends "ok" or "FAIL".
do $$
declare
  r text := ''; z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '40 years')::date::text; minor text := (current_date - interval '12 years')::date::text;
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); tn uuid := gen_random_uuid(); fm uuid := gen_random_uuid(); sa uuid := gen_random_uuid();
  pa uuid := gen_random_uuid(); ch uuid := gen_random_uuid(); ln uuid := gen_random_uuid(); op uuid := gen_random_uuid(); old_f uuid := gen_random_uuid(); cf uuid := gen_random_uuid();
  pl uuid := gen_random_uuid(); ch3 uuid := gen_random_uuid(); late_f uuid := gen_random_uuid(); x1 uuid := gen_random_uuid(); x2 uuid := gen_random_uuid(); nw uuid;
  e_ch uuid; e_ln uuid; e_op uuid; e_old uuid; e_cf uuid; e_ch3 uuid; e_late uuid;
  acode text; bcode text; suf text := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6)); k1 text; k2 text; k3 text; kb text;
  t text; j jsonb; s uuid; s2 uuid; q uuid; id1 uuid; v_price int := 280; v_pct numeric; v_comm int; v_full int; v_off15 int; v_pay15 int; v_get15 int; n int; w4 timestamptz[];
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
  create function pg_temp.book(p_payer uuid, p_learner uuid, p_tutor uuid, p_enr uuid, p_start timestamptz, p_rand integer) returns text language plpgsql as $f$
    begin
      return pg_temp.run_as(p_payer, format('select public.confirm_page_booking(%L, %L, %L, %L, %L, 1, %L, %s)::text', p_learner, p_enr, p_tutor, '2C', p_start,
        'zzdisc_' || replace(gen_random_uuid()::text, '-', ''), p_rand));
    end $f$;
  create function pg_temp.join_(p_u uuid, p_code text, p_tutor uuid default null) returns text language plpgsql as $f$
    declare j jsonb := pg_temp.js(pg_temp.run_as(p_u, format('select public.join_tutor_code(%L, %L)::text', p_code, p_tutor)));
    begin return concat_ws('/', j ->> 'joined', j ->> 'reason', j ->> 'percent', j ->> 'lessons', j ->> 'already'); end $f$;
  create function pg_temp.quote(p_u uuid, p_tutor uuid, p_rand int default 280) returns text language plpgsql as $f$
    declare j jsonb := pg_temp.js(pg_temp.run_as(p_u, format('select public.my_lesson_discount(%L, %s)::text', p_tutor, p_rand)));
    begin return case when j ->> 'applies' = 'true' then concat_ws('/', j ->> 'source', j ->> 'percent', j ->> 'discount_rand', j ->> 'pay_rand', j ->> 'lesson_number', j ->> 'lessons') else 'none' end; end $f$;
  -- a lesson's money: paid by the family / to the tutor / kept by us / the tutor's own discount
  create function pg_temp.money(p_s uuid) returns text language sql as $f$
    select concat_ws('/', gross_amount::int, tutor_payout_amount::int, (gross_amount - tutor_payout_amount)::int, promo_discount_rand, tutor_discount_rand) from public.sessions where id = p_s $f$;
  create function pg_temp.uses(p_family uuid) returns text language sql as $f$
    select count(*) filter (where u.returned_at is null) || ' used, ' || count(*) filter (where u.returned_at is not null) || ' returned'
      from public.tutor_discount_uses u join public.tutor_discount_joins j on j.id = u.join_id where j.family_id = p_family $f$;

  -- people -------------------------------------------------------------------------------------------------------------------------------------------------
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select x.id, z, 'authenticated', 'authenticated', 'disc.' || x.id || '@example.invalid', jsonb_build_object('role', x.role, 'first_name', x.first, 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
    from (values (ta, 'tutor', 'Odette'), (tb, 'tutor', 'Bo'), (tn, 'tutor', 'Zzquill' || suf), (pa, 'parent', 'Pat'), (ln, 'student', 'Nia'), (op, 'student', 'Opal'), (old_f, 'student', 'Olive'), (cf, 'student', 'Cody'), (pl, 'parent', 'Rae'),
                 (x1, 'student', 'Xan'), (x2, 'student', 'Xia')) x(id, role, first);
  update profiles set date_of_birth = adult::date where id in (ta, tb, tn, pa, ln, op, old_f, cf, pl, x1, x2);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (ch, z, 'authenticated', 'authenticated', 'disc.c.' || ch || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Cy', 'date_of_birth', minor), jsonb_build_object('created_by_guardian', pa, 'relationship', 'mother')),
    (ch3, z, 'authenticated', 'authenticated', 'disc.e.' || ch3 || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Ed', 'date_of_birth', minor), jsonb_build_object('created_by_guardian', pl, 'relationship', 'mother')),
    (fm, z, 'authenticated', 'authenticated', 'disc.fm.' || fm || '@example.invalid', jsonb_build_object('first_name', 'Fin', 'surname', 'Manager', 'date_of_birth', adult), '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values (fm, 'Fin', 'Manager', 'disc.fm.' || fm || '@example.invalid', '', 'finance_manager', true);
  update profiles set created_at = now() - interval '60 days', promo_code_id = null where id in (pa, ln, op, old_f, cf, pl, x1, x2);
  update tutor_profiles set is_verified = true, current_tier_id = 2, current_sub_tier_id = '2C', credential_floor_sub_tier_id = null, institution_id = null where id in (ta, tb);
  insert into tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on)
    select x, 'police_clearance', 'fixture/p-' || x, 'verified', (now() - interval '3 months')::date from unnest(array[ta, tb]) x;
  perform pg_temp.seed_verified_mark(x, 'Zorology') from unnest(array[ta, tb]) x;
  insert into tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status)
    select x, 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified' from unnest(array[ta, tb]) x;
  insert into tutor_availability (tutor_id, day_of_week, start_time, end_time) select x, d, '07:00'::time, '20:00'::time from generate_series(0, 6) d, unnest(array[ta, tb]) x;
  insert into tutor_public_profile (tutor_id, is_public) select x, true from unnest(array[ta, tb]) x on conflict (tutor_id) do update set is_public = true, withdrawn_at = null;
  insert into promo_codes (code, label, percent_off, uses_per_account, active, owner_tutor_id)
    select 'ZZDC' || substr(replace(x::text, '-', ''), 1, 8), 'zz test', 15, 3, true, x from unnest(array[ta, tb]) x where not exists (select 1 from promo_codes c where c.owner_tutor_id = x);
  update promo_codes set active = true, percent_off = 15, uses_per_account = 3, valid_from = now() - interval '1 day', valid_until = null, max_families = null where owner_tutor_id in (ta, tb);
  select code into acode from promo_codes where owner_tutor_id = ta limit 1;
  select code into bcode from promo_codes where owner_tutor_id = tb limit 1;
  delete from policy_acceptances where profile_id in (ta, tb);
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, method) select x, x, 'terms', '2026-11-28', 'signup_checkbox' from unnest(array[ta, tb]) x;
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, method) select x, x, 'terms', '2026-12-04', 'reaccept_prompt' from unnest(array[ta, tb]) x;  -- needed to make a code (20261210160000)
  update system_settings set setting_value = '"2026-11-28"'::jsonb where setting_key = 'current_terms_version';
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch, 'Zorology', 'Grade 10') returning id into e_ch;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ln, 'Zorology', 'Grade 10') returning id into e_ln;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (op, 'Zorology', 'Grade 10') returning id into e_op;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (old_f, 'Zorology', 'Grade 10') returning id into e_old;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (cf, 'Zorology', 'Grade 10') returning id into e_cf;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch3, 'Zorology', 'Grade 10') returning id into e_ch3;
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'wallet_payments_enabled';
  delete from system_settings where setting_key = 'travel_rate_rand_per_km';
  perform public.wallet_post(x, 'topup', 9000, 0, 'disc-top:' || x, null, 'test top-up') from unnest(array[pa, ln, op, old_f, cf, pl, x1, x2]) x;
  select commission_rate_pct into v_pct from sub_tier_definitions where id = '2C';
  update sub_tier_definitions set max_allowed_rate = v_price where id = '2C';
  v_comm := round(v_price * v_pct / 100)::int; v_full := v_price - v_comm; v_off15 := v_price - public.promo_paid_rand(v_price, 15); v_pay15 := v_price - v_off15; v_get15 := v_full - v_off15;
  r := r || format(E'(2C: price R%s, commission %s%% = R%s, tutor share R%s; 15%% off = R%s)\n', v_price, trim_scale(v_pct), v_comm, v_full, v_off15);
  k1 := 'ZZA' || suf; k2 := 'ZZB' || suf; k3 := 'ZZC' || suf; kb := 'ZZBO' || suf;

  -- A. the page address --------------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('A1 every tutor with a code has the same word as page address', (select count(*)::text from promo_codes c where c.owner_tutor_id is not null and not exists (select 1 from tutor_page_addresses a where a.tutor_id = c.owner_tutor_id)), '0');
  r := r || pg_temp.chk('A2 the test tutor''s page is found by the address', concat_ws('/', public.public_tutor_page(acode) ->> 'code' = acode, public.public_tutor_page(lower(acode)) is not null, pg_temp.run_as(pa, format('select public.tutor_booking_page(%L) ->> ''tutor_id''', acode)) = ta::text), 't/t/t');

  -- B. switched off ----------------------------------------------------------------------------------------------------------------------------------------
  -- this suite runs with the limits of line 124 set again (they are settings); what changes above them is proven by tutor_codes_no_cap.sql
  update system_settings set setting_value = '[5, 10, 15, 20]'::jsonb where setting_key = 'tutor_code_percents';
  update system_settings set setting_value = '20'::jsonb where setting_key = 'tutor_code_max_percent';
  update system_settings set setting_value = '3'::jsonb where setting_key = 'tutor_code_max_lessons';
  update system_settings set setting_value = 'false'::jsonb where setting_key = 'tutor_codes_open';  -- as delivered; release 3 opens it with its own file
  r := r || pg_temp.chk('B1 off as delivered', public.tutor_codes_open()::text || ' ' || coalesce(pg_temp.js(pg_temp.run_as(ta, 'select public.my_discount_codes()::text')) ->> 'open', 'null'), 'false false');
  r := r || pg_temp.chk('B2 no code can be made while off', pg_temp.run_as(ta, format('select public.create_discount_code(%L, 15, 2)::text', k1)), 'ERR: Tutor codes are not open.');
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'tutor_codes_open';

  -- C. the tutor sees what they receive, and makes codes ------------------------------------------------------------------------------------------------------
  j := pg_temp.js(pg_temp.run_as(ta, 'select public.my_discount_codes()::text'));
  r := r || pg_temp.chk('C1 sizes and limits come from settings', concat_ws(' ', j ->> 'percents', j ->> 'max_lessons', j ->> 'join_days', j ->> 'use_days', j ->> 'max_open', j ->> 'price_rand', j ->> 'share_rand'),
        concat_ws(' ', '[5, 10, 15, 20]', '3', '90', '90', '3', v_price, v_full));
  r := r || pg_temp.chk('C2 "you receive" for 15%: the family pays less by exactly what the tutor receives less', (select concat_ws('/', p ->> 'family_pays', p ->> 'discount_rand', p ->> 'you_receive') from jsonb_array_elements(j -> 'preview') p where p ->> 'percent' = '15'),
        concat_ws('/', v_pay15, v_off15, v_get15));
  r := r || pg_temp.chk('C3 no code until the tutor makes one', jsonb_array_length(j -> 'codes')::text, '0');
  r := r || pg_temp.chk('C4 a size not offered, too many lessons, a bad word: refused',
        concat_ws(' | ', pg_temp.run_as(ta, format('select public.create_discount_code(%L, 25, 2)::text', k1)), pg_temp.run_as(ta, format('select public.create_discount_code(%L, 15, 4)::text', k1)),
                  pg_temp.run_as(ta, 'select public.create_discount_code(''a b'', 15, 2)::text')),
        'ERR: Choose a discount from 1 to 20 percent. | ERR: Choose 1 to 3 lessons. | ERR: A code is 3 to 32 letters or numbers, with no spaces.');
  r := r || pg_temp.chk('C5 never a page address or another code', concat_ws(' | ', pg_temp.run_as(ta, format('select public.create_discount_code(%L, 15, 2)::text', lower(bcode))),
        pg_temp.run_as(ta, format('select public.create_discount_code(%L, 15, 2)::text', acode))), 'ERR: That code is taken. Choose another. | ERR: That code is taken. Choose another.');
  j := pg_temp.js(pg_temp.run_as(ta, format('select public.create_discount_code(%L, 15, 2)::text', lower(k1))));
  r := r || pg_temp.chk('C6 made: upper case, open, joining closes in 90 days', (select concat_ws('/', c ->> 'code' = k1, c ->> 'percent', c ->> 'lessons', c ->> 'state', ((c ->> 'join_until')::timestamptz between now() + interval '89 days' and now() + interval '91 days')::text) from jsonb_array_elements(j -> 'codes') c), 't/15/2/open/true');
  r := r || pg_temp.chk('C7 the same word again, by either tutor: taken', concat_ws(' | ', pg_temp.run_as(ta, format('select public.create_discount_code(%L, 5, 1)::text', k1)), pg_temp.run_as(tb, format('select public.create_discount_code(%L, 5, 1)::text', k1))),
        'ERR: That code is taken. Choose another. | ERR: That code is taken. Choose another.');
  begin
    insert into promo_codes (code, label, percent_off, uses_per_account, active) values (k1, 'zz clash', 10, 1, true);
    t := 'made';
  exception when unique_violation then t := 'refused'; end;
  r := r || pg_temp.chk('C8 and the company cannot make a code that is a tutor''s code', t, 'refused');
  t := pg_temp.run_as(ta, format('select public.create_discount_code(%L, 5, 1)::text', k2)); t := pg_temp.run_as(ta, format('select public.create_discount_code(%L, 20, 3)::text', k3));
  r := r || pg_temp.chk('C9 at most 3 open codes', pg_temp.run_as(ta, format('select public.create_discount_code(%L, 10, 1)::text', 'ZZD' || suf)), 'ERR: You can have 3 open codes at a time. Switch one off first.');
  select id into id1 from tutor_discount_codes where code = k2;
  r := r || pg_temp.chk('C10 only the owner changes a code', pg_temp.run_as(tb, format('select public.change_discount_code(%L, ''off'')::text', id1)), 'ERR: That code is not yours, or does not exist.');
  t := pg_temp.run_as(ta, format('select public.change_discount_code(%L, ''off'')::text', id1));
  r := r || pg_temp.chk('C11 switched off', (select x ->> 'state' from jsonb_array_elements(pg_temp.js(t) -> 'codes') x where x ->> 'code' = k2), 'off');
  r := r || pg_temp.chk('C12 a family or a visitor makes no code', concat_ws(' | ', pg_temp.run_as(pa, format('select public.create_discount_code(%L, 5, 1)::text', 'ZZE' || suf)), left(pg_temp.run_as(null, format('select public.create_discount_code(%L, 5, 1)::text', 'ZZE' || suf)), 22)),
        'ERR: Only a tutor can make a code. | ERR: permission denied');

  r := r || pg_temp.chk('C13 the booking page offers the code box only where a code is open', concat_ws('/', pg_temp.run_as(pa, format('select public.tutor_booking_page(%L) ->> ''own_codes''', acode)), pg_temp.run_as(pa, format('select public.tutor_booking_page(%L) ->> ''own_codes''', bcode))), 'true/false');

  -- D. who may join ----------------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('D1 an unknown word', pg_temp.join_(pa, 'ZZNOPE' || suf), 'false/invalid');
  r := r || pg_temp.chk('D2 another tutor''s code on this tutor''s page', pg_temp.join_(pa, k1, tb), 'false/other_tutor');
  r := r || pg_temp.chk('D3 a switched-off code', pg_temp.join_(pa, k2, ta), 'false/closed');
  r := r || pg_temp.chk('D4 a tutor cannot join', pg_temp.join_(tb, k1), 'false/not_eligible');
  t := pg_temp.book(old_f, old_f, ta, e_old, pg_temp.at_sa(6, '08:00'), 280);
  r := r || pg_temp.chk('D5 a family that already has a lesson with this tutor is not new', pg_temp.join_(old_f, k1, ta), 'false/not_new');
  select id into s from sessions where booked_by_profile_id = old_f;
  t := pg_temp.run_as(ta, format('select public.cancel_session(%L, null)::text', s));
  r := r || pg_temp.chk('D6 a lesson that was cancelled does not count', pg_temp.join_(old_f, k1, ta), 'true/15/2/false');
  update profiles set promo_code_id = (select id from promo_codes where owner_tutor_id = tb limit 1) where id = cf;
  r := r || pg_temp.chk('D7 a family with a Tutorlage discount waiting keeps that one', pg_temp.join_(cf, k1, ta) || ' ' || pg_temp.quote(cf, ta), 'false/has_discount tutorlage/15/' || v_off15 || '/' || v_pay15 || '/1/3');
  r := r || pg_temp.chk('D8 a new family joins and is told the terms', pg_temp.join_(pa, ' ' || lower(k1) || ' ', ta), 'true/15/2/false');
  r := r || pg_temp.chk('D9 joining again changes nothing; a second code of the same tutor is not added', pg_temp.join_(pa, k1) || ' ' || pg_temp.join_(pa, k3), 'true/15/2/true true/15/2/true');
  r := r || pg_temp.chk('D10 the price shown: this tutor only', pg_temp.quote(pa, ta) || ' ' || pg_temp.quote(pa, tb), 'tutor/15/' || v_off15 || '/' || v_pay15 || '/1/2 none');
  r := r || pg_temp.chk('D11 no Tutorlage code is added on top', (pg_temp.js(pg_temp.run_as(pa, format('select public.attach_my_promo_code(%L)::text', bcode))) ->> 'attached') || ' ' || coalesce((select promo_code_id::text from profiles where id = pa), 'none'), 'false none');
  r := r || pg_temp.chk('D12 the sign-up box says where a tutor''s code goes', concat_ws('/', pg_temp.js(pg_temp.run_as(null, format('select public.check_promo_code(%L)::text', k1))) ->> 'valid', pg_temp.js(pg_temp.run_as(null, format('select public.check_promo_code(%L)::text', k1))) ->> 'tutor_code'), 'false/true');

  -- E. the money -------------------------------------------------------------------------------------------------------------------------------------------
  t := pg_temp.book(pa, ch, ta, e_ch, pg_temp.at_sa(3, '10:00'), 280);
  r := r || pg_temp.chk('E1 the full price is no longer what the family is asked to confirm', (t like '%price has changed%')::text || ' ' || pg_temp.uses(pa), 'true 0 used, 0 returned');
  t := pg_temp.book(pa, ch, ta, e_ch, pg_temp.at_sa(3, '10:00'), v_pay15);
  s := (pg_temp.js(t) ->> 'session_id')::uuid;
  r := r || pg_temp.chk('E2 booked: family pays less, the tutor''s share pays it, we keep the same', coalesce(pg_temp.money(s), t), concat_ws('/', v_pay15, v_get15, v_comm, v_off15, v_off15));
  r := r || pg_temp.chk('E3 the request records our commission on the list price', (select commission_amount::int || '/' || wallet_hold_rand || '/' || tutor_discount_rand from session_requests where resulting_session_id = s), concat_ws('/', v_comm, v_pay15, v_off15));
  r := r || pg_temp.chk('E4 one use, linked to the lesson', pg_temp.uses(pa) || ' ' || (select count(*)::text from tutor_discount_uses where session_id = s), '1 used, 0 returned 1');
  t := pg_temp.book(pa, ch, tb, e_ch, pg_temp.at_sa(4, '10:00'), 280);
  s2 := (pg_temp.js(t) ->> 'session_id')::uuid;
  r := r || pg_temp.chk('E5 another tutor''s lesson: full price, that tutor loses nothing', coalesce(pg_temp.money(s2), t), concat_ws('/', v_price, v_full, v_comm, 0, 0));
  -- an open request: the tutor is unknown when the money is held
  t := pg_temp.run_as(pa, format('insert into public.session_requests (student_id, requested_by_profile_id, enrollment_id, requested_start, duration_hours, paystack_reference, min_sub_tier_id) values (%L, %L, %L, %L, 1, %L, ''2C'') returning id::text', ch, pa, e_ch, pg_temp.at_sa(5, '10:00'), 'zzopen_' || suf));
  q := t::uuid;
  j := pg_temp.js(pg_temp.run_as(pa, format('select public.send_request_wallet(%L)::text', q)));
  r := r || pg_temp.chk('E6 an open request is held at the full price', concat_ws('/', j ->> 'held_rand', j ->> 'discount_rand', (select tutor_discount_rand from session_requests where id = q)), concat_ws('/', v_price, 0, 0));
  update session_requests set status = 'cancelled' where id = q;
  -- a request addressed to the tutor
  t := pg_temp.run_as(pa, format('insert into public.session_requests (student_id, requested_by_profile_id, requested_tutor_id, enrollment_id, requested_start, duration_hours, paystack_reference, min_sub_tier_id, tutor_discount_rand) values (%L, %L, %L, %L, %L, 1, %L, ''2C'', 999) returning id::text', ch, pa, ta, e_ch, pg_temp.at_sa(7, '10:00'), 'zzaddr_' || suf));
  q := t::uuid;
  r := r || pg_temp.chk('E7 a browser cannot set the discount itself', coalesce((select tutor_discount_rand::text from session_requests where id = q), t), '0');
  j := pg_temp.js(pg_temp.run_as(pa, format('select public.send_request_wallet(%L)::text', q)));
  r := r || pg_temp.chk('E8 a request to the tutor is held at the discounted price (lesson 2 of 2)', concat_ws('/', j ->> 'held_rand', j ->> 'discount_rand') || ' ' || pg_temp.uses(pa), concat_ws('/', v_pay15, v_off15) || ' 2 used, 0 returned');
  r := r || pg_temp.chk('E9 the tutor sees which waiting request carries their discount; the other tutor sees none', pg_temp.run_as(ta, 'select string_agg(request_id::text || '':'' || discount_rand, '','') from public.my_request_discounts()') || ' ' || pg_temp.run_as(tb, 'select count(*)::text from public.my_request_discounts()'), q || ':' || v_off15 || ' 0');
  begin
    perform public.claim_session_request(q, tb); t := 'claimed';
  exception when others then t := 'refused'; end;
  r := r || pg_temp.chk('E10 only that tutor can accept it', t, 'refused');
  j := public.claim_session_request(q, ta); s2 := (j ->> 'session_id')::uuid;
  r := r || pg_temp.chk('E11 accepted: same split', pg_temp.money(s2), concat_ws('/', v_pay15, v_get15, v_comm, v_off15, v_off15));
  r := r || pg_temp.chk('E12 both lessons used: the next is full price', pg_temp.quote(pa, ta), 'none');
  t := pg_temp.run_as(ta, format('select public.cancel_session(%L, null)::text', s2));
  r := r || pg_temp.chk('E13 a refunded lesson gives the use back', pg_temp.uses(pa) || ' ' || pg_temp.quote(pa, ta), '1 used, 1 returned tutor/15/' || v_off15 || '/' || v_pay15 || '/2/2');
  update sessions set scheduled_start = now() - interval '3 hours', status = 'completed', completed_at = now() where id = s;
  r := r || pg_temp.chk('E14 completed: the tutor is credited the discounted share', coalesce((select sum(l.available_delta)::int::text from wallet_ledger l where l.idempotency_key = 'credit:' || s), 'no credit'), v_get15::text);
  r := r || pg_temp.chk('E15 and no credit failure was raised', (select count(*)::text from notifications where type = 'wallet_credit_failed' and body like '%' || s || '%'), '0');
  update tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C' where id = ta;  -- a finished lesson re-works the level; the test tutor stays at 2C
  -- a tutor's request that expires
  t := pg_temp.run_as(pa, format('insert into public.session_requests (student_id, requested_by_profile_id, requested_tutor_id, enrollment_id, requested_start, duration_hours, paystack_reference, min_sub_tier_id) values (%L, %L, %L, %L, %L, 1, %L, ''2C'') returning id::text', ch, pa, ta, e_ch, pg_temp.at_sa(8, '10:00'), 'zzexp_' || suf));
  q := t::uuid; t := pg_temp.run_as(pa, format('select public.send_request_wallet(%L)::text', q));
  update session_requests set status = 'expired' where id = q;
  r := r || pg_temp.chk('E16 an unanswered request gives the use back too', pg_temp.uses(pa), '1 used, 2 returned');

  -- F. time limits and switching off ----------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('F1 joining', pg_temp.join_(ln, k1, ta), 'true/15/2/false');
  select id into id1 from tutor_discount_codes where code = k1;
  t := pg_temp.run_as(ta, format('select public.change_discount_code(%L, ''off'')::text', id1));
  r := r || pg_temp.chk('F2 switching off stops new families only', pg_temp.join_(x1, k1) || ' ' || pg_temp.quote(ln, ta), 'false/closed tutor/15/' || v_off15 || '/' || v_pay15 || '/1/2');
  update tutor_discount_joins set use_until = now() + interval '2 days' where family_id = ln;
  t := pg_temp.book(ln, ln, ta, e_ln, pg_temp.at_sa(4, '12:00'), 280);
  s2 := (pg_temp.js(t) ->> 'session_id')::uuid;
  r := r || pg_temp.chk('F3 a lesson after the family''s last day is full price', coalesce(pg_temp.money(s2), t), concat_ws('/', v_price, v_full, v_comm, 0, 0));
  update tutor_discount_joins set use_until = now() - interval '1 minute' where family_id = ln;
  r := r || pg_temp.chk('F4 after that day nothing is shown', pg_temp.quote(ln, ta), 'none');
  t := pg_temp.run_as(ta, format('select public.change_discount_code(%L, ''renew'')::text', id1));
  r := r || pg_temp.chk('F5 renew: open again for 90 days', (select concat_ws('/', c.active, c.join_until > now() + interval '89 days') from tutor_discount_codes c where c.id = id1) || ' ' || pg_temp.join_(x1, k1), 't/t true/15/2/false');
  update tutor_discount_codes set join_until = now() - interval '1 minute' where id = id1;
  r := r || pg_temp.chk('F6 past the joining date: closed', pg_temp.join_(x2, k1) || ' ' || (select c ->> 'state' from jsonb_array_elements(pg_temp.js(pg_temp.run_as(ta, 'select public.my_discount_codes()::text')) -> 'codes') c where c ->> 'code' = k1), 'false/closed closed');
  update system_settings set setting_value = '10'::jsonb where setting_key = 'tutor_code_max_percent';
  j := pg_temp.js(pg_temp.run_as(ta, 'select public.my_discount_codes()::text'));
  r := r || pg_temp.chk('F7 a lower cap: fewer sizes, larger codes closed to new families, joined families keep theirs',
        concat_ws(' ', j ->> 'percents', (select c ->> 'state' from jsonb_array_elements(j -> 'codes') c where c ->> 'code' = k3), pg_temp.join_(x2, k3), pg_temp.quote(x1, ta)),
        '[5, 10] closed false/closed tutor/15/' || v_off15 || '/' || v_pay15 || '/1/2');
  update system_settings set setting_value = '20'::jsonb where setting_key = 'tutor_code_max_percent';
  j := (select c from jsonb_array_elements(pg_temp.js(pg_temp.run_as(ta, 'select public.my_discount_codes()::text')) -> 'codes') c where c ->> 'code' = k1);
  r := r || pg_temp.chk('F8 the tutor''s list: families, lessons used, what it cost', concat_ws('/', j ->> 'families', j ->> 'lessons_used', j ->> 'discount_rand'), '4/1/' || v_off15);

  -- G. same-day cancellation ------------------------------------------------------------------------------------------------------------------------------------
  update tutor_discount_codes set join_until = now() + interval '30 days' where id = id1;
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, accepted_at, method) values (x2, x2, 'terms', '2026-11-29', now() - interval '1 hour', 'reaccept_prompt');
  t := pg_temp.join_(x2, k1);
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (x2, 'Zorology', 'Grade 10') returning id into e_late;
  t := pg_temp.book(x2, x2, ta, e_late, pg_temp.at_sa(9, '10:00'), v_pay15); s := (pg_temp.js(t) ->> 'session_id')::uuid;
  update sessions set scheduled_start = now() + interval '2 hours' where id = s;
  t := pg_temp.run_as(x2, format('select (select 1 from (select public.cancel_session(%L, null, true)) y)::text', s));
  r := r || pg_temp.chk('G1 cancelled on the day: the use is spent, the tutor''s share is the discounted one', pg_temp.uses(x2) || ' ' || coalesce((select trim_scale(price_rand) || '/' || trim_scale(tutor_share_rand) from late_cancellations where session_id = s), t),
        '1 used, 0 returned ' || v_pay15 || '/' || v_get15);
  update late_cancellations set pay_due_at = now() - interval '1 minute' where session_id = s;
  n := public.late_cancel_pay_due();
  r := r || pg_temp.chk('G2 and is paid', coalesce((select sum(l.available_delta)::int::text from wallet_ledger l where l.idempotency_key = 'credit:' || s), 'no credit'), v_get15::text);
  t := pg_temp.book(x2, x2, ta, e_late, pg_temp.at_sa(10, '10:00'), v_pay15); s := (pg_temp.js(t) ->> 'session_id')::uuid;
  update sessions set scheduled_start = now() + interval '2 hours' where id = s;
  t := pg_temp.run_as(x2, format('select (select 1 from (select public.cancel_session(%L, null, true)) y)::text', s));
  t := pg_temp.run_as(fm, format('select public.admin_excuse_late_cancel(%L, ''hospitalisation'', ''Proof seen by e-mail'', %L)::text', s, gen_random_uuid()));
  r := r || pg_temp.chk('G3 refunded after all: the use comes back', pg_temp.uses(x2), '1 used, 1 returned');

  -- H. monthly plan: the discounted lessons first, then full price -----------------------------------------------------------------------------------------
  t := pg_temp.run_as(ta, format('select public.set_my_plan_settings(true, %L::integer[])::text', array[3, 3, 3, 3]));
  t := pg_temp.join_(pl, k1, ta);
  w4 := array(select pg_temp.at_sa(11 + 7 * w, '16:00') from generate_series(0, 2) w) || pg_temp.at_sa(26, '16:00');
  w4 := array(select x from unnest(w4) x order by x);
  t := pg_temp.run_as(pl, format('select public.confirm_lesson_plan(%L, %L, %L, ''2C'', %L, %L::timestamptz[], %L::integer[], %L, ''2026-11-28-online'', ''{}''::jsonb, null)::text', ch3, e_ch3, ta, public.plan_first_day(), w4,
        array[v_pay15, v_pay15, v_price, v_price], 'zzplan_' || replace(gen_random_uuid()::text, '-', '')));
  r := r || pg_temp.chk('H1 a plan of 4: two at the tutor''s discount, two at full price', coalesce((select string_agg(pg_temp.money(l.session_id), ' ' order by l.seq) from lesson_plan_lessons l join lesson_plans p on p.id = l.plan_id where p.payer_id = pl), t),
        concat_ws(' ', concat_ws('/', v_pay15, v_get15, v_comm, v_off15, v_off15), concat_ws('/', v_pay15, v_get15, v_comm, v_off15, v_off15), concat_ws('/', v_price, v_full, v_comm, 0, 0), concat_ws('/', v_price, v_full, v_comm, 0, 0)));
  r := r || pg_temp.chk('H2 the plan records the discount', coalesce((select total_rand || '/' || discount_rand from lesson_plans where payer_id = pl), 'none'), (2 * v_pay15 + 2 * v_price) || '/' || (2 * v_off15));

  -- I. the share never goes below zero; the tutor pays what the family does not -------------------------------------------------------------------------------------------------------------------------
  update sub_tier_definitions set commission_rate_pct = 90 where id = '2C';
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (x1, 'Zorology', 'Grade 10') returning id into e_late;
  t := pg_temp.book(x1, x1, ta, e_late, pg_temp.at_sa(12, '10:00'), v_pay15); s := (pg_temp.js(t) ->> 'session_id')::uuid;
  r := r || pg_temp.chk('I1 where our commission is more than the family pays, the share is nothing and the tutor pays the rest', coalesce(pg_temp.money(s) || ' ' || (select f.amount_rand || '/' || f.state from tutor_code_fees f join session_requests q9 on q9.id = f.request_id where q9.resulting_session_id = s), t),
        concat_ws('/', v_pay15, 0, v_pay15, v_off15, v_off15) || ' ' || (252 - v_pay15) || '/charged');
  update sub_tier_definitions set commission_rate_pct = v_pct where id = '2C';

  -- J. the page no longer depends on the code, and what closing a Tutorlage code does -----------------------------------------------------------------------------
  update profiles set promo_code_id = (select id from promo_codes where owner_tutor_id = tb limit 1) where id = op;
  update promo_codes set valid_until = now() - interval '1 minute' where owner_tutor_id = tb;
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (late_f, z, 'authenticated', 'authenticated', 'disc.late.' || late_f || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Lat', 'date_of_birth', adult, 'phone_number', '081 234 5678', 'signup_code', bcode), '{}');
  r := r || pg_temp.chk('J1 end date: page up with no discount shown; joined family keeps it; a later family by the same address gets no discount and is linked (20261210110000)',
        concat_ws('/', public.public_tutor_page(bcode) is not null, public.public_tutor_page(bcode) ->> 'discount' is null, pg_temp.quote(op, tb) like 'tutorlage/%', (select promo_code_id is null from profiles where id = late_f), pg_temp.run_as(late_f, 'select public.my_linked_tutor()::text') <> 'null', public.tutor_page_open_to(tb, late_f)),
        't/t/t/t/t/t');
  update promo_codes set valid_until = null, active = false where owner_tutor_id = tb;
  r := r || pg_temp.chk('J2 paused: the page now STAYS up and can be booked; the joined family loses the discount and the link', concat_ws('/', public.public_tutor_page(bcode) is not null, public.tutor_page_open_to(tb, op), pg_temp.quote(op, tb), pg_temp.run_as(op, 'select public.my_linked_tutor()::text')),
        't/t/none/null');
  r := r || pg_temp.chk('J3 the tutor still has the page and its address', concat_ws('/', pg_temp.js(pg_temp.run_as(tb, 'select public.my_public_profile()::text')) ->> 'code' = bcode, pg_temp.js(pg_temp.run_as(tb, 'select public.my_public_profile()::text')) ->> 'is_public'), 't/true');
  -- a tutor approved with no code at all gets an address and a page
  delete from promo_codes where owner_tutor_id = tn; delete from tutor_page_addresses where tutor_id = tn; delete from tutor_public_profile where tutor_id = tn;
  update tutor_profiles set is_verified = false, current_tier_id = 2, current_sub_tier_id = '2C' where id = tn;
  update tutor_profiles set is_verified = true where id = tn;
  r := r || pg_temp.chk('J4 a tutor approved without any code gets an address from their name and a live page', coalesce((select a.address like 'ZZQUILL%' from tutor_page_addresses a where a.tutor_id = tn)::text, 'no address') || ' ' || coalesce((select is_public::text from tutor_public_profile where tutor_id = tn), 'no page'), 'true true');
  insert into promo_codes (code, label, owner_tutor_id) select a.address, 'zz own', tn from tutor_page_addresses a where a.tutor_id = tn and not exists (select 1 from promo_codes c where c.owner_tutor_id = tn);
  r := r || pg_temp.chk('J5 and can later be given a code with that same word', (select count(*)::text from promo_codes where owner_tutor_id = tn), '1');

  -- K. rights ------------------------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('K1 visitors call none of the new functions', (select count(*)::text from unnest(array['join_tutor_code(text,uuid)', 'my_lesson_discount(uuid,integer)', 'my_discount_codes()', 'create_discount_code(text,integer,integer)', 'change_discount_code(uuid,text)', 'my_request_discounts()', 'tutor_discount_take(uuid,uuid,integer)', 'ensure_tutor_page_address(uuid)']) f where has_function_privilege('anon', 'public.' || f, 'execute')), '0');
  r := r || pg_temp.chk('K2 nobody signed in takes a use or makes an address directly', (select count(*)::text from unnest(array['tutor_discount_take(uuid,uuid,integer)', 'ensure_tutor_page_address(uuid)', 'tutor_by_page_address(text)', 'tutor_discount_waiting(uuid)']) f where has_function_privilege('authenticated', 'public.' || f, 'execute')), '0');
  r := r || pg_temp.chk('K3 the new tables are closed to browsers', (select count(*)::text from unnest(array['tutor_discount_codes', 'tutor_discount_joins', 'tutor_discount_uses', 'tutor_page_addresses']) tb_, unnest(array['select', 'insert', 'update', 'delete']) p where has_table_privilege('authenticated', 'public.' || tb_, p) or has_table_privilege('anon', 'public.' || tb_, p)), '0');
  r := r || pg_temp.chk('K4 the patch helper is gone', (to_regprocedure('public.tutor_codes_patch(regprocedure,text,text)') is null)::text, 'true');
  r := r || pg_temp.chk('K5 no commission rate changed by the file', (select count(*)::text from sub_tier_definitions where id = '2C' and commission_rate_pct = v_pct), '1');

  raise exception E'REPORT tutor_discount_codes\n%', r;
end $$;
