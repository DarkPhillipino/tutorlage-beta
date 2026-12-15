-- Rolled-back proof of the five stage 1 migrations of the recruitment standards (9 Dec 2026, PM line 169):
--   20261223100000_subject_marks.sql, 20261223100100_tutor_qualifications.sql, 20261223100200_competency_declaration.sql,
--   20261223100300_subject_exception_requests.sql, 20261223100400_subject_approval_gate.sql
-- Run all five and this file in ONE rolled-back statement (nothing is kept; the block ends with `raise exception`):
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/recruitment_stage1.sql supabase/migrations/20261223100000_subject_marks.sql
--        supabase/migrations/20261223100100_tutor_qualifications.sql supabase/migrations/20261223100200_competency_declaration.sql
--        supabase/migrations/20261223100300_subject_exception_requests.sql supabase/migrations/20261223100400_subject_approval_gate.sql
-- Fixtures are made-up people (example.invalid). Groups: A marks and the 70% rule, B qualifications and the declaration, C exception
-- requests, D every path / catalogue / Grade R to 12, E stop offering and the key, F education students and the old routes.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  v_today date := (now() at time zone 'Africa/Johannesburg')::date;
  adult text := (v_today - interval '30 years')::date::text;
  v_off uuid := gen_random_uuid();   -- verification officer
  v_sup uuid := gen_random_uuid();   -- support agent (not an officer)
  v_ta uuid := gen_random_uuid();    -- matric marks
  v_tb uuid := gen_random_uuid();    -- qualification route
  v_tc uuid := gen_random_uuid();    -- exception route
  v_td uuid := gen_random_uuid();    -- stop offering and the restriction
  v_te uuid := gen_random_uuid();    -- education student
  v_tf uuid := gen_random_uuid();    -- Tier 1 and the old credential route
  v_da uuid; v_db uuid; v_dc uuid; v_dd uuid; v_de uuid; v_df uuid; v_dq uuid; v_dq2 uuid; v_dx uuid;
  v_m uuid; v_c uuid; v_c2 uuid; v_q uuid; v_x uuid; v_h uuid; v_old uuid;
  v_ver int;
  v_crit uuid[];
  t text; n int; nfail int; nlines int;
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
    -- a tutor adds a subject the way the site does (as that tutor); returns the status it ended up with
    execute $mk$
      create function pg_temp.add(p_tutor uuid, p_subject text, p_cur text, p_min text, p_max text) returns text language plpgsql as $f$
      begin
        return pg_temp.run_as(p_tutor, format('with i as (insert into public.tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status) values (%L::uuid, %L, %L::public.curriculum_type, %L, %L, %L) returning verification_status) select verification_status::text from i',
          p_tutor, p_subject, p_cur, p_min, p_max, 'verified'));
      end $f$ $mk$;
    execute $mk$
      create function pg_temp.st(p_tutor uuid, p_subject text) returns text language sql as $f$
        select coalesce((select verification_status::text from public.tutor_subject_competencies where tutor_id = p_tutor and subject_name = p_subject order by created_at limit 1), 'none')
      $f$ $mk$;
    execute $mk$
      create function pg_temp.doc(p_tutor uuid, p_type text) returns uuid language plpgsql as $f$
      declare v uuid;
      begin
        insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status)
        values (p_tutor, p_type::public.doc_type, 'zz/' || p_tutor::text || '/' || p_type || '.pdf', 'pending') returning id into v;
        return v;
      end $f$ $mk$;

    -- the Module 7 rule is off in production (CEO, 29 Nov 2026) and may be on in an older database: this proof is about the recruitment rules
    insert into public.system_settings (setting_key, setting_value) values ('module7_gate_on', 'false'::jsonb)
      on conflict (setting_key) do update set setting_value = excluded.setting_value;
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
      (v_off, z, 'authenticated', 'authenticated', 'rs.o.' || uid || '@example.invalid', jsonb_build_object('first_name', 'Vic', 'surname', 'Officer', 'date_of_birth', adult), '{}'),
      (v_sup, z, 'authenticated', 'authenticated', 'rs.s.' || uid || '@example.invalid', jsonb_build_object('first_name', 'Sam', 'surname', 'Support', 'date_of_birth', adult), '{}'),
      (v_ta, z, 'authenticated', 'authenticated', 'rs.a.' || uid || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Ana', 'surname', 'A', 'date_of_birth', adult), '{}'),
      (v_tb, z, 'authenticated', 'authenticated', 'rs.b.' || uid || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Ben', 'surname', 'B', 'date_of_birth', adult), '{}'),
      (v_tc, z, 'authenticated', 'authenticated', 'rs.c.' || uid || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Cat', 'surname', 'C', 'date_of_birth', adult), '{}'),
      (v_td, z, 'authenticated', 'authenticated', 'rs.d.' || uid || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Dan', 'surname', 'D', 'date_of_birth', adult), '{}'),
      (v_te, z, 'authenticated', 'authenticated', 'rs.e.' || uid || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Eve', 'surname', 'E', 'date_of_birth', adult), '{}'),
      (v_tf, z, 'authenticated', 'authenticated', 'rs.f.' || uid || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Fay', 'surname', 'F', 'date_of_birth', adult), '{}');
    insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
      (v_off, 'Vic', 'Officer', 'rs.o.' || uid || '@example.invalid', '', 'verification_officer', true),
      (v_sup, 'Sam', 'Support', 'rs.s.' || uid || '@example.invalid', '', 'support_agent', true);
    select coalesce(array_agg(k.id), '{}') into v_crit from public.curriculum_criteria k where k.curriculum::text = 'caps' and k.active;
    v_da := pg_temp.doc(v_ta, 'subject_results'); v_db := pg_temp.doc(v_tb, 'teaching_qualification'); v_dc := pg_temp.doc(v_tc, 'proof_of_experience');
    v_dd := pg_temp.doc(v_td, 'subject_results'); v_de := pg_temp.doc(v_te, 'subject_results'); v_df := pg_temp.doc(v_tf, 'subject_results');
    r := r || format('S0 setup: officer, support agent, 6 tutors; minimum mark %s, declaration version %s, tutors with a competency before: %s',
      public.recruitment_min_pct(), (select version from public.competency_declaration_versions where is_current),
      (select count(*) from public.tutor_subject_competencies where tutor_id in (v_ta, v_tb, v_tc, v_td, v_te, v_tf))) || E'\n';

    -- ============================== A. marks and the 70% rule ==============================
    r := r || pg_temp.chk('A1', 'the pass mark setting is 70', public.recruitment_min_pct()::text, '70');
    t := pg_temp.run_as(v_ta, format('select public.tutor_submit_subject_mark(%L, 69, %L, %L::uuid)::text', 'Mathematics', 'matric', v_da));
    r := r || pg_temp.chk('A2', 'a tutor enters 69 for Mathematics with the results document (stored, pending)', (select status || '/' || mark_pct::text from public.tutor_subject_marks where tutor_id = v_ta and subject_name = 'Mathematics'), 'pending/69.00');
    select id into v_m from public.tutor_subject_marks where tutor_id = v_ta and subject_name = 'Mathematics';
    r := r || pg_temp.chk('A3', 'the officer verifies the 69', pg_temp.run_as(v_off, format('select public.admin_check_subject_mark(%L::uuid, %L, %L)::text', v_m, 'verified', 'matches the document')), '0');
    r := r || pg_temp.chk('A4', '69 is verified as a mark but does not pass', public.subject_mark_ok(v_ta, 'Mathematics')::text, 'false');
    r := r || pg_temp.chk('A5', 'the tutor adds Mathematics (the site sends verified): it is pending', pg_temp.add(v_ta, 'Mathematics', 'caps', 'Grade 8', 'Grade 12'), 'pending');
    select id into v_c from public.tutor_subject_competencies where tutor_id = v_ta and subject_name = 'Mathematics';
    r := r || pg_temp.has('A6', 'the officer cannot approve it by the checklist route either', pg_temp.run_as(v_off, format('select public.admin_review_tutor_subject(%L::uuid, %L, %L, %L::uuid[])::text', v_c, 'approve', 'looks fine to me', v_crit::text)), 'ERR: This subject cannot be approved: it needs a verified mark of 70 percent or more%');
    begin
      update public.tutor_subject_competencies set verification_status = 'verified' where id = v_c;
      r := r || E'A7 the owner role (SQL editor, server key) writing verified without a rule: accepted FAIL\n';
    exception when others then
      r := r || pg_temp.has('A7', 'the owner role writing verified without a rule is refused too (the gate ignores the role)', sqlerrm, 'This subject cannot be approved:%');
    end;
    r := r || pg_temp.has('A8', 'the tutor cannot set verified on their own row', pg_temp.run_as(v_ta, format('update public.tutor_subject_competencies set verification_status = %L where id = %L::uuid', 'verified', v_c)), 'ERR: Only Tutorlage can verify a subject');
    r := r || pg_temp.has('A9', 'the tutor cannot write the marks table directly', pg_temp.run_as(v_ta, format('insert into public.tutor_subject_marks (tutor_id, subject_name, mark_pct) values (%L::uuid, %L, 99)', v_ta, 'Accounting')), 'ERR: permission denied%');
    -- a better mark: 70 exactly (inclusive), through a new entry
    t := pg_temp.run_as(v_ta, format('select public.tutor_submit_subject_mark(%L, 70, %L, %L::uuid)::text', 'Mathematics', 'matric', v_da));
    select id into v_m from public.tutor_subject_marks where tutor_id = v_ta and subject_name = 'Mathematics' and status = 'pending';
    r := r || pg_temp.chk('A10', 'a new entry of 70 is stored (the decided 69 stays as history)', (select count(*)::text from public.tutor_subject_marks where tutor_id = v_ta and subject_name = 'Mathematics'), '2');
    r := r || pg_temp.chk('A11', 'verifying the 70 approves the waiting Mathematics subject (1)', pg_temp.run_as(v_off, format('select public.admin_check_subject_mark(%L::uuid, %L, %L)::text', v_m, 'verified', 'matches the document')), '1');
    r := r || pg_temp.chk('A12', 'Mathematics is verified, by the mark route', pg_temp.st(v_ta, 'Mathematics') || '/' || (select approval_route from public.tutor_subject_competencies where id = v_c), 'verified/mark');
    r := r || pg_temp.chk('A13', 'the mark is for exactly Mathematics: Mathematical Literacy is not approved by it (no substring match)', pg_temp.add(v_ta, 'Mathematical Literacy', 'caps', 'Grade 10', 'Grade 12'), 'pending');
    r := r || pg_temp.chk('A14', 'nor is Technical Mathematics', pg_temp.add(v_ta, 'Technical Mathematics', 'caps', 'Grade 10', 'Grade 12'), 'pending');
    -- a tutor with the mark adds the subject LATER in another curriculum: approved at once
    r := r || pg_temp.chk('A15', 'the same subject added later (IEB) is approved at once: the mark is already verified', pg_temp.add(v_ta, 'Mathematics', 'ieb', 'Grade 10', 'Grade 12'), 'verified');
    r := r || pg_temp.has('A16', 'a mark needs a results document of the tutor''s own', pg_temp.run_as(v_ta, format('select public.tutor_submit_subject_mark(%L, 80, %L, %L::uuid)::text', 'Accounting', 'matric', v_db)), 'ERR: Upload your results document first%');
    r := r || pg_temp.has('A17', 'a subject not on the list cannot get a mark', pg_temp.run_as(v_ta, format('select public.tutor_submit_subject_mark(%L, 80, %L, %L::uuid)::text', 'Underwater Basket Weaving', 'matric', v_da)), 'ERR: Choose the subject from the list');
    r := r || pg_temp.has('A18', 'a mark over 100 is refused', pg_temp.run_as(v_ta, format('select public.tutor_submit_subject_mark(%L, 100.5, %L, %L::uuid)::text', 'Accounting', 'matric', v_da)), 'ERR: Enter your mark as a percentage%');
    r := r || pg_temp.has('A19', 'a support agent cannot check a mark', pg_temp.run_as(v_sup, format('select public.admin_check_subject_mark(%L::uuid, %L, %L)::text', v_m, 'verified', 'x')), 'ERR: Only a verification officer or a super admin can check a mark');
    t := pg_temp.run_as(v_ta, format('select public.tutor_submit_subject_mark(%L, 55, %L, %L::uuid)::text', 'Accounting', 'matric', v_da));
    select id into v_m from public.tutor_subject_marks where tutor_id = v_ta and subject_name = 'Accounting';
    r := r || pg_temp.has('A20', 'rejecting a mark needs a reason', pg_temp.run_as(v_off, format('select public.admin_check_subject_mark(%L::uuid, %L, %L)::text', v_m, 'rejected', '')), 'ERR: Say why%');
    t := pg_temp.run_as(v_off, format('select public.admin_check_subject_mark(%L::uuid, %L, %L)::text', v_m, 'rejected', 'The mark on the document is 52, not 55.'));
    r := r || pg_temp.chk('A21', 'rejecting a mark with a reason works and tells the tutor', t || '/' || (select count(*)::text from public.notifications where profile_id = v_ta and type = 'subject_mark_checked'), '0/1');
    r := r || pg_temp.has('A22', 'a rejected mark cannot be decided again', pg_temp.run_as(v_off, format('select public.admin_check_subject_mark(%L::uuid, %L, %L)::text', v_m, 'verified', 'x')), 'ERR: This mark has already been decided');
    -- rows already verified before the standards are kept (a legacy row is written with the gate off, then touched)
    alter table public.tutor_subject_competencies disable trigger trg_subject_eligibility_gate;
    insert into public.tutor_subject_competencies (tutor_id, subject_name, subject_key, curriculum, min_grade_level, max_grade_level, verification_status, approval_route)
      values (v_ta, 'History', 'history', 'caps', 'Grade 8', 'Grade 12', 'verified', 'before_standards') returning id into v_old;
    alter table public.tutor_subject_competencies enable trigger trg_subject_eligibility_gate;
    update public.tutor_subject_competencies set updated_at = now() where id = v_old;
    r := r || pg_temp.chk('A23', 'an already verified row is kept as it is when it is touched', pg_temp.st(v_ta, 'History'), 'verified');
    r := r || pg_temp.chk('A24', 'two rows of one subject (Mathematics CAPS and IEB) share ONE offering id', (select count(distinct offering_id)::text from public.tutor_subject_competencies where tutor_id = v_ta and subject_key = 'mathematics'), '1');

    -- ============================== B. qualifications and the declaration ==============================
    r := r || pg_temp.chk('B1', 'before anything: no exemption', public.tutor_has_exempting_qualification(v_tb)::text, 'false');
    r := r || pg_temp.chk('B2', 'the tutor adds English Home Language: pending (provisional picks are not bookable)', pg_temp.add(v_tb, 'English Home Language', 'caps', 'Grade 4', 'Grade 12'), 'pending');
    r := r || pg_temp.has('B3', 'the Other qualification form needs the institution and its country', pg_temp.run_as(v_tb, format('select public.tutor_submit_qualification(%L, %L, %L, %L, 2015, 7, %L::uuid)::text', 'BA Humanities', 'bachelors', '', 'South Africa', v_db)), 'ERR: Enter the awarding institution%');
    r := r || pg_temp.has('B3b', 'and a finished year, not the future', pg_temp.run_as(v_tb, format('select public.tutor_submit_qualification(%L, %L, %L, %L, 2999, 7, %L::uuid)::text', 'BA Humanities', 'bachelors', 'UJ', 'South Africa', v_db)), 'ERR: Enter the year you completed it%');
    r := r || pg_temp.has('B3c', 'and the tutor''s own certificate', pg_temp.run_as(v_tb, format('select public.tutor_submit_qualification(%L, %L, %L, %L, 2015, 7, %L::uuid)::text', 'BA Humanities', 'bachelors', 'UJ', 'South Africa', v_da)), 'ERR: Upload the certificate first');
    t := pg_temp.run_as(v_tb, format('select public.tutor_submit_qualification(%L, %L, %L, %L, 2015, 5, %L::uuid)::text', 'Short course in tutoring', 'other', 'Online Academy', 'United Kingdom', v_db));
    select id into v_q from public.tutor_qualifications where tutor_id = v_tb and name = 'Short course in tutoring';
    r := r || pg_temp.chk('B4', 'a submitted qualification waits (pending), and exempts nothing', (select status from public.tutor_qualifications where id = v_q) || '/' || public.tutor_has_exempting_qualification(v_tb)::text, 'pending/false');
    r := r || pg_temp.has('B5', 'verifying needs the NQF level the officer confirms', pg_temp.run_as(v_off, format('select public.admin_check_qualification(%L::uuid, %L, null, %L)::text', v_q, 'verified', 'ok')), 'ERR: Confirm the NQF level%');
    r := r || pg_temp.chk('B6', 'a short course the officer confirms at NQF 4 is recorded and exempts nothing', pg_temp.run_as(v_off, format('select public.admin_check_qualification(%L::uuid, %L, 4, %L)::text', v_q, 'verified', 'short course, NQF 4')) || '/' || public.tutor_has_exempting_qualification(v_tb)::text, '0/false');
    r := r || pg_temp.chk('B6b', 'English Home Language is still pending', pg_temp.st(v_tb, 'English Home Language'), 'pending');
    t := pg_temp.run_as(v_tb, format('select public.tutor_submit_qualification(%L, %L, %L, %L, 2015, 7, %L::uuid)::text', 'BA Humanities', 'bachelors', 'University of Johannesburg', 'South Africa', v_db));
    select id into v_dq from public.tutor_qualifications where tutor_id = v_tb and name = 'BA Humanities';
    r := r || pg_temp.chk('B7', 'a degree is submitted', (select status from public.tutor_qualifications where id = v_dq), 'pending');
    r := r || pg_temp.chk('B8', 'the officer verifies it at NQF 7: no subjects approved yet (the declaration is missing)', pg_temp.run_as(v_off, format('select public.admin_check_qualification(%L::uuid, %L, 7, %L)::text', v_dq, 'verified', 'certificate and SAQA check ok')), '0');
    r := r || pg_temp.chk('B9', 'now the exemption is there', public.tutor_has_exempting_qualification(v_tb)::text, 'true');
    r := r || pg_temp.chk('B9b', 'and English Home Language is still pending: no declaration yet', pg_temp.st(v_tb, 'English Home Language'), 'pending');
    r := r || pg_temp.has('B10', 'the officer cannot approve it by hand without the declaration', pg_temp.run_as(v_off, format('select public.admin_review_tutor_subject(%L::uuid, %L, %L, %L::uuid[])::text', (select id from public.tutor_subject_competencies where tutor_id = v_tb and subject_name = 'English Home Language'), 'approve', 'fine', v_crit::text)), 'ERR: This subject cannot be approved yet: the tutor must accept the competency declaration%');
    select version into v_ver from public.competency_declaration_versions where is_current;
    r := r || pg_temp.has('B11', 'the declaration text is stored word for word', (select acknowledgement from public.competency_declaration_versions where version = 1), 'I confirm that I possess sufficient knowledge and competency to teach my selected subjects and grade levels. I understand that poor teaching performance may result in demotion, reduced earning potential or restrictions on my teaching privileges in accordance with Tutorlage''s performance standards.');
    r := r || pg_temp.has('B12', 'the declaration needs the tick (backend refuses without it)', pg_temp.run_as(v_tb, format('select public.tutor_accept_declaration(%s, false, %L::jsonb)::text', v_ver, '[{"subject":"English Home Language","curriculum":"caps","min_grade":"Grade 4","max_grade":"Grade 12"}]')), 'ERR: Tick the box to confirm the declaration');
    r := r || pg_temp.has('B13', 'and the current version', pg_temp.run_as(v_tb, format('select public.tutor_accept_declaration(%s, true, %L::jsonb)::text', v_ver + 5, '[{"subject":"English Home Language","curriculum":"caps","min_grade":"Grade 4","max_grade":"Grade 12"}]')), 'ERR: The declaration has changed%');
    r := r || pg_temp.has('B14', 'and real subjects and grades', pg_temp.run_as(v_tb, format('select public.tutor_accept_declaration(%s, true, %L::jsonb)::text', v_ver, '[{"subject":"Underwater Basket Weaving","curriculum":"caps","min_grade":"Grade 4","max_grade":"Grade 12"}]')), 'ERR: Selection 1 is not a subject on the list%');
    r := r || pg_temp.chk('B15', 'no acceptance was stored by the refusals', (select count(*)::text from public.tutor_competency_declarations where tutor_id = v_tb), '0');
    t := pg_temp.run_as(v_tb, format('select public.tutor_accept_declaration(%s, true, %L::jsonb)::text', v_ver, '[{"subject":"English Home Language","curriculum":"caps","min_grade":"Grade 4","max_grade":"Grade 12"}]'));
    r := r || pg_temp.chk('B16', 'accepting stores who, when, which version and which subject/grades', (select version::text || '/' || (selections -> 0 ->> 'subject') || '/' || (accepted_at is not null)::text from public.tutor_competency_declarations where tutor_id = v_tb), v_ver::text || '/English Home Language/true');
    r := r || pg_temp.chk('B17', 'and the waiting English Home Language is approved (qualification route, nobody approved it by hand)', pg_temp.st(v_tb, 'English Home Language') || '/' || (select approval_route from public.tutor_subject_competencies where tutor_id = v_tb and subject_name = 'English Home Language'), 'verified/qualification');
    r := r || pg_temp.chk('B18', 'an unrelated subject (Physical Sciences) is added: pending until the declaration covers it', pg_temp.add(v_tb, 'Physical Sciences', 'caps', 'Grade 10', 'Grade 12'), 'pending');
    t := pg_temp.run_as(v_tb, format('select public.tutor_accept_declaration(%s, true, %L::jsonb)::text', v_ver, '[{"subject":"English Home Language","curriculum":"caps","min_grade":"Grade 4","max_grade":"Grade 12"},{"subject":"Physical Sciences","curriculum":"caps","min_grade":"Grade 10","max_grade":"Grade 12"}]'));
    r := r || pg_temp.chk('B19', 'after accepting again it is approved, with no module marks, transcript or related degree asked', pg_temp.st(v_tb, 'Physical Sciences'), 'verified');
    r := r || pg_temp.chk('B20', 'the acceptances are kept as history (2 rows)', (select count(*)::text from public.tutor_competency_declarations where tutor_id = v_tb), '2');
    -- widening the grades sends it back for the declaration
    t := pg_temp.run_as(v_tb, format('with u as (update public.tutor_subject_competencies set min_grade_level = %L where tutor_id = %L::uuid and subject_name = %L returning 1) select count(*)::text from u', 'Grade 8', v_tb, 'Physical Sciences'));
    r := r || pg_temp.chk('B21', 'widening the grades (Grade 10 down to Grade 8) is pending again until the declaration covers them', pg_temp.st(v_tb, 'Physical Sciences') || ' [update says ' || t || ']', 'pending [update says 1]');
    -- a new version of the text makes every earlier acceptance stop counting
    update public.competency_declaration_versions set is_current = false where is_current;
    insert into public.competency_declaration_versions (version, title, intro, heading, body, acknowledgement, is_current) values (v_ver + 1, 'T', 'I', 'H', 'B', 'A', true);
    r := r || pg_temp.chk('B22', 'a new version: the old acceptance no longer covers English Home Language', public.declaration_covers(v_tb, 'English Home Language', 'caps', 'Grade 4', 'Grade 12')::text, 'false');
    r := r || pg_temp.chk('B23', 'English Home Language stays verified (approved subjects are kept)', pg_temp.st(v_tb, 'English Home Language'), 'verified');
    r := r || pg_temp.chk('B24', 'a new subject under the new version waits for the new acceptance', pg_temp.add(v_tb, 'Geography', 'caps', 'Grade 10', 'Grade 12'), 'pending');
    r := r || pg_temp.has('B25', 'acceptances cannot be changed or deleted by the tutor', pg_temp.run_as(v_tb, format('delete from public.tutor_competency_declarations where tutor_id = %L::uuid', v_tb)), 'ERR: permission denied%');
    -- a rejected qualification takes with it the subjects approved ONLY because of it
    r := r || pg_temp.chk('B26', 'the officer rejects the degree later (more checks): the qualification-route subject goes back to waiting', pg_temp.run_as(v_off, format('select public.admin_check_qualification(%L::uuid, %L, null, %L)::text', v_dq, 'rejected', 'The certificate is not genuine.')) || '/' || pg_temp.st(v_tb, 'English Home Language'), '0/pending');
    r := r || pg_temp.chk('B27', 'and the exemption is gone', public.tutor_has_exempting_qualification(v_tb)::text, 'false');
    r := r || pg_temp.chk('B28', 'and the tutor was told', (select count(*)::text from public.notifications where profile_id = v_tb and type = 'qualification_checked'), '1');
    -- mapping of verified degree-type credentials
    insert into public.tutor_credentials (tutor_id, credential_code, document_id, status, obtained_on, verified_at)
      values (v_tf, 'teaching_degree', pg_temp.doc(v_tf, 'teaching_qualification'), 'pending', date '2019-11-30', null) returning id into v_x;
    update public.tutor_verification_documents set status = 'verified' where tutor_id = v_tf and document_type::text = 'teaching_qualification';
    r := r || pg_temp.chk('B29', 'a credential that is not yet verified is not mapped', (select count(*)::text from public.tutor_qualifications where source_credential_id = v_x), '0');
    update public.tutor_credentials set status = 'verified', verified_at = now() where id = v_x;
    r := r || pg_temp.chk('B30', 'a teaching degree credential, once verified with a verified document, becomes a verified qualification at NQF 7', (select status || '/' || confirmed_nqf_level::text || '/' || completed_year::text from public.tutor_qualifications where source_credential_id = v_x), 'verified/7/2019');
    r := r || pg_temp.chk('B31', 'and it exempts', public.tutor_has_exempting_qualification(v_tf)::text, 'true');
    r := r || pg_temp.chk('B32', 'the only credential codes that map: 7 degree-type ones, none of the student or marker ones (production data is checked on the real tables)',
      (select count(*)::text from public.credential_definitions where code in ('teaching_degree', 'teaching_degree_2y', 'teaching_degree_3y', 'teaching_degree_4y', 'sace_registered_teacher', 'sace_fet_subject_teacher', 'higher_certificate_education')), '7');

    -- ============================== C. exception requests ==============================
    r := r || pg_temp.has('C1', 'an explanation that is too short is refused', pg_temp.run_as(v_tc, format('select public.tutor_submit_subject_exception(%L, %L, %L, %L, %L, %L::uuid[])::text', 'Accounting', 'caps', 'Grade 10', 'Grade 12', 'I know it', array[v_dc]::text)), 'ERR: Explain in 30 to 2000 characters%');
    r := r || pg_temp.has('C2', 'a tertiary curriculum is refused (Grade R to 12 only)', pg_temp.run_as(v_tc, format('select public.tutor_submit_subject_exception(%L, %L, %L, %L, %L, %L::uuid[])::text', 'Accounting', 'tertiary', 'Grade 10', 'Grade 12', 'Three years of tutoring first-year accounting and a finished diploma module.', array[v_dc]::text)), 'ERR: Choose a school curriculum%');
    r := r || pg_temp.has('C3', 'grades above Grade 12 are refused', pg_temp.run_as(v_tc, format('select public.tutor_submit_subject_exception(%L, %L, %L, %L, %L, %L::uuid[])::text', 'Accounting', 'caps', 'Grade 10', '1st Year Undergraduate', 'Three years of tutoring first-year accounting and a finished diploma module.', array[v_dc]::text)), 'ERR: Choose grades from Grade R to Grade 12%');
    r := r || pg_temp.has('C4', 'only the tutor''s own documents can be attached', pg_temp.run_as(v_tc, format('select public.tutor_submit_subject_exception(%L, %L, %L, %L, %L, %L::uuid[])::text', 'Accounting', 'caps', 'Grade 10', 'Grade 12', 'Three years of tutoring first-year accounting and a finished diploma module.', array[v_da]::text)), 'ERR: Attach only your own documents%');
    t := pg_temp.run_as(v_tc, format('select public.tutor_submit_subject_exception(%L, %L, %L, %L, %L, %L::uuid[])::text', 'Accounting', 'caps', 'Grade 10', 'Grade 12', 'Three years of tutoring first-year accounting and a finished diploma module.', array[v_dc]::text));
    select id into v_x from public.subject_exception_requests where tutor_id = v_tc and subject_name = 'Accounting';
    r := r || pg_temp.chk('C5', 'a request is stored (submitted) with its first history row', (select status from public.subject_exception_requests where id = v_x) || '/' || (select count(*)::text from public.subject_exception_events where request_id = v_x), 'submitted/1');
    r := r || pg_temp.chk('C6', 'the subject is not approved by being asked for', pg_temp.st(v_tc, 'Accounting'), 'none');
    r := r || pg_temp.chk('C7', 'the tutor adds it meanwhile: pending (the explanation alone approves nothing)', pg_temp.add(v_tc, 'Accounting', 'caps', 'Grade 10', 'Grade 12'), 'pending');
    r := r || pg_temp.has('C8', 'a support agent cannot decide', pg_temp.run_as(v_sup, format('select public.admin_decide_subject_exception(%L::uuid, %L, %L)::text', v_x, 'approve', 'fine')), 'ERR: Only a verification officer or a super admin can decide an exception');
    r := r || pg_temp.has('C9', 'asking for more needs words', pg_temp.run_as(v_off, format('select public.admin_decide_subject_exception(%L::uuid, %L, %L)::text', v_x, 'more_info', '')), 'ERR: Say why%');
    t := pg_temp.run_as(v_off, format('select public.admin_decide_subject_exception(%L::uuid, %L, %L)::text', v_x, 'more_info', 'Please attach the reference letter.'));
    r := r || pg_temp.chk('C10', 'more information asked: status and the tutor is told', (select status from public.subject_exception_requests where id = v_x) || '/' || (select count(*)::text from public.notifications where profile_id = v_tc and type = 'subject_exception_decided'), 'more_info_requested/1');
    t := pg_temp.run_as(v_tc, format('select public.tutor_submit_subject_exception(%L, %L, %L, %L, %L, %L::uuid[])::text', 'Accounting', 'caps', 'Grade 10', 'Grade 12', 'Three years of tutoring first-year accounting and a finished diploma module, reference letter attached.', array[v_dc]::text));
    r := r || pg_temp.chk('C11', 'the tutor sends it: the SAME request is open again (one open request) and the history grows', (select status from public.subject_exception_requests where id = v_x) || '/' || (select count(*)::text from public.subject_exception_requests where tutor_id = v_tc) || '/' || (select count(*)::text from public.subject_exception_events where request_id = v_x), 'submitted/1/3');
    r := r || pg_temp.has('C12', 'approving cannot widen the grades', pg_temp.run_as(v_off, format('select public.admin_decide_subject_exception(%L::uuid, %L, %L, %L, %L)::text', v_x, 'approve', 'Evidence checked.', 'Grade 8', 'Grade 12')), 'ERR: Approve the grades asked for, or fewer%');
    r := r || pg_temp.chk('C13', 'the officer approves Grade 10 to 11 only', pg_temp.run_as(v_off, format('select (public.admin_decide_subject_exception(%L::uuid, %L, %L, %L, %L) is not null)::text', v_x, 'approve', 'Evidence checked, Grade 10 and 11 only.', 'Grade 10', 'Grade 11')), 'true');
    r := r || pg_temp.chk('C14', 'the subject is now verified for exactly those grades, by the exception route', (select verification_status::text || '/' || min_grade_level || '/' || max_grade_level || '/' || approval_route from public.tutor_subject_competencies where tutor_id = v_tc and subject_name = 'Accounting'), 'verified/Grade 10/Grade 11/exception');
    r := r || pg_temp.chk('C15', 'the request keeps who decided, when, the reason and the limits', (select (decided_by = v_off)::text || '/' || (decided_at is not null)::text || '/' || granted_min_grade || '-' || granted_max_grade from public.subject_exception_requests where id = v_x), 'true/true/Grade 10-Grade 11');
    t := pg_temp.run_as(v_tc, format('with u as (update public.tutor_subject_competencies set max_grade_level = %L where tutor_id = %L::uuid and subject_name = %L returning 1) select count(*)::text from u', 'Grade 12', v_tc, 'Accounting'));
    r := r || pg_temp.chk('C16', 'the tutor widens to Grade 12: it is NOT covered by the exception, so it waits', pg_temp.st(v_tc, 'Accounting') || ' [update says ' || t || ']', 'pending [update says 1]');
    r := r || pg_temp.chk('C17', 'a different subject is not approved by that exception', pg_temp.add(v_tc, 'Economics', 'caps', 'Grade 10', 'Grade 11'), 'pending');
    r := r || pg_temp.has('C18', 'a decided request cannot be decided again', pg_temp.run_as(v_off, format('select public.admin_decide_subject_exception(%L::uuid, %L, %L)::text', v_x, 'reject', 'changed my mind')), 'ERR: This request has already been decided');
    t := pg_temp.run_as(v_tc, format('with u as (update public.tutor_subject_competencies set max_grade_level = %L where tutor_id = %L::uuid and subject_name = %L returning 1) select count(*)::text from u', 'Grade 11', v_tc, 'Accounting'));
    r := r || pg_temp.chk('C19', 'narrowed back to Grade 10 to 11 it is approved again by the same exception', pg_temp.st(v_tc, 'Accounting'), 'verified');
    t := pg_temp.run_as(v_off, format('select public.admin_revoke_subject_exception(%L::uuid, %L)::text', v_x, 'New information from the school.'));
    r := r || pg_temp.chk('C20', 'the officer revokes the exception later: the subject goes back to waiting, the history says why', t || '/' || pg_temp.st(v_tc, 'Accounting') || '/' || (select count(*)::text from public.subject_exception_events where request_id = v_x and event = 'revoked'), '/pending/1');
    -- reject path and the officer's pre-approval
    t := pg_temp.run_as(v_tc, format('select public.tutor_submit_subject_exception(%L, %L, %L, %L, %L, %L::uuid[])::text', 'History', 'caps', 'Grade 10', 'Grade 12', 'I read a lot of history books and watch many documentaries about it.', '{}'));
    select id into v_x from public.subject_exception_requests where tutor_id = v_tc and subject_name = 'History';
    r := r || pg_temp.has('C21', 'rejecting needs a reason', pg_temp.run_as(v_off, format('select public.admin_decide_subject_exception(%L::uuid, %L, %L)::text', v_x, 'reject', '')), 'ERR: Say why%');
    t := pg_temp.run_as(v_off, format('select public.admin_decide_subject_exception(%L::uuid, %L, %L)::text', v_x, 'reject', 'Not enough evidence of teaching or study in history.'));
    r := r || pg_temp.chk('C22', 'rejected: the status says so and nothing is approved', (select status from public.subject_exception_requests where id = v_x) || '/' || pg_temp.st(v_tc, 'History'), 'rejected/none');
    t := pg_temp.run_as(v_off, format('select (public.admin_preapprove_subject(%L::uuid, %L, %L, %L, %L, %L) is not null)::text', v_tc, 'caps', 'Life Orientation', 'Grade 8', 'Grade 9', 'Counsellor at a school for ten years'));
    r := r || pg_temp.chk('C23', 'the officer''s pre-approval still works and leaves an approved exception record', t || '/' || pg_temp.st(v_tc, 'Life Orientation') || '/' || (select count(*)::text from public.subject_exception_requests where tutor_id = v_tc and subject_name = 'Life Orientation' and source = 'admin_preapproval' and status = 'approved'), 'true/verified/1');
    r := r || pg_temp.chk('C24', 'a tutor who already has the 70% mark cannot ask for an exception (never asked for extra evidence)', pg_temp.run_as(v_ta, format('select public.tutor_submit_subject_exception(%L, %L, %L, %L, %L, %L::uuid[])::text', 'Mathematics', 'caps', 'Grade 10', 'Grade 12', 'Three years of tutoring first-year accounting and a finished diploma module.', '{}')), 'ERR: You already qualify to offer this subject; you do not need an exception');

    -- ============================== D. every path, the catalogue, Grade R to 12 ==============================
    r := r || pg_temp.has('D1', 'a tertiary curriculum row is refused for a tutor', pg_temp.add(v_td, 'Mathematics', 'tertiary', 'Grade 10', 'Grade 12'), 'ERR: Tutorlage offers lessons for Grade R to Grade 12 only');
    r := r || pg_temp.has('D2', 'grades above Grade 12 are refused for a tutor', pg_temp.add(v_td, 'Mathematics', 'caps', 'Grade 10', 'Honours'), 'ERR: Choose grades from Grade R to Grade 12%');
    r := r || pg_temp.has('D3', 'Adult / Professional Development is refused', pg_temp.add(v_td, 'Mathematics', 'caps', 'Grade R', 'Adult / Professional Development'), 'ERR: Choose grades from Grade R to Grade 12%');
    begin
      insert into public.tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status)
      values (v_td, 'Mathematics', 'tertiary', 'Grade 10', 'Grade 12', 'pending');
      r := r || E'D4b the owner role inserting a tertiary row: accepted FAIL\n';
    exception when others then
      r := r || pg_temp.chk('D4b', 'the owner role inserting a tertiary row is refused too', sqlerrm, 'Tutorlage offers lessons for Grade R to Grade 12 only');
    end;
    r := r || pg_temp.has('D5', 'a primary-phase band holds: Natural Sciences from Grade 4 is refused', pg_temp.add(v_td, 'Natural Sciences', 'caps', 'Grade 4', 'Grade 9'), 'ERR: Natural Sciences is taught from Grade 7 to Grade 9 only');
    r := r || pg_temp.chk('D6', 'and Grade 7 to 9 is accepted (pending)', pg_temp.add(v_td, 'Natural Sciences', 'caps', 'Grade 7', 'Grade 9'), 'pending');
    r := r || pg_temp.chk('D7', 'a typed subject that is not on the list can sit as a pending candidate', pg_temp.add(v_td, 'Underwater Basket Weaving', 'caps', 'Grade 8', 'Grade 12'), 'pending');
    begin
      update public.tutor_subject_competencies set verification_status = 'verified' where tutor_id = v_td and subject_name = 'Underwater Basket Weaving';
      r := r || E'D8 a subject not on the list became verified FAIL\n';
    exception when others then
      r := r || pg_temp.chk('D8', 'but it can never be verified, by anyone, until an admin adds it to the list', sqlerrm, 'This subject is not on Tutorlage''s subject list, so it cannot be approved');
    end;
    r := r || pg_temp.chk('D9', 'the primary-phase bands are seeded (6) and nothing else is banded', (select count(*)::text from public.subject_grade_bands), '6');
    r := r || pg_temp.chk('D10', 'the pass mark is read from the settings table, not from the page (a 79% rule would refuse a 75)', (select setting_value #>> '{}' from public.system_settings where setting_key = 'recruitment_min_subject_pct'), '70');

    -- ============================== E. stop offering and the key ==============================
    t := pg_temp.run_as(v_td, format('select public.tutor_submit_subject_mark(%L, 82, %L, %L::uuid)::text', 'Life Sciences', 'matric', v_dd));
    select id into v_m from public.tutor_subject_marks where tutor_id = v_td and subject_name = 'Life Sciences';
    t := pg_temp.run_as(v_off, format('select public.admin_check_subject_mark(%L::uuid, %L, %L)::text', v_m, 'verified', 'ok'));
    r := r || pg_temp.chk('E1', 'the tutor adds Life Sciences with a verified 82: verified', pg_temp.add(v_td, 'Life Sciences', 'caps', 'Grade 10', 'Grade 12'), 'verified');
    select id, offering_id into v_c, v_old from public.tutor_subject_competencies where tutor_id = v_td and subject_name = 'Life Sciences';
    r := r || pg_temp.has('E2', 'a tutor can no longer delete a subject row', pg_temp.run_as(v_td, format('delete from public.tutor_subject_competencies where id = %L::uuid', v_c)), 'ERR: permission denied%');
    r := r || pg_temp.chk('E3', 'no policy lets a tutor delete (no DELETE or ALL policy remains)', (select count(*)::text from pg_policies where schemaname = 'public' and tablename = 'tutor_subject_competencies' and cmd in ('DELETE', 'ALL')), '0');
    r := r || pg_temp.chk('E4', 'authenticated has no DELETE right on the table', has_table_privilege('authenticated', 'public.tutor_subject_competencies', 'delete')::text, 'false');
    r := r || pg_temp.has('E5', 'another tutor cannot stop my subject', pg_temp.run_as(v_ta, format('select public.tutor_stop_offering(%L::uuid)::text', v_c)), 'ERR: That is not one of your subjects');
    t := pg_temp.run_as(v_td, format('select public.tutor_stop_offering(%L::uuid)::text', v_c));
    select id into v_h from public.tutor_subject_offering_history where tutor_id = v_td and subject_key = 'life sciences';
    r := r || pg_temp.chk('E6', 'stop offering: the live row is gone and the tombstone keeps it (same offering id, status, route, who and when)', (select count(*)::text from public.tutor_subject_competencies where id = v_c) || '/' || (select (offering_id = v_old)::text || '/' || status_at_stop::text || '/' || approval_route || '/' || (stopped_by = v_td)::text from public.tutor_subject_offering_history where id = v_h), '0/true/verified/mark/true');
    r := r || pg_temp.chk('E7', 'the tutor can read their own history', pg_temp.run_as(v_td, 'select count(*)::text from public.tutor_subject_offering_history'), '1');
    r := r || pg_temp.chk('E8', 'and another tutor cannot', pg_temp.run_as(v_ta, 'select count(*)::text from public.tutor_subject_offering_history'), '0');
    t := pg_temp.add(v_td, 'Life Sciences', 'caps', 'Grade 10', 'Grade 12');
    r := r || pg_temp.chk('E9', 're-adding the subject gets the SAME offering id (history stays tied to a stable id)', t || '/' || coalesce((select (offering_id = v_old)::text from public.tutor_subject_competencies where tutor_id = v_td and subject_name = 'Life Sciences'), 'no row'), 'verified/true');
    -- a restriction on the tombstone survives a re-add (set here as the owner; a later stage sets it from the monitoring)
    update public.tutor_subject_competencies set verification_status = 'pending' where tutor_id = v_td and subject_name = 'Life Sciences';
    t := pg_temp.run_as(v_td, format('select public.tutor_stop_offering(id)::text from public.tutor_subject_competencies where tutor_id = %L::uuid and subject_name = %L', v_td, 'Life Sciences'));
    update public.tutor_subject_offering_history set restricted = true, restriction_note = 'test restriction', restricted_at = now() where tutor_id = v_td and subject_key = 'life sciences';
    r := r || pg_temp.chk('E10', 'removing and re-adding does not wash a restriction: the re-added subject stays pending even with a verified 82% mark', pg_temp.add(v_td, 'Life Sciences', 'caps', 'Grade 10', 'Grade 12'), 'pending');
    r := r || pg_temp.chk('E11', 'nor in another curriculum, nor with other grades', pg_temp.add(v_td, 'Life Sciences', 'ieb', 'Grade 11', 'Grade 12'), 'pending');
    begin
      update public.tutor_subject_competencies set verification_status = 'verified' where tutor_id = v_td and subject_name = 'Life Sciences' and curriculum = 'caps';
      r := r || E'E12 a restricted subject became verified FAIL\n';
    exception when others then
      r := r || pg_temp.chk('E12', 'and no path (not even the owner role) can verify it', sqlerrm, 'This subject is restricted for this tutor; it can only be lifted by Tutorlage');
    end;
    r := r || pg_temp.chk('E13', 'the restriction itself is not readable-writable by the tutor (the table has no write right)', has_table_privilege('authenticated', 'public.tutor_subject_offering_history', 'update')::text || '/' || has_table_privilege('authenticated', 'public.tutor_subject_offering_history', 'insert')::text, 'false/false');
    r := r || pg_temp.chk('E14', 'the live-row insert and update policies for a tutor are by id', (select count(*)::text from pg_policies where schemaname = 'public' and tablename = 'tutor_subject_competencies' and cmd in ('INSERT', 'UPDATE') and roles::text like '%public%'), '2');

    -- ============================== F. education students and the old routes ==============================
    r := r || pg_temp.chk('F1', 'a student teacher in a B.Ed no longer proves subject competence', (select proves_subject_competence::text from public.credential_definitions where code = 'student_teacher_enrolled'), 'false');
    r := r || pg_temp.chk('F2', 'nor does a completed practicum', (select proves_subject_competence::text from public.credential_definitions where code = 'practicum_complete'), 'false');
    r := r || pg_temp.chk('F3', 'but their credential and level are unchanged (1A and 2C)', (select string_agg(code || '=' || entry_sub_tier_id, ',' order by code) from public.credential_definitions where code in ('student_teacher_enrolled', 'practicum_complete')), 'practicum_complete=2C,student_teacher_enrolled=1A');
    r := r || pg_temp.chk('F4', 'a verified teaching degree still proves it (and now also maps to a qualification)', (select proves_subject_competence::text from public.credential_definitions where code = 'teaching_degree'), 'true');
    -- the old Tier 1 route: a verified 70+ record of the same subject satisfies the gate; training and the test stay Tier 1's own gates
    insert into public.tier1_academic_records (tutor_id, subject_name, mark_pct, source, document_path, status) values (v_tf, 'Accounting', 70, 'matric', 'zz/x.pdf', 'verified');
    r := r || pg_temp.chk('F5', 'a Tier 1 record of 70 in the subject satisfies the gate for an explicit approval (route tier1)', public.subject_eligibility_route(v_tf, 'Accounting', 'caps', 'Grade 10', 'Grade 12'), 'tier1');
    r := r || pg_temp.chk('F6', 'but it never approves a subject by itself on adding (Tier 1 training and test are still needed)', pg_temp.add(v_tf, 'Accounting', 'caps', 'Grade 10', 'Grade 12'), 'pending');
    r := r || pg_temp.chk('F7', 'the education student with nothing: Mathematics pending', pg_temp.add(v_te, 'Mathematics', 'caps', 'Grade 8', 'Grade 10'), 'pending');
    r := r || pg_temp.has('F8', 'and the checklist route is refused for them too', pg_temp.run_as(v_off, format('select public.admin_review_tutor_subject(%L::uuid, %L, %L, %L::uuid[])::text', (select id from public.tutor_subject_competencies where tutor_id = v_te), 'approve', 'a student', v_crit::text)), 'ERR: This subject cannot be approved:%');
  exception when others then
    r := r || E'ABORT before the end: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%' or l like 'ABORT%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'% lines, % FAIL/ABORT\n%', nlines, nfail, r;
end $$;
