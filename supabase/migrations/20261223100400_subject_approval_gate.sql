-- 2026-12-09, Recruitment standards, stage 1, part 5 of 5 (PM line 169 (c) (c2) (d) (e) (i), spec section 1 and 8):
-- the approval gate on EVERY path, the exact subject key, "Stop offering" instead of delete, Grade R to 12 only.
-- NOT applied until a PM publish line. Proof: supabase/tests/recruitment_gate.sql (the 70% rule, the paths, the key and the delete policy).
--
-- 1. `subject_key()`, `offering_id`, `approval_route`: a stable key per tutor and subject (exact name, lower case, spaces collapsed),
--    the way a subject was approved, and a tombstone table for what a tutor stops offering. Nothing a tutor removes is washed away.
-- 2. The gate: a BEFORE trigger on `tutor_subject_competencies` that ignores the caller's role (tutor, officer, server, SQL editor) and
--    refuses `verified` unless ONE rule holds: a verified mark of 70 or more in exactly that subject (or a Tier 1 record of the same kind),
--    a verified completed qualification plus the current declaration covering it, or an approved exception covering it. Rows that are
--    already verified are kept as they are. It also keeps subjects to Grade R to Grade 12 (no tertiary curriculum, no undergraduate to PhD
--    grades) and to the small grade bands of the primary-phase subjects, and a subject typed by a tutor that is not on the list can
--    sit as a pending candidate but can never become verified.
-- 3. A subject whose evidence is already there is approved by the same trigger when the tutor adds it (no hand approval for the
--    qualification route); `approve_waiting_subjects()` does the same for what was waiting when the evidence arrives.
-- 4. Tutors can no longer delete a competency row: the DELETE grant and the "manage own" policy go; `tutor_stop_offering()` moves the
--    row into `tutor_subject_offering_history` (the tombstone) and the live table loses it, so nothing that reads the live table (booking,
--    the public page, matching) changes. A restriction on the tombstone survives re-adding the subject.
-- 5. Education students: `student_teacher_enrolled` and `practicum_complete` no longer prove subject competence (their credential and
--    level stay; subjects already approved stay).

