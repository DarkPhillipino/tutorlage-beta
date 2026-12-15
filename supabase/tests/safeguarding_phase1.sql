-- Rolled-back proof of SAFEGUARDING PHASE 1 (11 Dec 2026, PM line 181 (l)): migrations 20261224100000 to 20261224140000.
-- They sit on the recruitment migrations (20261223100000 to 20261223140000), so run all of them in ONE rolled-back statement:
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/safeguarding_phase1.sql <the 18 recruitment files> <the 5 safeguarding files>
-- Fixtures are made-up people (example.invalid). Groups:
--   S the switch                         P policy v1 and its pathways (PM line 180), changed only by migration
--   C cases (one per tutor, reference)   D decisions (append-only, NOT_APPLICABLE impossible, VERIFIED needs evidence, reviewer and pathway)
--   K capabilities (states A to F)       G the gates with the switch ON (OFF is proved by safeguarding_phase1_off_equality.sql)
--   R two-user row access on every new table, and who may call each new function
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  v_off uuid := gen_random_uuid();   -- verification officer
  v_sup uuid := gen_random_uuid();   -- support agent (an admin, but not safeguarding staff)
  v_l uuid := gen_random_uuid();     -- a learner
  tA uuid := gen_random_uuid();      -- registered, not approved
  tB uuid := gen_random_uuid();      -- approved, no decisions
  tD uuid := gen_random_uuid();      -- approved, all three checks verified
  tE uuid := gen_random_uuid();      -- like tD, then NRSO restricted
  tF uuid := gen_random_uuid();      -- like tD, then a safety hold
  tR uuid := gen_random_uuid();      -- like tD, but the criminal check is past renewal
  v_pol uuid; v_caseB uuid; v_caseD uuid; v_dec uuid;
  n int; n2 int; t text; t2 text; j jsonb;
  nfail int; nlines int;
