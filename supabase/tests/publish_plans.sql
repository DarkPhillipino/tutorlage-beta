-- ROLLED BACK ONLY. Test of migration 20261202100000_publish_plans.sql (PM line 111, 29 Nov 2026). Run it with scripts/run-rolled-back-test.mjs with the
-- monthly plans, travel and this migration, and WITHOUT 20261202110000_plans_terms (it moves the Terms version for the whole run). The last line raises so
-- everything is undone. Never run bare on production. Made-up people only. Every line ends "ok" or "FAIL".
do $$
declare
  r text := ''; z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '40 years')::date::text; minor text := (current_date - interval '12 years')::date::text;
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); pa uuid := gen_random_uuid(); ch uuid := gen_random_uuid(); ln uuid := gen_random_uuid(); sa uuid := gen_random_uuid(); st uuid := gen_random_uuid();
  e_ch uuid; e_ln uuid; t text; j jsonb; q uuid; v_plan uuid; v_online uuid; s1 uuid; s2 uuid; so uuid; w1 timestamptz[]; w2 timestamptz[]; w3 timestamptz[]; v_when timestamptz;
begin
  create function pg_temp.chk(p_label text, p_got text, p_want text) returns text language sql as $f$
    select p_label || ': ' || case when p_got is not distinct from p_want then 'ok' else 'FAIL got ' || coalesce(p_got, 'null') || ' (want ' || coalesce(p_want, 'null') || ')' end || E'\n' $f$;
  create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
    declare v text;
    begin
      if p_u is null then perform set_config('request.jwt.claims', '', true); set local role anon;
      else perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated', 'iat', extract(epoch from now())::bigint)::text, true); set local role authenticated; end if;
      begin execute p_sql into v; reset role; return coalesce(v, 'null');
      exception when others then reset role; return 'ERR: ' || sqlerrm; end;
    end $f$;
  create function pg_temp.js(p_t text) returns jsonb language sql as $f$ select case when p_t like 'ERR%' or p_t in ('null', '') then null else p_t::jsonb end $f$;
  create function pg_temp.at_sa(p_days int, p_time text) returns timestamptz language sql as $f$
    select (((now() at time zone 'Africa/Johannesburg')::date + p_days) + p_time::time) at time zone 'Africa/Johannesburg' $f$;
  create function pg_temp.weekly(p_day int, p_time text) returns timestamptz[] language sql as $f$
    select array_agg(pg_temp.at_sa(p_day + 7 * k, p_time) order by k) from generate_series(0, 3) k $f$;
  create function pg_temp.plan(p_payer uuid, p_learner uuid, p_enr uuid, p_starts timestamptz[], p_choices jsonb, p_request uuid, p_tutor uuid, p_agree text) returns text language plpgsql as $f$
    declare v_from date := public.plan_first_day();
    begin
      return pg_temp.run_as(p_payer, format('select public.confirm_lesson_plan(%L, %L, %L, ''2C'', %L, %L::timestamptz[], %L::integer[], %L, %L, %L::jsonb, %L)::text', p_learner, p_enr, p_tutor,
        v_from, p_starts, array[280, 280, 280, 280], 'zzpub_' || replace(gen_random_uuid()::text, '-', ''), p_agree, p_choices, p_request));
    end $f$;
  create function pg_temp.places(p_who uuid, p_sessions uuid[]) returns text language sql as $f$
    select pg_temp.run_as(p_who, format('select coalesce(string_agg(place, '','' order by place), ''none'') || '' '' || count(*) from public.my_in_person_lessons(%L::uuid[])', p_sessions)) $f$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select x.id, z, 'authenticated', 'authenticated', 'pub.' || x.id || '@example.invalid', jsonb_build_object('role', x.role, 'first_name', x.first, 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
    from (values (ta, 'tutor', 'Odette'), (tb, 'tutor', 'Bo'), (pa, 'parent', 'Pat'), (ln, 'student', 'Nia'), (st, 'student', 'Sol')) as x(id, role, first);
  update profiles set date_of_birth = adult::date where id in (ta, tb, pa, ln, st);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (ch, z, 'authenticated', 'authenticated', 'pub.c.' || ch || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Cy', 'date_of_birth', minor), jsonb_build_object('created_by_guardian', pa, 'relationship', 'mother')),
    (sa, z, 'authenticated', 'authenticated', 'pub.sa.' || sa || '@example.invalid', jsonb_build_object('first_name', 'Sue', 'surname', 'Super', 'date_of_birth', adult), '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values (sa, 'Sue', 'Super', 'pub.sa.' || sa || '@example.invalid', '', 'super_admin', true);
  update profiles set created_at = now() - interval '60 days', promo_code_id = null where id in (pa, ln);
  update tutor_profiles set is_verified = true, current_tier_id = 2, current_sub_tier_id = '2C', credential_floor_sub_tier_id = null, institution_id = null where id in (ta, tb);
  insert into tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on) select x, 'police_clearance', 'fixture/p-' || x, 'verified', (now() - interval '3 months')::date from unnest(array[ta, tb]) x;
  perform pg_temp.seed_verified_mark(x, 'Zorology') from unnest(array[ta, tb]) x;
  insert into tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status) select x, 'Zorology', 'caps', 'Grade 8', 'Grade 12', 'verified' from unnest(array[ta, tb]) x;
  insert into tutor_availability (tutor_id, day_of_week, start_time, end_time) select x, d, '07:00'::time, '20:00'::time from generate_series(0, 6) d, unnest(array[ta, tb]) x;
  insert into tutor_public_profile (tutor_id, is_public) select x, true from unnest(array[ta, tb]) x on conflict (tutor_id) do update set is_public = true, withdrawn_at = null;
  insert into promo_codes (code, label, percent_off, uses_per_account, active, owner_tutor_id)
    select 'ZZPB' || substr(replace(x::text, '-', ''), 1, 8), 'zz test', 15, 3, true, x from unnest(array[ta, tb]) x where not exists (select 1 from promo_codes c where c.owner_tutor_id = x);
  update system_settings set setting_value = '"2026-11-29"'::jsonb where setting_key = 'current_terms_version';
  delete from policy_acceptances where profile_id in (ta, tb, pa, ln);
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, method) select x, x, 'terms', '2026-11-29', 'signup_checkbox' from unnest(array[ta, tb, pa, ln]) x;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ch, 'Zorology', 'Grade 10') returning id into e_ch;
  insert into student_subject_enrollments (student_id, subject_name, grade_level) values (ln, 'Zorology', 'Grade 10') returning id into e_ln;
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'wallet_payments_enabled';
  perform public.wallet_post(x.p, 'topup', x.a, 0, 'pub-top:' || x.p, null, 'test top-up') from (values (pa, 9000), (ln, 3000)) x(p, a);

  -- A. THE TUTOR'S ACCEPTANCE IS RECORDED
  perform pg_temp.run_as(ta, 'select public.set_my_plan_settings(true, array[7,7,7,7])::text');
  r := r || pg_temp.chk('A1 switching on records the version shown and the time', (select agreed_version || ' ' || (agreed_at is not null)::text from tutor_plan_settings where tutor_id = ta), '2026-11-28-online true');
  j := pg_temp.js(pg_temp.run_as(ta, 'select public.my_plan_settings()::text'));
  r := r || pg_temp.chk('A2 the screen is told the version, what was accepted and the price in the agreement', concat_ws(' ', j ->> 'agreement_version', j ->> 'agreed_version', j ->> 'price_rand'), '2026-11-28-online 2026-11-28-online 280');
  perform pg_temp.run_as(sa, format('select public.admin_set_tutor_contact_approval(%L, true)::text', ta));
  perform pg_temp.run_as(ta, 'select public.set_my_travel_limit(20)::text');
  r := r || pg_temp.chk('A3 approved afterwards: a new version applies; saving only the travel distance records nothing', (select concat_ws(' ', public.plan_agreement_for(ta), agreed_version) from tutor_plan_settings where tutor_id = ta), '2026-11-28b 2026-11-28-online');
  perform pg_temp.run_as(ta, 'select public.set_my_plan_settings(true, array[7,7,7,7])::text');
  r := r || pg_temp.chk('A4 saving the plan again, shown the new words, records the new version', (select agreed_version from tutor_plan_settings where tutor_id = ta), '2026-11-28b');
  perform pg_temp.run_as(tb, 'select public.set_my_travel_limit(10)::text');
  r := r || pg_temp.chk('A5 a tutor who never switched plans on has accepted nothing', (select is_on::text || ' ' || coalesce(agreed_version, 'none') from tutor_plan_settings where tutor_id = tb), 'false none');

  -- B. WHERE AN IN-PERSON LESSON IS
  w1 := pg_temp.weekly(2, '08:00'); w2 := pg_temp.weekly(3, '10:00'); w3 := pg_temp.weekly(4, '12:00');
  t := pg_temp.plan(pa, ch, e_ch, w1, '{"mode": "in_person", "place": "12 Test Road", "contact": "direct", "contact_detail": "WhatsApp 082 000 0000", "distance_km": "6"}', null, ta, '2026-11-28b');
  v_plan := (pg_temp.js(t) ->> 'plan_id')::uuid;
  t := pg_temp.plan(ln, ln, e_ln, w3, '{"mode": "online"}', null, ta, '2026-11-28b');
  v_online := (pg_temp.js(t) ->> 'plan_id')::uuid;
  select session_id into s1 from lesson_plan_lessons where plan_id = v_plan and seq = 1;
  select session_id into s2 from lesson_plan_lessons where plan_id = v_plan and seq = 2;
  select session_id into so from lesson_plan_lessons where plan_id = v_online and seq = 1;
  r := r || pg_temp.chk('B0 both plans booked', (v_plan is not null and v_online is not null)::text, 'true');
  r := r || pg_temp.chk('B1 the parent, the learner and the tutor are told the place', concat_ws(' | ', pg_temp.places(pa, array[s1, s2]), pg_temp.places(ch, array[s1]), pg_temp.places(ta, array[s1, so])), '12 Test Road,12 Test Road 2 | 12 Test Road 1 | 12 Test Road 1');
  r := r || pg_temp.chk('B2 a stranger, another family and another tutor are told nothing; an online lesson has no place', concat_ws(' | ', pg_temp.places(st, array[s1, s2]), pg_temp.places(ln, array[s1]), pg_temp.places(tb, array[s1]), pg_temp.places(ln, array[so])), 'none 0 | none 0 | none 0 | none 0');
  r := r || pg_temp.chk('B3 signed-out visitors cannot ask', (pg_temp.run_as(null, format('select count(*)::text from public.my_in_person_lessons(%L::uuid[])', array[s1])) like 'ERR: permission denied%')::text, 'true');
  perform pg_temp.run_as(ta, format('select public.cancel_session(%L, null)::text', s2));
  r := r || pg_temp.chk('B4 a cancelled lesson gives no place', pg_temp.places(pa, array[s1, s2]), '12 Test Road 1');

  -- C. A REQUEST WITH TRAVEL IS CALLED THAT
  delete from notifications where profile_id in (ta, pa);
  t := pg_temp.run_as(pa, format('select public.request_visit_plan(%L, %L, %L, ''2C'', %L, %L::timestamptz[], 1120, %L, ''12 Test Road'', 14)::text', ch, e_ch, ta, public.plan_first_day(), w2, 'zzpubask_' || replace(gen_random_uuid()::text, '-', '')));
  q := (pg_temp.js(t) ->> 'request_id')::uuid;
  r := r || pg_temp.chk('C1 the tutor''s notice names the travel and what accepting means', (select (title = 'A package request with travel')::text || ' ' || (body like '%Travel asked: R160 (14 km each way). Accepting agrees it.%')::text from notifications where profile_id = ta and type = 'plan_request'), 'true true');
  perform pg_temp.run_as(ta, format('select public.answer_plan_request(%L, true)::text', q));
  r := r || pg_temp.chk('C2 the family''s notice', (select title from notifications where profile_id = pa and type = 'plan_request_answered'), 'Odette accepted your package');
  t := pg_temp.plan(pa, ch, e_ch, w2, '{"mode": "in_person", "place": "12 Test Road", "contact": "parent", "distance_km": "14"}', q, ta, '2026-11-28b');
  r := r || pg_temp.chk('C3 booked, and the tutor''s notice says it was the package with travel', coalesce(pg_temp.js(t) ->> 'travel_rand', t) || ' ' || (select count(*)::text from notifications where profile_id = ta and type = 'session_booked' and body like '%Travel of R160 is paid to you visit by visit.%This is the package you accepted, with its travel.%'), '160 1');
  delete from notifications where profile_id = ta and type = 'plan_request';
  t := pg_temp.run_as(ln, format('select public.request_custom_plan(%L, %L, %L, ''2C'', %L, %L::timestamptz[], 560, %L, ''online'', null)::text', ln, e_ln, ta, public.plan_first_day(), array[pg_temp.at_sa(5, '15:00'), pg_temp.at_sa(12, '15:00')], 'zzpubown_' || replace(gen_random_uuid()::text, '-', '')));
  r := r || pg_temp.chk('C4 a request without travel keeps its old words', coalesce((select title || ' ' || (body not like '%Travel asked%')::text from notifications where profile_id = ta and type = 'plan_request'), t), 'A custom package request true');

  -- D. CLOSING AN ACCOUNT
  t := pg_temp.run_as(pa, 'select public.request_account_closure(''CLOSE'')::text');
  r := r || pg_temp.chk('D0 the parent closes the account (lessons cancelled, travel back)', (t not like 'ERR%')::text || ' ' || (select count(*)::text from lesson_travel where payer_id = pa and returned_at is not null), 'true 4');
  r := r || pg_temp.chk('D1 nothing of the plan is cleared before the deletion day', (select count(*)::text from lesson_plans where payer_id = pa and place is not null), '2');
  update account_closures set due_at = now() - interval '1 minute' where profile_id in (pa, ch);
  perform public.run_account_closures();
  r := r || pg_temp.chk('D2 on the deletion day the places and the number go; the record of what was agreed stays', (select concat_ws('/', count(*), count(place), count(contact_detail), count(agreement_version), count(agreed_at)) from lesson_plans where payer_id = pa), '2/0/0/2/2');
  r := r || pg_temp.chk('D3 waiting requests go; the travel money records stay without the address', (select count(*)::text from lesson_plan_requests where payer_id = pa or student_id = ch) || ' ' || (select concat_ws('/', count(*), count(*) filter (where place_key <> ''), sum(amount_rand)) from lesson_travel where payer_id = pa), '0 4/0/160');
  r := r || pg_temp.chk('D4 the deletion record counts them', (select (sum(coalesce((deleted ->> 'lesson_plan_places_and_numbers')::int, 0)) = 2 and sum(coalesce((deleted ->> 'lesson_travel_places')::int, 0)) = 4)::text from account_deletion_records where profile_id in (pa, ch)), 'true');
  r := r || pg_temp.chk('D5 another family is untouched', (select count(*)::text from lesson_plan_requests where payer_id = ln) || ' ' || (select count(*)::text from lesson_plans where payer_id = ln), '1 1');
  t := pg_temp.run_as(tb, 'select public.request_account_closure(''CLOSE'')::text');
  update account_closures set due_at = now() - interval '1 minute' where profile_id = tb;
  insert into tutor_contact_approvals (tutor_id, approved) values (tb, true) on conflict (tutor_id) do update set approved = true;
  perform public.run_account_closures();
  r := r || pg_temp.chk('D6 a tutor who closes loses the plan settings and the approval', (t not like 'ERR%')::text || ' ' || (select count(*)::text from tutor_plan_settings where tutor_id = tb) || ' ' || (select count(*)::text from tutor_contact_approvals where tutor_id = tb) || ' ' || (select count(*)::text from tutor_plan_settings where tutor_id = ta), 'true 0 0 1');
  r := r || pg_temp.chk('D7 no closure reported an error', (select coalesce(string_agg(left(last_error, 100), ' | '), 'none') from account_closures where profile_id in (pa, ch, tb) and last_error is not null), 'none');

  -- E. RIGHTS
  r := r || pg_temp.chk('E1 who may run the new functions', (select string_agg(p.proname || ':' || has_function_privilege('anon', p.oid, 'execute')::text || has_function_privilege('authenticated', p.oid, 'execute')::text, ' ' order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname in ('my_in_person_lessons', 'close_account_monthly_plans', 'plan_agreement_for', 'record_plan_acceptance')),
    'close_account_monthly_plans:falsefalse my_in_person_lessons:falsetrue plan_agreement_for:falsefalse record_plan_acceptance:falsefalse');
  raise exception E'REPORT publish_plans\n%', r;
end $$;
