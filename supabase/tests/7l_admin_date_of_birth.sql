-- Rolled-back test of admin_set_date_of_birth() auditing (migration 20260930210000). See README.md.
do $$
declare
  r text := E'\n';
  v_admin uuid := gen_random_uuid();
  v_tutor uuid := gen_random_uuid();
  v_officer uuid := gen_random_uuid();
  v_cnt int;
  z uuid := '00000000-0000-0000-0000-000000000000';
begin
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (v_admin, z,'authenticated','authenticated','t.a.'||v_admin||'@example.invalid', '{}'::jsonb, '{}'),
    (v_tutor, z,'authenticated','authenticated','t.t.'||v_tutor||'@example.invalid', jsonb_build_object('role','tutor'), '{}'),
    (v_officer, z,'authenticated','authenticated','t.o.'||v_officer||'@example.invalid', '{}'::jsonb, '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role) values (v_admin, 'T', 'Admin', 'x@example.invalid', '', 'super_admin'), (v_officer, 'O', 'Officer', 'o@example.invalid', '', 'verification_officer');   -- sign-up stage 1: only a super admin types a tutor's date of birth
  insert into public.tutor_onboarding (tutor_id, track, consented_at, consent_version) values (v_tutor, 'beginner', now(), '2026-11-30') on conflict (tutor_id) do update set consented_at = now(), consent_version = '2026-11-30';  -- a tutor whose software checks run
  perform set_config('request.jwt.claims', json_build_object('sub', v_officer, 'role','authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_set_date_of_birth(v_tutor, (current_date - interval '25 years')::date);
    r := r || 'A0 FAIL a verification officer typed a tutor''s date of birth' || E'\n';
  exception when others then r := r || 'A0 ok a verification officer is refused: ' || sqlerrm || E'\n'; end;
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role','authenticated')::text, true);
  perform public.admin_set_date_of_birth(v_tutor, (current_date - interval '25 years')::date);
  perform public.admin_set_date_of_birth(v_tutor, (current_date - interval '26 years')::date);
  select count(*) into v_cnt from admin_audit_logs where target_entity_id = v_tutor and action = 'date_of_birth_recorded';
  r := r || format('A1 two recordings -> audit rows=%s (want 2)', v_cnt) || E'\n';
  select count(*) into v_cnt from admin_audit_logs where target_entity_id = v_tutor and (metadata->>'was_already_recorded')::boolean;
  r := r || format('A2 second marked as a correction=%s (want 1)', v_cnt) || E'\n';
  -- P4 slice A: the old trigger (21 Oct) also wants an ID and a current police certificate that are not rejected; the owner adds them.
  reset role;
  insert into tutor_verification_documents (tutor_id, document_type, document_url, issued_on) values (v_tutor, 'identity_doc', 'fixture/' || gen_random_uuid(), null), (v_tutor, 'police_clearance', 'fixture/' || gen_random_uuid(), (now() at time zone 'Africa/Johannesburg')::date);
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role','authenticated')::text, true);
  set local role authenticated;
  begin
    update tutor_profiles set is_verified = true where id = v_tutor;
    r := r || 'A3 FAIL a direct approval went through' || E'\n';
  exception when others then r := r || 'A3 ok a direct approval is refused (migration B): ' || sqlerrm || E'\n'; end;
  reset role;
  update tutor_profiles set is_verified = true where id = v_tutor;   -- the owner, to show the date of birth and document rules pass
  get diagnostics v_cnt = row_count;
  r := r || format('A4 verified by the owner after the DOB was recorded: rows=%s (want 1)', v_cnt) || E'\n';
  raise exception 'ADMIN DOB TEST (rolled back): %', r;
end $$;
