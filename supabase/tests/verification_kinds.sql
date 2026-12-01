-- Rolled-back test of 20261129100000_verification_kinds.sql (verified by scan = online only; by person = online and in person; CEO, 28 Nov 2026).
-- Run with the runner after the monthly plans migration and every later one the database lacks. Made-up people (example.invalid).
-- Every line ends "ok" or "FAIL (want ...)".
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  t1 uuid := gen_random_uuid(); t2 uuid := gen_random_uuid(); t3 uuid := gen_random_uuid();
  p uuid := gen_random_uuid();
  sa uuid := gen_random_uuid(); vo uuid := gen_random_uuid(); spt uuid := gen_random_uuid();
  v text; nfail int; nlines int; n0 int;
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
        perform set_config('request.jwt.claims', '', true);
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
  execute $mk$ create function pg_temp.kind(p uuid) returns text language sql as $f$
      select coalesce((select kind || case when set_by is null then ' by nobody' else ' by admin' end from public.tutor_verification_kinds where tutor_id = p), 'none') $f$ $mk$;
  execute $mk$ create function pg_temp.plan_row(p_tutor uuid, p_payer uuid, p_mode text) returns text language plpgsql as $f$
    begin
      insert into public.lesson_plans (payer_id, student_id, tutor_id, reference, lessons, level_id, total_rand, agreement_version, mode, place, plan_from, first_start, last_start)
      values (p_payer, p_payer, p_tutor, 'zz_kind_' || replace(gen_random_uuid()::text, '-', ''), 1, '2C', 280, 'x', p_mode, case when p_mode = 'in_person' then '1 Test Road' end, current_date, now(), now());
      return 'ok';
    exception when others then return 'ERR: ' || sqlerrm;
    end $f$ $mk$;

  r := r || pg_temp.chk('B1', 'every tutor verified before has the kind "by person", none is without one',
    (select count(*) filter (where k.kind is null)::text || ' ' || count(*) filter (where k.kind = 'scan')::text from tutor_profiles tp left join tutor_verification_kinds k on k.tutor_id = tp.id where tp.is_verified), '0 0');

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 'vk.' || u || '@example.invalid', jsonb_build_object('role', rl, 'first_name', nm, 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (t1, 'tutor', 'Tia'), (t2, 'tutor', 'Tom'), (t3, 'tutor', 'Tam'), (p, 'parent', 'Pat')) x(u, rl, nm);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 'vk.' || u || '@example.invalid', '{}', '{}' from unnest(array[sa, vo, spt]) u;
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
    (sa, 'Sue', 'Admin', 'vk.' || sa || '@example.invalid', '', 'super_admin', true),
    (vo, 'Val', 'Officer', 'vk.' || vo || '@example.invalid', '', 'verification_officer', true),
    (spt, 'Sid', 'Support', 'vk.' || spt || '@example.invalid', '', 'support_agent', true);
  update profiles set date_of_birth = adult::date where id in (t1, t2, t3, p);
  insert into tutor_onboarding (tutor_id, track, grandfathered) values (t1, 'beginner', true), (t2, 'beginner', true), (t3, 'beginner', true)
    on conflict (tutor_id) do update set grandfathered = true;
  insert into tutor_verification_documents (tutor_id, document_type, document_url, status, issued_on)
    select tt, dt::public.doc_type, 'fixture/' || dt || '-' || tt, 'verified'::public.verification_status, current_date
      from unnest(array[t1, t2, t3]) tt, unnest(array['identity_doc', 'police_clearance']) dt;

  r := r || pg_temp.chk('K1', 'not verified: no kind', pg_temp.kind(t1), 'none');
  v := pg_temp.run_as(vo, format('select (public.admin_approve_tutor(%L) ->> %L)', t1, 'ready'));
  r := r || pg_temp.chk('K2', 'an officer''s approval is "by person"', v || ' ' || pg_temp.kind(t1), 'true person by admin');
  update tutor_profiles set onboarding_status = 'verified', is_verified = true where id = t2;
  r := r || pg_temp.chk('K3', 'any other approval is "by person" too', pg_temp.kind(t2), 'person by nobody');
  perform set_config('tutorlage.scan_approval', t3::text, true);
  update tutor_profiles set onboarding_status = 'verified', is_verified = true where id = t3;
  perform set_config('tutorlage.scan_approval', '', true);
  r := r || pg_temp.chk('K4', 'only the scan approval stamps "by scan"', pg_temp.kind(t3), 'scan by nobody');
  r := r || pg_temp.chk('K5', 'the tutor''s own screen is told', pg_temp.run_as(t3, 'select public.my_verification_kind()') || ' ' || pg_temp.run_as(t1, 'select public.my_verification_kind()') || ' ' || pg_temp.run_as(p, 'select public.my_verification_kind()'), 'scan person null');
  perform pg_temp.run_as(vo, format('select public.admin_reject_tutor(%L, %L)::text', t2, 'Withdrawn for this test'));
  r := r || pg_temp.chk('K6', 'taken back: the kind goes', pg_temp.kind(t2), 'none');

  -- contact and in person
  update system_settings set setting_value = '"2026-11-28b"'::jsonb where setting_key in ('current_terms_version', 'direct_contact_since_terms_version');
  r := r || pg_temp.chk('C1', 'approval for contact and in person is refused for a tutor verified by scan', pg_temp.run_as(sa, format('select public.admin_set_tutor_contact_approval(%L, true)::text', t3)),
    'ERR: Only a tutor verified by person can be approved for direct contact and in-person lessons.');
  v := pg_temp.run_as(sa, format('select public.admin_set_tutor_contact_approval(%L, true) ->> %L', t1, 'offered'));
  r := r || pg_temp.chk('C2', 'and allowed and offered for a tutor verified by person', v, 'true');
  r := r || pg_temp.chk('C3', 'an in-person plan: allowed by person, refused by scan, online allowed by scan',
    pg_temp.plan_row(t1, p, 'in_person') || ' | ' || pg_temp.plan_row(t3, p, 'in_person') || ' | ' || pg_temp.plan_row(t3, p, 'online'), 'ok | ERR: This tutor teaches online only. | ok');
  insert into tutor_contact_approvals (tutor_id, approved) values (t3, true) on conflict (tutor_id) do update set approved = true;
  r := r || pg_temp.chk('C4', 'even a flag written some other way offers nothing to a tutor verified by scan', public.tutor_contact_allowed(t3)::text, 'false');

  -- changing the kind
  r := r || pg_temp.chk('A1', 'a support agent, a tutor and a signed-out visitor cannot change it',
    concat_ws(' | ', pg_temp.run_as(spt, format('select public.admin_set_verification_kind(%L, %L, %L)::text', t3, 'person', 'Met in person at the campus')),
      pg_temp.run_as(t3, format('select public.admin_set_verification_kind(%L, %L, %L)::text', t3, 'person', 'Met in person at the campus')),
      (pg_temp.run_as(null, format('select public.admin_set_verification_kind(%L, %L, %L)::text', t3, 'person', 'Met in person at the campus')) like 'ERR: permission denied%')::text),
    'ERR: Only a verification officer or a super admin can change how a tutor is verified | ERR: Only a verification officer or a super admin can change how a tutor is verified | true');
  r := r || pg_temp.chk('A2', 'a reason is needed', pg_temp.run_as(vo, format('select public.admin_set_verification_kind(%L, %L, %L)::text', t3, 'person', 'ok')), 'ERR: Give the reason (10 to 500 characters), for example how you met or checked the tutor');
  select count(*) into n0 from admin_audit_logs where target_entity_id = t3;
  v := pg_temp.run_as(vo, format('select public.admin_set_verification_kind(%L, %L, %L) ->> %L', t3, 'person', 'Met in person at the campus', 'changed'));
  r := r || pg_temp.chk('A3', 'the officer moves a tutor to "by person": audited, and contact is now offered', v || ' ' || pg_temp.kind(t3) || ' ' || ((select count(*) from admin_audit_logs where target_entity_id = t3) - n0) || ' ' || public.tutor_contact_allowed(t3)::text, 'true person by admin 1 true');
  v := pg_temp.run_as(vo, format('select public.admin_set_verification_kind(%L, %L, %L) ->> %L', t1, 'scan', 'Recorded wrongly, not met yet', 'changed'));
  r := r || pg_temp.chk('A4', 'moved back to "by scan": contact stops being offered at once', v || ' ' || public.tutor_contact_allowed(t1)::text || ' ' || pg_temp.plan_row(t1, p, 'in_person'), 'true false ERR: This tutor teaches online only.');
  r := r || pg_temp.chk('A5', 'the admin list: only admins; verified tutors with their kind',
    pg_temp.run_as(vo, format('select string_agg(kind || %L || contact_approved, %L order by kind) from public.admin_verification_kinds() where tutor_id in (%L, %L, %L)', '/', ',', t1, t2, t3)) || ' | ' || pg_temp.run_as(p, 'select count(*)::text from public.admin_verification_kinds()'),
    'person/true,scan/true | ERR: Admins only');
  r := r || pg_temp.chk('A6', 'the table is closed to the app', (pg_temp.run_as(vo, 'select count(*)::text from public.tutor_verification_kinds') like 'ERR: permission denied%')::text, 'true');

  exception when others then
    r := r || 'UNEXPECTED ERROR FAIL: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'VERIFICATION KINDS TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
