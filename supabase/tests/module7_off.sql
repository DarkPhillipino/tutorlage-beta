-- Rolled-back test of 20261202120000 to 122000 (Module 7 off, hidden while off, never for qualified teachers; PM lines 119 and 120).
-- Run with the runner after every earlier migration the database lacks. Made-up people, undone with everything else. Lines end "ok" or "FAIL (want ...)".
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  m uuid := gen_random_uuid(); q uuid := gen_random_uuid(); st uuid := gen_random_uuid(); ad uuid := gen_random_uuid(); p uuid;
  subj text; v text; nfail int; nlines int;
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
  execute $mk$ create function pg_temp.offered(p_u uuid) returns text language sql as $f$ select pg_temp.run_as(p_u, 'select public.module7_offered()::text') $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 'm7.' || u || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Test', 'date_of_birth', adult), '{}'
      from unnest(array[m, q, st]) u;
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values (ad, z, 'authenticated', 'authenticated', 'm7.' || ad || '@example.invalid', '{}', '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values (ad, 'Ada', 'Admin', 'm7.' || ad || '@example.invalid', '', 'super_admin', true);
  insert into public.tutor_credentials (tutor_id, credential_code, status, obtained_on, verified_by, verified_at)
    values (q, 'teaching_degree', 'verified', current_date, ad, now()),
           (st, (select code from credential_definitions where code like 'student%' order by code limit 1), 'verified', current_date, ad, now());

  select subject_name into subj from tier1_subjects where status <> 'closed' order by 1 limit 1;
  insert into tier1_academic_records (tutor_id, subject_name, mark_pct, source, document_path, status) values (m, subj, 90, 'matric', m || '/r.pdf', 'verified'), (q, subj, 90, 'matric', q || '/r.pdf', 'verified');

  -- as the CEO left it: off
  r := r || pg_temp.chk('F1', 'the switch is off', (select setting_value::text from system_settings where setting_key = 'module7_gate_on'), 'false');
  r := r || pg_temp.chk('F2', 'nobody is refused a subject for the module', coalesce(subject_approval_blocker(m), 'none') || ' ' || coalesce(subject_approval_blocker(st), 'none'), 'none none');
  r := r || pg_temp.chk('F3', 'it is offered to nobody: a visitor, a tutor, a student teacher', pg_temp.offered(null) || ' ' || pg_temp.offered(m) || ' ' || pg_temp.offered(st), 'false false false');
  v := pg_temp.run_as(m, format('select public.tier1_status(%L)->>%L', subj, 'reason'));
  r := r || pg_temp.chk('F4', 'the tutor''s route message does not name the module', (v not ilike '%module%' and v like 'Your results are checked.%')::text, 'true');
  r := r || pg_temp.chk('F5', 'the admin app asks and gets no; others may not ask that way',
    pg_temp.run_as(ad, format('select public.admin_module7_offered(%L)::text', m)) || ' ' || pg_temp.run_as(m, format('select public.admin_module7_offered(%L)::text', m)), 'false ERR: Admins only');
  r := r || pg_temp.chk('F6', 'stored training records stay', (select count(*)::text from tier1_modules where module = 7), '1');

  -- the module finished one day: on
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'module7_gate_on';
  r := r || pg_temp.chk('N1', 'a tutor without the module is refused again; a student teacher too', (subject_approval_blocker(m) like 'This tutor has not finished Module 7%')::text || ' ' || (subject_approval_blocker(st) like 'This tutor has not finished Module 7%')::text, 'true true');
  r := r || pg_temp.chk('N2', 'a qualified teacher is never refused for it', coalesce(subject_approval_blocker(q), 'none'), 'none');
  r := r || pg_temp.chk('N3', 'offered to a tutor and a student teacher, not to a qualified teacher', pg_temp.offered(m) || ' ' || pg_temp.offered(st) || ' ' || pg_temp.offered(q), 'true true false');
  r := r || pg_temp.chk('N4', 'the admin app: not offered on a qualified teacher''s page', pg_temp.run_as(ad, format('select public.admin_module7_offered(%L)::text', q)), 'false');
  r := r || pg_temp.chk('N5', 'the route message: names the module for the tutor, never for the qualified teacher',
    (pg_temp.run_as(m, format('select public.tier1_status(%L)->>%L', subj, 'reason')) like 'Next, finish Module 7%')::text || ' ' || (pg_temp.run_as(q, format('select public.tier1_status(%L)->>%L', subj, 'reason')) not ilike '%module%')::text, 'true true');
  r := r || pg_temp.chk('N6', 'an unverified or rejected credential does not count', (
    select (not tutor_is_qualified_educator(m))::text from (select 1) x), 'true');
  update tutor_credentials set status = 'rejected' where tutor_id = q;
  r := r || pg_temp.chk('N7', 'a rejected degree asks for the module again', (subject_approval_blocker(q) is not null)::text, 'true');

  exception when others then
    r := r || 'UNEXPECTED ERROR FAIL: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'MODULE 7 OFF TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
