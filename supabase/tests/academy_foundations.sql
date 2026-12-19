-- Rolled-back test of 20261228100000_academy_foundations.sql (Tutorlage Academy, phase 1D foundations). Made-up people, undone with everything else.
-- Every line ends "ok" or "FAIL (want ...)". The runner (a generated DO block) raises the report at the end, which rolls everything back.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  ad uuid := gen_random_uuid(); ad2 uuid := gen_random_uuid(); rv uuid := gen_random_uuid();
  t1 uuid := gen_random_uuid(); t2 uuid := gen_random_uuid(); t3 uuid := gen_random_uuid();
  j jsonb; v text; au uuid; nfail int; nlines int;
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

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (ad,  z, 'authenticated', 'authenticated', 'acad.ad.'  || ad  || '@example.invalid', jsonb_build_object('first_name', 'Ada', 'date_of_birth', adult), '{}'),
    (ad2, z, 'authenticated', 'authenticated', 'acad.ad2.' || ad2 || '@example.invalid', jsonb_build_object('first_name', 'Bea', 'date_of_birth', adult), '{}'),
    (rv,  z, 'authenticated', 'authenticated', 'acad.rv.'  || rv  || '@example.invalid', jsonb_build_object('first_name', 'Rev', 'date_of_birth', adult), '{}'),
    (t1,  z, 'authenticated', 'authenticated', 'acad.t1.'  || t1  || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tia', 'date_of_birth', adult), '{}'),
    (t2,  z, 'authenticated', 'authenticated', 'acad.t2.'  || t2  || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tom', 'date_of_birth', adult), '{}'),
    (t3,  z, 'authenticated', 'authenticated', 'acad.t3.'  || t3  || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tess', 'date_of_birth', adult), '{}');
  insert into public.admin_profiles (id, first_name, surname, email, admin_role) values
    (ad,  'Ada', 'Admin', 'acad.ad.'  || ad  || '@example.invalid', 'super_admin'),
    (ad2, 'Bea', 'Admin', 'acad.ad2.' || ad2 || '@example.invalid', 'super_admin'),
    (rv,  'Rev', 'Viewer', 'acad.rv.' || rv  || '@example.invalid', 'support_agent');

  -- t1 has a verified subject (made before the Academy); t2 has none; t3 has a verified one in another curriculum
  set local session_replication_role = replica;
  insert into public.tutor_subject_competencies (tutor_id, subject_name, subject_key, curriculum, min_grade_level, max_grade_level, verification_status) values
    (t1, 'Mathematics', public.subject_key('Mathematics'), 'caps', 'Grade 8', 'Grade 10', 'verified'),
    (t3, 'Physical Sciences', public.subject_key('Physical Sciences'), 'cambridge', 'Grade 10', 'Grade 12', 'verified'),
    (t2, 'Life Sciences', public.subject_key('Life Sciences'), 'caps', 'Grade 10', 'Grade 12', 'pending');
  set local session_replication_role = origin;

  -- 1. switches off, gate cannot be switched on
  r := r || pg_temp.chk('A1', 'every academy switch starts off except the CEO''s two recorded approvals (D30; the four of this release and any added by later releases)', (select (count(*) filter (where setting_value = 'false'::jsonb))::text || '/' || count(*)::text || ' ' || (count(*) >= 4)::text from public.system_settings where setting_key like 'academy\_%' and setting_key not in ('academy_consent_text_approved', 'academy_retention_schedule_approved')), (select count(*)::text || '/' || count(*)::text || ' true' from public.system_settings where setting_key like 'academy\_%' and setting_key not in ('academy_consent_text_approved', 'academy_retention_schedule_approved')));
  v := 'ok';
  begin
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_gate_on';
    v := 'SWITCHED ON';
  exception when others then v := split_part(sqlerrm, ':', 1); end;
  r := r || pg_temp.chk('A2', 'the gate refuses to go on while it is not ready', v, 'academy_gate_not_ready');
  j := public.academy_gate_readiness();
  r := r || pg_temp.chk('A3', 'readiness says not ready and names what is missing', (j ->> 'ready') || ' ' || (jsonb_array_length(j -> 'missing') >= 3)::text, 'false true');

  -- 2. the dry run writes nothing
  j := (pg_temp.run_as(ad, 'select public.admin_academy_legacy_dry_run()::text'))::jsonb;
  r := r || pg_temp.chk('B1', 'dry run counts our two verified tutors as would-be legacy (at least)', (((j ->> 'would_be_legacy')::int) >= 2)::text, 'true');
  r := r || pg_temp.chk('B2', 'dry run wrote nothing', (select count(*)::text from public.tutor_teaching_stage), '0');
  r := r || pg_temp.chk('B3', 'a non-super admin cannot run it', pg_temp.run_as(rv, 'select public.admin_academy_legacy_dry_run()::text'), 'ERR: not allowed');
  r := r || pg_temp.chk('B4', 'a tutor cannot run it', pg_temp.run_as(t1, 'select public.admin_academy_legacy_dry_run()::text'), 'ERR: not allowed');

  -- 3. legacy classification: keeps the subject and grade, claims no competence, accounts alone get nothing
  j := (pg_temp.run_as(ad, 'select public.admin_academy_apply_legacy()::text'))::jsonb;
  r := r || pg_temp.chk('C1', 'a tutor authorised before the Academy is legacy', (select stage from public.tutor_teaching_stage where tutor_id = t1), 'legacy');
  r := r || pg_temp.chk('C2', 'a tutor with only a PENDING subject is not_started', (select stage from public.tutor_teaching_stage where tutor_id = t2), 'not_started');
  r := r || pg_temp.chk('C3', 'not_started has no scope at all', (select count(*)::text from public.tutor_teaching_scopes where tutor_id = t2), '0');
  r := r || pg_temp.chk('C4', 'the legacy scope keeps subject, curriculum and grades, with no teaching competence claimed',
        (select subject_name || '/' || curriculum || '/' || min_grade || '-' || max_grade || '/' || subject_competency || '/' || teaching_competency || '/' || delivery_environment
           from public.tutor_teaching_scopes where tutor_id = t1), 'Mathematics/caps/Grade 8-Grade 10/legacy/not_assessed/one_to_one_online');
  r := r || pg_temp.chk('C5', 'running it again changes nothing', ((pg_temp.run_as(ad, 'select public.admin_academy_apply_legacy()::text'))::jsonb ->> 'legacy'), '0');
  r := r || pg_temp.chk('C6', 'history was written for the change', (select count(*)::text from public.tutor_teaching_stage_history where tutor_id = t1), '1');
  v := 'ok';
  begin update public.tutor_teaching_stage_history set reason = 'x' where tutor_id = t1; v := 'CHANGED';
  exception when others then v := split_part(sqlerrm, ':', 1); end;
  r := r || pg_temp.chk('C7', 'history cannot be changed', v, 'append_only');

  -- 4. Established needs real-world observed evidence
  v := 'ok';
  begin update public.tutor_teaching_stage set stage = 'established' where tutor_id = t1; v := 'ESTABLISHED';
  exception when others then v := split_part(sqlerrm, ':', 1); end;
  r := r || pg_temp.chk('D1', 'a legacy tutor cannot become Established on nothing', v, 'established_needs_observed_real_world_evidence');
  insert into public.academy_evidence (tutor_id, evidence_type, competency, rating, note) values (t1, 'simulation', 'explanation', 4, 'Adult role play: clear explanation');
  insert into public.academy_evidence (tutor_id, evidence_type, competency, rating, note) values (t1, 'supplementary', 'lesson_design', 4, 'Lesson plan and debrief were strong');
  v := 'ok';
  begin update public.tutor_teaching_stage set stage = 'established' where tutor_id = t1; v := 'ESTABLISHED';
  exception when others then v := split_part(sqlerrm, ':', 1); end;
  r := r || pg_temp.chk('D2', 'simulation and supplementary evidence still do not award it', v, 'established_needs_observed_real_world_evidence');
  v := 'ok';
  begin insert into public.academy_evidence (tutor_id, evidence_type, competency, rating, note) values (t1, 'real_world_observed', 'explanation', 4, 'Observed a real lesson with consent');
        v := 'INSERTED'; exception when others then v := split_part(sqlerrm, ':', 1); end;
  r := r || pg_temp.chk('D3', 'real-world evidence needs a consent reference', v, 'new row for relation "academy_evidence" violates check constraint "academy_real_world_has_consent"');
  insert into public.academy_evidence (tutor_id, evidence_type, competency, rating, note, consent_reference) values (t1, 'real_world_observed', 'explanation', 2, 'Observed real lesson, rated low', 'consent-001');
  v := 'ok';
  begin update public.tutor_teaching_stage set stage = 'established' where tutor_id = t1; v := 'ESTABLISHED';
  exception when others then v := split_part(sqlerrm, ':', 1); end;
  r := r || pg_temp.chk('D4', 'observed evidence rated below 3 does not award it', v, 'established_needs_observed_real_world_evidence');
  insert into public.academy_evidence (tutor_id, evidence_type, competency, rating, note, consent_reference) values (t1, 'real_world_observed', 'diagnostic_judgement', 3, 'Observed real lesson, competent', 'consent-002');
  v := 'ok';
  begin update public.tutor_teaching_stage set stage = 'established' where tutor_id = t1; v := 'ESTABLISHED';
  exception when others then v := split_part(sqlerrm, ':', 1); end;
  r := r || pg_temp.chk('D4b', 'observed evidence with no spot check by a second reviewer does not award it (PM line 218, amendment A8)', v, 'established_needs_spot_check');
  insert into public.academy_evidence_checks (evidence_id, tutor_id, checker_id, outcome, note)
    select e.id, e.tutor_id, ad2, 'confirmed', 'Second reviewer confirmed the observed lesson' from public.academy_evidence e where e.tutor_id = t1 and e.rating >= 3 and e.evidence_type = 'real_world_observed' limit 1;
  update public.tutor_teaching_stage set stage = 'established' where tutor_id = t1;
  r := r || pg_temp.chk('D5', 'with observed real-world evidence at 3 or more and a spot check by a second reviewer it is allowed', (select stage from public.tutor_teaching_stage where tutor_id = t1), 'established');

  -- 5. reviewer authorisation is by scope; admin authority alone is not enough
  r := r || pg_temp.chk('E1', 'a super administrator with no authorisation may not review', public.academy_reviewer_covers(ad, 'pedagogical', 'mathematics', 'caps', 'Grade 9', 'explanation')::text, 'false');
  au := (pg_temp.run_as(ad, format('select public.admin_academy_authorise_reviewer(%L, ''pedagogical'', ''mathematics'', ''caps'', ''Grade 8'', ''Grade 10'', ''{}'', ''Taught Grade 8 to 10 maths for years'')::text', ad2)))::uuid;
  r := r || pg_temp.chk('E2', 'authorised but benchmark not passed: still not covered', public.academy_reviewer_covers(ad2, 'pedagogical', 'mathematics', 'caps', 'Grade 9', 'explanation')::text, 'false');
  r := r || pg_temp.chk('E3', 'a reviewer cannot record their own benchmark pass', pg_temp.run_as(ad2, format('select public.admin_academy_record_benchmark_pass(%L)::text', au)), 'ERR: not_your_own_benchmark');
  perform pg_temp.run_as(ad, format('select public.admin_academy_record_benchmark_pass(%L)::text', au));
  r := r || pg_temp.chk('E5', 'after the benchmark the reviewer covers Grade 9 mathematics CAPS', public.academy_reviewer_covers(ad2, 'pedagogical', 'mathematics', 'caps', 'Grade 9', 'explanation')::text, 'true');
  r := r || pg_temp.chk('E6', 'not Grade 12', public.academy_reviewer_covers(ad2, 'pedagogical', 'mathematics', 'caps', 'Grade 12', 'explanation')::text, 'false');
  r := r || pg_temp.chk('E7', 'not another subject', public.academy_reviewer_covers(ad2, 'pedagogical', 'physical sciences', 'caps', 'Grade 9', 'explanation')::text, 'false');
  r := r || pg_temp.chk('E8', 'not another curriculum', public.academy_reviewer_covers(ad2, 'pedagogical', 'mathematics', 'cambridge', 'Grade 9', 'explanation')::text, 'false');
  r := r || pg_temp.chk('E9', 'not another reviewer type', public.academy_reviewer_covers(ad2, 'academic', 'mathematics', 'caps', 'Grade 9', 'explanation')::text, 'false');
  r := r || pg_temp.chk('E10', 'a support agent cannot grant authorisations', pg_temp.run_as(rv, format('select public.admin_academy_authorise_reviewer(%L, ''academic'', null, null, null, null, ''{}'', ''Trying to grant myself rights'')::text', rv)), 'ERR: not allowed');

  -- 6. what the tutor sees
  r := r || pg_temp.chk('F1', 'with the Academy off the tutor sees nothing', pg_temp.run_as(t1, 'select (public.my_academy_status() ->> ''available'')'), 'false');
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_enabled';
  j := (pg_temp.run_as(t3, 'select public.my_academy_status()::text'))::jsonb;
  r := r || pg_temp.chk('F2', 'a legacy tutor sees legacy and the scope they already had', (j ->> 'stage') || ' ' || (j ->> 'legacy') || ' ' || jsonb_array_length(j -> 'scopes') || ' ' || (j -> 'scopes' -> 0 ->> 'curriculum'), 'legacy true 1 cambridge');
  r := r || pg_temp.chk('F3', 'a non-tutor cannot ask', pg_temp.run_as(ad, 'select public.my_academy_status()::text'), 'ERR: not_a_tutor');
  perform pg_temp.run_as(t2, 'select public.log_my_academy_event(''academy_opened'')');
  r := r || pg_temp.chk('F4', 'an opening event is logged with the stage', (select event || ' ' || stage from public.academy_events where tutor_id = t2), 'academy_opened not_started');
  r := r || pg_temp.chk('F5', 'an event a tutor may not send is refused', pg_temp.run_as(t2, 'select public.log_my_academy_event(''assessment_passed'')'), 'ERR: event_not_allowed');

  -- 7. no browser can read the tables
  r := r || pg_temp.chk('G1', 'a tutor cannot read the stage table directly', pg_temp.run_as(t1, 'select count(*)::text from public.tutor_teaching_stage'), 'ERR: permission denied for table tutor_teaching_stage');
  r := r || pg_temp.chk('G2', 'nor the evidence', pg_temp.run_as(t1, 'select count(*)::text from public.academy_evidence'), 'ERR: permission denied for table academy_evidence');

  -- 8. readiness becomes true only when everything is in place
  j := (pg_temp.run_as(ad, 'select public.admin_academy_overview()::text'))::jsonb;
  r := r || pg_temp.chk('H1', 'overview shows nine processes, none in place', jsonb_array_length(j -> 'processes') || ' ' || (select count(*)::text from public.academy_status_processes where in_place), '9 0');
  perform pg_temp.run_as(ad, format('select public.admin_academy_mark_process_in_place(%L, ''Walked end to end with a test tutor'')::text', stage)) from public.academy_status_processes;
  update public.system_settings set setting_value = 'true'::jsonb where setting_key in ('academy_consent_text_approved', 'academy_retention_schedule_approved');
  j := public.academy_gate_readiness();
  r := r || pg_temp.chk('H2', 'still not ready: no academic reviewer has passed the benchmark', (j ->> 'ready') || ' ' || (j -> 'missing' ->> 0), 'false no academic reviewer who passed the benchmark set');
  au := (pg_temp.run_as(ad, format('select public.admin_academy_authorise_reviewer(%L, ''academic'', ''mathematics'', ''caps'', ''Grade 8'', ''Grade 12'', ''{}'', ''Mathematics degree and teaching years'')::text', ad2)))::uuid;
  perform pg_temp.run_as(ad, format('select public.admin_academy_record_benchmark_pass(%L)::text', au));
  j := public.academy_gate_readiness();
  r := r || pg_temp.chk('H3', 'with processes, both reviewer types, consent and retention approved, and every verified tutor classified it is ready', (j ->> 'ready') || ' ' || jsonb_array_length(j -> 'missing'), 'true 0');
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_gate_on';
  r := r || pg_temp.chk('H4', 'and only then can the gate be switched on', (select setting_value::text from public.system_settings where setting_key = 'academy_gate_on'), 'true');

  nlines := (length(r) - length(replace(r, E'\n', '')));
  nfail := (length(r) - length(replace(r, 'FAIL', ''))) / 4;
  perform set_config('test.report', E'ACADEMY FOUNDATIONS PROOF\n' || r || nlines || ' lines, ' || nfail || ' FAIL' || E'\n', true);
end $$;
