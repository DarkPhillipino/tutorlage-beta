-- Test-only helper (recruitment standards, stage 2, PM line 170 (c)). scripts/run-rolled-back-test.mjs runs this file after the migrations and
-- before the test, so every rolled-back suite can call  pg_temp.seed_verified_mark(<tutor>, <subject>)  to give a made-up tutor a VERIFIED mark
-- (default 90 percent) in that subject. That is the evidence the subject-approval gate (20261223100400) asks for, so a suite that approves a
-- subject still can; only its setup changes, never what it asserts. A subject the suite made up is added to the subject list (the gate also asks for
-- that); a subject already on the list is used as spelled there (the match ignores capitals and spaces at the ends).
-- Before the stage 1 tables exist (an older database) it does nothing, so the same suite still runs there.
create or replace function pg_temp.seed_verified_mark(p_tutor uuid, p_subject text, p_mark numeric default 90)
returns void
language plpgsql
security definer   -- a suite may call it while it plays a signed-in role; the fixture still has to be written
set search_path = public
as $f$
declare
  v_name text;
begin
  if to_regclass('public.tutor_subject_marks') is null then
    return;
  end if;
  select s.name into v_name from public.subjects s where lower(btrim(s.name)) = lower(btrim(p_subject)) order by (s.name = p_subject) desc limit 1;
  if v_name is null then
    v_name := btrim(p_subject);
    insert into public.subjects (name) values (v_name);
  end if;
  insert into public.tutor_subject_marks (tutor_id, subject_name, mark_pct, source, status, checked_at, check_note)
  values (p_tutor, v_name, p_mark, 'other', 'verified', now(), 'test fixture');
end
$f$;
