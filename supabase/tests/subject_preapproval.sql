-- Rolled-back test of 20261205100000_subject_preapproval.sql (the admin approves a subject in advance; PM lines 116 and 119).
-- Run with the runner after every earlier migration the database lacks. Made-up people, undone with everything else. Lines end "ok" or "FAIL (want ...)".
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  t1 uuid := gen_random_uuid(); t2 uuid := gen_random_uuid(); sup uuid := gen_random_uuid(); vo uuid := gen_random_uuid(); sa uuid := gen_random_uuid();
  d1 uuid; d2 uuid; p1 uuid; p2 uuid; p3 uuid; c1 uuid; c2 uuid;
  v text; nfail int; nlines int;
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
      if p_u is null then
        perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
        set local role anon;
      else
        perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true);
        set local role authenticated;
      end if;
      begin
        execute p_sql into v;
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return coalesce(v, 'null');
      exception when others then
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return 'ERR: ' || sqlerrm;
      end;
    end $f$ $mk$;
  execute $mk$ create function pg_temp.pre(p_u uuid, p_t uuid, p_cur text, p_sub text, p_min text, p_max text, p_reason text, p_doc uuid default null) returns text language sql as $f$
      select pg_temp.run_as(p_u, format('select public.admin_preapprove_subject(%L, %L, %L, %L, %L, %L, %L)::text', p_t, p_cur, p_sub, p_min, p_max, p_reason, p_doc)) $f$ $mk$;
  execute $mk$ create function pg_temp.comp(p_t uuid, p_sub text) returns text language sql as $f$
      select coalesce((select verification_status::text || ' ' || min_grade_level || '-' || max_grade_level from public.tutor_subject_competencies where tutor_id = p_t and subject_name = p_sub and curriculum = 'caps'), 'none') $f$ $mk$;
  execute $mk$ create function pg_temp.notes(p_t uuid, p_type text) returns text language sql as $f$ select count(*)::text from public.notifications where profile_id = p_t and type = p_type $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 'pa.' || u || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Test', 'date_of_birth', adult), '{}' from unnest(array[t1, t2]) u;
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 'pa.' || u || '@example.invalid', '{}', '{}' from unnest(array[sup, vo, sa]) u;
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active)
    values (sup, 'Su', 'Per', 'pa.' || sup || '@example.invalid', '', 'super_admin', true), (vo, 'Val', 'Officer', 'pa.' || vo || '@example.invalid', '', 'verification_officer', true),
           (sa, 'Sid', 'Agent', 'pa.' || sa || '@example.invalid', '', 'support_agent', true);
  update tutor_profiles set is_verified = true where id = t1;
  insert into tutor_verification_documents (tutor_id, document_type, document_url) values (t2, 'teaching_qualification', t2 || '/q.pdf') returning id into d2;
  insert into tutor_verification_documents (tutor_id, document_type, document_url) values (t1, 'teaching_qualification', t1 || '/q.pdf') returning id into d1;
  insert into tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level) values (t2, 'Physical Sciences', 'caps', 'Grade 10', 'Grade 12') returning id into c2;

  v := pg_temp.pre(vo, t1, 'CAPS', 'mathematics', 'grade 8', 'Grade 12', 'Maths teacher at a school we know');
  p1 := case when v like 'ERR%' then null else v::uuid end;
  r := r || pg_temp.chk('A1', 'a subject the tutor never declared is approved at once, with the list''s spelling', pg_temp.comp(t1, 'Mathematics'), 'verified Grade 8-Grade 12');
  select id into c1 from tutor_subject_competencies where tutor_id = t1 and subject_name = 'Mathematics';
  r := r || pg_temp.chk('A2', 'who and why: the review note, the activity log and the record',
    (select (review_note = 'Approved in advance. Maths teacher at a school we know' and reviewed_by = vo)::text from tutor_subject_reviews where competency_id = c1) || ' ' ||
    (select count(*)::text from admin_audit_logs where target_entity_id = c1 and metadata ->> 'kind' = 'subject_preapproved' and admin_id = vo) || ' ' || (select (approved_by = vo and created_the_subject)::text from admin_subject_preapprovals where id = p1), 'true 1 true');
  r := r || pg_temp.chk('A3', 'the tutor is told what, and that it can be removed', (select (body like 'Mathematics (CAPS, Grade 8 to Grade 12) is now approved%remove it on your Teaching page.' and body not like '%once your profile is verified%')::text from notifications where profile_id = t1 and type = 'subject_preapproved'), 'true');

  v := pg_temp.pre(sup, t2, 'caps', 'Physical Sciences', 'Grade 11', 'Grade 12', null, d2);
  p2 := case when v like 'ERR%' then null else v::uuid end;
  r := r || pg_temp.chk('B1', 'a waiting claim is approved in advance on a document alone, with the grades chosen', pg_temp.comp(t2, 'Physical Sciences'), 'verified Grade 11-Grade 12');
  r := r || pg_temp.chk('B2', 'an unverified tutor stays unverified and is told families see it once verified',
    (select is_verified::text from tutor_profiles where id = t2) || ' ' || (select (body like '%Families will see it once your profile is verified (your ID and police clearance). If you do not want%')::text from notifications where profile_id = t2 and type = 'subject_preapproved'), 'false true');
  r := r || pg_temp.chk('B3', 'the note names the document', (select review_note from tutor_subject_reviews where competency_id = c2), 'Approved in advance.  Rests on the tutor''s document: teaching qualification.');

  r := r || pg_temp.chk('C1', 'already approved is refused', pg_temp.pre(vo, t1, 'caps', 'Mathematics', 'Grade 8', 'Grade 9', 'Another reason here'), 'ERR: This subject is already approved for this tutor');
  r := r || pg_temp.chk('C2', 'a reason or a document is required, and a reason of one word is too short', pg_temp.pre(vo, t1, 'caps', 'English Home Language', 'Grade 8', 'Grade 9', null) || ' / ' || pg_temp.pre(vo, t1, 'caps', 'English Home Language', 'Grade 8', 'Grade 9', 'yes'),
    'ERR: Give a short reason, or choose the document this rests on / ERR: The reason must be 10 to 500 characters');
  r := r || pg_temp.chk('C3', 'another tutor''s document is refused', pg_temp.pre(vo, t1, 'caps', 'Accounting', 'Grade 10', 'Grade 12', null, d2), 'ERR: That document is not one of this tutor''s accepted or waiting documents');
  r := r || pg_temp.chk('C4', 'unknown curriculum, subject or grades the wrong way round are refused', concat_ws(' / ', pg_temp.pre(vo, t1, 'xx', 'Accounting', 'Grade 10', 'Grade 12', 'A good reason here'), pg_temp.pre(vo, t1, 'caps', 'Alchemy', 'Grade 10', 'Grade 12', 'A good reason here'), pg_temp.pre(vo, t1, 'caps', 'Accounting', 'Grade 12', 'Grade 10', 'A good reason here')),
    'ERR: Choose the curriculum / ERR: Choose a subject from the list / ERR: Choose the grades, the lower one first');
  r := r || pg_temp.chk('C5', 'a support agent and a tutor are refused; a visitor cannot call it', concat_ws(' ', (pg_temp.pre(sa, t1, 'caps', 'Accounting', 'Grade 10', 'Grade 12', 'A good reason here') like 'ERR: Only a verification officer%')::text,
      (pg_temp.pre(t1, t1, 'caps', 'Accounting', 'Grade 10', 'Grade 12', 'A good reason here') like 'ERR: Only a verification officer%')::text, (pg_temp.pre(null, t1, 'caps', 'Accounting', 'Grade 10', 'Grade 12', 'A good reason here') like 'ERR: permission denied%')::text), 'true true true');
  r := r || pg_temp.chk('C6', 'nothing refused left a subject behind', (select count(*)::text from tutor_subject_competencies where tutor_id = t1), '1');
  r := r || pg_temp.chk('C7', 'the record is closed to the app', (pg_temp.run_as(sup, 'select count(*)::text from public.admin_subject_preapprovals') like 'ERR: permission denied%')::text, 'true');

  r := r || pg_temp.chk('L1', 'the admin reads the list with who and why', pg_temp.run_as(sa, format('select concat_ws(%L, x->0->>%L, x->0->>%L, x->0->>%L, x->0->>%L) from (select public.admin_tutor_preapprovals(%L) x) s', '|', 'subject', 'approved_by', 'reason', 'status_now', t1)),
    'Mathematics|Val Officer|Maths teacher at a school we know|verified');

  r := r || pg_temp.chk('W1', 'withdrawing needs a reason', pg_temp.run_as(vo, format('select public.admin_withdraw_preapproval(%L, %L)', p1, 'no')), 'ERR: Give the reason (10 to 500 characters)');
  r := r || pg_temp.chk('W2', 'a subject the admin created is removed, and the tutor told', pg_temp.run_as(vo, format('select public.admin_withdraw_preapproval(%L, %L)', p1, 'Added to the wrong tutor')) || ' ' || pg_temp.comp(t1, 'Mathematics') || ' ' || pg_temp.notes(t1, 'subject_preapproval_withdrawn'), 'removed none 1');
  r := r || pg_temp.chk('W3', 'twice is refused', pg_temp.run_as(vo, format('select public.admin_withdraw_preapproval(%L, %L)', p1, 'Added to the wrong tutor')), 'ERR: This approval was already withdrawn');
  v := pg_temp.run_as(sup, format('select public.admin_withdraw_preapproval(%L, %L)', p2, 'The document was the wrong year'));
  r := r || pg_temp.chk('W4', 'a claim that was waiting goes back to waiting with its own grades, its note gone', v || ' ' || pg_temp.comp(t2, 'Physical Sciences') || ' ' || (select count(*)::text from tutor_subject_reviews where competency_id = c2),
    'back_to_waiting pending Grade 10-Grade 12 0');

  v := pg_temp.pre(vo, t1, 'caps', 'Accounting', 'Grade 10', 'Grade 12', 'Accounting teacher for years');
  p3 := v::uuid;
  -- stage 1 (PM line 169 (e)): a tutor can no longer DELETE a subject; "Stop offering" keeps a tombstone and takes the subject out of what families see
  perform pg_temp.run_as(t1, format('select public.tutor_stop_offering((select id from public.tutor_subject_competencies where tutor_id = %L and subject_name = %L))::text', t1, 'Accounting'));
  r := r || pg_temp.chk('T1', 'the tutor removes it and the record says so', pg_temp.comp(t1, 'Accounting') || ' ' || (select (removed_by_tutor_at is not null)::text from admin_subject_preapprovals where id = p3), 'none true');
  r := r || pg_temp.chk('T2', 'withdrawing afterwards changes nothing and sends nothing', pg_temp.run_as(vo, format('select public.admin_withdraw_preapproval(%L, %L)', p3, 'Tidying the record up')) || ' ' || pg_temp.notes(t1, 'subject_preapproval_withdrawn'), 'already_removed 1');

  perform pg_temp.run_as(sup, format('select public.place_safety_hold(%L, %L)::text', t2, 'A made-up report for this test'));
  v := pg_temp.pre(vo, t2, 'caps', 'Mathematics', 'Grade 8', 'Grade 9', 'A good reason here');
  r := r || pg_temp.chk('H1', 'no notice goes to a person on a safety hold', (v not like 'ERR%')::text || ' ' || pg_temp.notes(t2, 'subject_preapproved'), 'true 1');

  insert into account_deletion_records (closure_id, profile_id, role, started_by, started_how, closed_at, deleted, kept, outside) values (gen_random_uuid(), t1, 'tutor', t1, 'self', now(), '{}', '{}', '{}');
  r := r || pg_temp.chk('X1', 'closing an account removes the words, keeps who and what, and says so', (select count(*) filter (where reason is not null or withdraw_reason is not null) || ' ' || count(*) from admin_subject_preapprovals where tutor_id = t1) || ' ' || (select deleted ->> 'subject_preapproval_reasons' from account_deletion_records where profile_id = t1), '0 2 2');

  exception when others then
    r := r || 'UNEXPECTED ERROR FAIL: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'SUBJECT PRE-APPROVAL TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
