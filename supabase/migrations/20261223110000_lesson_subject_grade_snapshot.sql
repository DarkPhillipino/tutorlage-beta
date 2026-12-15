-- RECRUITMENT STANDARDS, STAGE 2 (PM line 170 (g) 2; line 169 (k)). Additive.
-- A lesson (session) and its review carry the SUBJECT and GRADE the lesson was booked for, taken once, when the row is created, from the learner's
-- enrolment the booking points at (student_subject_enrollments). Later changes to the enrolment never change an old lesson. A lesson booked without an
-- enrolment has no subject (nothing is invented): it counts for the tutor-wide window and the overall rating only. NOTHING on the booking page changes.
--   * BEFORE INSERT trigger on sessions: copies subject and grade from the enrolment (a value sent by a browser is replaced, never trusted).
--   * BEFORE INSERT trigger on reviews: copies them from the lesson being reviewed.
--   * Browsers cannot change the two columns afterwards (the guard returns the old values for the API roles).
--   * One backfill of the rows that already exist and have an enrolment; the others stay empty (counted in the report).
alter table public.sessions add column if not exists subject_name text;
alter table public.sessions add column if not exists grade_level text;
alter table public.reviews add column if not exists subject_name text;
alter table public.reviews add column if not exists grade_level text;

comment on column public.sessions.subject_name is 'Subject the lesson was booked for, copied from the learner''s enrolment when the lesson was created (null: no enrolment).';
comment on column public.sessions.grade_level is 'Grade the lesson was booked for, copied from the learner''s enrolment when the lesson was created (null: no enrolment).';
comment on column public.reviews.subject_name is 'Subject of the reviewed lesson, copied from the lesson when the review was written.';
comment on column public.reviews.grade_level is 'Grade of the reviewed lesson, copied from the lesson when the review was written.';

-- the two columns are taken once, on INSERT (security definer: it may read the enrolment / the lesson whoever inserts)
create or replace function public.snapshot_session_subject_grade()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  new.subject_name := null;
  new.grade_level := null;
  if new.enrollment_id is not null then
    select e.subject_name, e.grade_level into new.subject_name, new.grade_level
      from public.student_subject_enrollments e where e.id = new.enrollment_id;
  end if;
  return new;
end;
$$;
revoke all on function public.snapshot_session_subject_grade() from public, anon, authenticated;

drop trigger if exists aa_snapshot_session_subject_grade on public.sessions;
create trigger aa_snapshot_session_subject_grade
  before insert on public.sessions
  for each row execute function public.snapshot_session_subject_grade();

create or replace function public.snapshot_review_subject_grade()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  new.subject_name := null;
  new.grade_level := null;
  select s.subject_name, s.grade_level into new.subject_name, new.grade_level from public.sessions s where s.id = new.session_id;
  return new;
end;
$$;
revoke all on function public.snapshot_review_subject_grade() from public, anon, authenticated;

drop trigger if exists aa_snapshot_review_subject_grade on public.reviews;
create trigger aa_snapshot_review_subject_grade
  before insert on public.reviews
  for each row execute function public.snapshot_review_subject_grade();

-- browsers cannot change the two columns afterwards. This guard is NOT security definer on purpose: it must see the real caller (the same
-- `current_user` test the other guards in this project use). Server code and the SQL editor can still correct a row.
create or replace function public.guard_lesson_subject_grade()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user in ('authenticated', 'anon') then
    new.subject_name := old.subject_name;
    new.grade_level := old.grade_level;
  end if;
  return new;
end;
$$;
revoke all on function public.guard_lesson_subject_grade() from public, anon, authenticated;

drop trigger if exists aa_guard_session_subject_grade on public.sessions;
create trigger aa_guard_session_subject_grade
  before update on public.sessions
  for each row execute function public.guard_lesson_subject_grade();
drop trigger if exists aa_guard_review_subject_grade on public.reviews;
create trigger aa_guard_review_subject_grade
  before update on public.reviews
  for each row execute function public.guard_lesson_subject_grade();

-- Backfill: lessons that already have an enrolment, and the reviews of those lessons. Rows without an enrolment stay empty on purpose.
update public.sessions s
   set subject_name = e.subject_name, grade_level = e.grade_level
  from public.student_subject_enrollments e
 where e.id = s.enrollment_id and s.subject_name is null and s.grade_level is null;

update public.reviews r
   set subject_name = s.subject_name, grade_level = s.grade_level
  from public.sessions s
 where s.id = r.session_id and r.subject_name is null and r.grade_level is null and s.subject_name is not null;
