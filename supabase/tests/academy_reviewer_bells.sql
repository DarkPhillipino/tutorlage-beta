-- Rolled-back test of 20261228240000_academy_reviewer_bells.sql (Tutorlage Academy, PM line 219 (b)). Made-up people, made-up course content, nothing kept.
-- Chain: the level/assessment migrations a database lacks, the safeguarding migrations, 20261228100000 to 20261228190000, 20261228220000, 20261228230000, then 20261228240000.
-- Groups: Z silent while the Academy (or practical scoring, for practicals) is off   R a practical waiting for a review   A an appeal waiting   S a spot check waiting   W wording, recipients, internals
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  ad uuid := gen_random_uuid(); vo uuid := gen_random_uuid(); sa2 uuid := gen_random_uuid(); xo uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid(); r2 uuid := gen_random_uuid(); r3 uuid := gen_random_uuid(); r4 uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); tc uuid := gen_random_uuid(); td uuid := gen_random_uuid(); te uuid := gen_random_uuid(); tf uuid := gen_random_uuid();
  s1 uuid; s2 uuid; s3 uuid; s4 uuid; s5 uuid; s6 uuid; s7 uuid; s8 uuid; s9 uuid; s10 uuid; ap1 uuid; ap2 uuid; au uuid;
  j jsonb; q text; v text; nfail int; nlines int;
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
        return coalesce(v, '');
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
        return coalesce(v, '');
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
  -- the tutor finishes every unit of the current approved version, as the tutor
  execute $mk$
    create function pg_temp.units_done(p_tutor uuid, p_code text) returns void language plpgsql as $f$
    declare u record;
    begin
      for u in select x.id from public.academy_course_units x join public.academy_course_versions v on v.course_code = x.course_code and v.version = x.version and v.status = 'APPROVED'
                where x.course_code = p_code loop
        perform pg_temp.run_as(p_tutor, format('select public.complete_my_academy_unit(%L)::text', u.id));
      end loop;
    end $f$ $mk$;
  -- the answers that are all right for an attempt (the first option is the right one; the shown order is shuffled)
  execute $mk$
    create function pg_temp.right_answers(p_attempt uuid) returns text language sql as $f$
      select '{' || string_agg((select (o.i - 1)::text from jsonb_array_elements_text(t.e -> 'order') with ordinality o(v, i) where o.v = '1'), ',' order by t.n) || '}'
        from public.academy_course_attempts a, jsonb_array_elements(a.items) with ordinality t(e, n) where a.id = p_attempt
    $f$ $mk$;


  -- helpers for this test ---------------------------------------------------------------------------------------------------------------------------
  execute $mk$
    create function pg_temp.rate(p_vals int[]) returns jsonb language sql as $f$
      select jsonb_agg(jsonb_build_object('competency', c, 'rating', p_vals[i], 'note', 'Evidence for this competency.') order by i)
        from unnest(array['subject_accuracy', 'explanation', 'diagnostic_judgement', 'questioning', 'lesson_design', 'scaffolding', 'feedback', 'adaptive_teaching',
                          'assessment_literacy', 'inclusive_communication', 'ethics_safeguarding']) with ordinality t(c, i)
    $f$ $mk$;
  execute $mk$
    create function pg_temp.rate_all(p_v int) returns jsonb language sql as $f$ select pg_temp.rate(array_fill(p_v, array[11])) $f$ $mk$;
  execute $mk$
    create function pg_temp.score(p_admin uuid, p_sub uuid, p_ratings jsonb) returns text language sql as $f$
      select pg_temp.run_as(p_admin, format('select public.admin_academy_submit_practical_scores(%L, %L::jsonb)::text', p_sub, p_ratings::text))
    $f$ $mk$;
  execute $mk$
    create function pg_temp.decide(p_admin uuid, p_sub uuid, p_note text) returns text language sql as $f$
      select pg_temp.run_as(p_admin, format('select public.admin_academy_decide_practical(%L, %L)::text', p_sub, p_note))
    $f$ $mk$;
  execute $mk$
    create function pg_temp.book(p_tutor uuid, p_course text, p_kind text, p_grade text, p_when timestamptz) returns text language sql as $f$
      select pg_temp.run_as(p_tutor, format('select public.book_my_academy_practical(%L, %L, ''mathematics'', ''caps'', %L, %L)::text', p_course, p_kind, p_grade, p_when))
    $f$ $mk$;
  execute $mk$
    create function pg_temp.st(p_sub uuid) returns text language sql as $f$ select status from public.academy_practical_submissions where id = p_sub $f$ $mk$;
  execute $mk$
    create function pg_temp.past(p_sub uuid) returns void language sql as $f$
      update public.academy_practical_submissions set booked_for = now() - interval '1 hour' where id = p_sub and kind = 'live_scenario' $f$ $mk$;
  execute $mk$
    create function pg_temp.try(p_sql text) returns text language plpgsql as $f$
    begin execute p_sql; return 'ok'; exception when others then return split_part(sqlerrm, ':', 1); end $f$ $mk$;
  execute $mk$
    create function pg_temp.grant_reviewer(p_admin uuid, p_type text, p_min text, p_max text) returns void language sql as $f$
      insert into public.academy_reviewer_authorisations (admin_id, reviewer_type, subject_key, curriculum, min_grade, max_grade, competencies, evidence_note, benchmark_passed_at)
      values (p_admin, p_type, 'mathematics', 'caps', p_min, p_max, '{}', 'Made-up authorisation for the test', now())
    $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select u.id, z, 'authenticated', 'authenticated', 'acad.d29.' || u.n || '.' || u.id || '@example.invalid',
         case when u.tutor then jsonb_build_object('role', 'tutor', 'first_name', u.n, 'date_of_birth', adult) else jsonb_build_object('first_name', u.n, 'date_of_birth', adult) end, '{}'::jsonb
    from (values (ad, 'ad', false), (vo, 'vo', false), (sa2, 'sa2', false), (xo, 'xo', false), (r1, 'r1', false), (r2, 'r2', false), (r3, 'r3', false), (r4, 'r4', false),
                 (du, 'du', true), (ta, 'ta', true), (tb, 'tb', true), (tc, 'tc', true), (td, 'td', true), (te, 'te', true), (tf, 'tf', true)) u(id, n, tutor);
  insert into public.admin_profiles (id, first_name, surname, email, admin_role) values
    (ad, 'Ada', 'Admin', 'acad.d29.ad.' || ad || '@example.invalid', 'super_admin'),
    (vo, 'Vic', 'Officer', 'acad.d29.vo.' || vo || '@example.invalid', 'verification_officer'),
    (sa2, 'Sam', 'Second', 'acad.d29.sa2.' || sa2 || '@example.invalid', 'super_admin'),
    (xo, 'Xia', 'Outsider', 'acad.d29.xo.' || xo || '@example.invalid', 'support_agent'),
    (r1, 'Rae', 'One', 'acad.d29.r1.' || r1 || '@example.invalid', 'support_agent'),
    (r2, 'Rob', 'Two', 'acad.d29.r2.' || r2 || '@example.invalid', 'support_agent'),
    (r3, 'Ria', 'Three', 'acad.d29.r3.' || r3 || '@example.invalid', 'support_agent'),
    (r4, 'Ray', 'Four', 'acad.d29.r4.' || r4 || '@example.invalid', 'support_agent'),
    (du, 'Dee', 'Dual', 'acad.d29.du.' || du || '@example.invalid', 'support_agent');
  update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A', is_verified = true where id in (du, ta, tb, tc, td, te, tf);
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('f01', 1)::text));
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('f02', 1)::text));
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''f01'', 1, ''Test Reviewer'', ''test review'')::text');
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''f02'', 1, ''Test Reviewer'', ''test review'')::text');

  -- helpers for this test ---------------------------------------------------------------------------------------------------------------------------
  execute $mk$
    create function pg_temp.bn(p_admin uuid, p_type text) returns text language sql as $f$ select count(*)::text from public.notifications where profile_id = p_admin and type = p_type and read_at is null $f$ $mk$;
  execute $mk$
    create function pg_temp.readall() returns void language sql as $f$ update public.notifications set read_at = now() where read_at is null and type like 'academy\_%' $f$ $mk$;
  execute $mk$
    create function pg_temp.allbells() returns text language sql as $f$
      select count(*)::text from public.notifications where type in ('academy_review_waiting', 'academy_appeal_waiting', 'academy_spot_check_waiting') $f$ $mk$;
  execute $mk$
    create function pg_temp.who(p_type text) returns text language sql as $f$
      select coalesce(string_agg(x.k, ',' order by x.k), '-') from (
        select case n.profile_id when current_setting('acb.r1')::uuid then 'r1' when current_setting('acb.r2')::uuid then 'r2' when current_setting('acb.r3')::uuid then 'r3'
                                 when current_setting('acb.r4')::uuid then 'r4' when current_setting('acb.xo')::uuid then 'xo' when current_setting('acb.ad')::uuid then 'ad'
                                 when current_setting('acb.du')::uuid then 'du' else 'other' end as k
          from public.notifications n where n.type = p_type and n.read_at is null) x $f$ $mk$;
  execute $mk$
    create function pg_temp.sub(p_tutor uuid, p_status text, p_double boolean, p_course text) returns uuid language plpgsql as $f$
    declare v_comp uuid; v uuid;
    begin
      select id into v_comp from public.academy_course_completions where tutor_id = p_tutor and course_code = p_course;
      insert into public.academy_practical_submissions (tutor_id, completion_id, course_code, kind, subject_key, curriculum, grade, status, double_scored)
      values (p_tutor, v_comp, p_course, 'demonstration', 'mathematics', 'caps', 'Grade 9', p_status, p_double) returning id into v;
      return v;
    end $f$ $mk$;
  execute $mk$
    create function pg_temp.setscope(p_tutor uuid, p_assessed_by uuid) returns void language plpgsql as $f$
    begin
      delete from public.tutor_teaching_scopes where tutor_id = p_tutor;
      insert into public.tutor_teaching_scopes (tutor_id, subject_key, subject_name, curriculum, min_grade, max_grade, basis, subject_competency, teaching_competency, stage, assessed_by)
      values (p_tutor, 'mathematics', 'Mathematics', 'CAPS', 'Grade 9', 'Grade 11', 'academy', 'passed', 'passed', 'provisional', p_assessed_by);
    end $f$ $mk$;
  execute $mk$
    create function pg_temp.setstage(p_tutor uuid, p_stage text) returns void language sql as $f$
      insert into public.tutor_teaching_stage (tutor_id, stage) values (p_tutor, p_stage) on conflict (tutor_id) do update set stage = excluded.stage, changed_at = now()
    $f$ $mk$;
  perform set_config('acb.r1', r1::text, true); perform set_config('acb.r2', r2::text, true); perform set_config('acb.r3', r3::text, true); perform set_config('acb.r4', r4::text, true);
  perform set_config('acb.xo', xo::text, true); perform set_config('acb.ad', ad::text, true); perform set_config('acb.du', du::text, true);
  update public.system_settings set setting_value = 'false'::jsonb where setting_key in ('safeguarding_enforcement_on', 'academy_enabled', 'academy_gate_on', 'academy_practical_scoring_live');
  perform pg_temp.grant_reviewer(r1, 'pedagogical', 'Grade 8', 'Grade 12');
  perform pg_temp.grant_reviewer(r2, 'pedagogical', 'Grade 8', 'Grade 12');
  perform pg_temp.grant_reviewer(r3, 'pedagogical', 'Grade 8', 'Grade 12');
  perform pg_temp.grant_reviewer(du, 'pedagogical', 'Grade 8', 'Grade 12');
  perform pg_temp.grant_reviewer(r4, 'academic', 'Grade 8', 'Grade 10');
  perform pg_temp.complete(ta, 'f01', 1); perform pg_temp.complete(tb, 'f01', 1); perform pg_temp.complete(tc, 'f01', 1); perform pg_temp.complete(du, 'f01', 1);
  perform pg_temp.complete(td, 'f01', 1); perform pg_temp.complete(te, 'f01', 1); perform pg_temp.complete(tf, 'f01', 1);

  -- ============================== Z. silent while off ==============================
  s1 := pg_temp.sub(ta, 'ready', true, 'f01');
  r := r || pg_temp.chk('Z1', 'the Academy off: a practical that becomes ready rings nobody', pg_temp.allbells(), '0');
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_enabled';
  s2 := pg_temp.sub(tb, 'ready', true, 'f01');
  r := r || pg_temp.chk('Z2', 'the Academy on but practical scoring off: still silent (the practical queue is empty then)', pg_temp.allbells(), '0');
  s3 := pg_temp.sub(tc, 'ready', true, 'f01');
  update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'academy_enabled';
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_practical_scoring_live';
  s4 := pg_temp.sub(td, 'ready', true, 'f01');
  r := r || pg_temp.chk('Z3', 'scoring on but the Academy off: silent', pg_temp.allbells(), '0');
  update public.academy_practical_submissions set status = 'withdrawn' where id in (s1, s2, s3, s4);

  -- ============================== R. a practical waiting for a review ==============================
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_enabled';
  s5 := pg_temp.sub(ta, 'ready', true, 'f01');
  r := r || pg_temp.chk('R1', 'a practical ready: exactly the reviewers who cover all eleven competencies are told (the dual-role one and the academic reviewer who covers every competency too)', pg_temp.who('academy_review_waiting'), 'du,r1,r2,r3,r4');
  r := r || pg_temp.chk('R2', 'the outsider and the super administrator (no authorisation) are not told', pg_temp.bn(xo, 'academy_review_waiting') || pg_temp.bn(ad, 'academy_review_waiting'), '00');
  perform pg_temp.sub(tb, 'ready', true, 'f01');
  r := r || pg_temp.chk('R3', 'a second practical while the first bell is unread: no second bell', pg_temp.bn(r1, 'academy_review_waiting'), '1');
  perform pg_temp.readall();
  s6 := pg_temp.sub(du, 'ready', true, 'f01');
  r := r || pg_temp.chk('R4', 'a reviewer''s own practical never rings them', pg_temp.who('academy_review_waiting') || ' ' || pg_temp.bn(du, 'academy_review_waiting'), 'r1,r2,r3,r4 0');
  perform pg_temp.readall();
  perform pg_temp.score(r1, s5, pg_temp.rate_all(4));
  r := r || pg_temp.chk('R5', 'the first review of a double-scored practical: the OTHER reviewers are told, the one who scored is not', pg_temp.who('academy_review_waiting'), 'du,r2,r3,r4');
  perform pg_temp.readall();
  s7 := pg_temp.sub(tc, 'ready', false, 'f01');
  perform pg_temp.readall();
  perform pg_temp.score(r2, s7, pg_temp.rate_all(4));
  r := r || pg_temp.chk('R6', 'a first review that meets everything on a single-scored practical needs no second review: no bell', pg_temp.who('academy_review_waiting'), '-');
  s8 := pg_temp.sub(td, 'ready', false, 'f01');
  perform pg_temp.readall();
  perform pg_temp.score(r2, s8, pg_temp.rate(array[4,4,4,4,4,4,4,4,4,4,1]));
  r := r || pg_temp.chk('R7', 'a first review that missed a minimum needs a second one: told, without the scorer', pg_temp.who('academy_review_waiting'), 'du,r1,r3,r4');
  perform pg_temp.readall();
  perform pg_temp.score(r1, s8, pg_temp.rate_all(4));
  r := r || pg_temp.chk('R8', 'the second review disagrees: the tie-break rings only the reviewers who took no part', pg_temp.who('academy_review_waiting') || ' ' || pg_temp.st(s8), 'du,r3,r4 disagreement');
  perform pg_temp.readall();
  update public.academy_practical_submissions set status = 'ready' where id = s8;
  r := r || pg_temp.chk('R9', 'a change of status to ready with reviews already recorded does not ring those who took part', pg_temp.bn(r1, 'academy_review_waiting') || pg_temp.bn(r2, 'academy_review_waiting'), '00');
  perform pg_temp.readall();

  -- ============================== A. an appeal waiting ==============================
  perform pg_temp.setscope(te, r1); perform pg_temp.setstage(te, 'suspended');
  update public.tutor_teaching_stage set basis = '{"reason":"A made-up reason"}', changed_at = now() where tutor_id = te;
  insert into public.academy_stage_appeals (tutor_id, stage, decision_at, statement) select te, 'suspended', changed_at, 'A made-up statement that is long enough to count' from public.tutor_teaching_stage where tutor_id = te;
  r := r || pg_temp.chk('A1', 'a stage appeal: the pedagogical reviewers who cover the tutor''s scopes and took no part (the one who assessed the scope is left out)', pg_temp.who('academy_appeal_waiting'), 'du,r2,r3');
  r := r || pg_temp.chk('A2', 'the academic-only reviewer and the outsider are not told', pg_temp.bn(r4, 'academy_appeal_waiting') || pg_temp.bn(xo, 'academy_appeal_waiting'), '00');
  perform pg_temp.readall();
  perform pg_temp.setscope(tf, du); perform pg_temp.setstage(tf, 'restricted');
  update public.tutor_teaching_stage set basis = '{"reason":"Another made-up reason"}', changed_at = now() where tutor_id = tf;
  insert into public.academy_stage_appeals (tutor_id, stage, decision_at, statement) select tf, 'restricted', changed_at, 'A made-up statement that is long enough to count' from public.tutor_teaching_stage where tutor_id = tf;
  r := r || pg_temp.chk('A3', 'another tutor: the reviewer who assessed THAT scope is the one left out', pg_temp.who('academy_appeal_waiting'), 'r1,r2,r3');
  perform pg_temp.readall();
  -- a practical appeal on a decided practical that r1 scored
  s9 := pg_temp.sub(tc, 'decided', false, 'f01');
  update public.academy_practical_submissions set outcome = 'not_yet', decided_at = now() where id = s9;
  insert into public.academy_practical_reviews (submission_id, reviewer_id, role, all_met) values (s9, r1, 'first', false);
  insert into public.academy_practical_appeals (submission_id, tutor_id, reason) values (s9, tc, 'A made-up reason that is long enough to count here');
  r := r || pg_temp.chk('A4', 'a practical appeal: reviewers who cover all eleven and took no part (the scorer)', pg_temp.who('academy_appeal_waiting'), 'du,r2,r3,r4');
  perform pg_temp.readall();
  update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'academy_practical_scoring_live';
  s10 := pg_temp.sub(tb, 'decided', false, 'f01');
  update public.academy_practical_submissions set outcome = 'not_yet', decided_at = now() where id = s10;
  insert into public.academy_practical_appeals (submission_id, tutor_id, reason) values (s10, tb, 'A made-up reason that is long enough to count here');
  r := r || pg_temp.chk('A5', 'with practical scoring off a practical appeal rings nobody (its queue is empty)', pg_temp.who('academy_appeal_waiting'), '-');
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_practical_scoring_live';

  -- ============================== S. a spot check waiting ==============================
  perform pg_temp.setscope(tb, r1); perform pg_temp.setstage(tb, 'provisional');
  insert into public.academy_evidence (tutor_id, evidence_type, competency, rating, note, reviewer_id, consent_reference) values (tb, 'simulation', 'explanation', 3, 'A made-up simulation note', r1, null);
  r := r || pg_temp.chk('S1', 'evidence that is not real-world observed rings nobody', pg_temp.who('academy_spot_check_waiting'), '-');
  insert into public.academy_evidence (tutor_id, evidence_type, competency, rating, note, reviewer_id, consent_reference) values (tb, 'real_world_observed', 'explanation', 3, 'A made-up observation note', r1, 'consent-form-1');
  r := r || pg_temp.chk('S2', 'real-world observed evidence: the other covering pedagogical reviewers are told, the recorder is not', pg_temp.who('academy_spot_check_waiting'), 'du,r2,r3');
  r := r || pg_temp.chk('S3', 'the academic-only reviewer and the outsider are not told', pg_temp.bn(r4, 'academy_spot_check_waiting') || pg_temp.bn(xo, 'academy_spot_check_waiting'), '00');
  perform pg_temp.readall();
  perform pg_temp.setstage(tc, 'in_training'); perform pg_temp.setscope(tc, r1);
  insert into public.academy_evidence (tutor_id, evidence_type, competency, rating, note, reviewer_id, consent_reference) values (tc, 'real_world_observed', 'explanation', 3, 'A made-up observation note', r1, 'consent-form-2');
  r := r || pg_temp.chk('S4', 'a tutor who is not provisional or legacy has no spot check waiting: nobody is told', pg_temp.who('academy_spot_check_waiting'), '-');

  -- ============================== W. wording, recipients, internals ==============================
  r := r || pg_temp.chk('W1', 'the reviewer bells name no tutor, subject, grade, score or note, and no booking or payment word',
    (select count(*)::text from public.notifications where type in ('academy_review_waiting', 'academy_appeal_waiting', 'academy_spot_check_waiting')
      and (title || ' ' || body) ~* '(book|pay|price|wallet|refund|checkout|invoice|\mrand\M|mathematics|grade|made-up|\m(Ann|Ben|Cal|Dee)\M|score|rating)'), '0');
  r := r || pg_temp.chk('W2', 'a bell goes only to an administrator: no tutor or learner got one of the three kinds',
    (select count(*)::text from public.notifications n where n.type in ('academy_review_waiting', 'academy_appeal_waiting', 'academy_spot_check_waiting') and not exists (select 1 from public.admin_profiles a where a.id = n.profile_id)), '0');
  r := r || pg_temp.chk('W3', 'no tutor got an appeal bell from these inserts (the tutors'' own bells are D27''s, unchanged)',
    (select count(*)::text from public.notifications where type in ('academy_appeal_received', 'academy_appeal_decided') and profile_id in (ta, tb, tc, td, te, tf)), '0');
  r := r || pg_temp.chk('W4', 'the helpers are internal', pg_temp.run_as(r1, format('select public.academy_reviewer_bell(%L, ''x'', ''y'', ''z'')::text', r1)), 'ERR: permission denied for function academy_reviewer_bell');
  r := r || pg_temp.chk('W5', 'who the live reviewers are is internal too', pg_temp.run_as(r1, 'select count(*)::text from public.academy_live_reviewers()'), 'ERR: permission denied for function academy_live_reviewers');
  r := r || pg_temp.chk('W6', 'a reviewer reads only their own bells (the notification table is the tutors'' own and the reviewers'' own)',
    pg_temp.run_as(r1, format('select count(*)::text from public.notifications where profile_id = %L', r2)), '0');
  update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'academy_enabled';
  perform pg_temp.readall();
  q := pg_temp.allbells();
  perform pg_temp.sub(te, 'ready', true, 'f01');
  r := r || pg_temp.chk('W7', 'the Academy switched off again: silent once more (no new bell, none unread)', (pg_temp.allbells() = q)::text || ' ' || pg_temp.who('academy_review_waiting'), 'true -');

  nlines := (length(r) - length(replace(r, E'\n', '')));
  nfail := (length(r) - length(replace(r, 'FAIL', ''))) / 4;
  perform set_config('test.report', E'ACADEMY REVIEWER BELLS PROOF\n' || r || nlines || ' lines, ' || nfail || ' FAIL' || E'\n', true);
end $$;
