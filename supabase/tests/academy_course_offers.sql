-- Rolled-back test of 20261228130000_academy_course_offers.sql (Tutorlage Academy, D19). Made-up people, made-up course content, a MOCK payment reference.
-- Chain: the level/assessment migrations a database lacks, then 20261228100000, 110000, 120000 (the Tier 4 gate, so purchases are proved against it), 130000, then this file.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  ad uuid := gen_random_uuid(); vo uuid := gen_random_uuid(); stu uuid := gen_random_uuid();
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); tc uuid := gen_random_uuid();
  j jsonb; v text; pol uuid; o1 uuid; o2 uuid; o3 uuid; en uuid; n_ledger int; n_comp int; nfail int; nlines int;
begin
  execute $mk$
    create function pg_temp.chk(p_id text, p_label text, p_got text, p_want text) returns text language sql as $f$
      select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null')
             || case when p_got is not distinct from p_want then ' ok' else ' FAIL (want ' || coalesce(p_want, 'null') || ')' end || E'\n'
    $f$ $mk$;
  execute $mk$
    create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
    declare v text;
    begin
      perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true);
      set local role authenticated;
      begin
        execute p_sql into v;
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return coalesce(v, 'null');
      exception when others then
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return 'ERR: ' || split_part(sqlerrm, ':', 1);
      end;
    end $f$ $mk$;
  execute $mk$
    create function pg_temp.run_anon(p_sql text) returns text language plpgsql as $f$
    declare v text;
    begin
      perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
      set local role anon;
      begin
        execute p_sql into v;
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return coalesce(v, 'null');
      exception when others then
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return 'ERR: ' || split_part(sqlerrm, ':', 1);
      end;
    end $f$ $mk$;
  execute $mk$
    create function pg_temp.payload(p_code text, p_ver int) returns jsonb language sql as $f$
      select jsonb_build_object('course_code', p_code, 'version', p_ver, 'title', 'Test course ' || p_code, 'minutes', 60, 'can_test_out', false, 'requires_safeguarding', false,
        'units', jsonb_build_array(jsonb_build_object('sequence', 1, 'title', 'Unit 1', 'content', 'content 1', 'minutes', 10),
                                   jsonb_build_object('sequence', 2, 'title', 'Unit 2', 'content', 'content 2', 'minutes', 10)),
        'items',
          (select jsonb_agg(jsonb_build_object('code', p_code || '-' || f || '-' || lpad(n::text, 2, '0'), 'form', f, 'objective', 'o' || ((n + 1) / 2),
                  'competency', 'diagnostic_judgement', 'critical', n = 1, 'question', 'Q ' || f || n, 'options', jsonb_build_array('right', 'wrong1', 'wrong2'), 'explanation', 'Because.'))
             from unnest(array['A', 'B']) f, generate_series(1, 10) n)
          || (select jsonb_agg(jsonb_build_object('code', p_code || '-D-' || lpad(n::text, 2, '0'), 'form', 'D', 'objective', 'o1',
                  'competency', 'assessment_literacy', 'critical', false, 'question', 'QD' || n, 'options', jsonb_build_array('right', 'wrong1', 'wrong2'), 'explanation', 'Because.'))
             from generate_series(1, 3) n)
          || (select jsonb_agg(jsonb_build_object('code', p_code || '-R-' || lpad(n::text, 2, '0'), 'form', 'R', 'objective', 'o' || ((n + 1) / 2),
                  'competency', 'assessment_literacy', 'critical', false, 'question', 'QR' || n, 'options', jsonb_build_array('right', 'wrong1', 'wrong2'), 'explanation', 'Because.'))
             from generate_series(1, 10) n),
        'remediation', (select jsonb_agg(jsonb_build_object('objective', 'o' || n, 'title', 'Card o' || n, 'content', 'Do this.')) from generate_series(1, 5) n))
    $f$ $mk$;
  execute $mk$
    create function pg_temp.complete(p_tutor uuid, p_code text, p_ver int) returns void language plpgsql as $f$
    declare v_att uuid;
    begin
      insert into public.academy_course_attempts (tutor_id, course_code, version, route, form, items, submitted_at, score, total, critical_passed, passed)
      values (p_tutor, p_code, p_ver, 'course', 'A', '[]'::jsonb, now(), 10, 10, true, true) returning id into v_att;
      insert into public.academy_course_completions (tutor_id, course_code, version, attempt_id, route) values (p_tutor, p_code, p_ver, v_att, 'course');
    end $f$ $mk$;
  execute $mk$
    create function pg_temp.lvl(p_tutor uuid) returns text language sql as $f$ select current_sub_tier_id from public.tutor_profiles where id = p_tutor $f$ $mk$;
  execute $mk$
    create function pg_temp.recalc(p_tutor uuid) returns text language plpgsql as $f$
    begin perform public.fn_recalculate_tutor_tier(p_tutor); return pg_temp.lvl(p_tutor); end $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (ad, z, 'authenticated', 'authenticated', 'acad.d19.ad.' || ad || '@example.invalid', jsonb_build_object('first_name', 'Ada', 'date_of_birth', adult), '{}'),
    (vo, z, 'authenticated', 'authenticated', 'acad.d19.vo.' || vo || '@example.invalid', jsonb_build_object('first_name', 'Vic', 'date_of_birth', adult), '{}'),
    (stu, z, 'authenticated', 'authenticated', 'acad.d19.st.' || stu || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Stu', 'date_of_birth', adult), '{}'),
    (ta, z, 'authenticated', 'authenticated', 'acad.d19.ta.' || ta || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tia', 'date_of_birth', adult), '{}'),
    (tb, z, 'authenticated', 'authenticated', 'acad.d19.tb.' || tb || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tom', 'date_of_birth', adult), '{}'),
    (tc, z, 'authenticated', 'authenticated', 'acad.d19.tc.' || tc || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tess', 'date_of_birth', adult), '{}');
  insert into public.admin_profiles (id, first_name, surname, email, admin_role) values
    (ad, 'Ada', 'Admin', 'acad.d19.ad.' || ad || '@example.invalid', 'super_admin'),
    (vo, 'Vic', 'Officer', 'acad.d19.vo.' || vo || '@example.invalid', 'verification_officer');
  -- ta: 1A with a 4A floor (an ordinary result in Tier 4 that the gate holds), tb and tc: plain 1A tutors
  update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A', credential_floor_sub_tier_id = '4A', is_verified = true where id = ta;
  update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A', is_verified = true where id in (tb, tc);
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'assessment_engine_on';

  -- 1. nothing is seeded, nothing is priced ------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('O1', 'no offer exists and no price has been invented', (select count(*)::text from public.academy_course_offers), '0');
  r := r || pg_temp.chk('O2', 'Foundations are free for ever: no offer can be made for f01', pg_temp.run_as(ad, 'select public.admin_academy_save_offer(''f01'')::text'), 'ERR: invalid_field');
  r := r || pg_temp.chk('O3', 'an officer cannot save an offer', pg_temp.run_as(vo, 'select public.admin_academy_save_offer(''at08'')::text'), 'ERR: not allowed');
  r := r || pg_temp.chk('O3b', 'a price needs a currency', pg_temp.run_as(ad, 'select public.admin_academy_save_offer(''at08'', 5000)::text'), 'ERR: invalid_field');
  r := r || pg_temp.chk('O3c', 'a price must be above zero', pg_temp.run_as(ad, 'select public.admin_academy_save_offer(''at08'', 0, ''ZAR'')::text'), 'ERR: invalid_field');
  o1 := pg_temp.run_as(ad, 'select public.admin_academy_save_offer(''at08'', null, null, ''free pilot'')::text')::uuid;
  r := r || pg_temp.chk('O4', 'an offer is FREE by default, as a draft', (select price_model || ' ' || coalesce(price_cents::text, '-') || ' ' || coalesce(currency, '-') || ' ' || status from public.academy_course_offers where id = o1), 'free - - draft');
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_enabled';
  r := r || pg_temp.chk('O5', 'a draft offer is not shown to a tutor', pg_temp.run_as(ta, 'select public.my_academy_offers()::text'), '[]');
  r := r || pg_temp.chk('O5b', 'making it active needs a reason', pg_temp.run_as(ad, format('select public.admin_academy_set_offer_status(%L, ''active'', ''ok'')::text', o1)), 'ERR: invalid_field');
  perform pg_temp.run_as(ad, format('select public.admin_academy_set_offer_status(%L, ''active'', ''the CEO opened the course free of charge'')::text', o1));
  j := (pg_temp.run_as(ta, 'select public.my_academy_offers()::text'))::jsonb;
  r := r || pg_temp.chk('O6', 'the tutor sees one free offer with no price', (j -> 0 ->> 'course_code') || ' ' || (j -> 0 ->> 'price_model') || ' ' || coalesce(j -> 0 ->> 'price_cents', 'none') || ' ' || (j -> 0 ->> 'enrolled'), 'at08 free none false');

  -- 2. enrolling is access only ------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('O7', 'a tutor enrols themselves in a FREE offer', ((pg_temp.run_as(ta, 'select public.my_academy_enrol(''at08'')::text'))::jsonb ->> 'new'), 'true');
  r := r || pg_temp.chk('O7b', 'enrolling twice changes nothing (one active row)', ((pg_temp.run_as(ta, 'select public.my_academy_enrol(''at08'')::text'))::jsonb ->> 'new') || ' ' || (select count(*)::text from public.academy_enrolments where tutor_id = ta), 'false 1');
  r := r || pg_temp.chk('O7c', 'enrolling completes nothing, changes no stage and no level', (select count(*)::text from public.academy_course_completions where tutor_id = ta) || ' ' || (select count(*)::text from public.tutor_teaching_stage where tutor_id = ta) || ' ' || pg_temp.lvl(ta), '0 0 1A');
  r := r || pg_temp.chk('O7d', 'no offer for a course that has none', pg_temp.run_as(ta, 'select public.my_academy_enrol(''at07'')::text'), 'ERR: no_offer');

  -- 3. a paid version: a purchase is an entitlement and nothing else ----------------------------------------------------------------------------
  o2 := pg_temp.run_as(ad, 'select public.admin_academy_save_offer(''at08'', 150000, ''zar'', ''pilot price for the test'')::text')::uuid;
  perform pg_temp.run_as(ad, format('select public.admin_academy_set_offer_status(%L, ''active'', ''the CEO priced the course for the test'')::text', o2));
  r := r || pg_temp.chk('O8', 'activating version 2 retires version 1; one active offer', (select string_agg(version || ':' || status, ' ' order by version) from public.academy_course_offers where course_code = 'at08'), '1:retired 2:active');
  r := r || pg_temp.chk('O8b', 'the price is stored in cents with a capital-letter currency', (select price_cents || ' ' || currency from public.academy_course_offers where id = o2), '150000 ZAR');
  r := r || pg_temp.chk('O9', 'a tutor cannot self-enrol in a paid offer (no payment screen exists)', pg_temp.run_as(tb, 'select public.my_academy_enrol(''at08'')::text'), 'ERR: payment_not_available');
  r := r || pg_temp.chk('O9b', 'access: ta keeps the entitlement from the free period; tb has none and the course is now paid', public.academy_course_access_ok(ta, 'at08')::text || ' ' || public.academy_course_access_ok(tb, 'at08')::text || ' ' || public.academy_course_access_ok(tb, 'at07')::text, 'true false true');
  r := r || pg_temp.chk('O9c', 'no caller can run the purchase step (it is internal)', pg_temp.run_as(ad, format('select public.academy_record_purchase(%L, %L, ''MOCK-0001'')::text', tb, o2)), 'ERR: permission denied for function academy_record_purchase');
  -- the gate, ON, with the rule satisfied except for the course itself: a purchase must not lift the hold
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('at08', 1)::text));
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''at08'', 1, ''Test Reviewer'', ''test review'')::text');
  select id into pol from public.academy_progression_policies where target_tier = 4 and version = 1;
  perform pg_temp.run_as(ad, format('select public.admin_academy_decide_policy(%L, ''active'', ''CEO approved the pilot rule for the test'', now() - interval ''1 minute'')::text', pol));
  -- from 20261228180000 the switch needs three authorised reviewers (its own test proves that); here it is only a stand-in for 'the scoring path is live'
  if exists (select 1 from pg_trigger where tgname = 'academy_practical_scoring_switch_guard') then execute 'alter table public.system_settings disable trigger academy_practical_scoring_switch_guard'; end if;
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_practical_scoring_live';
  update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A' where id = ta;
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_tier4_gate_on';
  r := r || pg_temp.chk('O10', 'gate ON: ta (4A floor) is held at 1A', pg_temp.recalc(ta), '1A');
  select count(*) into n_ledger from public.wallet_ledger;
  select count(*) into n_comp from public.academy_course_completions;
  en := public.academy_record_purchase(tb, o2, 'MOCK-0001');
  r := r || pg_temp.chk('O11', 'a MOCK purchase creates an entitlement (source purchase) and nothing else', (select source || ' ' || status || ' ' || payment_reference from public.academy_enrolments where id = en), 'purchase active MOCK-0001');
  r := r || pg_temp.chk('O11b', '...it completes no course, moves no stage, touches no wallet ledger', (select count(*) from public.academy_course_completions)::text || ' ' || (select count(*) from public.tutor_teaching_stage where tutor_id = tb) || ' ' || ((select count(*) from public.wallet_ledger) - n_ledger), n_comp::text || ' 0 0');
  r := r || pg_temp.chk('O11c', '...and access now opens', public.academy_course_access_ok(tb, 'at08')::text, 'true');
  r := r || pg_temp.chk('O11d', 'a repeated payment event changes nothing (no second entitlement)', coalesce(public.academy_record_purchase(tb, o2, 'MOCK-0001')::text, 'none') || ' ' || (select count(*)::text from public.academy_enrolments where tutor_id = tb), 'none 1');
  r := r || pg_temp.chk('O12', 'the purchase never moves a level: ta buys at08 and stays held at 1A', coalesce(public.academy_record_purchase(ta, o2, 'MOCK-0002')::text, 'none') || ' ' || pg_temp.recalc(ta), 'none 1A');
  update public.tutor_profiles set credential_floor_sub_tier_id = '4A' where id = tb;
  r := r || pg_temp.chk('O12b', 'a purchaser with a 4A floor is held too (purchase is not completion)', pg_temp.recalc(tb) || ' ' || public.academy_tier_gate_outcome(tb, 4), '1A INELIGIBLE_REQUIRED_COURSE');
  begin
    perform public.academy_record_purchase(tc, o1, 'MOCK-0003');
    r := r || 'O13b a retired free offer cannot be bought: NOT REFUSED FAIL' || E'\n';
  exception when others then
    r := r || pg_temp.chk('O13b', 'a retired or free offer cannot be bought', split_part(sqlerrm, ':', 1), 'offer_not_for_sale');
  end;

  -- 4. admin grants and revokes ------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('O14', 'an officer cannot grant', pg_temp.run_as(vo, format('select public.admin_academy_grant_enrolment(%L, ''at08'', ''granted to a trial tutor'')::text', tc)), 'ERR: not allowed');
  r := r || pg_temp.chk('O14b', 'a grant needs a reason', pg_temp.run_as(ad, format('select public.admin_academy_grant_enrolment(%L, ''at08'', ''x'')::text', tc)), 'ERR: invalid_field');
  r := r || pg_temp.chk('O14c', 'an unknown tutor is refused', pg_temp.run_as(ad, format('select public.admin_academy_grant_enrolment(%L, ''at08'', ''granted to nobody at all'')::text', gen_random_uuid())), 'ERR: invalid_field');
  en := pg_temp.run_as(ad, format('select public.admin_academy_grant_enrolment(%L, ''at08'', ''granted to a trial tutor'')::text', tc))::uuid;
  r := r || pg_temp.chk('O15', 'a super admin grant is an entitlement with source admin_grant', (select source || ' ' || status || ' ' || (granted_by = ad)::text from public.academy_enrolments where id = en), 'admin_grant active true');
  -- completion evidence survives a revoke and a refund
  perform pg_temp.complete(tc, 'at08', 1);
  update public.academy_course_completions set practical_passed_at = now() where tutor_id = tc;
  perform pg_temp.run_as(ad, format('select public.admin_academy_revoke_enrolment(%L, false, ''the trial ended for this tutor'')::text', en));
  r := r || pg_temp.chk('O16', 'revoked: access closed, the completion and its scored practical remain', (select status from public.academy_enrolments where id = en) || ' ' || public.academy_course_access_ok(tc, 'at08')::text || ' ' || (select count(*) from public.academy_course_completions where tutor_id = tc and practical_passed_at is not null)::text, 'revoked false 1');
  select id into en from public.academy_enrolments where tutor_id = tb and status = 'active';
  perform pg_temp.run_as(ad, format('select public.admin_academy_revoke_enrolment(%L, true, ''the payment was refunded in full'')::text', en));
  r := r || pg_temp.chk('O16b', 'refunded: status refunded, access closed', (select status from public.academy_enrolments where id = en) || ' ' || public.academy_course_access_ok(tb, 'at08')::text, 'refunded false');
  r := r || pg_temp.chk('O16c', 'a second revoke finds nothing active', pg_temp.run_as(ad, format('select public.admin_academy_revoke_enrolment(%L, false, ''revoking it a second time'')::text', en)), 'ERR: no active enrolment');
  -- retiring an offer ends no entitlement
  perform pg_temp.run_as(ad, format('select public.admin_academy_set_offer_status(%L, ''retired'', ''the offer was withdrawn for the test'')::text', o2));
  r := r || pg_temp.chk('O17', 'retiring the offer ends no entitlement already granted (ta still has a free-period one)', (select count(*)::text from public.academy_enrolments where tutor_id = ta and status = 'active'), '1');

  -- 5. privacy of the new data -----------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('O18', 'a tutor sees only their own enrolments', (pg_temp.run_as(tc, 'select jsonb_array_length(public.my_academy_enrolments())::text')) || ' ' || (pg_temp.run_as(ta, 'select jsonb_array_length(public.my_academy_enrolments())::text')), '1 1');
  r := r || pg_temp.chk('O18b', 'a student gets nothing from the tutor calls', pg_temp.run_as(stu, 'select public.my_academy_enrolments()::text') || ' ' || pg_temp.run_as(stu, 'select public.my_academy_offers()::text'), 'ERR: not_a_tutor ERR: not_a_tutor');
  r := r || pg_temp.chk('O18c', 'anonymous gets nothing from any new call', pg_temp.run_anon('select public.my_academy_offers()::text') || ' | ' || pg_temp.run_anon('select public.admin_academy_offers()::text'), 'ERR: permission denied for function my_academy_offers | ERR: permission denied for function admin_academy_offers');
  r := r || pg_temp.chk('O18d', 'a tutor cannot read the admin list', pg_temp.run_as(tb, 'select public.admin_academy_offers()::text'), 'ERR: not allowed');
  r := r || pg_temp.chk('O18e', 'an officer can read the admin list', (pg_temp.run_as(vo, 'select jsonb_array_length(public.admin_academy_offers())::text')), '2');
  r := r || pg_temp.chk('O18f', 'the new tables are not readable directly', pg_temp.run_as(tb, 'select count(*)::text from public.academy_enrolments') || ' | ' || pg_temp.run_as(tb, 'select count(*)::text from public.academy_course_offers'),
                        'ERR: permission denied for table academy_enrolments | ERR: permission denied for table academy_course_offers');

  nlines := (length(r) - length(replace(r, E'\n', '')));
  nfail := (length(r) - length(replace(r, 'FAIL', ''))) / 4;
  perform set_config('test.report', E'ACADEMY OFFERS AND ENROLMENTS PROOF\n' || r || nlines || ' lines, ' || nfail || ' FAIL' || E'\n', true);
end $$;
