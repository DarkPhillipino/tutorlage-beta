-- Rolled-back test of 20261228120000_academy_tier4_gate.sql (Tutorlage Academy, D18, the Tier 4 gate). Made-up people and made-up course content.
-- Chain: the level/assessment migrations a database lacks, then 20261228100000, 20261228110000, 20261228120000, then this file. Every line ends "ok" or "FAIL (want ...)".
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  ad uuid := gen_random_uuid(); vo uuid := gen_random_uuid(); stu uuid := gen_random_uuid();
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); tc uuid := gen_random_uuid(); td uuid := gen_random_uuid(); te uuid := gen_random_uuid();
  j jsonb; v text; pol uuid; pol2 uuid; nfail int; nlines int;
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
  -- a completion written the way the engine writes it (an attempt, then the completion); the practical is scored later by a reviewer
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
  execute $mk$
    create function pg_temp.switch_on() returns text language plpgsql as $f$
    begin
      update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_tier4_gate_on';
      return 'accepted';
    exception when others then
      return sqlerrm;
    end $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (ad, z, 'authenticated', 'authenticated', 'acad.g4.ad.' || ad || '@example.invalid', jsonb_build_object('first_name', 'Ada', 'date_of_birth', adult), '{}'),
    (vo, z, 'authenticated', 'authenticated', 'acad.g4.vo.' || vo || '@example.invalid', jsonb_build_object('first_name', 'Vic', 'date_of_birth', adult), '{}'),
    (stu, z, 'authenticated', 'authenticated', 'acad.g4.st.' || stu || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Stu', 'date_of_birth', adult), '{}'),
    (ta, z, 'authenticated', 'authenticated', 'acad.g4.ta.' || ta || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tia', 'date_of_birth', adult), '{}'),
    (tb, z, 'authenticated', 'authenticated', 'acad.g4.tb.' || tb || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tom', 'date_of_birth', adult), '{}'),
    (tc, z, 'authenticated', 'authenticated', 'acad.g4.tc.' || tc || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tess', 'date_of_birth', adult), '{}'),
    (td, z, 'authenticated', 'authenticated', 'acad.g4.td.' || td || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tad', 'date_of_birth', adult), '{}'),
    (te, z, 'authenticated', 'authenticated', 'acad.g4.te.' || te || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tee', 'date_of_birth', adult), '{}');
  insert into public.admin_profiles (id, first_name, surname, email, admin_role) values
    (ad, 'Ada', 'Admin', 'acad.g4.ad.' || ad || '@example.invalid', 'super_admin'),
    (vo, 'Vic', 'Officer', 'acad.g4.vo.' || vo || '@example.invalid', 'verification_officer');
  -- ta: 1A, a 4A credential floor lifts the ordinary result to Tier 4 (a NEW grant); tb: already in Tier 4 (4B); tc: legacy, already 4A;
  -- td: legacy, 1A with a 4A floor (a new grant); te: 2B with a 4A floor (a new grant from a higher start)
  update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A', credential_floor_sub_tier_id = '4A', is_verified = true where id in (ta, td);
  update public.tutor_profiles set current_tier_id = 4, current_sub_tier_id = '4B', credential_floor_sub_tier_id = '4B', is_verified = true where id = tb;
  update public.tutor_profiles set current_tier_id = 4, current_sub_tier_id = '4A', credential_floor_sub_tier_id = '4A', is_verified = true where id = tc;
  update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2B', credential_floor_sub_tier_id = '4A', is_verified = true where id = te;
  insert into public.tutor_teaching_stage (tutor_id, stage, basis) values (tc, 'legacy', '{"reason":"test"}'), (td, 'legacy', '{"reason":"test"}');
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'assessment_engine_on';

  -- D30 (20261228250000): the CEO's two approvals are now recorded TRUE by the migration, and the Tier 4 rule is ACTIVE; this test starts from the state it was written for: the rule proposed
  update public.academy_progression_policies set status = 'proposed', approved_at = null, effective_from = null, approval_note = null, approved_by = null where target_tier = 4 and version = 1;

  -- 1. the data and the switch while nothing is ready ----------------------------------------------------------------------------------------
  r := r || pg_temp.chk('G1', 'the one seeded rule is proposed: at08 plus established', (select status || ' ' || array_to_string(required_course_codes, ',') || ' ' || required_teaching_stage from public.academy_progression_policies where target_tier = 4), 'proposed at08 established');
  r := r || pg_temp.chk('G2', 'both new switches ship OFF', (select string_agg(setting_key || '=' || (setting_value #>> '{}'), ' ' order by setting_key) from public.system_settings where setting_key in ('academy_tier4_gate_on', 'academy_practical_scoring_live')), 'academy_practical_scoring_live=false academy_tier4_gate_on=false');
  r := r || pg_temp.chk('G3', 'the switch cannot go ON with nothing ready (names what is missing)', (pg_temp.switch_on() like 'academy_tier4_gate_not_ready%' and pg_temp.switch_on() like '%no active rule for Tier 4%' and pg_temp.switch_on() like '%practical scoring path is not live%')::text, 'true');

  -- 2. switch OFF: no change for anyone ------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('G4', 'OFF: a 4A floor still lifts a new tutor into Tier 4 exactly as today (ta 1A -> 4A)', pg_temp.recalc(ta), '4A');
  r := r || pg_temp.chk('G4b', 'OFF: te 2B -> 4A', pg_temp.recalc(te), '4A');
  r := r || pg_temp.chk('G4c', 'OFF: tb stays 4B', pg_temp.recalc(tb), '4B');
  update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A' where id = ta;
  update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2B' where id = te;
  delete from public.tutor_progression_logs where tutor_id in (ta, te);

  -- 3. the shadow check changes nothing and stores a snapshot ------------------------------------------------------------------------------------
  j := (pg_temp.run_as(vo, format('select public.admin_academy_tier_eligibility(%L, 4)::text', ta)))::jsonb;
  r := r || pg_temp.chk('G5', 'no active rule: PENDING_POLICY, with a plain reason', (j ->> 'outcome') || ' / ' || (j -> 'reasons' ->> 0), 'PENDING_POLICY / The rule for this level is proposed and has not been approved yet.');
  r := r || pg_temp.chk('G5b', 'a snapshot was stored and the level did not move', (select count(*)::text from public.academy_tier_eligibility_snapshots where tutor_id = ta) || ' ' || pg_temp.lvl(ta), '1 1A');
  r := r || pg_temp.chk('G5c', 'a student gets nothing from the admin check', pg_temp.run_as(stu, format('select public.admin_academy_tier_eligibility(%L, 4)::text', ta)), 'ERR: not allowed');
  r := r || pg_temp.chk('G5d', 'a tutor gets nothing from it either', pg_temp.run_as(tb, format('select public.admin_academy_tier_eligibility(%L, 4)::text', ta)), 'ERR: not allowed');
  r := r || pg_temp.chk('G5e', 'anonymous gets nothing', pg_temp.run_anon(format('select public.admin_academy_tier_eligibility(%L, 4)::text', ta)), 'ERR: permission denied for function admin_academy_tier_eligibility');
  r := r || pg_temp.chk('G5f', 'the internal check is not callable by a signed-in user', pg_temp.run_as(ad, format('select public.academy_tier_gate_calc(%L, 4)::text', ta)), 'ERR: permission denied for function academy_tier_gate_calc');

  -- 4. approving a rule is a super admin's decision, with a reason -----------------------------------------------------------------------------
  select id into pol from public.academy_progression_policies where target_tier = 4 and version = 1;
  r := r || pg_temp.chk('G6', 'a verification officer cannot approve a rule', pg_temp.run_as(vo, format('select public.admin_academy_decide_policy(%L, ''active'', ''approved by the officer'', now())::text', pol)), 'ERR: not allowed');
  r := r || pg_temp.chk('G6b', 'approving needs a reason', pg_temp.run_as(ad, format('select public.admin_academy_decide_policy(%L, ''active'', ''ok'', now())::text', pol)), 'ERR: invalid_field');
  r := r || pg_temp.chk('G6c', 'a rule with no course and no stage is refused', pg_temp.run_as(ad, 'select public.admin_academy_save_policy(4, ''{}''::text[], '''', ''an empty rule is not allowed'')::text'), 'ERR: invalid_field');
  r := r || pg_temp.chk('G6d', 'an unknown course code is refused', pg_temp.run_as(ad, 'select public.admin_academy_save_policy(4, array[''zz99''], ''established'', ''an unknown course code'')::text'), 'ERR: invalid_field');
  perform pg_temp.run_as(ad, format('select public.admin_academy_decide_policy(%L, ''active'', ''CEO approved the pilot rule for the test'', now() - interval ''1 minute'')::text', pol));
  r := r || pg_temp.chk('G7', 'the rule is active, approved by the super admin', (select status || ' ' || (approved_by = ad)::text from public.academy_progression_policies where id = pol), 'active true');

  -- 5. the rule is active but the course is not approved and scoring is not live: the switch is still refused -------------------------------------------
  r := r || pg_temp.chk('G8', 'the switch is refused while at08 is not approved', (pg_temp.switch_on() like '%required course at08 is not approved%')::text, 'true');
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('at08', 1)::text));
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''at08'', 1, ''Test Reviewer'', ''test review'')::text');
  r := r || pg_temp.chk('G9', 'the switch is refused while the practical scoring path is not live', (pg_temp.switch_on() like '%practical scoring path is not live%' and pg_temp.switch_on() not like '%not approved%')::text, 'true');
  -- from 20261228180000 the switch needs three authorised reviewers (its own test proves that); here it is only a stand-in for 'the scoring path is live'
  if exists (select 1 from pg_trigger where tgname = 'academy_practical_scoring_switch_guard') then execute 'alter table public.system_settings disable trigger academy_practical_scoring_switch_guard'; end if;
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_practical_scoring_live';
  update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'assessment_engine_on';
  r := r || pg_temp.chk('G9b', 'the switch is refused while the level engine is off (the cap would do nothing)', (pg_temp.switch_on() like '%level engine%' and pg_temp.switch_on() not like '%not approved%')::text, 'true');
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'assessment_engine_on';
  v := pg_temp.switch_on();
  r := r || pg_temp.chk('G10', 'with everything ready the switch can go ON', v || ' ' || (select (setting_value #>> '{}') from public.system_settings where setting_key = 'academy_tier4_gate_on'), 'accepted true');

  -- 6. switch ON: new grants into Tier 4 are held; nobody is lowered --------------------------------------------------------------------------------
  r := r || pg_temp.chk('G11', 'ON, no course done: ta (1A, 4A floor) is HELD at 1A', pg_temp.recalc(ta), '1A');
  r := r || pg_temp.chk('G11b', 'ON: te (2B, 4A floor) is held at 2B, not lowered and not raised into Tier 4', pg_temp.recalc(te), '2B');
  r := r || pg_temp.chk('G11c', 'ON: tb, already in Tier 4, is NOT touched', pg_temp.recalc(tb), '4B');
  r := r || pg_temp.chk('G11d', 'ON: legacy tc, already 4A, keeps 4A', pg_temp.recalc(tc), '4A');
  r := r || pg_temp.chk('G11e', 'ON: legacy td, a new grant, is held like anyone else', pg_temp.recalc(td), '1A');
  j := (pg_temp.run_as(vo, format('select public.admin_academy_tier_eligibility(%L, 4)::text', ta)))::jsonb;
  r := r || pg_temp.chk('G12', 'ta: INELIGIBLE_REQUIRED_COURSE, and the reason names the course', (j ->> 'outcome') || ' / ' || (j -> 'reasons' ->> 0), 'INELIGIBLE_REQUIRED_COURSE / Level 4 needs the Advanced course "Test course at08"; it has not been completed yet.');
  r := r || pg_temp.chk('G12b', 'no promotion or demotion rows were written by the holds', (select count(*)::text from public.tutor_progression_logs where tutor_id in (ta, te, tb, tc, td) and action_type in ('PROMOTION', 'DEMOTION')), '0');

  -- 7. a completion alone, then the practical, then the stage ---------------------------------------------------------------------------------------
  perform pg_temp.complete(ta, 'at08', 1);
  r := r || pg_temp.chk('G13', 'completion alone (practical not scored) is PENDING_EVIDENCE', public.academy_tier_gate_outcome(ta, 4), 'PENDING_EVIDENCE');
  r := r || pg_temp.chk('G13b', 'and completion alone does not move the level', pg_temp.recalc(ta), '1A');
  update public.academy_course_completions set practical_passed_at = now() where tutor_id = ta and course_code = 'at08';
  r := r || pg_temp.chk('G14', 'course passed but the teaching stage is not Established: PENDING_EVIDENCE, still held', public.academy_tier_gate_outcome(ta, 4) || ' ' || pg_temp.recalc(ta), 'PENDING_EVIDENCE 1A');
  r := r || pg_temp.chk('G14b', 'with the Academy switched off the tutor sees nothing', ((pg_temp.run_as(ta, 'select public.my_academy_tier4_note()::text'))::jsonb ->> 'applies'), 'false');
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_enabled';
  r := r || pg_temp.chk('G14c', 'switched on, the tutor sees their own reason (no answer keys)', ((pg_temp.run_as(ta, 'select public.my_academy_tier4_note()::text'))::jsonb -> 'reasons' ->> 0), 'Level 4 needs the teaching stage "established"; the tutor is at "not started".');
  r := r || pg_temp.chk('G14d', 'a student gets nothing from the tutor note', pg_temp.run_as(stu, 'select public.my_academy_tier4_note()::text'), 'ERR: not_a_tutor');
  r := r || pg_temp.chk('G14e', 'anonymous gets nothing from the tutor note', pg_temp.run_anon('select public.my_academy_tier4_note()::text'), 'ERR: permission denied for function my_academy_tier4_note');
  r := r || pg_temp.chk('G14f', 'a tutor already in Tier 4 is told nothing applies', ((pg_temp.run_as(tb, 'select public.my_academy_tier4_note()::text'))::jsonb ->> 'applies'), 'false');
  insert into public.academy_evidence (tutor_id, evidence_type, competency, rating, note, consent_reference)
  values (ta, 'real_world_observed', 'explanation', 3, 'observed real lesson, test note', 'test consent');
  insert into public.academy_evidence_checks (evidence_id, tutor_id, checker_id, outcome, note)
    select e.id, e.tutor_id, ad, 'confirmed', 'Second reviewer confirmed the observed lesson' from public.academy_evidence e where e.tutor_id = ta and e.evidence_type = 'real_world_observed' limit 1;
  insert into public.tutor_teaching_stage (tutor_id, stage, basis) values (ta, 'established', '{"reason":"test"}')
    on conflict (tutor_id) do update set stage = 'established';
  r := r || pg_temp.chk('G15', 'course passed AND Established: ELIGIBLE', public.academy_tier_gate_outcome(ta, 4), 'ELIGIBLE');
  v := pg_temp.recalc(ta) || ' ' || pg_temp.recalc(ta);
  r := r || pg_temp.chk('G15b', 'the ordinary rules then decide: ta is promoted to the floor, once', v || ' ' || (select count(*)::text from public.tutor_progression_logs where tutor_id = ta and action_type = 'PROMOTION'), '4A 4A 1');
  begin
    perform pg_temp.complete(ta, 'at08', 1);
    r := r || 'G16 a duplicate completion of the same course version: NOT REFUSED FAIL' || E'\n';
  exception when unique_violation then
    r := r || 'G16 a duplicate completion of the same course version is refused: ok' || E'\n';
  end;
  v := pg_temp.recalc(ta);
  r := r || pg_temp.chk('G16b', '...and nothing moved twice', v || ' ' || (select count(*)::text from public.tutor_progression_logs where tutor_id = ta and action_type = 'PROMOTION'), '4A 1');

  -- 8. the rule goes missing while the switch is ON: no new grants, nobody lowered ------------------------------------------------------------------
  update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A' where id = td;
  perform pg_temp.run_as(ad, format('select public.admin_academy_decide_policy(%L, ''retired'', ''the rule is withdrawn for this test'')::text', pol));
  r := r || pg_temp.chk('G17', 'rule retired, switch still ON: no ACTIVE rule', (select count(*)::text from public.academy_progression_policies where status = 'active'), '0');
  r := r || pg_temp.chk('G17b', 'a new grant is HELD (td stays 1A)', pg_temp.recalc(td), '1A');
  r := r || pg_temp.chk('G17c', 'tutors already in Tier 4 are NEVER lowered by a missing rule (ta, tb, tc)', pg_temp.recalc(ta) || ' ' || pg_temp.recalc(tb) || ' ' || pg_temp.recalc(tc), '4A 4B 4A');
  r := r || pg_temp.chk('G17d', 'the shadow check says PENDING_POLICY', public.academy_tier_gate_outcome(te, 4), 'PENDING_POLICY');
  pol2 := pg_temp.run_as(ad, 'select public.admin_academy_save_policy(4, array[''at08'', ''at07''], ''established'', ''the CEO changed the rule on one line'')::text')::uuid;
  perform pg_temp.run_as(ad, format('select public.admin_academy_decide_policy(%L, ''active'', ''CEO approved version 2 for the test'', now() - interval ''1 minute'')::text', pol2));
  r := r || pg_temp.chk('G18', 'version 2 is the one active rule', (select count(*)::text || ' ' || max(version)::text from public.academy_progression_policies where status = 'active'), '1 2');
  r := r || pg_temp.chk('G18b', 'one active rule per tier is enforced by an index', (select count(*)::text from pg_indexes where indexname = 'academy_policy_one_active'), '1');
  r := r || pg_temp.chk('G18c', 'version 2 asks for at07 too: ta is INELIGIBLE_REQUIRED_COURSE yet stays 4A (already there)', public.academy_tier_gate_outcome(ta, 4) || ' ' || pg_temp.recalc(ta), 'INELIGIBLE_REQUIRED_COURSE 4A');

  -- 9. the dry run (totals only) ----------------------------------------------------------------------------------------------------------------
  j := (pg_temp.run_as(vo, 'select public.admin_academy_tier_dry_run(4)::text'))::jsonb;
  r := r || pg_temp.chk('G19', 'the dry run is totals only and writes nothing new', (j ? 'outcomes')::text || ' ' || (j ? 'tutors')::text || ' ' || (select count(*)::text from public.academy_tier_eligibility_snapshots where tutor_id = te), 'true true 0');
  r := r || pg_temp.chk('G19b', 'a student cannot run it', pg_temp.run_as(stu, 'select public.admin_academy_tier_dry_run(4)::text'), 'ERR: not allowed');
  r := r || pg_temp.chk('G19c', 'the rule list is for admins only', pg_temp.run_as(tb, 'select public.admin_academy_progression_policies()::text'), 'ERR: not allowed');

  -- 10. no direct access to the new tables ----------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('G20', 'a signed-in user cannot read the rules directly', pg_temp.run_as(tb, 'select count(*)::text from public.academy_progression_policies'), 'ERR: permission denied for table academy_progression_policies');
  r := r || pg_temp.chk('G20b', '...nor anonymous the snapshots', pg_temp.run_anon('select count(*)::text from public.academy_tier_eligibility_snapshots'), 'ERR: permission denied for table academy_tier_eligibility_snapshots');

  nlines := (length(r) - length(replace(r, E'\n', '')));
  nfail := (length(r) - length(replace(r, 'FAIL', ''))) / 4;
  perform set_config('test.report', E'ACADEMY TIER 4 GATE PROOF\n' || r || nlines || ' lines, ' || nfail || ' FAIL' || E'\n', true);
end $$;
