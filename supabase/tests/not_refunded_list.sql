-- ROLLED BACK ONLY. Test of 20261209100000_not_refunded_list.sql. Made-up people only. Every line ends "ok" or "FAIL".
do $$
declare
  r text := ''; z uuid := '00000000-0000-0000-0000-000000000000'; adult text := (current_date - interval '40 years')::date::text; minor text := (current_date - interval '12 years')::date::text;
  t1 uuid := gen_random_uuid(); pa uuid := gen_random_uuid(); ch uuid := gen_random_uuid(); other uuid := gen_random_uuid();
  s1 uuid := gen_random_uuid(); s2 uuid := gen_random_uuid(); s3 uuid := gen_random_uuid(); nfail int; nlines int;
begin
  begin
  execute $mk$ create function pg_temp.chk(p_label text, p_got text, p_want text) returns text language sql as $f$
    select p_label || ': ' || case when p_got is not distinct from p_want then 'ok' else 'FAIL got ' || coalesce(p_got, 'null') || ' (want ' || coalesce(p_want, 'null') || ')' end || E'\n' $f$ $mk$;
  execute $mk$ create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
    declare v text;
    begin
      if p_u is null then perform set_config('request.jwt.claims', '', true); set local role anon;
      else perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true); set local role authenticated; end if;
      begin execute p_sql into v; reset role; return coalesce(v, 'null');
      exception when others then reset role; return 'ERR: ' || sqlerrm; end;
    end $f$ $mk$;
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'nrl.' || x.id || '@example.invalid', jsonb_build_object('role', x.role, 'first_name', x.first, 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (t1, 'tutor', 'Tia'), (pa, 'parent', 'Pat'), (other, 'parent', 'Oli')) x(id, role, first);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (ch, z, 'authenticated', 'authenticated', 'nrl.c.' || ch || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Cy', 'date_of_birth', minor), jsonb_build_object('created_by_guardian', pa, 'relationship', 'mother'));
  -- three cancelled lessons: kept, refunded after proof, and an ordinary cancellation with no record
  insert into sessions (id, student_id, tutor_id, duration_hours, hourly_rate_charged, platform_commission_pct, gross_amount, tutor_payout_amount, scheduled_start, booked_by_profile_id, currency_code, status)
    select x, ch, t1, 1, 280, 26, 280, 207, now() - interval '1 day' * n, pa, 'ZAR', 'cancelled_by_student' from unnest(array[s1, s2, s3]) with ordinality u(x, n);
  insert into late_cancellations (session_id, request_id, payer_id, tutor_id, cancelled_by, how, paid_by, lesson_start, price_rand, tutor_share_rand, pay_due_at, excused_at, excused_by, excuse_kind)
    select x, gen_random_uuid(), pa, t1, pa, 'family', 'credit', now() - interval '1 day', 280, 207, now(), case when x = s2 then now() end, case when x = s2 then other end, case when x = s2 then 'other_serious' end from unnest(array[s1, s2]) x;
  r := r || pg_temp.chk('N1 the parent is told only the kept one', pg_temp.run_as(pa, format('select coalesce(string_agg(session_id::text, %L), %L) from public.my_unrefunded_cancellations(array[%L, %L, %L]::uuid[])', ',', 'none', s1, s2, s3)), s1::text);
  r := r || pg_temp.chk('N2 the learner too', pg_temp.run_as(ch, format('select count(*)::text from public.my_unrefunded_cancellations(array[%L, %L, %L]::uuid[])', s1, s2, s3)), '1');
  r := r || pg_temp.chk('N3 another family learns nothing', pg_temp.run_as(other, format('select count(*)::text from public.my_unrefunded_cancellations(array[%L]::uuid[])', s1)), '0');
  r := r || pg_temp.chk('N4 signed out is refused', (pg_temp.run_as(null, format('select count(*)::text from public.my_unrefunded_cancellations(array[%L]::uuid[])', s1)) like 'ERR: permission denied%')::text, 'true');
  r := r || pg_temp.chk('N5 the table itself stays closed', (pg_temp.run_as(pa, 'select count(*)::text from public.late_cancellations') like 'ERR: permission denied%')::text, 'true');
  r := r || pg_temp.chk('N6 too long a list is refused', (pg_temp.run_as(pa, 'select count(*)::text from public.my_unrefunded_cancellations(array(select gen_random_uuid() from generate_series(1, 501)))') like 'ERR: Too many%')::text, 'true');
  exception when others then
    r := r || 'UNEXPECTED ERROR FAIL: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'NOT REFUNDED LIST TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
