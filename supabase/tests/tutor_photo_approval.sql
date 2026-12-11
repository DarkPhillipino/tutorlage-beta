-- RUN THROUGH THE ROLLED-BACK RUNNER WITH THE MIGRATION (never bare on production):
--   node scripts/run-rolled-back-test.mjs out.sql supabase/tests/tutor_photo_approval.sql supabase/migrations/20261222150000_tutor_photo_approval.sql
-- Rolled-back test of migration 20261222150000_tutor_photo_approval.sql (11 Dec 2026): the admin approves or rejects a tutor's waiting photo. The last line raises so
-- everything is undone. Made-up people only.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); stu uuid := gen_random_uuid(); adm uuid := gen_random_uuid(); sup uuid := gen_random_uuid();
  ca text; nfail int; nlines int; pa timestamptz; pb timestamptz;
  jpg text := 'data:image/jpeg;base64,/9j/4AAQSkZJRgABAQ==';
  jpg2 text := 'data:image/jpeg;base64,/9j/4AAQSkZJRgABAgA=';
begin
  begin
    execute $mk$
      create function pg_temp.chk(p_id text, p_label text, p_got text, p_want text) returns text language sql as $f$
        select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null') || case when p_got is not distinct from p_want then ' ok' else ' FAIL (want ' || coalesce(p_want, 'null') || ')' end || E'\n' $f$ $mk$;
    execute $mk$
      create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
      declare v text;
      begin
        if p_u is null then perform set_config('request.jwt.claims', '', true); set local role anon;
        else perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true); set local role authenticated; end if;
        begin execute p_sql into v; reset role; return coalesce(v, 'null');
        exception when others then reset role; return 'ERR: ' || sqlerrm; end;
      end $f$ $mk$;

    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x, z, 'authenticated', 'authenticated', 'pa.' || x || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tessa', 'date_of_birth', adult), '{}' from unnest(array[ta, tb]) x;
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x, z, 'authenticated', 'authenticated', 'pa.s.' || x || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Lee', 'date_of_birth', adult), '{}' from unnest(array[stu, adm, sup]) x;
    insert into admin_profiles (id, first_name, surname, email, admin_role, is_active) values
      (adm, 'Vera', 'Test', 'pa.v.' || adm || '@example.invalid', 'verification_officer', true),
      (sup, 'Sam', 'Test', 'pa.sa.' || sup || '@example.invalid', 'support_agent', true);
    update tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A' where id = any (array[ta, tb]);
    insert into promo_codes (code, label, percent_off, uses_per_account, active, owner_tutor_id)
      select 'ZZPA' || substr(replace(x::text, '-', ''), 1, 8), 'zz test', 10, 3, true, x from unnest(array[ta, tb]) x
       where not exists (select 1 from promo_codes c where c.owner_tutor_id = x);
    update tutor_profiles set is_verified = true where id = any (array[ta, tb]);
    insert into tutor_public_profile (tutor_id, is_public) values (ta, true) on conflict (tutor_id) do update set is_public = true;
    select code into ca from promo_codes where owner_tutor_id = ta;

    -- both tutors send a photo
    perform pg_temp.run_as(ta, format('insert into storage.objects (bucket_id, name) values (''tutor-photos'', %L) returning name', ta::text || '/pending.jpg'));
    perform pg_temp.run_as(tb, format('insert into storage.objects (bucket_id, name) values (''tutor-photos'', %L) returning name', tb::text || '/pending.jpg'));
    perform pg_temp.run_as(ta, format('select public.submit_my_photo(%L)', ta::text || '/pending.jpg'));
    perform pg_temp.run_as(tb, format('select public.submit_my_photo(%L)', tb::text || '/pending.jpg'));
    select pending_at into pa from tutor_photo where tutor_id = ta;
    select pending_at into pb from tutor_photo where tutor_id = tb;

    -- A. who may see the queue
    r := r || pg_temp.chk('A1', 'the verification officer sees both waiting photos', pg_temp.run_as(adm, format('select count(*)::text from jsonb_array_elements(public.admin_tutor_photo_queue()) e where (e->>''tutor_id'')::uuid = any (array[%L, %L]::uuid[])', ta, tb)), '2');
    r := r || pg_temp.chk('A2', 'each line names the file, the code and whether her page is on', pg_temp.run_as(adm, format('select (e->>''pending_path'') = %L and (e->>''code'') = %L and (e->>''page_on'')::boolean and (e->>''approved'') is null from jsonb_array_elements(public.admin_tutor_photo_queue()) e where (e->>''tutor_id'')::uuid = %L', ta::text || '/pending.jpg', ca, ta)), 'true');
    r := r || pg_temp.chk('A3', 'a support agent cannot see the queue', left(pg_temp.run_as(sup, 'select public.admin_tutor_photo_queue()::text'), 23), 'ERR: Only a verificatio');
    r := r || pg_temp.chk('A4', 'a tutor cannot see the queue', left(pg_temp.run_as(ta, 'select public.admin_tutor_photo_queue()::text'), 23), 'ERR: Only a verificatio');
    r := r || pg_temp.chk('A5', 'a visitor cannot call any of the three', (has_function_privilege('anon', 'public.admin_tutor_photo_queue()', 'execute') or has_function_privilege('anon', 'public.admin_approve_tutor_photo(uuid, timestamptz, text)', 'execute') or has_function_privilege('anon', 'public.admin_reject_tutor_photo(uuid, timestamptz, text)', 'execute'))::text, 'false');

    -- B. approve
    r := r || pg_temp.chk('B1', 'a tutor cannot approve her own photo', left(pg_temp.run_as(ta, format('select public.admin_approve_tutor_photo(%L, %L, %L)', ta, pa, jpg)), 23), 'ERR: Only a verificatio');
    r := r || pg_temp.chk('B2', 'something that is not a JPEG is refused', left(pg_temp.run_as(adm, format('select public.admin_approve_tutor_photo(%L, %L, %L)', ta, pa, 'data:image/png;base64,AAAA')), 29), 'ERR: The photo must be a JPEG');
    r := r || pg_temp.chk('B3', 'an older upload time is refused (a newer photo came in)', left(pg_temp.run_as(adm, format('select public.admin_approve_tutor_photo(%L, %L, %L)', ta, pa - interval '1 minute', jpg)), 25), 'ERR: She sent a newer pho');
    r := r || pg_temp.chk('B4', 'before approval the public page has no photo', coalesce(public.public_tutor_page(ca)->>'photo', 'null'), 'null');
    r := r || pg_temp.chk('B5', 'the officer approves', pg_temp.run_as(adm, format('select public.admin_approve_tutor_photo(%L, %L, %L)::text', ta, pa, jpg)), '');
    r := r || pg_temp.chk('B6', 'the public page now shows it', public.public_tutor_page(ca)->>'photo', jpg);
    r := r || pg_temp.chk('B7', 'she sees it approved and nothing waiting', pg_temp.run_as(ta, 'select (public.my_photo() ->> ''approved'' is not null)::text || ''/'' || (public.my_photo() ->> ''pending'')'), 'true/false');
    r := r || pg_temp.chk('B8', 'she is told in her bell', (select count(*)::text from notifications where profile_id = ta and type = 'photo_approved'), '1');
    r := r || pg_temp.chk('B9', 'it left the queue', pg_temp.run_as(adm, format('select count(*)::text from jsonb_array_elements(public.admin_tutor_photo_queue()) e where (e->>''tutor_id'')::uuid = %L', ta)), '0');
    r := r || pg_temp.chk('B10', 'approving again is refused (nothing waiting)', left(pg_temp.run_as(adm, format('select public.admin_approve_tutor_photo(%L, %L, %L)', ta, pa, jpg)), 30), 'ERR: This tutor has no photo w');
    r := r || pg_temp.chk('B11', 'who and when are kept', (select (reviewed_by = adm::text and reviewed_at is not null and basis is not null)::text from tutor_photo where tutor_id = ta), 'true');

    -- C. reject a first photo
    r := r || pg_temp.chk('C1', 'a reason is required', left(pg_temp.run_as(adm, format('select public.admin_reject_tutor_photo(%L, %L, %L)', tb, pb, ' ')), 20), 'ERR: Tell her why (5');
    r := r || pg_temp.chk('C2', 'the officer rejects with a reason', pg_temp.run_as(adm, format('select public.admin_reject_tutor_photo(%L, %L, %L)::text', tb, pb, 'Your face is hard to see.')), '');
    r := r || pg_temp.chk('C3', 'she sees "rejected" and nothing waiting', pg_temp.run_as(tb, 'select (public.my_photo() ->> ''rejected'') || ''/'' || (public.my_photo() ->> ''pending'')'), 'true/false');
    r := r || pg_temp.chk('C4', 'her bell gives the reason', (select body from notifications where profile_id = tb and type = 'photo_rejected'), 'Your face is hard to see. You can send another one on your Teaching page.');

    -- D. a replacement for an approved photo is rejected: the approved one stays public
    perform pg_temp.run_as(ta, format('select public.submit_my_photo(%L)', ta::text || '/pending.jpg'));
    select pending_at into pa from tutor_photo where tutor_id = ta;
    r := r || pg_temp.chk('D1', 'the queue shows her current public photo beside the new one', pg_temp.run_as(adm, format('select e->>''approved'' from jsonb_array_elements(public.admin_tutor_photo_queue()) e where (e->>''tutor_id'')::uuid = %L', ta)), jpg);
    r := r || pg_temp.chk('D2', 'the officer rejects the replacement', pg_temp.run_as(adm, format('select public.admin_reject_tutor_photo(%L, %L, %L)::text', ta, pa, 'Please use a photo without sunglasses.')), '');
    r := r || pg_temp.chk('D3', 'the old approved photo is still public', public.public_tutor_page(ca)->>'photo', jpg);
    r := r || pg_temp.chk('D4', 'her bell says her current photo stays', (select body from notifications where profile_id = ta and type = 'photo_rejected'), 'Please use a photo without sunglasses. Your current photo stays on your page. You can send another one on your Teaching page.');

    -- E. a replacement is approved: the new one replaces the old
    perform pg_temp.run_as(ta, format('select public.submit_my_photo(%L)', ta::text || '/pending.jpg'));
    select pending_at into pa from tutor_photo where tutor_id = ta;
    r := r || pg_temp.chk('E1', 'the officer approves the replacement', pg_temp.run_as(adm, format('select public.admin_approve_tutor_photo(%L, %L, %L)::text', ta, pa, jpg2)), '');
    r := r || pg_temp.chk('E2', 'the public page shows the new one', public.public_tutor_page(ca)->>'photo', jpg2);
    r := r || pg_temp.chk('E3', 'four decisions were logged', (select count(*)::text from admin_audit_logs where target_entity_type = 'tutor_photo' and target_entity_id = any (array[ta, tb]) and admin_id = adm), '4');
  exception when others then
    r := r || E'ABORT before the end: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%' or l like 'ABORT%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'% lines, % FAIL/ABORT\n%', nlines, nfail, r;
end $$;
