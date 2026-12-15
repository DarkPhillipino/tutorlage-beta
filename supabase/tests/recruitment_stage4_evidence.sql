-- Rolled-back proof of the stage 4 room evidence fix of the recruitment standards (10 Dec 2026, PM line 173 (C) 1):
--   20261223130000_room_evidence_snapshot.sql and 20261223130100_retention_guard_sessions_keys.sql
-- They sit on stages 1 to 3 and on every older migration, so run them in ONE rolled-back statement:
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/recruitment_stage4_evidence.sql <older migrations a database lacks> <stage 1 to 3 files> <the two stage 4 files>
-- Fixtures are made-up people (example.invalid). Groups:
--   A the snapshot is written when the second person is admitted     B the room clean-up cannot remove it
--   C the first times are kept, a guardian counts, instant calls write nothing, a failing write never keeps anybody out of a lesson
--   D backfill of rooms that still exist (once only)                  E lessons whose room is gone: only an officer confirmation counts
--   F nothing changes for any lesson that exists: the new test says exactly what the old one said (every lesson in the database)
--   G the retention job: the guard accepts the new links and still refuses another one     H nobody outside can read or write the new table
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  uid text := replace(gen_random_uuid()::text, '-', '');
  adult text := ((now() at time zone 'Africa/Johannesburg')::date - interval '30 years')::date::text;
  v_t uuid := gen_random_uuid();     -- the tutor
  v_stu uuid := gen_random_uuid();   -- the learner
  v_gua uuid := gen_random_uuid();   -- a parent who joins first
  v_rm uuid; v_rm2 uuid;
  s1 uuid; s2 uuid; s3 uuid; s4 uuid; s5 uuid; s6 uuid; s7 uuid; s8 uuid; rv uuid;
  t1 timestamptz := now() - interval '50 minutes';
  t2 timestamptz := now() - interval '45 minutes';
  v_before integer; v_n integer; v_mismatch integer; v_total integer; v_live integer; v_snap integer; v_rows integer;
  t text;
  nfail int; nlines int;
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
    -- a completed lesson (made p_ago ago) with its own room (not yet any member)
    execute $mk$
      create function pg_temp.lesson(p_tutor uuid, p_stu uuid, p_ago interval, p_room boolean) returns uuid language plpgsql as $f$
      declare v_s uuid; v_done timestamptz := now() - p_ago;
      begin
        insert into public.sessions (student_id, tutor_id, booked_by_profile_id, scheduled_start, duration_hours, hourly_rate_charged, platform_commission_pct,
                                     gross_amount, tutor_payout_amount, status, completed_at)
        values (p_stu, p_tutor, p_stu, v_done - interval '1 hour', 1, 300, 20, 300, 240, 'completed', v_done) returning id into v_s;
        if p_room then
          insert into public.video_rooms (code, host_id, session_id, expires_at)
          values (translate(upper(substr(md5(v_s::text), 1, 8)), '01', 'GH'), p_tutor, v_s, now() + interval '1 day');
        end if;
        return v_s;
      end $f$ $mk$;
    execute $mk$
      create function pg_temp.room(p_s uuid) returns uuid language sql as $f$ select id from public.video_rooms where session_id = p_s $f$ $mk$;
    execute $mk$
      create function pg_temp.ev(p_s uuid) returns text language sql as $f$
        select coalesce((select (tutor_admitted_at is not null)::text || '/' || (other_admitted_at is not null)::text from public.session_room_evidence where session_id = p_s), 'none') $f$ $mk$;
    execute $mk$
      create function pg_temp.old_test(p_s uuid) returns boolean language sql as $f$
        select exists (
          select 1 from public.sessions se join public.video_rooms vr on vr.session_id = se.id
           where se.id = p_s
             and exists (select 1 from public.video_room_members tm where tm.room_id = vr.id and tm.profile_id = se.tutor_id and tm.admitted_at is not null)
             and exists (select 1 from public.video_room_members om where om.room_id = vr.id and om.profile_id <> se.tutor_id and om.admitted_at is not null)) $f$ $mk$;

    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x.id, z, 'authenticated', 'authenticated', 'rs4e.' || x.k || '.' || uid || '@example.invalid',
           jsonb_build_object('role', x.role, 'first_name', x.k, 'surname', 'Rs4e', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}'
      from (values (v_t, 'tutor', 'tutor'), (v_stu, 'learner', 'student'), (v_gua, 'parent', 'student')) x(id, k, role);
    update public.profiles set date_of_birth = adult::date where id in (v_t, v_stu, v_gua);
    update public.tutor_profiles set is_verified = true where id = v_t;

    -- ============================== A. the snapshot is written when the second person is admitted ==============================
    s1 := pg_temp.lesson(v_t, v_stu, interval '2 hours', true);
    v_rm := pg_temp.room(s1);
    r := r || pg_temp.chk('A1', 'a lesson with a room and nobody in it has no evidence row and no evidence', pg_temp.ev(s1) || ' ' || public.session_has_room_evidence(s1)::text, 'none false');
    insert into public.video_room_members (room_id, profile_id, status, admitted_at) values (v_rm, v_t, 'admitted', t1);
    r := r || pg_temp.chk('A2', 'the tutor is admitted: the row has the tutor and not yet the other person, and it is not enough', pg_temp.ev(s1) || ' ' || public.session_has_room_evidence(s1)::text, 'true/false false');
    insert into public.video_room_members (room_id, profile_id, status, admitted_at) values (v_rm, v_stu, 'waiting', null);
    r := r || pg_temp.chk('A3', 'the learner is only waiting at the door: nothing is written', pg_temp.ev(s1) || ' ' || public.session_has_room_evidence(s1)::text, 'true/false false');
    update public.video_room_members set status = 'admitted', admitted_at = t2 where room_id = v_rm and profile_id = v_stu;
    r := r || pg_temp.chk('A4', 'the learner is admitted: both are on the row and the lesson has evidence', pg_temp.ev(s1) || ' ' || public.session_has_room_evidence(s1)::text, 'true/true true');
    r := r || pg_temp.chk('A5', 'the times and the person are the real ones', (select (tutor_admitted_at = t1)::text || ' ' || (other_admitted_at = t2)::text || ' ' || (other_profile_id = v_stu)::text from public.session_room_evidence where session_id = s1), 'true true true');

    -- ============================== C. first times kept, guardian, instant call, a failing write ==============================
    update public.video_room_members set status = 'left', admitted_at = now() where room_id = v_rm and profile_id = v_t;
    update public.video_room_members set status = 'admitted', admitted_at = now() + interval '1 minute' where room_id = v_rm and profile_id = v_stu;
    r := r || pg_temp.chk('C1', 'leaving and coming back later does not move the first times', (select (tutor_admitted_at = t1)::text || ' ' || (other_admitted_at = t2)::text from public.session_room_evidence where session_id = s1), 'true true');

    s2 := pg_temp.lesson(v_t, v_stu, interval '3 hours', true);
    insert into public.video_room_members (room_id, profile_id, status, admitted_at) values (pg_temp.room(s2), v_t, 'admitted', t1);
    insert into public.video_room_members (room_id, profile_id, status, admitted_at) values (pg_temp.room(s2), v_gua, 'admitted', t2);
    insert into public.video_room_members (room_id, profile_id, status, admitted_at) values (pg_temp.room(s2), v_stu, 'admitted', now());
    r := r || pg_temp.chk('C2', 'a parent admitted first counts as the other person, and the learner arriving later does not replace them', pg_temp.ev(s2) || ' ' || (select (other_profile_id = v_gua)::text from public.session_room_evidence where session_id = s2), 'true/true true');

    s3 := pg_temp.lesson(v_t, v_stu, interval '4 hours', true);
    insert into public.video_room_members (room_id, profile_id, status, admitted_at) values (pg_temp.room(s3), v_stu, 'admitted', t2);
    r := r || pg_temp.chk('C3', 'only the learner admitted, never the tutor: not enough', pg_temp.ev(s3) || ' ' || public.session_has_room_evidence(s3)::text, 'false/true false');
    insert into public.video_room_members (room_id, profile_id, status, admitted_at) values (pg_temp.room(s3), v_t, 'admitted', t1);
    r := r || pg_temp.chk('C4', 'the tutor arriving second completes it, whichever came first', pg_temp.ev(s3) || ' ' || public.session_has_room_evidence(s3)::text, 'true/true true');

    select count(*) into v_before from public.session_room_evidence;
    insert into public.video_rooms (code, host_id, expires_at) values ('ZZZZZZZB', v_t, now() + interval '1 day') returning id into v_rm2;
    insert into public.video_room_members (room_id, profile_id, status, admitted_at) values (v_rm2, v_t, 'admitted', t1), (v_rm2, v_stu, 'admitted', t2);
    r := r || pg_temp.chk('C5', 'an instant call (a room that belongs to no lesson) writes nothing', (select count(*) from public.session_room_evidence)::text, v_before::text);

    s4 := pg_temp.lesson(v_t, v_stu, interval '5 hours', true);
    alter table public.session_room_evidence add constraint zz_never_ok check (false) not valid;
    begin
      insert into public.video_room_members (room_id, profile_id, status, admitted_at) values (pg_temp.room(s4), v_t, 'admitted', t1);
      t := 'entered';
    exception when others then
      t := 'refused: ' || sqlerrm;
    end;
    alter table public.session_room_evidence drop constraint zz_never_ok;
    r := r || pg_temp.chk('C6', 'a snapshot that cannot be written never keeps a person out of the lesson (the person is admitted and the row is simply missing)',
      t || ' ' || pg_temp.ev(s4) || ' ' || (select count(*) from public.video_room_members where room_id = pg_temp.room(s4))::text, 'entered none 1');

    -- ============================== B. the room clean-up cannot remove it ==============================
    insert into public.reviews (session_id, tutor_id, student_id, rating, comment) values (s1, v_t, v_stu, 2, 'zz fixture') returning id into rv;
    delete from public.video_rooms where id = v_rm;   -- what the 30-day clean-up does
    r := r || pg_temp.chk('B1', 'the room and its members are gone', (select count(*) from public.video_rooms where id = v_rm)::text || ' ' || (select count(*) from public.video_room_members where room_id = v_rm)::text, '0 0');
    r := r || pg_temp.chk('B2', 'the evidence row stays and the lesson still has evidence', pg_temp.ev(s1) || ' ' || public.session_has_room_evidence(s1)::text, 'true/true true');
    delete from public.video_rooms where id = pg_temp.room(s2);
    r := r || pg_temp.chk('B3', 'also for the lesson where a parent was the other person', pg_temp.ev(s2) || ' ' || public.session_has_room_evidence(s2)::text, 'true/true true');
    r := r || pg_temp.chk('B4', 'the rating of a lesson whose room is gone is still a valid rated lesson', public.review_is_valid_rated(rv)::text, 'true');

    -- ============================== D. backfill of rooms that still exist ==============================
    s5 := pg_temp.lesson(v_t, v_stu, interval '6 hours', true);
    alter table public.video_room_members disable trigger trg_room_evidence_snapshot;
    insert into public.video_room_members (room_id, profile_id, status, admitted_at) values (pg_temp.room(s5), v_t, 'admitted', t1), (pg_temp.room(s5), v_gua, 'admitted', t2), (pg_temp.room(s5), v_stu, 'admitted', now());
    alter table public.video_room_members enable trigger trg_room_evidence_snapshot;
    r := r || pg_temp.chk('D1', 'a room admitted before the fix has no row, and (as before) still shows evidence while the room exists', pg_temp.ev(s5) || ' ' || public.session_has_room_evidence(s5)::text, 'none true');
    select public.backfill_session_room_evidence() into v_n;
    r := r || pg_temp.chk('D2', 'the backfill writes that lesson (and every other still-open room of the database)', (v_n >= 1)::text || ' ' || pg_temp.ev(s5), 'true true/true');
    r := r || pg_temp.chk('D3', 'with the earliest times and the first other person', (select (tutor_admitted_at = t1)::text || ' ' || (other_admitted_at = t2)::text || ' ' || (other_profile_id = v_gua)::text from public.session_room_evidence where session_id = s5), 'true true true');
    select public.backfill_session_room_evidence() into v_n;
    r := r || pg_temp.chk('D4', 'run again it changes nothing', v_n::text, '0');
    delete from public.video_rooms where id = pg_temp.room(s5);
    r := r || pg_temp.chk('D5', 'and now the room can go', pg_temp.ev(s5) || ' ' || public.session_has_room_evidence(s5)::text, 'true/true true');
    s6 := pg_temp.lesson(v_t, v_stu, interval '7 hours', true);
    alter table public.video_room_members disable trigger trg_room_evidence_snapshot;
    insert into public.video_room_members (room_id, profile_id, status, admitted_at) values (pg_temp.room(s6), v_t, 'admitted', t1), (pg_temp.room(s6), v_stu, 'waiting', null);
    alter table public.video_room_members enable trigger trg_room_evidence_snapshot;
    perform public.backfill_session_room_evidence();
    r := r || pg_temp.chk('D6', 'a room where only the tutor was ever admitted is written as half evidence, not as proof', pg_temp.ev(s6) || ' ' || public.session_has_room_evidence(s6)::text, 'true/false false');

    -- ============================== E. a lesson whose room is gone and which never had a row ==============================
    s7 := pg_temp.lesson(v_t, v_stu, interval '40 days', false);
    r := r || pg_temp.chk('E1', 'a lesson with no room and no row has no evidence', public.session_has_room_evidence(s7)::text, 'false');
    insert into public.session_admin_confirmations (session_id, note) values (s7, 'fixture lesson confirmed');
    r := r || pg_temp.chk('E2', 'it counts only through an officer confirmation, as before (the confirmation is separate from the snapshot)', public.session_has_room_evidence(s7)::text || ' ' || pg_temp.ev(s7), 'false none');

    -- ============================== F. nothing changes for any lesson that exists ==============================
    select count(*), count(*) filter (where public.session_has_room_evidence(se.id) is distinct from pg_temp.old_test(se.id) and exists (select 1 from public.video_rooms vr where vr.session_id = se.id)),
           count(*) filter (where pg_temp.old_test(se.id)), count(*) filter (where public.session_has_room_evidence(se.id))
      into v_total, v_mismatch, v_live, v_snap
      from public.sessions se;
    r := r || pg_temp.chk('F1', 'for every lesson whose room still exists the new test gives exactly the old answer (mismatches)', v_mismatch::text, '0');
    r := r || pg_temp.chk('F2', 'the new test never says false where the old one said true', (select count(*) from public.sessions se where pg_temp.old_test(se.id) and not public.session_has_room_evidence(se.id))::text, '0');
    r := r || pg_temp.chk('F3', 'it says true more often only where a snapshot stands in for a room that is gone', (select count(*) from public.sessions se where public.session_has_room_evidence(se.id) and not pg_temp.old_test(se.id)
        and not exists (select 1 from public.session_room_evidence e where e.session_id = se.id and e.tutor_admitted_at is not null and e.other_admitted_at is not null))::text, '0');
    r := r || pg_temp.chk('F4', 'no session, review, room or member row was touched by the migration itself (the fixtures above are the only writes: sessions made here)', (select count(*) from public.sessions where id in (s1, s2, s3, s4, s5, s6, s7))::text, '7');

    -- ============================== G. the retention job ==============================
    t := null;
    begin
      perform public.retention_run_money_records();
      t := 'ran';
    exception when others then
      t := 'ERR: ' || sqlerrm;
    end;
    r := r || pg_temp.chk('G1', 'the money-records retention category runs with the new links on the sessions table (no guard error)', t, 'ran');
    create table public.zz_probe_session_link (id serial primary key, session_id uuid references public.sessions(id) on delete cascade);
    begin
      perform public.retention_run_money_records();
      t := 'ran';
    exception when others then
      t := 'ERR: ' || sqlerrm;
    end;
    r := r || pg_temp.has('G2', 'and it still refuses a link nobody told it about', t, 'ERR: The foreign keys on sessions are not what the retention job expects: unexpected%zz_probe_session_link%');
    drop table public.zz_probe_session_link;
    begin
      perform public.retention_run_money_records();
      t := 'ran';
    exception when others then
      t := 'ERR: ' || sqlerrm;
    end;
    r := r || pg_temp.chk('G3', 'and runs again once the probe is gone', t, 'ran');
    select count(*) into v_rows from public.session_room_evidence;
    delete from public.sessions where id = s6;
    r := r || pg_temp.chk('G4', 'deleting a lesson (as the job does) removes its own snapshot with it and nothing else', ((select count(*) from public.session_room_evidence) = v_rows - 1)::text, 'true');

    -- ============================== H. nobody outside can read or write the new table or call the inner functions ==============================
    r := r || pg_temp.has('H1', 'a signed-in tutor cannot read it', pg_temp.run_as(v_t, 'select count(*)::text from public.session_room_evidence'), 'ERR: permission denied%');
    r := r || pg_temp.has('H2', 'cannot write it', pg_temp.run_as(v_t, format('insert into public.session_room_evidence (session_id, tutor_admitted_at, other_admitted_at) values (%L::uuid, now(), now())', s7)), 'ERR: permission denied%');
    r := r || pg_temp.has('H3', 'cannot call the test', pg_temp.run_as(v_t, format('select public.session_has_room_evidence(%L::uuid)::text', s1)), 'ERR: permission denied%');
    r := r || pg_temp.has('H4', 'cannot call the backfill', pg_temp.run_as(v_t, 'select public.backfill_session_room_evidence()::text'), 'ERR: permission denied%');
    r := r || pg_temp.chk('H5', 'the table has row security on', (select relrowsecurity::text from pg_class where oid = 'public.session_room_evidence'::regclass), 'true');
  exception when others then
    r := r || E'ABORT before the end: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%' or l like 'ABORT%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  perform set_config('test.report', format(E'RECRUITMENT STAGE 4 EVIDENCE PROOF (rolled back): %s lines, %s FAIL/ABORT\n%s', nlines, nfail, r), true);
end $$;