begin
  begin
    execute $mk$
      create function pg_temp.chk(p_id text, p_label text, p_got text, p_want text) returns text language sql as $f$
        select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null')
               || case when p_got is not distinct from p_want then ' ok' else ' FAIL (want ' || coalesce(p_want, 'null') || ')' end || E'\n'
      $f$ $mk$;
    execute $mk$
      create function pg_temp.has(p_id text, p_label text, p_got text, p_pat text) returns text language sql as $f$
        select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null')
               || case when p_got like p_pat then ' ok' else ' FAIL (want like ' || p_pat || ')' end || E'\n'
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
          return coalesce(v, 'null');
        exception when others then
          reset role;
          return 'ERR: ' || sqlerrm;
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
          return coalesce(v, 'null');
        exception when others then
          reset role;
          return 'ERR: ' || sqlerrm;
        end;
      end $f$ $mk$;
    -- a decision written as the owner (as the case screens' SECURITY DEFINER code will); returns 'ok' or the error
    execute $mk$
      create function pg_temp.dec(p_tutor uuid, p_check text, p_decision text, p_pathway text, p_evidence text, p_reviewer uuid,
                                  p_renewal timestamptz default null, p_supersedes uuid default null) returns text language plpgsql as $f$
      begin
        insert into public.safeguarding_verification_decisions (tutor_id, check_type, decision, pathway_type, evidence_kind, verification_method, issuer,
               reviewed_by, reviewed_at, reason_code, applicable_policy_version, renewal_due_at, supersedes_id)
        values (p_tutor, p_check, p_decision, p_pathway, p_evidence,
                case when p_decision = 'VERIFIED' then 'original_seen' end, case when p_decision = 'VERIFIED' then 'fixture issuer' end,
                p_reviewer, case when p_reviewer is not null then now() end, case when p_decision = 'VERIFIED' then 'fixture_ok' else 'fixture' end,
                1, p_renewal, p_supersedes);
        return 'ok';
      exception when others then
        return 'ERR: ' || sqlerrm;
      end $f$ $mk$;
    execute $mk$
      create function pg_temp.full_set(p_tutor uuid, p_reviewer uuid) returns text language sql as $f$
        select pg_temp.dec(p_tutor, 'CRIMINAL_BACKGROUND', 'VERIFIED', null, 'SAPS_69I_REPORT', p_reviewer) || '/' ||
               pg_temp.dec(p_tutor, 'NRSO', 'VERIFIED', 'NRSO_FORM_8_ORGANISATION', 'NRSO_CLEARANCE', p_reviewer) || '/' ||
               pg_temp.dec(p_tutor, 'NCPR', 'VERIFIED', 'NCPR_FORM_29_ORGANISATION', 'NCPR_CLEARANCE', p_reviewer)
      $f$ $mk$;

    -- ---- people -------------------------------------------------------------------------------------------------------------------------
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'sg1.' || x.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', x.role, 'first_name', x.k, 'surname', 'Sg', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (v_off, 'officer', 'student'), (v_sup, 'support', 'student'), (v_l, 'learner', 'student'),
                   (tA, 'ta', 'tutor'), (tB, 'tb', 'tutor'), (tD, 'td', 'tutor'), (tE, 'te', 'tutor'), (tF, 'tf', 'tutor'), (tR, 'tr', 'tutor')) x(id, k, role);
    update public.profiles set date_of_birth = adult::date where id in (v_l, tA, tB, tD, tE, tF, tR);
    insert into public.admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
      (v_off, 'Vic', 'Officer', 'sg1.o.' || uid || '@example.invalid', '', 'verification_officer', true),
      (v_sup, 'Sam', 'Support', 'sg1.s.' || uid || '@example.invalid', '', 'support_agent', true);
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C', is_verified = true where id in (tB, tD, tE, tF, tR);
    update public.tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C' where id = tA;

    -- ============================== S. the switch ==============================
    r := r || pg_temp.chk('S1', 'the setting exists and is OFF', (select setting_value::text from public.system_settings where setting_key = 'safeguarding_enforcement_on'), 'false');
    r := r || pg_temp.chk('S2', 'safeguarding_enforcement_on() answers false', public.safeguarding_enforcement_on()::text, 'false');
    r := r || pg_temp.chk('S3', 'the sign-up pages may read it signed in and signed out', has_function_privilege('anon', 'public.safeguarding_enforcement_on()', 'execute')::text || '/' || has_function_privilege('authenticated', 'public.safeguarding_enforcement_on()', 'execute')::text, 'true/true');
    r := r || pg_temp.chk('S4', 'a signed-out visitor reads false', pg_temp.run_anon('select public.safeguarding_enforcement_on()::text'), 'false');
    t := pg_temp.run_as(tB, 'update public.system_settings set setting_value = ''true''::jsonb where setting_key = ''safeguarding_enforcement_on'' returning 1::text');
    r := r || pg_temp.chk('S5', 'a tutor cannot switch it on (it still reads OFF)', public.safeguarding_enforcement_on()::text, 'false');
    t := pg_temp.run_as(v_off, 'update public.system_settings set setting_value = ''true''::jsonb where setting_key = ''safeguarding_enforcement_on'' returning 1::text');
    r := r || pg_temp.chk('S6', 'a verification officer cannot switch it on either (only a super admin, as with every setting)', public.safeguarding_enforcement_on()::text, 'false');

    -- ============================== P. policy v1 and pathways ==============================
    select id into v_pol from public.safeguarding_policy_versions where version = 1;
    r := r || pg_temp.chk('P1', 'policy v1 is the current policy, approved', (public.safeguarding_current_policy()).version::text || ' ' || (public.safeguarding_current_policy()).status, '1 APPROVED');
    r := r || pg_temp.chk('P2', 'the restricted adult pathway is off; the course gate is not live (D10, Q2); Huru is not accepted',
      (select restricted_adult_pathway_enabled::text || ' ' || (training_requirements ->> 'course_gate_live') || ' ' || (applicable_screening_requirements #>> '{CRIMINAL_BACKGROUND,huru_accepted}') from public.safeguarding_policy_versions where id = v_pol), 'false false false');
    r := r || pg_temp.chk('P3', 'teaching needs criminal background, NRSO and NCPR', (select (applicable_screening_requirements -> 'teaching_requires')::text from public.safeguarding_policy_versions where id = v_pol), '["CRIMINAL_BACKGROUND", "NRSO", "NCPR"]');
    r := r || pg_temp.chk('P4', 'the seven pathways and their statuses (PM line 180)',
      (select string_agg(pathway_type || '=' || status, ' ' order by pathway_type) from public.safeguarding_pathways where policy_version_id = v_pol),
      'INDEPENDENT_CERTIFICATE_ACCEPTANCE=AWAITING_CONFIRMATION NCPR_FORM_29_ORGANISATION=APPROVED NCPR_FORM_30_INDIVIDUAL=AWAITING_CONFIRMATION NRSO_FORM_7_INDIVIDUAL=AWAITING_CONFIRMATION NRSO_FORM_8_ORGANISATION=APPROVED NRSO_FORM_8A_EXCEPTION=NOT_CONFIGURED RESTRICTED_RECIPIENT_TUTORING=DISABLED');
    r := r || pg_temp.chk('P5', 'the two approvals carry the CEO''s words',
      (select string_agg(distinct approved_by || ': ' || approval_reference, ' | ') from public.safeguarding_pathways where policy_version_id = v_pol and status = 'APPROVED'), 'CEO: CEO, PM chat 11 Dec 2026: ''Yes, I approve''');
    r := r || pg_temp.chk('P6', 'every policy row written is in the audit history (1 policy + 7 pathways)', (select count(*)::text from public.safeguarding_policy_events), '8');
    r := r || pg_temp.has('P7', 'a super admin through the API cannot change a pathway (no grant)', pg_temp.run_as(v_off, format('update public.safeguarding_pathways set status = ''APPROVED'' where policy_version_id = %L returning 1::text', v_pol)), 'ERR:%');
    begin
      set local role service_role;
      update public.safeguarding_pathways set notes = 'changed by the server key' where policy_version_id = v_pol and pathway_type = 'NCPR_FORM_30_INDIVIDUAL';
      reset role;
      r := r || 'P8 FAIL the server key changed a pathway' || E'\n';
    exception when others then
      reset role;
      r := r || pg_temp.has('P8', 'even the server key cannot change a pathway (no grant; the trigger if one appears)', sqlerrm, 'permission denied%') || pg_temp.chk('P8b', 'its notes are unchanged', (select (notes not like 'changed%')::text from public.safeguarding_pathways where policy_version_id = v_pol and pathway_type = 'NCPR_FORM_30_INDIVIDUAL'), 'true');
    end;
    r := r || pg_temp.chk('P9', 'so Form 7 is still awaiting confirmation', public.safeguarding_pathway_status('NRSO_FORM_7_INDIVIDUAL'), 'AWAITING_CONFIRMATION');
    begin
      delete from public.safeguarding_pathways where policy_version_id = v_pol and pathway_type = 'NRSO_FORM_8A_EXCEPTION';
      r := r || 'P10 FAIL a pathway was deleted' || E'\n';
    exception when others then
      r := r || pg_temp.has('P10', 'a pathway is never deleted, not even by the owner', sqlerrm, '%never deleted%');
    end;
    begin
      delete from public.safeguarding_policy_events;
      r := r || 'P11 FAIL the audit history was deleted' || E'\n';
    exception when others then
      r := r || pg_temp.has('P11', 'the audit history is append-only', sqlerrm, '%append-only%');
    end;
    begin
      insert into public.safeguarding_pathways (policy_version_id, pathway_type, register, status) values (v_pol, 'NRSO_FORM_8A_EXCEPTION', 'NRSO', 'APPROVED');
      r := r || 'P12 FAIL' || E'\n';
    exception when others then
      r := r || pg_temp.has('P12', 'an APPROVED pathway needs approved_by, approved_at and a reference', sqlerrm, '%safeguarding_pathway_approved_has_approval%');
    end;

    -- ============================== C. cases ==============================
    select count(*) into n from public.safeguarding_cases;
    r := r || pg_temp.chk('C1', 'the cohort migration made a case for every approved tutor or consented sign-up that is not a test account (rule recomputed here)', n::text,
      (select count(*)::text from public.tutor_profiles tp left join public.tutor_onboarding o on o.tutor_id = tp.id
        where (coalesce(tp.is_verified, false) or o.consented_at is not null) and not public.source_test_account(tp.id) and not public.account_is_closed(tp.id)
          and tp.id not in ('ee09e8be-adb6-4fd6-8122-f53f98e5b6d5', '7e002573-da0e-4fd4-bd62-1c54f930e5d3')
          and tp.id not in (tA, tB, tD, tE, tF, tR)));
    r := r || pg_temp.chk('C2', 'every cohort case: policy 1, made by the cohort migration, NOT_STARTED, reference TL-SG-nnnnnn',
      (select count(*)::text from public.safeguarding_cases where applicable_policy_version = 1 and created_by_process = 'cohort_migration' and current_status = 'NOT_STARTED' and internal_case_reference ~ '^TL-SG-[0-9]{6}$'), n::text);
    insert into public.safeguarding_cases (tutor_id, applicable_policy_version, created_by_process)
    select tp.id, 1, 'cohort_migration' from public.tutor_profiles tp left join public.tutor_onboarding o on o.tutor_id = tp.id
     where (coalesce(tp.is_verified, false) or o.consented_at is not null) and not public.source_test_account(tp.id) and not public.account_is_closed(tp.id)
       and tp.id not in ('ee09e8be-adb6-4fd6-8122-f53f98e5b6d5'::uuid, '7e002573-da0e-4fd4-bd62-1c54f930e5d3'::uuid) and tp.id not in (tA, tB, tD, tE, tF, tR)
    on conflict (tutor_id) do nothing;
    r := r || pg_temp.chk('C3', 'running the cohort insert again adds nothing', (select count(*)::text from public.safeguarding_cases), n::text);
    insert into public.safeguarding_cases (tutor_id, applicable_policy_version) values (tB, 1) returning id into v_caseB;
    insert into public.safeguarding_cases (tutor_id, applicable_policy_version) values (tD, 1) returning id into v_caseD;
    r := r || pg_temp.chk('C4', 'two new cases get the next two references', (select (substr(b.internal_case_reference, 7)::int - substr(a.internal_case_reference, 7)::int)::text from public.safeguarding_cases a, public.safeguarding_cases b where a.id = v_caseB and b.id = v_caseD), '1');
    begin
      insert into public.safeguarding_cases (tutor_id, applicable_policy_version) values (tB, 1);
      r := r || 'C5 FAIL a second case for one tutor' || E'\n';
    exception when unique_violation then
      r := r || 'C5 one case per tutor: a second is refused ok' || E'\n';
    end;
    r := r || pg_temp.has('C6', 'the tutor cannot open a case', pg_temp.run_as(tA, format('insert into public.safeguarding_cases (tutor_id, applicable_policy_version) values (%L, 1) returning 1::text', tA)), 'ERR:%');
    r := r || pg_temp.has('C7', 'the tutor cannot change their case', pg_temp.run_as(tB, format('update public.safeguarding_cases set current_status = ''COMPLETED'' where id = %L returning 1::text', v_caseB)), 'ERR:%');
    r := r || pg_temp.has('C8', 'nor delete it', pg_temp.run_as(tB, format('delete from public.safeguarding_cases where id = %L returning 1::text', v_caseB)), 'ERR:%');
    begin
      update public.safeguarding_cases set internal_case_reference = 'TL-SG-999999' where id = v_caseB;
      r := r || 'C9 FAIL a reference was changed' || E'\n';
    exception when others then
      r := r || pg_temp.has('C9', 'a case keeps its reference, even for the owner', sqlerrm, '%keeps its tutor, reference%');
    end;
    begin
      delete from public.safeguarding_cases where id = v_caseB;
      r := r || 'C10 FAIL a case was deleted' || E'\n';
    exception when others then
      r := r || pg_temp.has('C10', 'a case is never deleted', sqlerrm, '%never deleted%');
    end;

    -- ============================== D. decisions ==============================
    r := r || pg_temp.has('D1', 'NOT_APPLICABLE cannot be stored as a decision', pg_temp.dec(tB, 'NRSO', 'NOT_APPLICABLE', null, null, null), 'ERR:%check constraint%');
    r := r || pg_temp.has('D2', 'VERIFIED without a reviewer is refused', pg_temp.dec(tB, 'CRIMINAL_BACKGROUND', 'VERIFIED', null, 'SAPS_69I_REPORT', null), 'ERR:%verification officer or super admin%');
    r := r || pg_temp.has('D2b', 'VERIFIED by an officer but naming no evidence is refused', pg_temp.dec(tB, 'CRIMINAL_BACKGROUND', 'VERIFIED', null, null, v_off), 'ERR:%safeguarding_decision_verified_complete%');
    r := r || pg_temp.has('D3', 'VERIFIED by a support agent is refused', pg_temp.dec(tB, 'CRIMINAL_BACKGROUND', 'VERIFIED', null, 'SAPS_69I_REPORT', v_sup), 'ERR:%verification officer or super admin%');
    r := r || pg_temp.has('D4', 'a Huru report does not satisfy the criminal check under policy v1', pg_temp.dec(tB, 'CRIMINAL_BACKGROUND', 'VERIFIED', null, 'HURU_CRIMINAL_REPORT', v_off), 'ERR:%does not accept HURU_CRIMINAL_REPORT%');
    r := r || pg_temp.has('D5', 'NRSO VERIFIED under Form 7 (awaiting confirmation) is refused', pg_temp.dec(tB, 'NRSO', 'VERIFIED', 'NRSO_FORM_7_INDIVIDUAL', 'NRSO_CLEARANCE', v_off), 'ERR:%not approved%');
    r := r || pg_temp.has('D6', 'NRSO VERIFIED under an independent certificate (awaiting confirmation) is refused', pg_temp.dec(tB, 'NRSO', 'VERIFIED', 'INDEPENDENT_CERTIFICATE_ACCEPTANCE', 'NRSO_CLEARANCE', v_off), 'ERR:%not approved%');
    r := r || pg_temp.has('D7', 'NCPR VERIFIED under the NRSO form is refused', pg_temp.dec(tB, 'NCPR', 'VERIFIED', 'NRSO_FORM_8_ORGANISATION', 'NCPR_CLEARANCE', v_off), 'ERR:%not approved%');
    r := r || pg_temp.has('D8', 'NRSO VERIFIED with no pathway is refused', pg_temp.dec(tB, 'NRSO', 'VERIFIED', null, 'NRSO_CLEARANCE', v_off), 'ERR:%not approved%');
    r := r || pg_temp.has('D9', 'evidence of the wrong kind for the check is refused', pg_temp.dec(tB, 'NCPR', 'VERIFIED', 'NCPR_FORM_29_ORGANISATION', 'NRSO_CLEARANCE', v_off), 'ERR:%safeguarding_decision_evidence_fits_check%');
    r := r || pg_temp.chk('D10', 'a complete set (SAPS 69(i); NRSO Form 8; NCPR Form 29) by an officer is accepted', pg_temp.full_set(tD, v_off), 'ok/ok/ok');
    select id into v_dec from public.safeguarding_verification_decisions where tutor_id = tD and check_type = 'NRSO';
    begin
      update public.safeguarding_verification_decisions set decision = 'RESTRICTED' where id = v_dec;
      r := r || 'D11 FAIL a decision was changed' || E'\n';
    exception when others then
      r := r || pg_temp.has('D11', 'a decision is never changed, even by the owner', sqlerrm, '%append-only%');
    end;
    begin
      delete from public.safeguarding_verification_decisions where id = v_dec;
      r := r || 'D12 FAIL a decision was deleted' || E'\n';
    exception when others then
      r := r || pg_temp.has('D12', 'nor deleted', sqlerrm, '%append-only%');
    end;
    begin
      truncate public.safeguarding_verification_decisions;
      r := r || 'D13 FAIL the decisions were truncated' || E'\n';
    exception when others then
      r := r || pg_temp.has('D13', 'nor truncated', sqlerrm, 'safeguarding_verification_decisions is append-only');
    end;
    r := r || pg_temp.has('D14', 'a correction must supersede a decision of the same tutor and check', pg_temp.dec(tB, 'NRSO', 'RESTRICTED', null, null, null, null, v_dec), 'ERR:%same tutor and check%');
    r := r || pg_temp.has('D15', 'a tutor cannot record a decision', pg_temp.run_as(tB, format('insert into public.safeguarding_verification_decisions (tutor_id, check_type, decision, applicable_policy_version) values (%L, ''NRSO'', ''UNDER_REVIEW'', 1) returning 1::text', tB)), 'ERR:%');
    r := r || pg_temp.has('D16', 'an officer cannot write one directly through the API either', pg_temp.run_as(v_off, format('insert into public.safeguarding_verification_decisions (tutor_id, check_type, decision, applicable_policy_version) values (%L, ''NRSO'', ''UNDER_REVIEW'', 1) returning 1::text', tB)), 'ERR:%');
    begin
      set local role service_role;
      insert into public.safeguarding_verification_decisions (tutor_id, check_type, decision, applicable_policy_version) values (tB, 'NRSO', 'UNDER_REVIEW', 1);
      reset role;
      r := r || 'D17 FAIL the server key wrote a decision directly' || E'\n';
    exception when others then
      reset role;
      r := r || pg_temp.has('D17', 'nor the server key directly (no grant on dev; the guard if a grant appears)', 'refused: ' || sqlerrm, 'refused: %');
    end;
    r := r || pg_temp.chk('D18', 'a pathway approval marks no check done: tB has no decision and no counting check',
      (public.safeguarding_capabilities_for(tB) -> 'checks_counting')::text, '{"NRSO": false, "NCPR": false, "CERTIFIED_IDENTITY": false, "CRIMINAL_BACKGROUND": false}'::jsonb::text);

    -- ============================== K. capabilities ==============================
    r := r || pg_temp.chk('K1', 'tA (not approved): state A, may edit but not accept', (public.safeguarding_capabilities_for(tA) ->> 'state') || ' ' || (public.safeguarding_capabilities_for(tA) #>> '{capabilities,can_edit_profile}') || ' ' || (public.safeguarding_capabilities_for(tA) #>> '{capabilities,can_accept_eligible_booking}'), 'A true false');
    r := r || pg_temp.chk('K2', 'tB (approved, nothing verified): state B, may publish, may not teach a minor', (public.safeguarding_capabilities_for(tB) ->> 'state') || ' ' || (public.safeguarding_capabilities_for(tB) #>> '{capabilities,can_publish_profile}') || ' ' || (public.safeguarding_capabilities_for(tB) #>> '{capabilities,can_teach_minor}'), 'B true false');
    r := r || pg_temp.chk('K3', 'tD (all three verified): state D, may teach a minor and accept', (public.safeguarding_capabilities_for(tD) ->> 'state') || ' ' || (public.safeguarding_capabilities_for(tD) #>> '{capabilities,can_teach_minor}') || ' ' || (public.safeguarding_capabilities_for(tD) #>> '{capabilities,can_accept_eligible_booking}'), 'D true true');
    r := r || pg_temp.chk('K4', 'tE set up like tD', pg_temp.full_set(tE, v_off), 'ok/ok/ok');
    select id into v_dec from public.safeguarding_verification_decisions where tutor_id = tE and check_type = 'NRSO';
    r := r || pg_temp.chk('K5', 'then a RESTRICTED NRSO decision supersedes the verified one', pg_temp.dec(tE, 'NRSO', 'RESTRICTED', null, null, null, null, v_dec), 'ok');
    r := r || pg_temp.chk('K6', 'tE: state E, may not teach a minor; the history keeps both rows', (public.safeguarding_capabilities_for(tE) ->> 'state') || ' ' || (public.safeguarding_capabilities_for(tE) #>> '{capabilities,can_teach_minor}') || ' ' || (select count(*)::text from public.safeguarding_verification_decisions where tutor_id = tE and check_type = 'NRSO'), 'E false 2');
    r := r || pg_temp.chk('K7', 'tF set up like tD', pg_temp.full_set(tF, v_off), 'ok/ok/ok');
    t := pg_temp.run_as(v_off, format('select public.place_safety_hold(%L, ''fixture hold'')::text', tF));
    r := r || pg_temp.chk('K8', 'tF on a safety hold: state F, may not even edit', (public.safeguarding_capabilities_for(tF) ->> 'state') || ' ' || (public.safeguarding_capabilities_for(tF) #>> '{capabilities,can_edit_profile}'), 'F false');
    r := r || pg_temp.chk('K9', 'tR: a criminal check past renewal, plus NRSO and NCPR',
      pg_temp.dec(tR, 'CRIMINAL_BACKGROUND', 'VERIFIED', null, 'SAPS_365_CERTIFICATE', v_off, now() - interval '1 day') || '/' ||
      pg_temp.dec(tR, 'NRSO', 'VERIFIED', 'NRSO_FORM_8_ORGANISATION', 'NRSO_CLEARANCE', v_off) || '/' || pg_temp.dec(tR, 'NCPR', 'VERIFIED', 'NCPR_FORM_29_ORGANISATION', 'NCPR_CLEARANCE', v_off), 'ok/ok/ok');
    r := r || pg_temp.chk('K10', 'tR: state E (renewal is due), criminal does not count', (public.safeguarding_capabilities_for(tR) ->> 'state') || ' ' || (public.safeguarding_capabilities_for(tR) #>> '{checks_counting,CRIMINAL_BACKGROUND}'), 'E false');
    r := r || pg_temp.chk('K11', 'nobody is in state C: the restricted adult pathway is off', (select count(*)::text from (values (tA), (tB), (tD), (tE), (tF), (tR)) x(id) where public.safeguarding_capabilities_for(x.id) ->> 'state' = 'C'), '0');
    r := r || pg_temp.chk('K12', 'not a tutor: no capabilities', coalesce(public.safeguarding_capabilities_for(v_l)::text, 'null'), 'null');
    r := r || pg_temp.chk('K13', 'the tutor reads their own (my_safeguarding_capabilities)', pg_temp.run_as(tD, 'select (public.my_safeguarding_capabilities() ->> ''state'') || '' '' || (public.my_safeguarding_capabilities() ->> ''tutor_id'')'), 'D ' || tD);
    r := r || pg_temp.has('K14', 'a tutor cannot read another tutor''s', pg_temp.run_as(tB, format('select public.admin_safeguarding_capabilities(%L)::text', tD)), 'ERR:%not allowed%');
    r := r || pg_temp.has('K15', 'nor a support agent', pg_temp.run_as(v_sup, format('select public.admin_safeguarding_capabilities(%L)::text', tD)), 'ERR:%not allowed%');
    r := r || pg_temp.chk('K16', 'a verification officer can', pg_temp.run_as(v_off, format('select public.admin_safeguarding_capabilities(%L) ->> ''state''', tD)), 'D');
    r := r || pg_temp.chk('K17', 'the internal function is closed to signed-in users and visitors', has_function_privilege('authenticated', 'public.safeguarding_capabilities_for(uuid)', 'execute')::text || '/' || has_function_privilege('anon', 'public.safeguarding_capabilities_for(uuid)', 'execute')::text || '/' || has_function_privilege('authenticated', 'public.safeguarding_booking_problem(uuid)', 'execute')::text, 'false/false/false');
    r := r || pg_temp.chk('K18', 'a learner gets null from my_safeguarding_capabilities', pg_temp.run_as(v_l, 'select public.my_safeguarding_capabilities()::text'), 'null');

    -- ============================== G. the gates, switch OFF then ON ==============================
    r := r || pg_temp.chk('G1', 'OFF: the request gate is the police check (tB has no certificate)', public.safeguarding_booking_problem(tB), 'police_clearance_missing');
    r := r || pg_temp.chk('G2', 'OFF: even tD (screened) still needs a police certificate', public.safeguarding_booking_problem(tD), 'police_clearance_missing');
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'safeguarding_enforcement_on';
    r := r || pg_temp.chk('G3', 'ON: police_clearance_problem answers nothing', coalesce(public.police_clearance_problem(tB), 'none'), 'none');
    r := r || pg_temp.chk('G4', 'ON: the gate answers per state (A B D E F R)',
      concat_ws(' ', coalesce(public.safeguarding_booking_problem(tA), 'ok'), coalesce(public.safeguarding_booking_problem(tB), 'ok'), coalesce(public.safeguarding_booking_problem(tD), 'ok'),
                     coalesce(public.safeguarding_booking_problem(tE), 'ok'), coalesce(public.safeguarding_booking_problem(tF), 'ok'), coalesce(public.safeguarding_booking_problem(tR), 'ok')),
      'safeguarding_not_eligible safeguarding_not_eligible ok safeguarding_not_eligible safeguarding_suspended safeguarding_not_eligible');
    set local role service_role;
    begin perform public.claim_session_request(gen_random_uuid(), tB); t := 'claimed'; exception when others then t := sqlerrm; end;
    begin perform public.claim_session_request(gen_random_uuid(), tD); t2 := 'claimed'; exception when others then t2 := sqlerrm; end;
    reset role;
    r := r || pg_temp.chk('G5', 'ON: claiming as tB is refused with the safeguarding token', t, 'safeguarding_not_eligible');
    r := r || pg_temp.has('G6', 'ON: tD passes the gate (and stops only at the made-up request)', t2, '%');
    r := r || pg_temp.chk('G6b', '... so tD''s refusal is not a safeguarding or police one', (t2 not like '%safeguarding%' and t2 not like '%police%')::text, 'true');
    perform set_config('request.jwt.claims', json_build_object('sub', tB, 'role', 'authenticated')::text, true);
    begin perform public.accept_session_request(gen_random_uuid()); t := 'accepted'; exception when others then t := sqlerrm; end;
    perform set_config('request.jwt.claims', json_build_object('sub', tF, 'role', 'authenticated')::text, true);
    begin perform public.accept_session_request(gen_random_uuid()); t2 := 'accepted'; exception when others then t2 := sqlerrm; end;
    r := r || pg_temp.chk('G7', 'ON: accepting as tB, then as tF', t || ' / ' || t2, 'safeguarding_not_eligible / safeguarding_suspended');
    -- tB has an ID and nothing else police-related: ON, approval and sign-up no longer ask for police
    insert into public.tutor_onboarding (tutor_id, track, consented_at, consent_version) values (tA, 'experienced', now(), 'fixture')
      on conflict (tutor_id) do update set track = excluded.track, consented_at = excluded.consented_at;
    insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status) values
      (tA, 'identity_doc', 'fixture/' || gen_random_uuid(), 'verified'), (tA, 'proof_of_experience', 'fixture/' || gen_random_uuid(), 'verified');
    j := public.tutor_readiness(tA);
    r := r || pg_temp.chk('G8', 'ON: tutor_readiness names no police reason', (select count(*)::text from jsonb_array_elements_text(j -> 'reasons') x where x like 'police%'), '0');
    r := r || pg_temp.chk('G9', 'ON: scan approval asks for no police file and no police read', (select count(*)::text from unnest(public.scan_approval_problems(tA)) x where x like '%police%'), '0');
    update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'safeguarding_enforcement_on';
    j := public.tutor_readiness(tA);
    r := r || pg_temp.chk('G10', 'OFF again: tutor_readiness asks for the police certificate as before', (select string_agg(x, ',') from jsonb_array_elements_text(j -> 'reasons') x where x like 'police%'), 'police_missing');
    r := r || pg_temp.chk('G11', 'OFF again: scan approval asks for the police file and its reading', (select string_agg(x, ',' order by x) from unnest(public.scan_approval_problems(tA)) x where x like '%police%'), 'missing:police_clearance,police_result_not_read_by_a_person');
    r := r || pg_temp.chk('G12', 'OFF again: the gate is the police check', public.safeguarding_booking_problem(tD), 'police_clearance_missing');

    -- ============================== R. two-user row access ==============================
    insert into public.safeguarding_cases (tutor_id, applicable_policy_version) values (tE, 1);
    r := r || pg_temp.chk('R1', 'tB reads exactly their own case', pg_temp.run_as(tB, 'select count(*)::text || '' '' || bool_and(tutor_id = auth.uid())::text from public.safeguarding_cases'), '1 true');
    r := r || pg_temp.chk('R2', 'tD reads their own case and not tB''s', pg_temp.run_as(tD, format('select count(*) filter (where tutor_id = %L)::text || '' '' || count(*) filter (where tutor_id = %L)::text from public.safeguarding_cases', tD, tB)), '1 0');
    r := r || pg_temp.chk('R3', 'tD reads their own three decisions, none of tE''s', pg_temp.run_as(tD, format('select count(*) filter (where tutor_id = %L)::text || '' '' || count(*) filter (where tutor_id <> %L)::text from public.safeguarding_verification_decisions', tD, tD)), '3 0');
    r := r || pg_temp.chk('R4', 'tE reads their own four decisions, none of tD''s', pg_temp.run_as(tE, format('select count(*) filter (where tutor_id = %L)::text || '' '' || count(*) filter (where tutor_id <> %L)::text from public.safeguarding_verification_decisions', tE, tE)), '4 0');
    -- reviewed_by, supporting_evidence_reference and confidential_notes_reference are not granted to any API role: the case screens read them through
    -- their own functions (phase 4), so neither a tutor nor an officer selects them directly
    r := r || pg_temp.has('R5', 'a tutor cannot read the confidential notes reference, even on their own decision', pg_temp.run_as(tD, 'select count(confidential_notes_reference)::text from public.safeguarding_verification_decisions'), 'ERR:%permission denied%');
    r := r || pg_temp.chk('R6', 'a tutor reads no policy, pathway or policy history', pg_temp.run_as(tD, 'select (select count(*) from public.safeguarding_policy_versions) || ''/'' || (select count(*) from public.safeguarding_pathways) || ''/'' || (select count(*) from public.safeguarding_policy_events)'), '0/0/0');
    r := r || pg_temp.chk('R7', 'a learner reads no case and no decision', pg_temp.run_as(v_l, 'select (select count(*) from public.safeguarding_cases) || ''/'' || (select count(*) from public.safeguarding_verification_decisions)'), '0/0');
    r := r || pg_temp.chk('R8', 'a support agent reads none of it', pg_temp.run_as(v_sup, 'select (select count(*) from public.safeguarding_cases) || ''/'' || (select count(*) from public.safeguarding_verification_decisions) || ''/'' || (select count(*) from public.safeguarding_pathways)'), '0/0/0');
    r := r || pg_temp.chk('R9', 'the officer reads every case, every decision, the policy and its pathways',
      pg_temp.run_as(v_off, 'select ((select count(*) from public.safeguarding_cases) = (select count(*) from public.safeguarding_cases c where true))::text || ''/'' || (select count(*) from public.safeguarding_verification_decisions) || ''/'' || (select count(*) from public.safeguarding_policy_versions) || ''/'' || (select count(*) from public.safeguarding_pathways)'),
      'true/' || (select count(*)::text from public.safeguarding_verification_decisions) || '/1/7');
    r := r || pg_temp.has('R5b', 'nor the reviewer or the evidence reference', pg_temp.run_as(tD, 'select count(reviewed_by)::text from public.safeguarding_verification_decisions') || ' / ' || pg_temp.run_as(tD, 'select count(supporting_evidence_reference)::text from public.safeguarding_verification_decisions'), 'ERR:%permission denied% / ERR:%permission denied%');
    r := r || pg_temp.chk('R9b', '... the officer sees all the cases the owner sees', pg_temp.run_as(v_off, 'select count(*)::text from public.safeguarding_cases'), (select count(*)::text from public.safeguarding_cases));
    r := r || pg_temp.has('R10', 'a signed-out visitor reads nothing (no grant)', pg_temp.run_anon('select count(*)::text from public.safeguarding_cases'), 'ERR:%permission denied%');
    r := r || pg_temp.has('R11', 'nor decisions', pg_temp.run_anon('select count(*)::text from public.safeguarding_verification_decisions'), 'ERR:%permission denied%');
    r := r || pg_temp.has('R12', 'nor pathways', pg_temp.run_anon('select count(*)::text from public.safeguarding_pathways'), 'ERR:%permission denied%');
    r := r || pg_temp.chk('R13', 'row security is on for all five new tables',
      (select string_agg(c.relname || '=' || c.relrowsecurity::text, ' ' order by c.relname) from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname like 'safeguarding\_%' and c.relkind = 'r'),
      'safeguarding_cases=true safeguarding_pathways=true safeguarding_policy_events=true safeguarding_policy_versions=true safeguarding_verification_decisions=true');
    r := r || pg_temp.chk('R14', 'no signed-in user may insert, update or delete any of them',
      (select count(*)::text from information_schema.role_table_grants where table_schema = 'public' and table_name like 'safeguarding\_%' and grantee in ('authenticated', 'anon') and privilege_type in ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE')), '0');
    r := r || pg_temp.chk('R14b', 'the server key has no write right either (revoked by name)',
      (select count(*)::text from information_schema.role_table_grants where table_schema = 'public' and table_name like 'safeguarding\_%' and grantee = 'service_role'), '0');
    r := r || pg_temp.chk('R15', 'the case-reference sequence is closed to signed-in users', has_sequence_privilege('authenticated', 'public.safeguarding_case_ref_seq', 'usage')::text, 'false');
  exception when others then
    r := r || E'ABORT before the end: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%' or l like 'ABORT%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  perform set_config('test.report', format(E'SAFEGUARDING PHASE 1 PROOF (rolled back): %s lines, %s FAIL/ABORT\n%s', nlines, nfail, r), true);
end $$;
