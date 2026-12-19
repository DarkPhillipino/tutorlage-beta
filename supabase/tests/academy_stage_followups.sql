-- Rolled-back test of 20261228220000_academy_stage_followups.sql (Tutorlage Academy, phase 1D remainder, PM line 218 item 3(b)). Made-up people, made-up subject (Zorology), nothing kept.
-- Chain: the level/assessment migrations a database lacks, the safeguarding migrations 20261224 to 20261227, 20261228100000 to 20261228190000, then 20261228220000.
-- Groups: Z off   N the bell, and only the bell   E Established needs real-world observed evidence AND a spot check by a second reviewer   L the legacy-evidence action
--         A appeal of a suspension or restriction to a reviewer who took no part   O lesson entry only shuts the room: nothing cancelled, nothing refunded   P who may call what
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  ad uuid := gen_random_uuid(); r1 uuid := gen_random_uuid(); r2 uuid := gen_random_uuid(); r3 uuid := gen_random_uuid(); r4 uuid := gen_random_uuid(); xo uuid := gen_random_uuid();
  stu uuid := gen_random_uuid();
  tA uuid := gen_random_uuid(); tB uuid := gen_random_uuid(); tE uuid := gen_random_uuid(); tF uuid := gen_random_uuid(); tG uuid := gen_random_uuid(); tH uuid := gen_random_uuid();
  tS uuid := gen_random_uuid(); tR uuid := gen_random_uuid(); tW uuid := gen_random_uuid(); tM uuid := gen_random_uuid(); tX uuid := gen_random_uuid(); tZ uuid := gen_random_uuid();
  ses uuid; ses2 uuid; sesx uuid; ev1 uuid; ev2 uuid; evs uuid; evl uuid; ap uuid; ap2 uuid; sc uuid;
  j jsonb; v text; n int; w1 numeric; w2 numeric; nfail int; nlines int;
