-- Rolled-back test of 20261229100000_academy_practical_recordings.sql (PM line 222, Part B). Made-up people, course, files and ratings; no real file is moved.
-- Chain: the level/assessment migrations a database lacks, then 20261228100000 to 20261229100000, then this file. Helpers and set-up as in academy_practical_scoring.sql.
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
  select u.id, z, 'authenticated', 'authenticated', 'acad.b222.' || u.n || '.' || u.id || '@example.invalid',
         case when u.tutor then jsonb_build_object('role', 'tutor', 'first_name', u.n, 'date_of_birth', adult) else jsonb_build_object('first_name', u.n, 'date_of_birth', adult) end, '{}'::jsonb
    from (values (ad, 'ad', false), (vo, 'vo', false), (sa2, 'sa2', false), (xo, 'xo', false), (r1, 'r1', false), (r2, 'r2', false), (r3, 'r3', false), (r4, 'r4', false),
                 (du, 'du', true), (ta, 'ta', true), (tb, 'tb', true), (tc, 'tc', true), (td, 'td', true), (te, 'te', true), (tf, 'tf', true)) u(id, n, tutor);
  insert into public.admin_profiles (id, first_name, surname, email, admin_role) values
    (ad, 'Ada', 'Admin', 'acad.b222.ad.' || ad || '@example.invalid', 'super_admin'),
    (vo, 'Vic', 'Officer', 'acad.b222.vo.' || vo || '@example.invalid', 'verification_officer'),
    (sa2, 'Sam', 'Second', 'acad.b222.sa2.' || sa2 || '@example.invalid', 'super_admin'),
    (xo, 'Xia', 'Outsider', 'acad.b222.xo.' || xo || '@example.invalid', 'support_agent'),
    (r1, 'Rae', 'One', 'acad.b222.r1.' || r1 || '@example.invalid', 'support_agent'),
    (r2, 'Rob', 'Two', 'acad.b222.r2.' || r2 || '@example.invalid', 'support_agent'),
    (r3, 'Ria', 'Three', 'acad.b222.r3.' || r3 || '@example.invalid', 'support_agent'),
    (r4, 'Ray', 'Four', 'acad.b222.r4.' || r4 || '@example.invalid', 'support_agent'),
    (du, 'Dee', 'Dual', 'acad.b222.du.' || du || '@example.invalid', 'support_agent');
  update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A', is_verified = true where id in (du, ta, tb, tc, td, te, tf);
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('f01', 1)::text));
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('f02', 1)::text));
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''f01'', 1, ''Test Reviewer'', ''test review'')::text');
  perform pg_temp.run_as(ad, 'select public.admin_academy_approve_course(''f02'', 1, ''Test Reviewer'', ''test review'')::text');

  -- set-up: a file row in the bucket as the person themselves (the storage rule decides), and who they are ---------------------------------------------------
  execute $mk$
    create function pg_temp.ins(p_u uuid, p_name text) returns text language plpgsql as $f$
    begin
      perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true);
      set local role authenticated;
      begin
        insert into storage.objects (bucket_id, name, owner_id, metadata) values ('academy-demonstrations', p_name, p_u::text, '{"size": 1000}'::jsonb);
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return 'ok';
      exception when others then
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return 'ERR: ' || case when sqlerrm like '%row-level security%' then 'refused' else sqlerrm end;
      end;
    end $f$ $mk$;
  execute $mk$
    create function pg_temp.path(p_tutor uuid, p_sub uuid, p_tag text) returns text language sql as $f$ select p_tutor::text || '/' || p_sub::text || '-' || p_tag || '.mp4' $f$ $mk$;
  execute $mk$
    create function pg_temp.sees(p_u uuid, p_name text) returns text language sql as $f$
      select pg_temp.run_as(p_u, format('select count(*)::text from storage.objects where bucket_id = ''academy-demonstrations'' and name = %L', p_name)) $f$ $mk$;
  execute $mk$
    create function pg_temp.reg(p_tutor uuid, p_sub uuid, p_tag text, p_b text) returns text language sql as $f$
      select pg_temp.run_as(p_tutor, format('select public.register_my_academy_demonstration(%L, %L, ''v1'', %L)::text', p_sub, pg_temp.path(p_tutor, p_sub, p_tag), p_b)) $f$ $mk$;
  execute $mk$
    create function pg_temp.upload(p_tutor uuid, p_sub uuid, p_b text) returns text language sql as $f$
      select pg_temp.ins(p_tutor, pg_temp.path(p_tutor, p_sub, 'aaaa1111')) || ' ' || pg_temp.reg(p_tutor, p_sub, 'aaaa1111', p_b) $f$ $mk$;
  execute $mk$
    create function pg_temp.bn(p_who uuid, p_type text) returns text language sql as $f$ select count(*)::text from public.notifications where profile_id = p_who and type = p_type and read_at is null $f$ $mk$;
  execute $mk$
    create function pg_temp.queued(p_path text) returns text language sql as $f$
      select count(*)::text from public.account_closure_tasks t where t.kind = 'storage_remove' and t.payload ->> 'bucket' = 'academy-demonstrations' and t.payload -> 'paths' ? p_path $f$ $mk$;
  execute $mk$
    create function pg_temp.why(p_sub uuid) returns text language sql as $f$ select coalesce(recording_delete_reason, '-') from public.academy_practical_submissions where id = p_sub $f$ $mk$;
  execute $mk$
    create function pg_temp.pass(p_completion_tutor uuid, p_course text) returns text language sql as $f$
      select (practical_passed_at is not null)::text from public.academy_course_completions where tutor_id = p_completion_tutor and course_code = p_course $f$ $mk$;

  perform pg_temp.grant_reviewer(r1, 'pedagogical', 'Grade 8', 'Grade 12');
  perform pg_temp.grant_reviewer(r2, 'pedagogical', 'Grade 8', 'Grade 12');
  perform pg_temp.grant_reviewer(r3, 'pedagogical', 'Grade 8', 'Grade 12');
  perform pg_temp.grant_reviewer(du, 'pedagogical', 'Grade 8', 'Grade 12');
  perform pg_temp.grant_reviewer(r4, 'academic', 'Grade 8', 'Grade 10');
  update public.system_settings set setting_value = 'true'::jsonb where setting_key in ('academy_enabled', 'academy_practical_scoring_live', 'academy_consent_text_approved', 'academy_retention_schedule_approved');
  update public.academy_standard_values set value = '100' where version = 1 and key = 'practical_double_score_pct';
  perform pg_temp.complete(ta, 'f01', 1); perform pg_temp.complete(tb, 'f01', 1); perform pg_temp.complete(tc, 'f01', 1); perform pg_temp.complete(td, 'f01', 1);
  perform pg_temp.complete(te, 'f01', 1); perform pg_temp.complete(du, 'f01', 1); perform pg_temp.complete(tf, 'f01', 1);

  -- 0. what the migration set up -------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('K1', 'the bucket is private, 250 MB a file, three video types', (select public::text || ' ' || file_size_limit || ' ' || array_to_string(allowed_mime_types, ',') from storage.buckets where id = 'academy-demonstrations'), 'false 262144000 video/mp4,video/webm,video/quicktime');
  r := r || pg_temp.chk('K2', 'the two jobs are scheduled', (select count(*)::text from cron.job where jobname in ('academy-recording-retention', 'academy-live-scenario-due')), '2');

  -- 1. booking: one open booking for each part ------------------------------------------------------------------------------------------------------------
  s1 := pg_temp.book(ta, 'f01', 'demonstration', 'Grade 9', null);
  s2 := pg_temp.book(ta, 'f01', 'live_scenario', 'Grade 9', now() + interval '1 day');
  r := r || pg_temp.chk('R1', 'a demonstration and a live scenario are open at the same time', pg_temp.st(s1) || ' ' || pg_temp.st(s2), 'awaiting_upload booked');
  r := r || pg_temp.chk('R2', 'a second demonstration while one is open is refused', pg_temp.book(ta, 'f01', 'demonstration', 'Grade 9', null), 'ERR: practical_already_open');
  r := r || pg_temp.chk('R3', 'booking a live scenario told the reviewers to send a link, and nobody else', pg_temp.bn(r1, 'academy_live_booked') || pg_temp.bn(r4, 'academy_live_booked') || pg_temp.bn(xo, 'academy_live_booked') || pg_temp.bn(ta, 'academy_live_booked'), '1100');

  -- 2. the storage rule: who may put a file where ----------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('U1', 'another tutor cannot upload into this folder', pg_temp.ins(tb, pg_temp.path(ta, s1, 'abcd1234')), 'ERR: refused');
  r := r || pg_temp.chk('U2', 'a file type outside the three is refused', pg_temp.ins(ta, ta::text || '/' || s1::text || '-abcd1234.exe'), 'ERR: refused');
  r := r || pg_temp.chk('U3', 'a name that is not under an open demonstration is refused', pg_temp.ins(ta, pg_temp.path(ta, gen_random_uuid(), 'abcd1234')), 'ERR: refused');
  r := r || pg_temp.chk('U4', 'a live scenario takes no file', pg_temp.ins(ta, pg_temp.path(ta, s2, 'abcd1234')), 'ERR: refused');
  update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'academy_consent_text_approved';
  r := r || pg_temp.chk('U5', 'with the consent text approval off nothing can be uploaded', pg_temp.ins(ta, pg_temp.path(ta, s1, 'abcd1234')), 'ERR: refused');
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_consent_text_approved';
  r := r || pg_temp.chk('U6', 'the tutor uploads under their own waiting demonstration', pg_temp.ins(ta, pg_temp.path(ta, s1, 'abcd1234')), 'ok');
  r := r || pg_temp.chk('U7', 'the tutor cannot read the file back through storage', pg_temp.sees(ta, pg_temp.path(ta, s1, 'abcd1234')), '0');
  r := r || pg_temp.chk('U8', 'four more tries are allowed, a sixth file is not',
    pg_temp.ins(ta, pg_temp.path(ta, s1, 'try00002')) || pg_temp.ins(ta, pg_temp.path(ta, s1, 'try00003')) || pg_temp.ins(ta, pg_temp.path(ta, s1, 'try00004')) || pg_temp.ins(ta, pg_temp.path(ta, s1, 'try00005')) || pg_temp.ins(ta, pg_temp.path(ta, s1, 'try00006')),
    'okokokokERR: refused');

  -- 3. registering it with consent -------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('G1', 'a path with no file behind it is refused', pg_temp.reg(ta, s1, 'nofile00', null), 'ERR: file_not_uploaded');
  r := r || pg_temp.chk('G2', 'a version of consent B that does not exist is refused', pg_temp.reg(ta, s1, 'abcd1234', 'v9'), 'ERR: consent_needed');
  r := r || pg_temp.chk('G3', 'registered with consent A and B', pg_temp.reg(ta, s1, 'abcd1234', 'v1'), '');
  r := r || pg_temp.chk('G4', 'status ready; both versions and the size are kept', (select status || ' ' || consent_version || ' ' || training_consent_version || ' ' || recording_bytes || ' ' || (training_consented_at is not null)::text from public.academy_practical_submissions where id = s1), 'ready v1 v1 1000 true');
  r := r || pg_temp.chk('G5', 'both are on the audit trail', (select count(*)::text from public.academy_practical_audit where submission_id = s1 and action in ('upload_registered', 'training_agreed')), '2');
  r := r || pg_temp.chk('G6', 'once registered no further file can be put there', pg_temp.ins(ta, pg_temp.path(ta, s1, 'late0000')), 'ERR: refused');
  r := r || pg_temp.chk('T1', 'another tutor cannot change consent B', pg_temp.run_as(tb, format('select public.set_my_academy_training_consent(%L, false)::text', s1)), 'ERR: not_found');
  perform pg_temp.run_as(ta, format('select public.set_my_academy_training_consent(%L, false)::text', s1));
  r := r || pg_temp.chk('T2', 'the tutor takes consent B back', (select (training_withdrawn_at is not null)::text from public.academy_practical_submissions where id = s1), 'true');
  perform pg_temp.run_as(ta, format('select public.set_my_academy_training_consent(%L, true)::text', s1));
  r := r || pg_temp.chk('T3', 'and gives it again', (select (training_withdrawn_at is null and training_consented_at is not null)::text from public.academy_practical_submissions where id = s1), 'true');

  -- 4. watching: asked, logged, then allowed --------------------------------------------------------------------------------------------------------------
  v := pg_temp.path(ta, s1, 'abcd1234');
  r := r || pg_temp.chk('V1', 'a reviewer cannot read the file before asking to open it', pg_temp.sees(r1, v), '0');
  j := (pg_temp.run_as(r1, format('select public.admin_academy_open_recording(%L)::text', s1)))::jsonb;
  r := r || pg_temp.chk('V2', 'opening it answers with the bucket, the file and a five-minute link life', (j ->> 'bucket') || ' ' || (j ->> 'path' = v)::text || ' ' || (j ->> 'seconds'), 'academy-demonstrations true 300');
  r := r || pg_temp.chk('V3', 'one line in the access log, as a reviewer', (select count(*)::text || ' ' || min(viewer_role) from public.academy_recording_views where submission_id = s1), '1 reviewer');
  r := r || pg_temp.chk('V4', 'the one who opened it can now read it; another reviewer who did not cannot', pg_temp.sees(r1, v) || pg_temp.sees(r2, v), '10');
  insert into public.academy_recording_views (at, viewer_id, viewer_role, submission_id, path) values (now() - interval '2 minutes', r2, 'reviewer', s1, v);
  r := r || pg_temp.chk('V5', 'a line older than a minute opens nothing', pg_temp.sees(r2, v), '0');
  delete from public.academy_recording_views where viewer_id = r2 and submission_id = s1;
  r := r || pg_temp.chk('V6', 'an admin with no authorisation is refused', pg_temp.run_as(xo, format('select public.admin_academy_open_recording(%L)::text', s1)), 'ERR: not allowed');
  r := r || pg_temp.chk('V7', 'a tutor is refused', pg_temp.run_as(ta, format('select public.admin_academy_open_recording(%L)::text', s1)), 'ERR: not allowed');
  perform pg_temp.run_as(ad, format('select public.admin_academy_open_recording(%L)::text', s1));
  r := r || pg_temp.chk('V8', 'the super administrator may, and is logged as such', (select count(*)::text from public.academy_recording_views where submission_id = s1 and viewer_role = 'super_admin'), '1');
  s3 := pg_temp.book(du, 'f01', 'demonstration', 'Grade 12', null);
  perform pg_temp.upload(du, s3, null);
  r := r || pg_temp.chk('V9', 'nobody opens their own recording', pg_temp.run_as(du, format('select public.admin_academy_open_recording(%L)::text', s3)), 'ERR: conflict_of_interest');
  r := r || pg_temp.chk('V10', 'a reviewer outside the grade is refused', pg_temp.run_as(r4, format('select public.admin_academy_open_recording(%L)::text', s3)), 'ERR: outside_authorisation');
  j := (pg_temp.run_as(ta, format('select public.my_academy_recording_views(%L)::text', s1)))::jsonb;
  r := r || pg_temp.chk('V11', 'the tutor sees when and by what role, never who', jsonb_array_length(j)::text || ' ' || (position(r1::text in j::text) = 0 and position(ad::text in j::text) = 0)::text, '2 true');
  r := r || pg_temp.chk('V12', 'another tutor cannot see them', pg_temp.run_as(tb, format('select public.my_academy_recording_views(%L)::text', s1)), 'ERR: not_found');
  insert into public.tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level) values (ta, 'Mathematics', 'caps', 'Grade 9', 'Grade 11');
  j := (pg_temp.run_as(ta, 'select public.my_academy_practical_screen()::text'))::jsonb;
  r := r || pg_temp.chk('P0', 'the screen offers the tutor''s own subjects with their grades', (j -> 'subjects' -> 0 ->> 'key') || ' ' || (j -> 'subjects' -> 0 ->> 'curriculum') || ' ' || (j -> 'subjects' -> 0 -> 'grades')::text, 'mathematics caps ["Grade 9", "Grade 10", "Grade 11"]');
  r := r || pg_temp.chk('P1', 'the screen call: available, open for upload, limits, two consent texts, the course', (j ->> 'available') || ' ' || (j ->> 'upload_open') || ' ' || (j ->> 'max_mb') || ' ' || (j ->> 'max_minutes') || ' ' || jsonb_array_length(j -> 'consent') || ' ' || (j -> 'courses' -> 0 ->> 'code'), 'true true 250 10 2 f01');
  r := r || pg_temp.chk('P2', 'it shows the recording and the consent, and no reviewer', (select e ->> 'has_recording' || ' ' || (e ->> 'training_agreed') from jsonb_array_elements(j -> 'practicals') e where e ->> 'id' = s1::text) || ' ' || (position(r1::text in j::text) = 0)::text, 'true true true');

  -- 5. the live scenario's link and time -----------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('L1', 'a link must be https', pg_temp.run_as(r1, format('select public.admin_academy_set_meeting_link(%L, ''http://example.invalid/call'')::text', s2)), 'ERR: link_must_be_https');
  r := r || pg_temp.chk('L2', 'an unauthorised admin cannot set it', pg_temp.run_as(xo, format('select public.admin_academy_set_meeting_link(%L, ''https://example.invalid/call'')::text', s2)), 'ERR: not allowed');
  r := r || pg_temp.chk('L3', 'a demonstration takes no link', pg_temp.run_as(r1, format('select public.admin_academy_set_meeting_link(%L, ''https://example.invalid/call'')::text', s1)), 'ERR: not_an_open_booking');
  perform pg_temp.run_as(r1, format('select public.admin_academy_set_meeting_link(%L, ''https://example.invalid/call'')::text', s2));
  r := r || pg_temp.chk('L4', 'the reviewer sets it: stored, the tutor is told once', (select meeting_link from public.academy_practical_submissions where id = s2) || ' ' || pg_temp.bn(ta, 'academy_live_link'), 'https://example.invalid/call 1');
  q := pg_temp.run_as(r2, 'select public.admin_academy_live_scenarios()::text');
  r := r || pg_temp.chk('L5', 'the list of live scenarios shows the link and no tutor', (select e ->> 'meeting_link' from jsonb_array_elements(q::jsonb) e where e ->> 'id' = s2::text) || ' ' || (position(ta::text in q) = 0)::text, 'https://example.invalid/call true');
  update public.notifications set read_at = now() where read_at is null;
  r := r || pg_temp.chk('D1', 'before the time no bell', public.academy_live_scenario_due_bells()::text || pg_temp.bn(r1, 'academy_review_waiting'), '00');
  perform pg_temp.past(s2);
  perform public.academy_live_scenario_due_bells();
  r := r || pg_temp.chk('D2', 'once the time has come the reviewers are told', pg_temp.bn(r1, 'academy_review_waiting') || pg_temp.bn(r2, 'academy_review_waiting') || pg_temp.bn(xo, 'academy_review_waiting'), '110');

  -- 6. a decision bell, and a pass only with both parts ------------------------------------------------------------------------------------------------
  update public.notifications set read_at = now() where read_at is null;
  perform pg_temp.score(r1, s1, pg_temp.rate_all(4));
  r := r || pg_temp.chk('N1', 'one review of two: no decision bell yet', pg_temp.bn(r3, 'academy_decision_waiting'), '0');
  perform pg_temp.score(r2, s1, pg_temp.rate_all(4));
  r := r || pg_temp.chk('N2', 'every review in: a decision bell for the reviewers', pg_temp.bn(r3, 'academy_decision_waiting') || pg_temp.bn(xo, 'academy_decision_waiting'), '10');
  perform pg_temp.decide(r3, s1, 'Both reviews agree, the demonstration passes');
  r := r || pg_temp.chk('N3', 'demonstration passed alone: the practical is NOT passed', pg_temp.st(s1) || ' ' || pg_temp.pass(ta, 'f01'), 'decided false');
  j := (pg_temp.run_as(ta, 'select public.my_academy_practical_screen()::text'))::jsonb;
  r := r || pg_temp.chk('N4', 'the screen says which part is done', (j -> 'courses' -> 0 ->> 'demonstration_passed') || ' ' || (j -> 'courses' -> 0 ->> 'live_passed') || ' ' || (j -> 'courses' -> 0 ->> 'practical_passed'), 'true false false');
  r := r || pg_temp.chk('N5', 'a part already passed cannot be booked again', pg_temp.book(ta, 'f01', 'demonstration', 'Grade 9', null), 'ERR: part_already_passed');
  perform pg_temp.score(r1, s2, pg_temp.rate_all(4)); perform pg_temp.score(r2, s2, pg_temp.rate_all(4));
  perform pg_temp.decide(r3, s2, 'Both reviews agree, the live scenario passes');
  r := r || pg_temp.chk('N6', 'both parts passed: the practical is passed', pg_temp.pass(ta, 'f01'), 'true');

  -- 7. "delete it sooner" ----------------------------------------------------------------------------------------------------------------------------------
  s4 := pg_temp.book(tb, 'f01', 'demonstration', 'Grade 9', null);
  perform pg_temp.upload(tb, s4, 'v1');
  r := r || pg_temp.chk('X1', 'another tutor cannot ask for its deletion', pg_temp.run_as(ta, format('select public.delete_my_academy_recording(%L)::text', s4)), 'ERR: not_found');
  perform pg_temp.run_as(tb, format('select public.delete_my_academy_recording(%L)::text', s4));
  r := r || pg_temp.chk('X2', 'asked before a decision: the attempt is withdrawn and consent B with it', (select status || ' ' || (recording_delete_requested_at is not null)::text || ' ' || (training_withdrawn_at is not null)::text from public.academy_practical_submissions where id = s4), 'withdrawn true true');
  r := r || pg_temp.chk('X3', 'from that moment nobody can open it', pg_temp.run_as(ad, format('select public.admin_academy_open_recording(%L)::text', s4)), 'ERR: recording_not_available');
  s5 := pg_temp.book(tc, 'f01', 'demonstration', 'Grade 9', null);
  perform pg_temp.upload(tc, s5, null);
  update public.academy_practical_submissions set status = 'decided', outcome = 'not_yet', decided_at = now() where id = s5;
  perform pg_temp.run_as(tc, format('select public.delete_my_academy_recording(%L)::text', s5));
  r := r || pg_temp.chk('X4', 'after a not-yet, deleting the video ends the appeal (the screen warns first)', pg_temp.run_as(tc, format('select public.appeal_my_academy_practical(%L, %L)::text', s5, 'I would like this looked at again, please.')), 'ERR: recording_deleted');

  -- 8. the nightly deletion job ------------------------------------------------------------------------------------------------------------------------------
  s6 := pg_temp.book(td, 'f01', 'demonstration', 'Grade 9', null); perform pg_temp.upload(td, s6, null);
  s7 := pg_temp.book(te, 'f01', 'demonstration', 'Grade 9', null); perform pg_temp.upload(te, s7, null);
  update public.academy_practical_submissions set status = 'decided', outcome = 'not_yet', decided_at = now() - interval '200 days' where id in (s6, s7);
  update public.academy_practical_submissions set decided_at = now() - interval '200 days' where id = s1;
  insert into public.academy_practical_appeals (submission_id, tutor_id, reason) values (s7, te, 'A made-up reason that is long enough to count here');
  insert into public.safety_hold_events (profile_id, event, reason, admin_id) values (tc, 'placed', 'A made-up hold', ad);
  r := r || pg_temp.chk('J0', 'no tutor and no admin can run the job', pg_temp.run_as(ad, 'select public.academy_recording_retention_job()::text'), 'ERR: permission denied for function academy_recording_retention_job');
  perform public.academy_recording_retention_job();
  r := r || pg_temp.chk('J1', 'asked for by the tutor: queued', pg_temp.why(s4) || ' ' || pg_temp.queued(pg_temp.path(tb, s4, 'aaaa1111')), 'tutor_request 1');
  r := r || pg_temp.chk('J2', 'a safety hold keeps it, and the job notes that it saw one', pg_temp.why(s5) || ' ' || (select (recording_blocked_seen_at is not null)::text from public.academy_practical_submissions where id = s5), '- true');
  r := r || pg_temp.chk('J3', 'consent B keeps a recording past 180 days', pg_temp.why(s1), '-');
  r := r || pg_temp.chk('J4', '180 days after the decision, without consent B: queued', pg_temp.why(s6) || ' ' || pg_temp.queued(pg_temp.path(td, s6, 'aaaa1111')), 'retention 1');
  r := r || pg_temp.chk('J5', 'an open appeal holds it', pg_temp.why(s7), '-');
  r := r || pg_temp.chk('J6', 'the files registered but undecided are left alone', pg_temp.why(s3), '-');
  perform public.academy_recording_retention_job();
  r := r || pg_temp.chk('J7', 'the next night queues nothing twice', pg_temp.queued(pg_temp.path(tb, s4, 'aaaa1111')), '1');
  perform set_config('storage.allow_delete_query', 'true', true);
  delete from storage.objects where bucket_id = 'academy-demonstrations' and name in (pg_temp.path(tb, s4, 'aaaa1111'), pg_temp.path(td, s6, 'aaaa1111'));
  perform public.academy_recording_retention_job();
  r := r || pg_temp.chk('J8', 'once the file is gone it is recorded as deleted', (select count(*)::text from public.academy_practical_submissions where id in (s4, s6) and recording_deleted_at is not null), '2');
  perform pg_temp.run_as(ta, format('select public.set_my_academy_training_consent(%L, false)::text', s1));
  perform public.academy_recording_retention_job();
  r := r || pg_temp.chk('J9', 'consent B taken back on an old recording: queued', pg_temp.why(s1), 'retention');
  insert into public.safety_hold_events (profile_id, event, reason, admin_id) values (tc, 'released', 'Made-up release', ad);
  perform public.academy_recording_retention_job();
  r := r || pg_temp.chk('J10', 'the hold is over, but 30 more days are kept', pg_temp.why(s5), '-');
  update public.academy_practical_submissions set recording_blocked_seen_at = now() - interval '31 days' where id = s5;
  perform public.academy_recording_retention_job();
  r := r || pg_temp.chk('J11', 'after those 30 days: queued', pg_temp.why(s5), 'tutor_request');
  s8 := pg_temp.book(te, 'f01', 'live_scenario', 'Grade 9', now() + interval '1 day');
  insert into public.account_tombstones (profile_id, closure_id, role, closed_at) values (te, gen_random_uuid(), 'tutor', now());
  perform public.academy_recording_retention_job();
  r := r || pg_temp.chk('J12', 'a closed account: the open attempt is withdrawn, the appealed recording still waits', pg_temp.st(s8) || ' ' || pg_temp.why(s7), 'withdrawn -');
  update public.academy_practical_appeals set status = 'decided', outcome = 'dismissed', decided_at = now() - interval '31 days' where submission_id = s7;
  perform public.academy_recording_retention_job();
  r := r || pg_temp.chk('J13', 'the appeal is over: queued because the account is closed', pg_temp.why(s7), 'account_closed');
  insert into storage.objects (bucket_id, name, created_at, metadata) values ('academy-demonstrations', pg_temp.path(tf, gen_random_uuid(), 'orphan00'), now() - interval '2 days', '{"size": 1}'::jsonb);
  j := public.academy_recording_retention_job();
  r := r || pg_temp.chk('J14', 'a file that never became a submission goes after a day', j ->> 'orphans', '1');
  insert into public.account_tombstones (profile_id, closure_id, role, closed_at) values (td, gen_random_uuid(), 'tutor', now() - interval '4 years');
  perform public.academy_recording_retention_job();
  r := r || pg_temp.chk('J15', 'three years after the account closed the scores and decisions go too', (select count(*)::text from public.academy_practical_submissions where tutor_id = td), '0');

  nlines := (length(r) - length(replace(r, E'\n', '')));
  nfail := (length(r) - length(replace(r, 'FAIL', ''))) / 4;
  perform set_config('test.report', E'ACADEMY PRACTICAL RECORDINGS PROOF\n' || r || nlines || ' lines, ' || nfail || ' FAIL' || E'\n', true);
end $$;
