-- ROLLED BACK ONLY. Test of migration 20261211100000_code_fees_followups.sql (PM line 130). Run after every earlier file. The last line raises so everything is undone.
-- Never run bare on production. Made-up people only. Every line ends "ok" or "FAIL".
do $$
declare
  r text := ''; z uuid := '00000000-0000-0000-0000-000000000000'; adult text := (current_date - interval '40 years')::date::text;
  ta uuid := gen_random_uuid(); fm uuid := gen_random_uuid();
  pa uuid := gen_random_uuid(); pb uuid := gen_random_uuid(); pc uuid := gen_random_uuid(); pd uuid := gen_random_uuid();
  e_a uuid; e_b uuid; e_c uuid; e_d uuid;
  suf text := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6)); kfull text; kmost text; khalf text;
  t text; j jsonb; s1 uuid; s2 uuid; s3 uuid; s4 uuid; s5 uuid; q uuid; v_price int := 280; v_pct numeric; v_comm int; v_fee int; v_half int; k1 uuid := gen_random_uuid(); k2 uuid := gen_random_uuid(); k3 uuid := gen_random_uuid();
  before_totals jsonb; bal0 text; v_audit int;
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
  execute $mk$ create function pg_temp.book(p_payer uuid, p_tutor uuid, p_enr uuid, p_start timestamptz, p_rand integer) returns uuid language sql as $f$
    select (pg_temp.js(pg_temp.run_as(p_payer, format('select public.confirm_page_booking(%L, %L, %L, %L, %L, 1, %L, %s)::text', p_payer, p_enr, p_tutor, '2C', p_start,
      'zzcf_' || replace(gen_random_uuid()::text, '-', ''), p_rand))) ->> 'session_id')::uuid $f$ $mk$;
  -- finishing a lesson recalculates the made-up tutor's level (they have no hours), so it is put back to 2C for the next booking
  execute $mk$ create function pg_temp.done(p_s uuid, p_hours int) returns void language sql as $f$
    update public.sessions set scheduled_start = now() - make_interval(hours => p_hours), status = 'completed', completed_at = now() where id = p_s;
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C' where id = (select tutor_id from public.sessions where id = p_s) $f$ $mk$;
  execute $mk$ create function pg_temp.fee(p_s uuid) returns text language sql as $f$
    select coalesce((select concat_ws('/', f.amount_rand, f.returned_rand, f.state) from public.tutor_code_fees f join public.session_requests q on q.id = f.request_id where q.resulting_session_id = p_s), 'none') $f$ $mk$;
  execute $mk$ create function pg_temp.bal(p_u uuid) returns text language sql as $f$
    select coalesce((select w.available_rand || '/' || w.held_rand from public.wallets w where w.profile_id = p_u), '0/0') $f$ $mk$;
  execute $mk$ create function pg_temp.refund(p_by uuid, p_s uuid, p_amount int, p_take boolean, p_key uuid) returns text language sql as $f$
    select pg_temp.run_as(p_by, format('select public.admin_refund_to_wallet(%L, %s, %L, %L, %L)::text', p_s, p_amount, 'zz problem reported', p_take, p_key)) $f$ $mk$;
  execute $mk$ create function pg_temp.back(p_by uuid, p_s uuid, p_reason text, p_key uuid) returns text language sql as $f$
    select pg_temp.run_as(p_by, format('select public.admin_return_code_fee(%L, %L, %L)::text', p_s, p_reason, p_key)) $f$ $mk$;
  execute $mk$ create function pg_temp.line(p_fm uuid, p_family uuid, p_s uuid) returns text language sql as $f$
    select pg_temp.run_as(p_fm, format('select coalesce((select concat_ws(''/'', price_rand, refunded_rand, tutor_share_rand, tutor_credited, code_discount_rand, tutor_fee_rand, tutor_fee_returned_rand) from public.admin_wallet_sessions(%L) where session_id = %L), ''not listed'')', p_family, p_s)) $f$ $mk$;

  -- people ------------------------------------------------------------------------------------------------------------------------------------------------
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select x.id, z, 'authenticated', 'authenticated', 'codefees.' || x.id || '@example.invalid', jsonb_build_object('role', x.role, 'first_name', x.first, 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
    from (values (ta, 'tutor', 'Odette'), (pa, 'student', 'Ana'), (pb, 'student', 'Ben'), (pc, 'student', 'Cat'), (pd, 'student', 'Dan')) x(id, role, first);
  update profiles set date_of_birth = adult::date where id in (ta, pa, pb, pc, pd);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (fm, z, 'authenticated', 'authenticated', 'codefees.fm.' || fm || '@example.invalid', jsonb_build_object('first_name', 'Fin', 'surname', 'Manager', 'date_of_birth', adult), '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values (fm, 'Fin', 'Manager', 'codefees.fm.' || fm || '@example.invalid', '', 'finance_manager', true);
  update profiles set created_at = now() - interval '60 days', promo_code_id = null where id in (pa, pb, pc, pd);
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
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, accepted_at, method) select x, x, 'terms', '2026-11-29', now() - interval '1 hour', 'reaccept_prompt' from unnest(array[pa, pb, pc, pd]) x;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pa, 'Zorology', 'Grade 10') returning id into e_a;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pb, 'Zorology', 'Grade 10') returning id into e_b;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pc, 'Zorology', 'Grade 10') returning id into e_c;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (pd, 'Zorology', 'Grade 10') returning id into e_d;
  update system_settings set setting_value = 'true'::jsonb where setting_key in ('wallet_payments_enabled', 'tutor_codes_open');
  delete from system_settings where setting_key = 'travel_rate_rand_per_km';
  before_totals := pg_temp.js(pg_temp.run_as(fm, 'select public.admin_code_fee_totals()::text'));
  perform public.wallet_post(x, 'topup', 3000, 0, 'cf-top:' || x, null, 'test top-up') from unnest(array[pa, pb, pc, pd]) x;
  perform public.wallet_post(ta, 'topup', 2000, 0, 'cf-t:' || ta, null, 'test');
  select commission_rate_pct into v_pct from sub_tier_definitions where id = '2C';
  update sub_tier_definitions set max_allowed_rate = v_price where id = '2C';
  v_comm := round(v_price * v_pct / 100)::int; v_fee := v_comm - 28; v_half := round(v_fee * 14.0 / 28)::int;
  r := r || format(E'(2C: price R%s, commission R%s; 90%% off: family R28, tutor''s fee R%s)\n', v_price, v_comm, v_fee);
  kfull := 'ZZF' || suf; kmost := 'ZZM' || suf; khalf := 'ZZH' || suf;
  t := pg_temp.run_as(ta, format('select public.create_discount_code(%L, 100, 10)::text', kfull));
  t := pg_temp.run_as(ta, format('select public.create_discount_code(%L, 90, 10)::text', kmost));
  t := pg_temp.run_as(ta, format('select public.create_discount_code(%L, 50, 10)::text', khalf));
  t := pg_temp.run_as(pa, format('select public.join_tutor_code(%L, null)::text', kmost));
  t := pg_temp.run_as(pb, format('select public.join_tutor_code(%L, null)::text', kfull));
  t := pg_temp.run_as(pc, format('select public.join_tutor_code(%L, null)::text', khalf));
  t := pg_temp.run_as(pd, format('select public.join_tutor_code(%L, null)::text', kfull));

  -- A. a part-paid lesson: the refund returns the fee in the same share ------------------------------------------------------------------------------------
  s1 := pg_temp.book(pa, ta, e_a, pg_temp.at_sa(3, '10:00'), 28);
  r := r || pg_temp.chk('A1 booked at 90%: the fee is taken', concat_ws(' ', pg_temp.fee(s1), pg_temp.bal(ta), pg_temp.bal(pa)), concat_ws(' ', v_fee || '/0/charged', (2000 - v_fee) || '/0', '2972/0'));
  perform pg_temp.done(s1, 3);
  j := pg_temp.js(pg_temp.refund(fm, s1, 14, false, k1));
  r := r || pg_temp.chk('A2 half refunded (tutor keeps any credit): half the fee goes back by itself', concat_ws(' ', j ->> 'refunded_rand', j ->> 'tutor_fee_returned_rand', pg_temp.fee(s1), pg_temp.bal(ta), pg_temp.bal(pa)),
        concat_ws(' ', 14, v_half, v_fee || '/' || v_half || '/charged', (2000 - v_fee + v_half) || '/0', '2986/0'));
  r := r || pg_temp.chk('A3 the tutor is told the amount', (select count(*)::text from notifications where profile_id = ta and type = 'wallet_adjusted' and body like 'R' || v_half || ' of our fee%'), '1');
  j := pg_temp.js(pg_temp.refund(fm, s1, 14, false, k1));
  r := r || pg_temp.chk('A4 the same click again: nothing more', concat_ws(' ', j ->> 'already', pg_temp.fee(s1), pg_temp.bal(ta)), concat_ws(' ', 'true', v_fee || '/' || v_half || '/charged', (2000 - v_fee + v_half) || '/0'));
  j := pg_temp.js(pg_temp.refund(fm, s1, 14, true, k2));
  r := r || pg_temp.chk('A5 the rest refunded: the whole fee is back, never more', concat_ws(' ', j ->> 'tutor_fee_returned_rand', pg_temp.fee(s1), pg_temp.bal(ta), pg_temp.bal(pa)),
        concat_ws(' ', v_fee - v_half, v_fee || '/' || v_fee || '/returned', '2000/0', '3000/0'));
  r := r || pg_temp.chk('A6 nothing left to refund', left(pg_temp.refund(fm, s1, 1, false, gen_random_uuid()), 26), 'ERR: At most R0 can still ');
  r := r || pg_temp.chk('A7 the list: price, refunded, share, discount, fee and what went back', pg_temp.line(fm, pa, s1), concat_ws('/', 28, 28, 0, 'f', 252, v_fee, v_fee));

  -- B. a lesson paid nothing for ----------------------------------------------------------------------------------------------------------------------------
  s2 := pg_temp.book(pb, ta, e_b, pg_temp.at_sa(4, '10:00'), 0);
  r := r || pg_temp.chk('B1 while booked: the fee cannot be returned on its own', left(pg_temp.back(fm, s2, 'zz problem reported', gen_random_uuid()), 40), 'ERR: Only a finished session can be deal');
  perform pg_temp.done(s2, 6);
  r := r || pg_temp.chk('B2 it is in the family''s list although nothing was charged', pg_temp.line(fm, pb, s2), concat_ws('/', 0, 0, 0, 'f', 280, v_comm, 0));
  r := r || pg_temp.chk('B3 there is nothing to refund to the family', left(pg_temp.refund(fm, s2, 1, false, gen_random_uuid()), 25), 'ERR: At most R0 can still');
  r := r || pg_temp.chk('B4 a family, the tutor and a visitor cannot return a fee', concat_ws(' | ', pg_temp.back(pb, s2, 'zz problem reported', gen_random_uuid()), pg_temp.back(ta, s2, 'zz problem reported', gen_random_uuid()), left(pg_temp.back(null, s2, 'zz problem reported', gen_random_uuid()), 22)),
        'ERR: Finance admins only | ERR: Finance admins only | ERR: permission denied');
  r := r || pg_temp.chk('B5 a reason is needed', pg_temp.back(fm, s2, 'no', gen_random_uuid()), 'ERR: A written reason is needed (5 to 400 characters)');
  r := r || pg_temp.chk('B6 a paid lesson goes through the refund instead', left(pg_temp.back(fm, s1, 'zz problem reported', gen_random_uuid()), 36), 'ERR: The family paid for that lesson');
  -- one audit line: counted from the log, or from the runner's recorder where it stands in for the log
  v_audit := coalesce(nullif(current_setting('test.audit_calls', true), ''), '0')::int + (select count(*) from admin_audit_logs where target_entity_id = s2);
  j := pg_temp.js(pg_temp.back(fm, s2, 'zz the tutor was not at fault', k3));
  r := r || pg_temp.chk('B7 returned, in full, with one audit line', concat_ws(' ', j ->> 'returned_rand', pg_temp.fee(s2), pg_temp.bal(ta), coalesce(nullif(current_setting('test.audit_calls', true), ''), '0')::int + (select count(*) from admin_audit_logs where target_entity_id = s2) - v_audit),
        concat_ws(' ', v_comm, v_comm || '/' || v_comm || '/returned', '2000/0', 1));
  r := r || pg_temp.chk('B8 the same click again, and a second click: once only', concat_ws(' | ', pg_temp.js(pg_temp.back(fm, s2, 'zz the tutor was not at fault', k3)) ->> 'already', pg_temp.back(fm, s2, 'zz again please', gen_random_uuid()), pg_temp.bal(ta)),
        'true | ERR: There is no fee of ours left to return for this lesson | 2000/0');
  r := r || pg_temp.chk('B9 the tutor reads the reason', (select count(*)::text from notifications where profile_id = ta and type = 'wallet_adjusted' and body like '%zz the tutor was not at fault'), '1');

  -- C. where the tutor owed nothing, a refund returns nothing of a fee --------------------------------------------------------------------------------------
  s3 := pg_temp.book(pc, ta, e_c, pg_temp.at_sa(5, '10:00'), 140);
  perform pg_temp.done(s3, 9);
  bal0 := pg_temp.bal(ta);
  j := pg_temp.js(pg_temp.refund(fm, s3, 140, false, gen_random_uuid()));
  r := r || pg_temp.chk('C1 50% off, no fee: the refund works and no fee moves', concat_ws(' ', j ->> 'refunded_rand', j ->> 'tutor_fee_returned_rand', pg_temp.fee(s3), (pg_temp.bal(ta) = bal0)::text), '140 0 none true');

  -- D. the other ways a fee goes back still do ----------------------------------------------------------------------------------------------------------------
  s4 := pg_temp.book(pd, ta, e_d, pg_temp.at_sa(6, '10:00'), 0);
  t := pg_temp.run_as(ta, format('select public.cancel_session(%L, null)::text', s4));
  r := r || pg_temp.chk('D1 cancelled by the tutor: the whole fee back, counted as returned', concat_ws(' ', t not like 'ERR%', pg_temp.fee(s4)), concat_ws(' ', 't', v_comm || '/' || v_comm || '/returned'));
  s5 := pg_temp.book(pd, ta, e_d, pg_temp.at_sa(7, '10:00'), 0);
  update sessions set scheduled_start = now() + interval '2 hours' where id = s5;
  t := pg_temp.run_as(pd, format('select (select 1 from (select public.cancel_session(%L, null, true)) y)::text', s5));
  t := pg_temp.run_as(fm, format('select public.admin_excuse_late_cancel(%L, ''death'', ''Proof seen by e-mail'', %L)::text', s5, gen_random_uuid()));
  r := r || pg_temp.chk('D2 excused after a same-day cancel: the whole fee back', coalesce(concat_ws(' ', t not like 'ERR%', pg_temp.fee(s5)), t), concat_ws(' ', 't', v_comm || '/' || v_comm || '/returned'));

  -- E. the totals -------------------------------------------------------------------------------------------------------------------------------------------
  q := pg_temp.run_as(pd, format('insert into public.session_requests (student_id, requested_by_profile_id, requested_tutor_id, enrollment_id, requested_start, duration_hours, paystack_reference, min_sub_tier_id) values (%L, %L, %L, %L, %L, 1, %L, ''2C'') returning id::text', pd, pd, ta, e_d, pg_temp.at_sa(9, '10:00'), 'zzcfq_' || replace(gen_random_uuid()::text, '-', '')))::uuid;
  t := pg_temp.run_as(pd, format('select public.send_request_wallet(%L)::text', q));
  s4 := pg_temp.book(pb, ta, e_b, pg_temp.at_sa(8, '10:00'), 0);
  j := pg_temp.js(pg_temp.run_as(fm, 'select public.admin_code_fee_totals()::text'));
  r := r || pg_temp.chk('E1 held, taken and returned add up (this test''s own part)',
        concat_ws(' ', (j ->> 'held_rand')::int - (before_totals ->> 'held_rand')::int, (j ->> 'held_lessons')::int - (before_totals ->> 'held_lessons')::int,
                  (j ->> 'taken_rand')::int - (before_totals ->> 'taken_rand')::int, (j ->> 'taken_lessons')::int - (before_totals ->> 'taken_lessons')::int,
                  (j ->> 'returned_rand')::int - (before_totals ->> 'returned_rand')::int),
        concat_ws(' ', v_comm, 1, v_comm, 1, v_fee + 3 * v_comm));
  r := r || pg_temp.chk('E2 only finance sees them', concat_ws(' | ', pg_temp.run_as(ta, 'select public.admin_code_fee_totals()::text'), pg_temp.run_as(ta, format('select count(*)::text from public.admin_wallet_sessions(%L)', pa)), left(pg_temp.run_as(null, 'select public.admin_code_fee_totals()::text'), 22)),
        'ERR: Finance admins only | ERR: Finance admins only | ERR: permission denied');

  -- F. our codes by hand while automatic codes are off --------------------------------------------------------------------------------------------------------
  update system_settings set setting_value = 'false'::jsonb where setting_key = 'tutor_personal_codes_auto';
  v_audit := (select count(*) from promo_codes where owner_tutor_id is not null);
  r := r || pg_temp.chk('F1 refused in words, and nothing made', concat_ws(' | ', pg_temp.run_as(fm, 'select public.admin_make_missing_tutor_codes()::text'), (select count(*) from promo_codes where owner_tutor_id is not null) - v_audit),
        'ERR: Automatic Tutorlage codes are switched off: tutors make their own discount codes. Nothing was made. | 0');
  r := r || pg_temp.chk('F2 others still hear finance only', pg_temp.run_as(ta, 'select public.admin_make_missing_tutor_codes()::text'), 'ERR: Finance admins only');
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'tutor_personal_codes_auto';
  j := pg_temp.js(pg_temp.run_as(fm, 'select public.admin_make_missing_tutor_codes()::text'));
  r := r || pg_temp.chk('F3 with automatic codes on it works as before', ((j ->> 'made')::int >= 1)::text, 'true');

  -- G. closed doors --------------------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('G1 the helpers are closed to the app; the patch helper is gone', concat_ws(' ',
        has_function_privilege('authenticated', 'public.tutor_fee_refund_share(uuid,integer,integer,uuid)', 'execute'), has_function_privilege('anon', 'public.tutor_fee_refund_share(uuid,integer,integer,uuid)', 'execute'),
        has_function_privilege('authenticated', 'public.tutor_fee_return(uuid)', 'execute'), has_function_privilege('anon', 'public.admin_return_code_fee(uuid,text,uuid)', 'execute'),
        has_function_privilege('anon', 'public.admin_wallet_sessions(uuid)', 'execute'), has_function_privilege('authenticated', 'public.admin_wallet_sessions(uuid)', 'execute'),
        to_regprocedure('public.code_fees_patch(regprocedure,text,text)') is null), 'f f f f f t t');
  r := r || pg_temp.chk('G2 the balances still add up', (public.wallet_check_balances() ->> 'mismatch_count'), '0');
  r := r || pg_temp.chk('G3 no notice says free or R0 to these people', (select count(*)::text from notifications where profile_id in (ta, pa, pb, pc, pd) and (body ~* '\mfree\M' or title ~* '\mfree\M' or body ~ 'R0\M') and type <> 'tutor_code_fee_short'), '0');
  exception when others then r := r || 'UNEXPECTED: FAIL ' || sqlstate || ' ' || sqlerrm || E'\n';
  end;
  select count(*) into nfail from regexp_matches(r, ': FAIL|FAIL ', 'g');
  select count(*) into nlines from regexp_matches(r, E': (ok|FAIL)', 'g');
  raise exception E'CODE FEES FOLLOW-UP TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