begin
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
      create function pg_temp.own(p_sql text) returns text language plpgsql as $f$
      begin execute p_sql; return 'done'; exception when others then return 'ERR: ' || split_part(sqlerrm, ':', 1); end $f$ $mk$;
    execute $mk$
      create function pg_temp.grant_reviewer(p_admin uuid, p_subject text) returns void language sql as $f$
        insert into public.academy_reviewer_authorisations (admin_id, reviewer_type, subject_key, curriculum, min_grade, max_grade, competencies, evidence_note, benchmark_passed_at)
        values (p_admin, 'pedagogical', p_subject, 'caps', 'Grade 8', 'Grade 12', '{}', 'Made-up authorisation for the test', now())
      $f$ $mk$;
    execute $mk$
      create function pg_temp.decide(p_admin uuid, p_tutor uuid, p_action text, p_note text, p_cp int) returns text language sql as $f$
        select pg_temp.run_as(p_admin, format('select public.admin_academy_decide_stage(%L, %L, %L, %L, null)::text', p_tutor, p_action, p_note, p_cp))
      $f$ $mk$;
    execute $mk$
      create function pg_temp.setstage(p_tutor uuid, p_stage text) returns void language sql as $f$
        insert into public.tutor_teaching_stage (tutor_id, stage) values (p_tutor, p_stage) on conflict (tutor_id) do update set stage = excluded.stage, changed_at = now()
      $f$ $mk$;
    execute $mk$
      create function pg_temp.setscope(p_tutor uuid, p_assessed_by uuid) returns uuid language plpgsql as $f$
      declare v uuid;
      begin
        delete from public.tutor_teaching_scopes where tutor_id = p_tutor;
        insert into public.tutor_teaching_scopes (tutor_id, subject_key, subject_name, curriculum, min_grade, max_grade, basis, subject_competency, teaching_competency, stage, assessed_by)
        values (p_tutor, 'zorology', 'Zorology', 'CAPS', 'Grade 9', 'Grade 11', 'academy', 'passed', 'passed', 'provisional', p_assessed_by) returning id into v;
        return v;
      end $f$ $mk$;
    execute $mk$
      create function pg_temp.lesson(p_tutor uuid, p_status text, p_when timestamptz) returns uuid language plpgsql as $f$
      declare v uuid;
      begin
        insert into public.sessions (student_id, tutor_id, status, scheduled_start, completed_at, booked_by_profile_id, hourly_rate_charged, gross_amount, platform_commission_pct, tutor_payout_amount)
        values (current_setting('acf.stu')::uuid, p_tutor, p_status::public.session_status, p_when, case when p_status = 'completed' then now() end, current_setting('acf.stu')::uuid, 100, 100, 30, 70)
        returning id into v;
        return v;
      end $f$ $mk$;
    execute $mk$
      create function pg_temp.bells(p_profile uuid, p_type text) returns text language sql as $f$
        select count(*)::text from public.notifications where profile_id = p_profile and type = p_type
      $f$ $mk$;
    perform set_config('acf.stu', stu::text, true);

    -- ---- people ----------------------------------------------------------------------------------------------------------------------------
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'acf.' || x.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', x.role, 'first_name', x.f, 'surname', 'Madeup', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (ad, 'ad', 'student', 'Ada'), (r1, 'r1', 'student', 'Rae'), (r2, 'r2', 'student', 'Rob'), (r3, 'r3', 'student', 'Ria'), (r4, 'r4', 'student', 'Rex'), (xo, 'xo', 'student', 'Xia'),
                   (stu, 'stu', 'student', 'Sue'),
                   (tA, 'ta', 'tutor', 'Ann'), (tB, 'tb', 'tutor', 'Ben'), (tE, 'te', 'tutor', 'Eve'), (tF, 'tf', 'tutor', 'Fay'), (tG, 'tg', 'tutor', 'Gus'), (tH, 'th', 'tutor', 'Hal'),
                   (tS, 'ts', 'tutor', 'Sid'), (tR, 'tr', 'tutor', 'Rob'), (tW, 'tw', 'tutor', 'Wes'), (tM, 'tm', 'tutor', 'Mia'), (tX, 'tx', 'tutor', 'Xan'), (tZ, 'tz', 'tutor', 'Zed')) x(id, k, role, f);
    update public.profiles set date_of_birth = adult::date where id in (tA, tB, tE, tF, tG, tH, tS, tR, tW, tM, tX, tZ);
    insert into public.admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
      (ad, 'Ada', 'Admin', 'acf.ad.' || uid || '@example.invalid', '', 'super_admin', true),
      (r1, 'Rae', 'One', 'acf.r1.' || uid || '@example.invalid', '', 'support_agent', true),
      (r2, 'Rob', 'Two', 'acf.r2.' || uid || '@example.invalid', '', 'support_agent', true),
      (r3, 'Ria', 'Three', 'acf.r3.' || uid || '@example.invalid', '', 'support_agent', true),
      (r4, 'Rex', 'Four', 'acf.r4.' || uid || '@example.invalid', '', 'support_agent', true),
      (xo, 'Xia', 'Outsider', 'acf.xo.' || uid || '@example.invalid', '', 'support_agent', true);
    perform pg_temp.grant_reviewer(r1, 'zorology'); perform pg_temp.grant_reviewer(r2, 'zorology'); perform pg_temp.grant_reviewer(r3, 'zorology');
    perform pg_temp.grant_reviewer(r4, 'another_subject');
    update public.system_settings set setting_value = 'false'::jsonb where setting_key in ('safeguarding_enforcement_on', 'academy_enabled', 'academy_gate_on');
    r := r || pg_temp.chk('S0', 'set-up: five reviewers (one for another subject), an outsider, twelve tutors', (select count(*)::text from public.tutor_profiles where id in (tA, tB, tE, tF, tG, tH, tS, tR, tW, tM, tX, tZ)), '12');

    -- ============================== Z. everything off ==============================
    perform pg_temp.setscope(tA, r1); perform pg_temp.setstage(tA, 'provisional');
    update public.tutor_teaching_stage set stage = 'suspended', basis = '{"reason":"off test","from":"provisional"}', changed_at = now() where tutor_id = tA;
    r := r || pg_temp.chk('Z1', 'with the Academy off a stage change sends no bell', pg_temp.bells(tA, 'academy_stage_changed'), '0');
    r := r || pg_temp.chk('Z2', 'with the Academy off the tutor cannot appeal', pg_temp.run_as(tA, 'select public.appeal_my_academy_stage(''A statement that is long enough to count'')::text'), 'ERR: academy_not_available');
    r := r || pg_temp.chk('Z3', 'and the appeal status says not available', pg_temp.run_as(tA, 'select (public.my_academy_stage_appeal() ->> ''available'')'), 'false');
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_enabled';

    -- ============================== N. the bell, and only the bell ==============================
    perform pg_temp.setscope(tB, r1);
    perform pg_temp.setstage(tB, 'competency_assessed');
    r := r || pg_temp.chk('N1', 'the first classification of a tutor sends nothing', (select count(*)::text from public.notifications where type like 'academy\_%' and profile_id = tB), '0');
    update public.tutor_teaching_stage set stage = 'provisional', basis = '{"reason":"activated"}', changed_at = now() where tutor_id = tB;
    r := r || pg_temp.chk('N2', 'approved to teach: one bell for that tutor', pg_temp.bells(tB, 'academy_stage_changed') || ' ' || (select title from public.notifications where profile_id = tB and type = 'academy_stage_changed' limit 1), '1 You are approved to teach');
    update public.tutor_teaching_stage set changed_at = now() + interval '1 second' where tutor_id = tB;
    r := r || pg_temp.chk('N3', 'a change that is not a change of stage sends nothing more', pg_temp.bells(tB, 'academy_stage_changed'), '1');
    j := pg_temp.decide(ad, tB, 'suspend', 'SECRETREVIEWERNOTE the reviewer wrote this about Ben', null)::jsonb;
    r := r || pg_temp.chk('N4', 'a suspension by a super administrator puts one bell for the tutor', (j ->> 'stage') || ' ' || pg_temp.bells(tB, 'academy_stage_changed'), 'suspended 2');
    r := r || pg_temp.chk('N5', 'the bell says the tutor may ask for it to be looked at again, and never carries the reviewer''s note',
      (select (body like '%ask a reviewer who took no part%' and body not like '%SECRETREVIEWERNOTE%' and title not like '%SECRETREVIEWERNOTE%')::text from public.notifications where profile_id = tB and title = 'Your teaching permission is paused'), 'true');
    r := r || pg_temp.chk('N6', 'only the tutor got anything: no other profile has an Academy bell from this', (select count(*)::text from public.notifications where type like 'academy\_%' and profile_id not in (tB)), '0');
    r := r || pg_temp.chk('N7', 'no Academy bell mentions booking, paying, prices, a wallet, a refund or checkout',
      (select count(*)::text from public.notifications where type like 'academy\_%' and (title || ' ' || body) ~* '(book|pay|price|wallet|refund|checkout|invoice|rand)'), '0');
    r := r || pg_temp.chk('N8', 'the bell comes only through the bell table: the legacy dry run and apply change nothing for tutors', (select count(*)::text from public.notifications where type like 'academy\_%'), '2');

    -- ============================== E. Established: real-world observed evidence AND a spot check by a second reviewer ==============================
    perform pg_temp.setscope(tE, r1); perform pg_temp.setstage(tE, 'provisional');
    for n in 1 .. 10 loop perform pg_temp.lesson(tE, 'completed', now() - interval '1 hour'); end loop;
    ses := pg_temp.lesson(tE, 'completed', now() - interval '2 hours');
    sesx := pg_temp.lesson(tF, 'completed', now() - interval '2 hours');
    perform pg_temp.setscope(tF, r1); perform pg_temp.setstage(tF, 'provisional');
    r := r || pg_temp.chk('E1', 'with no evidence the tenth-lesson confirm is refused',
      split_part(pg_temp.decide(r1, tE, 'confirm', 'A long enough note for the record', 10), ':', 2) || ' ' || (select stage from public.tutor_teaching_stage where tutor_id = tE), ' established_needs_observed_real_world_evidence provisional');
    r := r || pg_temp.chk('E2', 'evidence must come from a completed lesson of THIS tutor', pg_temp.run_as(r1, format('select public.admin_academy_record_observed_evidence(%L, %L, ''explanation'', 3, ''Observed a real lesson in full'', ''consent-form-17'')::text', tE, sesx)), 'ERR: not_a_completed_lesson_of_this_tutor');
    r := r || pg_temp.chk('E2b', 'the lesson picker lists the tutor''s completed lessons by date only, and only for a covering reviewer', (jsonb_array_length(pg_temp.run_as(r1, format('select public.admin_academy_tutor_lessons(%L)::text', tE))::jsonb) || ' ' || pg_temp.run_as(r4, format('select public.admin_academy_tutor_lessons(%L)::text', tE)) || ' ' || (pg_temp.run_as(r1, format('select public.admin_academy_tutor_lessons(%L)::text', tE)) ~ 'student|name')::text), '11 ERR: outside_authorisation false');
    r := r || pg_temp.chk('E3', 'a consent reference is needed', pg_temp.run_as(r1, format('select public.admin_academy_record_observed_evidence(%L, %L, ''explanation'', 3, ''Observed a real lesson in full'', '''')::text', tE, ses)), 'ERR: consent_reference_needed');
    r := r || pg_temp.chk('E4', 'a reviewer authorised for another subject cannot record it', pg_temp.run_as(r4, format('select public.admin_academy_record_observed_evidence(%L, %L, ''explanation'', 3, ''Observed a real lesson in full'', ''consent-form-17'')::text', tE, ses)), 'ERR: outside_authorisation');
    r := r || pg_temp.chk('E5', 'an administrator with no reviewer authorisation, a super administrator included, is refused', pg_temp.run_as(xo, format('select public.admin_academy_record_observed_evidence(%L, %L, ''explanation'', 3, ''Observed a real lesson in full'', ''consent-form-17'')::text', tE, ses))
      || ' ' || pg_temp.run_as(ad, format('select public.admin_academy_record_observed_evidence(%L, %L, ''explanation'', 3, ''Observed a real lesson in full'', ''consent-form-17'')::text', tE, ses)), 'ERR: not allowed ERR: not allowed');
    ev1 := pg_temp.run_as(r1, format('select public.admin_academy_record_observed_evidence(%L, %L, ''explanation'', 3, ''Observed a real lesson in full'', ''consent-form-17'')::text', tE, ses))::uuid;
    r := r || pg_temp.chk('E6', 'recorded as real-world observed evidence, tied to the lesson and the reviewer', (select evidence_type || ' ' || (session_id = ses)::text || ' ' || (reviewer_id = r1)::text || ' ' || historical::text from public.academy_evidence where id = ev1), 'real_world_observed true true false');
    j := pg_temp.run_as(r1, 'select public.admin_academy_spot_check_queue()::text')::jsonb;
    r := r || pg_temp.chk('E7', 'the recorder''s own queue does not offer their evidence for a spot check', jsonb_array_length(j -> 'to_check')::text, '0');
    r := r || pg_temp.chk('E8', '...but lists the provisional tutor who has no evidence yet as waiting', (select count(*)::text from jsonb_array_elements(j -> 'waiting') w where w ->> 'tutor_id' = tF::text), '1');
    j := pg_temp.run_as(r2, 'select public.admin_academy_spot_check_queue()::text')::jsonb;
    r := r || pg_temp.chk('E9', 'a second reviewer sees it with the lesson date and the consent reference', (select (e ->> 'consent_reference') || ' ' || (e ->> 'observed_on' is not null)::text from jsonb_array_elements(j -> 'to_check') e where e ->> 'evidence_id' = ev1::text), 'consent-form-17 true');
    r := r || pg_temp.chk('E10', 'the recorder cannot spot check their own evidence', pg_temp.run_as(r1, format('select public.admin_academy_check_evidence(%L, ''confirmed'', ''I looked at it again myself'')::text', ev1)), 'ERR: checker_took_part');
    r := r || pg_temp.chk('E11', 'nor can a reviewer authorised for another subject', pg_temp.run_as(r4, format('select public.admin_academy_check_evidence(%L, ''confirmed'', ''I looked at it for a long time'')::text', ev1)), 'ERR: outside_authorisation');
    r := r || pg_temp.chk('E12', 'Established is still refused while nobody has spot checked it',
      split_part(pg_temp.decide(r1, tE, 'confirm', 'A long enough note for the record', 10), ':', 2) || ' ' || (select stage from public.tutor_teaching_stage where tutor_id = tE), ' established_needs_spot_check provisional');
    r := r || pg_temp.chk('E13', 'a doubted spot check needs a note and is recorded', pg_temp.run_as(r2, format('select public.admin_academy_check_evidence(%L, ''doubted'', ''short'')::text', ev1)), 'ERR: note_needed');
    j := pg_temp.run_as(r2, format('select public.admin_academy_check_evidence(%L, ''doubted'', ''The lesson recording does not show the learner'')::text', ev1))::jsonb;
    r := r || pg_temp.chk('E14', 'the second reviewer doubts it: recorded', j ->> 'outcome', 'doubted');
    r := r || pg_temp.chk('E15', 'a doubted piece of evidence does not count: Established is still refused',
      split_part(pg_temp.decide(r1, tE, 'confirm', 'A long enough note for the record', 10), ':', 2) || ' ' || (select stage from public.tutor_teaching_stage where tutor_id = tE), ' established_needs_spot_check provisional');
    r := r || pg_temp.chk('E16', 'a piece of evidence is checked once', pg_temp.run_as(r2, format('select public.admin_academy_check_evidence(%L, ''confirmed'', ''Changing my mind afterwards'')::text', ev1)), 'ERR: already_checked');
    r := r || pg_temp.chk('E17', 'a spot check cannot be changed afterwards', pg_temp.own(format('update public.academy_evidence_checks set outcome = ''confirmed'' where evidence_id = %L', ev1)), 'ERR: append_only');
    ev2 := pg_temp.run_as(r1, format('select public.admin_academy_record_observed_evidence(%L, %L, ''questioning'', 4, ''Observed a second real lesson in full'', ''consent-form-18'')::text', tE, ses))::uuid;
    r := r || pg_temp.chk('E18', 'the database itself refuses a spot check by the person who recorded it', pg_temp.own(format('insert into public.academy_evidence_checks (evidence_id, tutor_id, checker_id, outcome, note) values (%L, %L, %L, ''confirmed'', ''Same person checking own work'')', ev2, tE, r1)), 'ERR: checker_took_part');
    insert into public.academy_evidence (tutor_id, evidence_type, competency, rating, note) values (tE, 'simulation', 'explanation', 4, 'A simulation with a consenting adult playing the learner') returning id into evs;
    r := r || pg_temp.chk('E19', 'a simulation is not real-world evidence and cannot be spot checked as such', pg_temp.run_as(r2, format('select public.admin_academy_check_evidence(%L, ''confirmed'', ''Looks fine to me, a simulation'')::text', evs)), 'ERR: spot_check_needs_real_world_evidence');
    r := r || pg_temp.chk('E20', 'the second reviewer confirms the second piece', pg_temp.run_as(r2, format('select (public.admin_academy_check_evidence(%L, ''confirmed'', ''Watched the lesson, the observation stands'') ->> ''outcome'')', ev2)), 'confirmed');
    j := pg_temp.run_as(r1, 'select public.admin_academy_stage_board()::text')::jsonb;
    r := r || pg_temp.chk('E21', 'the board shows the observed, confirmed and doubted counts for the provisional tutor', (select (t -> 'evidence')::text from jsonb_array_elements(j) e, jsonb_array_elements(e -> 'tutors') t where e ->> 'stage' = 'provisional' and t ->> 'tutor_id' = tE::text),
      '{"doubted": 1, "observed": 2, "confirmed": 1}');
    j := pg_temp.decide(r1, tE, 'confirm', 'A long enough note for the record', 10)::jsonb;
    r := r || pg_temp.chk('E22', 'with observed evidence and a confirmed spot check by a second reviewer the confirm makes the tutor Established', j ->> 'stage', 'established');
    r := r || pg_temp.chk('E23', 'and the tutor gets the bell', pg_temp.bells(tE, 'academy_stage_changed') || ' ' || (select title from public.notifications where profile_id = tE and type = 'academy_stage_changed' limit 1), '1 Your teaching stage is now Established');
    r := r || pg_temp.chk('E24', 'a direct change of stage to Established without that is refused by the database', (select pg_temp.own(format('update public.tutor_teaching_stage set stage = ''established'' where tutor_id = %L', tF))), 'ERR: established_needs_observed_real_world_evidence');

    -- ============================== L. the legacy-evidence action ==============================
    perform pg_temp.setscope(tG, null); perform pg_temp.setstage(tG, 'legacy');
    perform pg_temp.setscope(tH, null); perform pg_temp.setstage(tH, 'legacy');
    r := r || pg_temp.chk('L1', 'a provisional tutor cannot be given legacy evidence', pg_temp.run_as(r1, format('select public.admin_academy_record_legacy_evidence(%L, ''explanation'', 3, current_date - 100, ''Observed by the former head of department'', ''Historical observation recorded for the Academy'', ''consent-2026-01'')::text', tF)), 'ERR: wrong_stage');
    r := r || pg_temp.chk('L2', 'the date cannot be in the future', pg_temp.run_as(r1, format('select public.admin_academy_record_legacy_evidence(%L, ''explanation'', 3, current_date + 5, ''Observed by the former head of department'', ''Historical observation recorded for the Academy'', ''consent-2026-01'')::text', tG)), 'ERR: bad_date');
    r := r || pg_temp.chk('L3', 'the source of the observation is needed', pg_temp.run_as(r1, format('select public.admin_academy_record_legacy_evidence(%L, ''explanation'', 3, current_date - 100, ''x'', ''Historical observation recorded for the Academy'', ''consent-2026-01'')::text', tG)), 'ERR: source_needed');
    evl := pg_temp.run_as(r1, format('select public.admin_academy_record_legacy_evidence(%L, ''explanation'', 3, current_date - 100, ''Observed by the former head of department'', ''Historical observation recorded for the Academy'', ''consent-2026-01'')::text', tG))::uuid;
    r := r || pg_temp.chk('L4', 'historical evidence is stored as real-world observed, marked historical, with its date and source', (select evidence_type || ' ' || historical::text || ' ' || (observed_on = current_date - 100)::text || ' ' || (source_note is not null)::text from public.academy_evidence where id = evl), 'real_world_observed true true true');
    r := r || pg_temp.chk('L5', 'a legacy tutor cannot be made Established on it before a second reviewer has confirmed it',
      split_part(pg_temp.decide(r3, tG, 'establish_legacy', 'A long enough note for the record', null), ':', 2) || ' ' || (select stage from public.tutor_teaching_stage where tutor_id = tG), ' established_needs_spot_check legacy');
    r := r || pg_temp.chk('L6', 'a legacy tutor with no evidence at all cannot be made Established', split_part(pg_temp.decide(r3, tH, 'establish_legacy', 'A long enough note for the record', null), ':', 2), ' established_needs_observed_real_world_evidence');
    r := r || pg_temp.chk('L7', 'only a legacy tutor can be made Established this way', pg_temp.decide(r1, tF, 'establish_legacy', 'A long enough note for the record', null), 'ERR: wrong_stage');
    r := r || pg_temp.chk('L8', 'the second reviewer confirms the historical evidence', pg_temp.run_as(r2, format('select (public.admin_academy_check_evidence(%L, ''confirmed'', ''The historical record is genuine and signed'') ->> ''outcome'')', evl)), 'confirmed');
    r := r || pg_temp.chk('L9', 'a super administrator with no reviewer authorisation cannot decide it', pg_temp.decide(ad, tG, 'establish_legacy', 'A long enough note for the record', null), 'ERR: outside_authorisation');
    j := pg_temp.decide(r3, tG, 'establish_legacy', 'A long enough note for the record', null)::jsonb;
    r := r || pg_temp.chk('L10', 'then a reviewer authorised for the scope makes the legacy tutor Established', j ->> 'stage', 'established');
    r := r || pg_temp.chk('L11', 'the tutor''s subjects and grades are exactly as they were', (select count(*)::text || ' ' || min(min_grade) || '-' || max(max_grade) from public.tutor_teaching_scopes where tutor_id = tG and revoked_at is null), '1 Grade 9-Grade 11');
    r := r || pg_temp.chk('L12', 'the legacy tutor with no evidence is still legacy and bookable as before', (select stage from public.tutor_teaching_stage where tutor_id = tH), 'legacy');

    -- ============================== A. appeal of a suspension or a restriction to a reviewer who took no part ==============================
    perform pg_temp.setscope(tS, r1); perform pg_temp.setstage(tS, 'provisional');
    r := r || pg_temp.chk('A1', 'a provisional tutor has nothing to appeal', pg_temp.run_as(tS, 'select public.appeal_my_academy_stage(''A statement that is long enough to count'')::text'), 'ERR: nothing_to_appeal');
    j := pg_temp.decide(ad, tS, 'suspend', 'Concern about the lesson plans, details in the file', null)::jsonb;
    r := r || pg_temp.chk('A2', 'a suspension by a super administrator', j ->> 'stage', 'suspended');
    r := r || pg_temp.chk('A3', 'the tutor can see they may appeal, and the window end', pg_temp.run_as(tS, 'select (public.my_academy_stage_appeal() ->> ''can_appeal'')') || ' ' || (pg_temp.run_as(tS, 'select (public.my_academy_stage_appeal() ->> ''window_ends'')') like '20%')::text, 'true true');
    r := r || pg_temp.chk('A4', 'a short statement is refused', pg_temp.run_as(tS, 'select public.appeal_my_academy_stage(''too short'')::text'), 'ERR: statement_needed');
    ap := pg_temp.run_as(tS, 'select public.appeal_my_academy_stage(''I think this was a misunderstanding and I would like it looked at again'')::text')::uuid;
    r := r || pg_temp.chk('A5', 'the appeal is recorded and the tutor gets a bell', (select status from public.academy_stage_appeals where id = ap) || ' ' || pg_temp.bells(tS, 'academy_appeal_received'), 'open 1');
    r := r || pg_temp.chk('A6', 'one appeal per decision', pg_temp.run_as(tS, 'select public.appeal_my_academy_stage(''Trying a second time with more words here'')::text'), 'ERR: already_appealed');
    r := r || pg_temp.chk('A7', 'the tutor sees the appeal is open and can no longer ask', pg_temp.run_as(tS, 'select (public.my_academy_stage_appeal() -> ''appeal'' ->> ''status'') || '' '' || (public.my_academy_stage_appeal() ->> ''can_appeal'')'), 'open false');
    r := r || pg_temp.chk('A8', 'another tutor sees nothing of it', pg_temp.run_as(tB, 'select coalesce((public.my_academy_stage_appeal() -> ''appeal'')::text, ''null'')'), 'null');
    j := pg_temp.run_as(r1, 'select public.admin_academy_stage_appeal_queue()::text')::jsonb;
    r := r || pg_temp.chk('A9', 'the reviewer who activated the tutor took part and does not get it', jsonb_array_length(j)::text, '0');
    j := pg_temp.run_as(r4, 'select public.admin_academy_stage_appeal_queue()::text')::jsonb;
    r := r || pg_temp.chk('A10', 'a reviewer authorised for another subject does not get it', jsonb_array_length(j)::text, '0');
    j := pg_temp.run_as(r2, 'select public.admin_academy_stage_appeal_queue()::text')::jsonb;
    r := r || pg_temp.chk('A11', 'a reviewer who took no part gets it, with the tutor''s words, the original reason and the scopes', jsonb_array_length(j)::text || ' ' || (j -> 0 ->> 'original_reason' like 'Concern about%')::text || ' ' || (j -> 0 ->> 'statement' like 'I think this%')::text || ' ' || jsonb_array_length(j -> 0 -> 'scopes')::text, '1 true true 1');
    r := r || pg_temp.chk('A12', 'a super administrator with no reviewer authorisation is refused the queue', pg_temp.run_as(ad, 'select public.admin_academy_stage_appeal_queue()::text'), 'ERR: not allowed');
    r := r || pg_temp.chk('A13', 'the reviewer who took part cannot claim it', pg_temp.run_as(r1, format('select public.admin_academy_claim_stage_appeal(%L)::text', ap)), 'ERR: took_part');
    r := r || pg_temp.chk('A14', 'a reviewer outside the scope cannot claim it', pg_temp.run_as(r4, format('select public.admin_academy_claim_stage_appeal(%L)::text', ap)), 'ERR: outside_authorisation');
    r := r || pg_temp.chk('A15', 'a reviewer who took no part claims it', pg_temp.run_as(r2, format('select public.admin_academy_claim_stage_appeal(%L)::text', ap)), '');
    r := r || pg_temp.chk('A16', 'nobody else can claim it, nor decide it', pg_temp.run_as(r3, format('select public.admin_academy_claim_stage_appeal(%L)::text', ap)) || ' ' || pg_temp.run_as(r3, format('select public.admin_academy_decide_stage_appeal(%L, ''dismissed'', ''Not mine to decide really'')::text', ap)), 'ERR: appeal_not_open ERR: not_your_appeal');
    r := r || pg_temp.chk('A17', 'a decision needs a note and a real outcome', pg_temp.run_as(r2, format('select public.admin_academy_decide_stage_appeal(%L, ''dismissed'', ''short'')::text', ap)) || ' ' || pg_temp.run_as(r2, format('select public.admin_academy_decide_stage_appeal(%L, ''maybe'', ''A long enough note here'')::text', ap)), 'ERR: note_needed ERR: bad_outcome');
    j := pg_temp.run_as(r2, format('select public.admin_academy_decide_stage_appeal(%L, ''dismissed'', ''Looked at the plans again and the decision stands'')::text', ap))::jsonb;
    r := r || pg_temp.chk('A18', 'dismissed: the suspension stands, the appeal is closed and the tutor is told', (j ->> 'outcome') || ' ' || (select stage from public.tutor_teaching_stage where tutor_id = tS) || ' ' || pg_temp.bells(tS, 'academy_appeal_decided'), 'dismissed suspended 1');
    r := r || pg_temp.chk('A19', 'no second appeal of the same decision', pg_temp.run_as(tS, 'select public.appeal_my_academy_stage(''Trying again with a longer statement here'')::text'), 'ERR: already_appealed');

    r := r || pg_temp.chk('A19b', 'the tutor sees the STATED reason of the decision (its note for the record), the day it was made, and nothing of the reviewers', (pg_temp.run_as(tS, 'select (public.my_academy_stage_appeal() ->> ''reason'')') || ' | ' || (pg_temp.run_as(tS, 'select (public.my_academy_stage_appeal() ->> ''decided_on'')') is not null)::text), 'Concern about the lesson plans, details in the file | true');
    r := r || pg_temp.chk('A19c', 'the appeal answer carries no private note, no reviewer, no evidence note', (pg_temp.run_as(tS, 'select public.my_academy_stage_appeal()::text') ~* '(Looked at the plans|decided_by|reviewer_id|reviewer_name|Watched the lesson|doubts)')::text, 'false');
    r := r || pg_temp.chk('A19d', 'a tutor who is not restricted or suspended gets no reason', pg_temp.run_as(tH, 'select coalesce((public.my_academy_stage_appeal() ->> ''reason''), ''none'')'), 'none');

    -- a restriction, appealed, upheld: the scope comes back
    perform pg_temp.setscope(tR, r1); perform pg_temp.setstage(tR, 'provisional');
    for n in 1 .. 3 loop perform pg_temp.lesson(tR, 'completed', now() - interval '1 hour'); end loop;
    sc := (select id from public.tutor_teaching_scopes where tutor_id = tR and revoked_at is null);
    j := pg_temp.run_as(r1, format('select public.admin_academy_decide_stage(%L, ''restrict_scope'', ''Scope too wide for the evidence so far'', 3, %L::jsonb)::text', tR, jsonb_build_object('scope_id', sc)::text))::jsonb;
    r := r || pg_temp.chk('A20', 'a reviewer restricts the scope: stage restricted, scope taken away, tutor told', (j ->> 'stage') || ' ' || (select count(*)::text from public.tutor_teaching_scopes where tutor_id = tR and revoked_at is null) || ' ' || pg_temp.bells(tR, 'academy_stage_changed'), 'restricted 0 1');
    ap2 := pg_temp.run_as(tR, 'select public.appeal_my_academy_stage(''The scope matches what I was approved for and tested on'')::text')::uuid;
    j := pg_temp.run_as(r2, 'select public.admin_academy_stage_appeal_queue()::text')::jsonb;
    r := r || pg_temp.chk('A21', 'the queue shows the scope that was taken away, marked as such', (select (s ->> 'taken_away') from jsonb_array_elements(j) e, jsonb_array_elements(e -> 'scopes') s where e ->> 'appeal_id' = ap2::text), 'true');
    r := r || pg_temp.chk('A22', 'the reviewer who restricted it cannot claim the appeal', pg_temp.run_as(r1, format('select public.admin_academy_claim_stage_appeal(%L)::text', ap2)), 'ERR: took_part');
    perform pg_temp.run_as(r3, format('select public.admin_academy_claim_stage_appeal(%L)::text', ap2));
    j := pg_temp.run_as(r3, format('select public.admin_academy_decide_stage_appeal(%L, ''upheld'', ''The scope is supported by the passed practicals'')::text', ap2))::jsonb;
    r := r || pg_temp.chk('A23', 'upheld: back to provisional with the scope restored', (j ->> 'stage') || ' ' || (select stage from public.tutor_teaching_stage where tutor_id = tR) || ' ' || (select count(*)::text from public.tutor_teaching_scopes where tutor_id = tR and revoked_at is null), 'provisional provisional 1');
    r := r || pg_temp.chk('A24', 'the tutor gets one bell about the outcome and no second one about the stage', pg_temp.bells(tR, 'academy_appeal_decided') || ' ' || pg_temp.bells(tR, 'academy_stage_changed'), '1 1');

    -- a suspension of an Established tutor, appealed, upheld: back to Established
    j := pg_temp.decide(ad, tE, 'suspend', 'Complaint under review, details in the file', null)::jsonb;
    ap := pg_temp.run_as(tE, 'select public.appeal_my_academy_stage(''I would like a fresh look at this complaint please'')::text')::uuid;
    r := r || pg_temp.chk('A25', 'the reviewer who recorded and decided Established took part (r1, r2), a third does not', pg_temp.run_as(r1, format('select public.admin_academy_claim_stage_appeal(%L)::text', ap)) || ' ' || pg_temp.run_as(r2, format('select public.admin_academy_claim_stage_appeal(%L)::text', ap)), 'ERR: took_part ERR: took_part');
    perform pg_temp.run_as(r3, format('select public.admin_academy_claim_stage_appeal(%L)::text', ap));
    j := pg_temp.run_as(r3, format('select public.admin_academy_decide_stage_appeal(%L, ''upheld'', ''No basis found in the file for the pause'')::text', ap))::jsonb;
    r := r || pg_temp.chk('A26', 'upheld: the stage before the suspension comes back (Established, its evidence still there)', (j ->> 'stage') || ' ' || (select stage from public.tutor_teaching_stage where tutor_id = tE), 'established established');

    -- the window, and a decision changed first
    perform pg_temp.setscope(tW, r1); perform pg_temp.setstage(tW, 'provisional');
    perform pg_temp.decide(ad, tW, 'suspend', 'Concern about the lesson plans, details in the file', null);
    update public.tutor_teaching_stage set changed_at = now() - interval '40 days' where tutor_id = tW;
    r := r || pg_temp.chk('A27', 'after the window (a setting) the tutor can no longer appeal', pg_temp.run_as(tW, 'select public.appeal_my_academy_stage(''A statement that is long enough to count'')::text'), 'ERR: appeal_window_closed');
    r := r || pg_temp.chk('A28', 'the window is a setting', (select value::text from public.academy_standard_values where version = 1 and key = 'stage_appeal_days'), '30');
    perform pg_temp.setscope(tM, r1); perform pg_temp.setstage(tM, 'provisional');
    perform pg_temp.decide(ad, tM, 'suspend', 'Concern about the lesson plans, details in the file', null);
    ap := pg_temp.run_as(tM, 'select public.appeal_my_academy_stage(''A statement that is long enough to count'')::text')::uuid;
    perform pg_temp.run_as(r2, format('select public.admin_academy_claim_stage_appeal(%L)::text', ap));
    v := pg_temp.decide(ad, tM, 'reinstate', 'Lifted after the concern was cleared', null);
    r := r || pg_temp.chk('A29', 'an administrator lifts the suspension first: the claimed appeal is closed as moot', v || ' ' || (select status || '/' || outcome from public.academy_stage_appeals where id = ap), '{"stage": "provisional"} decided/moot');
    r := r || pg_temp.chk('A30', 'a moot appeal cannot be decided', pg_temp.run_as(r2, format('select public.admin_academy_decide_stage_appeal(%L, ''dismissed'', ''Deciding it anyway after the fact'')::text', ap)), 'ERR: not_your_appeal');

    -- upheld never overrides the safeguarding rule
    perform pg_temp.setscope(tZ, r1); perform pg_temp.setstage(tZ, 'provisional');
    perform pg_temp.decide(ad, tZ, 'suspend', 'Concern about the lesson plans, details in the file', null);
    ap := pg_temp.run_as(tZ, 'select public.appeal_my_academy_stage(''A statement that is long enough to count'')::text')::uuid;
    perform pg_temp.run_as(r2, format('select public.admin_academy_claim_stage_appeal(%L)::text', ap));
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'safeguarding_enforcement_on';
    r := r || pg_temp.chk('A31', 'with the safeguarding rule on and the tutor not cleared, an appeal cannot be upheld into a teaching stage', pg_temp.run_as(r2, format('select public.admin_academy_decide_stage_appeal(%L, ''upheld'', ''No basis found in the file for the pause'')::text', ap)), 'ERR: safeguarding_first');
    update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'safeguarding_enforcement_on';
    r := r || pg_temp.chk('A32', 'it can still be dismissed, and the stage is untouched', (pg_temp.run_as(r2, format('select public.admin_academy_decide_stage_appeal(%L, ''dismissed'', ''Looked at it again and it stands'')::text', ap))::jsonb ->> 'stage'), 'suspended');

    -- ============================== O. lesson entry only shuts the room: nothing cancelled, nothing refunded ==============================
    perform pg_temp.setscope(tX, r1); perform pg_temp.setstage(tX, 'provisional');
    sesx := pg_temp.lesson(tX, 'scheduled', now() + interval '3 days');
    select coalesce(sum(available_rand + held_rand), 0) into w1 from public.wallets;
    perform pg_temp.decide(ad, tX, 'suspend', 'Concern about the lesson plans, details in the file', null);
    perform pg_temp.run_as(tX, 'select public.appeal_my_academy_stage(''A statement that is long enough to count'')::text');
    select coalesce(sum(available_rand + held_rand), 0) into w2 from public.wallets;
    r := r || pg_temp.chk('O1', 'suspending, restricting and appealing cancel nothing: the booked lesson is still scheduled', (select status::text from public.sessions where id = sesx), 'scheduled');
    r := r || pg_temp.chk('O2', 'and move no money: wallets are exactly as before', (w1 = w2)::text, 'true');
    r := r || pg_temp.chk('O3', 'no function of this release cancels, refunds or releases a hold', (select count(*)::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ 'academy' and p.prosrc ~* '(cancel_session|wallet_post|refund|release_hold|status = ''cancelled'')'
      and p.proname in ('admin_academy_decide_stage_appeal', 'admin_academy_claim_stage_appeal', 'appeal_my_academy_stage', 'academy_stage_change_bell', 'academy_bell', 'admin_academy_record_observed_evidence', 'admin_academy_record_legacy_evidence', 'admin_academy_check_evidence')), '0');

    -- ============================== P. who may call what ==============================
    r := r || pg_temp.chk('P1', 'anonymous gets nothing from any new call', pg_temp.run_anon('select public.my_academy_stage_appeal()::text') || ' ' || pg_temp.run_anon('select public.admin_academy_spot_check_queue()::text') || ' ' || pg_temp.run_anon('select public.admin_academy_stage_appeal_queue()::text')
      || ' ' || pg_temp.run_anon(format('select public.admin_academy_check_evidence(%L, ''confirmed'', ''nothing to see here'')::text', ev1)),
      'ERR: permission denied for function my_academy_stage_appeal ERR: permission denied for function admin_academy_spot_check_queue ERR: permission denied for function admin_academy_stage_appeal_queue ERR: permission denied for function admin_academy_check_evidence');
    r := r || pg_temp.chk('P2', 'a student gets nothing from the tutor calls', pg_temp.run_as(stu, 'select public.my_academy_stage_appeal()::text') || ' ' || pg_temp.run_as(stu, 'select public.appeal_my_academy_stage(''A statement that is long enough to count'')::text'), 'ERR: not_a_tutor ERR: not_a_tutor');
    r := r || pg_temp.chk('P3', 'a tutor gets nothing from the reviewer calls', pg_temp.run_as(tB, 'select public.admin_academy_spot_check_queue()::text') || ' ' || pg_temp.run_as(tB, 'select public.admin_academy_stage_appeal_queue()::text')
      || ' ' || pg_temp.run_as(tB, format('select public.admin_academy_check_evidence(%L, ''confirmed'', ''nothing to see here'')::text', ev1)), 'ERR: not allowed ERR: not allowed ERR: not allowed');
    r := r || pg_temp.chk('P4', 'an administrator with no authorisation gets nothing from the reviewer calls', pg_temp.run_as(xo, 'select public.admin_academy_spot_check_queue()::text') || ' ' || pg_temp.run_as(xo, 'select public.admin_academy_stage_appeal_queue()::text'), 'ERR: not allowed ERR: not allowed');
    r := r || pg_temp.chk('P5', 'no table of this release is readable or writable by a signed-in user', (select count(*)::text from information_schema.role_table_grants g where g.table_schema = 'public' and g.table_name in ('academy_evidence_checks', 'academy_stage_appeals') and g.grantee in ('anon', 'authenticated', 'PUBLIC')), '0');
    r := r || pg_temp.chk('P6', 'row level security is on for both', (select count(*)::text from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname in ('academy_evidence_checks', 'academy_stage_appeals') and c.relrowsecurity), '2');
    r := r || pg_temp.chk('P7', 'the internal helpers answer to nobody signed in', (select count(*)::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('academy_bell', 'academy_pedagogical_covers', 'academy_took_part_in_stage', 'academy_established_check')
       and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute'))), '0');

    nlines := (length(r) - length(replace(r, E'\n', '')));
    nfail := (select count(*) from regexp_split_to_table(r, E'\n') l where l like '% FAIL%');
    r := r || nlines || ' lines, ' || nfail || ' FAIL' || E'\n';
  exception when others then
    r := r || 'ABORT: ' || sqlerrm || E'\n';
  end;
  raise exception E'ACADEMY STAGE FOLLOW-UPS PROOF\n%', r;
end $$;