-- ---------------------------------------------------------------------------------------------------------
-- 1. Keys, route, history
create or replace function public.subject_key(p_name text)
returns text
language sql
immutable
set search_path = public
as $$
  select lower(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'));
$$;
grant execute on function public.subject_key(text) to anon, authenticated;

alter table public.tutor_subject_competencies add column if not exists subject_key text;
alter table public.tutor_subject_competencies add column if not exists offering_id uuid;
alter table public.tutor_subject_competencies add column if not exists approval_route text
  check (approval_route is null or approval_route in ('before_standards', 'mark', 'tier1', 'qualification', 'exception'));

update public.tutor_subject_competencies set subject_key = public.subject_key(subject_name) where subject_key is null;
-- one offering id per tutor and subject (the same subject in two curricula is ONE offering)
update public.tutor_subject_competencies c set offering_id = o.oid
  from (select tutor_id, subject_key, gen_random_uuid() as oid from public.tutor_subject_competencies group by tutor_id, subject_key) o
 where c.offering_id is null and c.tutor_id = o.tutor_id and c.subject_key = o.subject_key;
update public.tutor_subject_competencies set approval_route = 'before_standards' where verification_status = 'verified' and approval_route is null;
alter table public.tutor_subject_competencies alter column subject_key set not null;
alter table public.tutor_subject_competencies alter column offering_id set not null;
alter table public.tutor_subject_competencies alter column offering_id set default gen_random_uuid();
create index if not exists tutor_subject_competencies_offering on public.tutor_subject_competencies (tutor_id, subject_key);

-- the tombstone: what a tutor stopped offering. A restriction placed here (by an admin, or by the monitoring in a later stage) survives re-adding.
create table if not exists public.tutor_subject_offering_history (
  id uuid primary key default gen_random_uuid(),
  offering_id uuid not null,
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  subject_name text not null,
  subject_key text not null,
  curriculum public.curriculum_type not null,
  min_grade_level text not null,
  max_grade_level text not null,
  status_at_stop public.verification_status,
  approval_route text,
  was_competency_id uuid,
  review_snapshot jsonb,
  stopped_at timestamptz not null default now(),
  stopped_by uuid references public.profiles(id) on delete set null,
  restricted boolean not null default false,
  restriction_note text,
  restricted_at timestamptz
);
create index if not exists tutor_subject_offering_history_tutor on public.tutor_subject_offering_history (tutor_id, subject_key);
create index if not exists tutor_subject_offering_history_offering on public.tutor_subject_offering_history (offering_id);
create index if not exists tutor_subject_offering_history_stopped_by on public.tutor_subject_offering_history (stopped_by);
alter table public.tutor_subject_offering_history enable row level security;
revoke all on public.tutor_subject_offering_history from anon, authenticated;
grant select on public.tutor_subject_offering_history to authenticated;
drop policy if exists "Tutor or admin reads offering history" on public.tutor_subject_offering_history;
create policy "Tutor or admin reads offering history" on public.tutor_subject_offering_history for select to authenticated
  using (tutor_id = (select auth.uid()) or public.is_active_admin());

-- NOTE (PM line 171): the band must not NARROW what the umbrella allowed before. Production holds a verified Grade 4 to Grade 9 row for Natural Sciences and Technology and the umbrella reaches its parts to Grade 7, so this band is Grade 4 to Grade 9.
-- the small allow-list of grade bands (the primary-phase subjects, from capsGradeBand); every other list subject is Grade R to 12
create table if not exists public.subject_grade_bands (
  subject_key text primary key,
  min_grade text not null,
  max_grade text not null
);
alter table public.subject_grade_bands enable row level security;
revoke all on public.subject_grade_bands from anon, authenticated;
grant select on public.subject_grade_bands to authenticated;
drop policy if exists "Signed-in users read grade bands" on public.subject_grade_bands;
create policy "Signed-in users read grade bands" on public.subject_grade_bands for select to authenticated using (true);
insert into public.subject_grade_bands (subject_key, min_grade, max_grade) values
  ('life skills', 'Grade R', 'Grade 6'),
  ('natural sciences and technology', 'Grade 4', 'Grade 9'),
  ('social sciences', 'Grade 4', 'Grade 9'),
  ('natural sciences', 'Grade 7', 'Grade 9'),
  ('technology', 'Grade 7', 'Grade 9'),
  ('economic and management sciences', 'Grade 7', 'Grade 9')
on conflict (subject_key) do nothing;

-- ---------------------------------------------------------------------------------------------------------
-- 2. The rule, in one place
create or replace function public.subject_eligibility_route(p_tutor uuid, p_subject text, p_curriculum text, p_min text, p_max text)
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if public.subject_mark_ok(p_tutor, p_subject) then
    return 'mark';
  end if;
  if public.tier1_academic_ok(p_tutor, p_subject) then
    return 'tier1';
  end if;
  if public.tutor_has_exempting_qualification(p_tutor) and public.declaration_covers(p_tutor, p_subject, p_curriculum, p_min, p_max) then
    return 'qualification';
  end if;
  if public.exception_covers(p_tutor, p_subject, p_curriculum, p_min, p_max) then
    return 'exception';
  end if;
  return null;
end;
$$;
revoke all on function public.subject_eligibility_route(uuid, text, text, text, text) from public, anon, authenticated;

-- may subjects be approved for this tutor right now (the shared blocker, a safety hold, a rejected application)?
create or replace function public.subject_approval_open(p_tutor uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.subject_approval_blocker(p_tutor) is null
     and not public.profile_is_on_safety_hold(p_tutor)
     and not exists (select 1 from public.tutor_profiles t where t.id = p_tutor and t.onboarding_status::text = 'rejected');
$$;
revoke all on function public.subject_approval_open(uuid) from public, anon, authenticated;

create or replace function public.enforce_subject_eligibility()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_changed boolean;
  v_becoming boolean;
  v_route text;
  v_band public.subject_grade_bands%rowtype;
  v_lo integer := public.grade_order('Grade R');
  v_hi integer := public.grade_order('Grade 12');
  v_oid uuid;
begin
  new.subject_key := public.subject_key(new.subject_name);
  v_changed := tg_op = 'INSERT'
    or (new.subject_name, new.curriculum, new.min_grade_level, new.max_grade_level) is distinct from (old.subject_name, old.curriculum, old.min_grade_level, old.max_grade_level);
  v_becoming := coalesce(new.verification_status = 'verified' and (tg_op = 'INSERT' or old.verification_status is distinct from 'verified'), false);

  -- the stable offering id: the same tutor and subject always get the same one (live rows, then the tombstone)
  if tg_op = 'INSERT' or new.subject_key is distinct from old.subject_key then
    select x.offering_id into v_oid from (
      select c.offering_id, 1 as o from public.tutor_subject_competencies c where c.tutor_id = new.tutor_id and c.subject_key = new.subject_key and c.id <> new.id
      union all
      select h.offering_id, 2 from public.tutor_subject_offering_history h where h.tutor_id = new.tutor_id and h.subject_key = new.subject_key
    ) x order by x.o limit 1;
    new.offering_id := coalesce(v_oid, case when tg_op = 'INSERT' then coalesce(new.offering_id, gen_random_uuid()) else gen_random_uuid() end);
  end if;

  -- Grade R to Grade 12 only, and the primary-phase bands
  if v_changed or v_becoming then
    if new.curriculum::text = 'tertiary' then
      raise exception 'Tutorlage offers lessons for Grade R to Grade 12 only' using errcode = '23514';
    end if;
    if public.grade_order(new.min_grade_level) is null or public.grade_order(new.max_grade_level) is null
       or public.grade_order(new.min_grade_level) < v_lo or public.grade_order(new.max_grade_level) > v_hi
       or public.grade_order(new.min_grade_level) > public.grade_order(new.max_grade_level) then
      raise exception 'Choose grades from Grade R to Grade 12, the lower one first' using errcode = '23514';
    end if;
    select * into v_band from public.subject_grade_bands b where b.subject_key = new.subject_key;
    if found and (public.grade_order(new.min_grade_level) < public.grade_order(v_band.min_grade) or public.grade_order(new.max_grade_level) > public.grade_order(v_band.max_grade)) then
      raise exception '% is taught from % to % only', new.subject_name, v_band.min_grade, v_band.max_grade using errcode = '23514';
    end if;
  end if;

  if v_becoming then
    if not exists (select 1 from public.subjects s where s.name = new.subject_name) then
      raise exception 'This subject is not on Tutorlage''s subject list, so it cannot be approved' using errcode = '23514';
    end if;
    if exists (select 1 from public.tutor_subject_offering_history h where h.tutor_id = new.tutor_id and h.subject_key = new.subject_key and h.restricted) then
      raise exception 'This subject is restricted for this tutor; it can only be lifted by Tutorlage' using errcode = '23514';
    end if;
    v_route := public.subject_eligibility_route(new.tutor_id, new.subject_name, new.curriculum::text, new.min_grade_level, new.max_grade_level);
    if v_route is null then
      if public.tutor_has_exempting_qualification(new.tutor_id) then
        raise exception 'This subject cannot be approved yet: the tutor must accept the competency declaration for this subject and these grades' using errcode = '23514';
      end if;
      raise exception 'This subject cannot be approved: it needs a verified mark of % percent or more in it, a verified completed qualification with the declaration, or an approved exception request', public.recruitment_min_pct() using errcode = '23514';
    end if;
    new.approval_route := v_route;
  elsif new.verification_status::text in ('pending', 'under_review') or new.verification_status is null then
    -- waiting subject: approved now if the evidence is already there (marks, a verified qualification with the declaration, an approved exception)
    if v_changed and public.subject_approval_open(new.tutor_id)
       and exists (select 1 from public.subjects s where s.name = new.subject_name)
       and not exists (select 1 from public.tutor_subject_offering_history h where h.tutor_id = new.tutor_id and h.subject_key = new.subject_key and h.restricted) then
      v_route := public.subject_eligibility_route(new.tutor_id, new.subject_name, new.curriculum::text, new.min_grade_level, new.max_grade_level);
      if v_route in ('mark', 'qualification', 'exception') then
        new.verification_status := 'verified';
        new.approval_route := v_route;
      end if;
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.enforce_subject_eligibility() from public, anon, authenticated;
drop trigger if exists trg_subject_eligibility_gate on public.tutor_subject_competencies;
-- named so it fires after `guard_tutor_subject_verification` (alphabetical order): the guard keeps a tutor's own insert pending first
create trigger trg_subject_eligibility_gate before insert or update on public.tutor_subject_competencies
  for each row execute function public.enforce_subject_eligibility();

-- subjects that were waiting, approved now that their evidence is there (the gate still decides each one)
create or replace function public.approve_waiting_subjects(p_tutor uuid, p_subject text, p_note text)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  c record;
  v_route text;
  n integer := 0;
begin
  if not public.subject_approval_open(p_tutor) then
    return 0;
  end if;
  for c in
    select s.* from public.tutor_subject_competencies s
     where s.tutor_id = p_tutor and (p_subject is null or s.subject_name = p_subject)
       and (s.verification_status is null or s.verification_status::text in ('pending', 'under_review'))
     order by s.created_at for update
  loop
    continue when not exists (select 1 from public.subjects x where x.name = c.subject_name)
               or exists (select 1 from public.tutor_subject_offering_history h where h.tutor_id = c.tutor_id and h.subject_key = c.subject_key and h.restricted);
    v_route := public.subject_eligibility_route(c.tutor_id, c.subject_name, c.curriculum::text, c.min_grade_level, c.max_grade_level);
    continue when v_route is null or v_route = 'tier1';
    update public.tutor_subject_competencies set verification_status = 'verified', updated_at = now() where id = c.id;
    insert into public.tutor_subject_reviews (competency_id, reviewed_by, reviewed_at, review_note, criteria_met)
    values (c.id, case when public.is_active_admin() then auth.uid() end, now(), p_note, '{}')
    on conflict (competency_id) do update
      set reviewed_by = excluded.reviewed_by, reviewed_at = excluded.reviewed_at, review_note = excluded.review_note, criteria_met = excluded.criteria_met;
    n := n + 1;
  end loop;
  return n;
end;
$$;
revoke all on function public.approve_waiting_subjects(uuid, text, text) from public, anon, authenticated;

-- when the evidence a subject rested on falls away (a qualification rejected, an exception revoked), the subject goes back to waiting.
-- Subjects approved before these standards, or by a mark, keep their approval.
create or replace function public.revert_subjects_without_route(p_tutor uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  c record;
  n integer := 0;
begin
  for c in
    select s.* from public.tutor_subject_competencies s
     where s.tutor_id = p_tutor and s.verification_status = 'verified' and s.approval_route in ('qualification', 'exception') for update
  loop
    if public.subject_eligibility_route(c.tutor_id, c.subject_name, c.curriculum::text, c.min_grade_level, c.max_grade_level) is null then
      update public.tutor_subject_competencies set verification_status = 'pending', approval_route = null, updated_at = now() where id = c.id;
      n := n + 1;
    end if;
  end loop;
  return n;
end;
$$;
revoke all on function public.revert_subjects_without_route(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 4. Tutors no longer delete; "Stop offering" keeps the history
drop policy if exists "Tutors manage own competencies" on public.tutor_subject_competencies;
drop policy if exists "Tutors add own competencies" on public.tutor_subject_competencies;
create policy "Tutors add own competencies" on public.tutor_subject_competencies for insert to public
  with check ((select auth.uid()) = tutor_id);
drop policy if exists "Tutors change own competencies" on public.tutor_subject_competencies;
create policy "Tutors change own competencies" on public.tutor_subject_competencies for update to public
  using ((select auth.uid()) = tutor_id) with check ((select auth.uid()) = tutor_id);
revoke delete on public.tutor_subject_competencies from authenticated, anon;

create or replace function public.tutor_stop_offering(p_competency uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  c public.tutor_subject_competencies%rowtype;
  v_id uuid;
begin
  select * into c from public.tutor_subject_competencies where id = p_competency and tutor_id = auth.uid() for update;
  if not found then
    raise exception 'That is not one of your subjects';
  end if;
  insert into public.tutor_subject_offering_history (offering_id, tutor_id, subject_name, subject_key, curriculum, min_grade_level, max_grade_level,
                                                     status_at_stop, approval_route, was_competency_id, review_snapshot, stopped_by)
  values (c.offering_id, c.tutor_id, c.subject_name, c.subject_key, c.curriculum, c.min_grade_level, c.max_grade_level,
          c.verification_status, c.approval_route, c.id,
          (select to_jsonb(r) from public.tutor_subject_reviews r where r.competency_id = c.id), auth.uid())
  returning id into v_id;
  delete from public.tutor_subject_competencies where id = c.id;   -- the live table loses the row, so booking and the public page need no change
  return v_id;
end;
$$;
revoke all on function public.tutor_stop_offering(uuid) from public, anon;
grant execute on function public.tutor_stop_offering(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 5. Education students: their subjects follow the 70% route or an exception (credential and level are unchanged)
update public.credential_definitions set proves_subject_competence = false where code in ('student_teacher_enrolled', 'practicum_complete');

-- ---------------------------------------------------------------------------------------------------------
-- 6. The officer's pre-approval stays a way a decision becomes verified, so it records an approved exception for the subject first
do $m$
declare
  v_def text;
  v_new text;
  v_old constant text := E'  perform set_config(''tutorlage.preapproval'', ''on'', true);\n';
  v_add constant text := E'  insert into public.subject_exception_requests (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, explanation, document_ids, source, status, decided_by, decided_at, decision_reason, granted_min_grade, granted_max_grade)\n'
    || E'  values (p_tutor, v_subject, v_curriculum, v_min, v_max, coalesce(v_reason, ''Approved in advance by an officer''), case when p_document is not null then array[p_document] else ''{}''::uuid[] end,\n'
    || E'          ''admin_preapproval'', ''approved'', auth.uid(), now(), coalesce(v_reason, ''Approved in advance''), v_min, v_max);\n'
    || E'  perform set_config(''tutorlage.preapproval'', ''on'', true);\n';
begin
  v_def := pg_get_functiondef('public.admin_preapprove_subject(uuid, text, text, text, text, text, uuid)'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'admin_preapprove_subject: expected exactly one place to add the exception record; nothing changed';
  end if;
  v_new := replace(v_def, v_old, v_add);
  execute v_new;
end
$m$;
