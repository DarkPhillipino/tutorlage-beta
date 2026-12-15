-- RECRUITMENT STANDARDS, STAGE 3, part 1 of 2 (PM line 172 (e) 2 and 3; spec sections 5, 8). Additive. NOT applied until a PM publish line.
--
-- The offering status of a subject, in action:
--   * one row per tutor and subject KEY (the stable key from stage 1, so removing and re-adding a subject, or renaming its case or spacing, cannot wash it):
--     active, under review, restricted (to a range of grades), suspended, removed. A subject with no row is active.
--   * an admin decision log of its own (text keys) for every change, and one plain bell notice to the tutor for every change (no accusation).
--   * the booking checks READ it: a suspended or removed subject, or a grade outside a restriction, cannot be booked or accepted, whichever entry is used
--     (the request check `tutor_qualify_problem`, the claim `claim_session_request` and the matching lists through it, the insert check
--     `addressed_request_problem` that the tutor-page booking also passes, the monthly-plan request, the public page and the public read of the subjects).
--     Under review changes nothing for bookings. An already agreed booking is never touched: nothing here reads or changes `sessions`.
--   * with NO status row every one of those functions returns exactly what it returns today.
--   * the EMPTY-SUBJECT bypass: a request with no subject skipped every subject check, so a tutor with no approved subject could take it. Behind its own
--     switch `empty_subject_gate_on` (default OFF) the booking check now needs the tutor to have at least one approved subject that is not suspended or
--     removed. The request itself stays acceptable exactly as today: no front-end change, no new question for the family.

-- ---------------------------------------------------------------------------------------------------------
-- 0. The switch for the empty-subject check
insert into public.system_settings (setting_key, setting_value, description) values
  ('empty_subject_gate_on', 'false'::jsonb,
   'Recruitment standards, stage 3: when true, a request that names no subject can only be taken by a tutor who has at least one approved subject that is not suspended or removed. Default false: today''s behaviour (a request with no subject passes every subject check).')
on conflict (setting_key) do nothing;

create or replace function public.empty_subject_gate_on()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select (s.setting_value #>> '{}')::boolean from public.system_settings s where s.setting_key = 'empty_subject_gate_on'), false);
$$;
revoke all on function public.empty_subject_gate_on() from public, anon;
grant execute on function public.empty_subject_gate_on() to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------------------
-- 1. The status table and the decision log (no browser can read or write either; admins go through the functions below)
create table if not exists public.tutor_offering_status (
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  subject_key text not null,
  offering_id uuid,
  subject_name text not null,
  status text not null default 'active' check (status in ('active', 'under_review', 'restricted', 'suspended', 'removed')),
  allowed_min_grade text,
  allowed_max_grade text,
  reason text,
  decided_by uuid references public.profiles(id) on delete set null,
  decided_at timestamptz not null default now(),
  primary key (tutor_id, subject_key),
  constraint tutor_offering_status_grades check (
    (status = 'restricted' and allowed_min_grade is not null and allowed_max_grade is not null)
    or (status <> 'restricted' and allowed_min_grade is null and allowed_max_grade is null))
);
create index if not exists tutor_offering_status_decided_by on public.tutor_offering_status (decided_by);

create table if not exists public.tutor_offering_decisions (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  subject_key text not null,
  subject_name text not null,
  case_id uuid,
  decision text not null,
  from_status text not null,
  to_status text not null,
  allowed_min_grade text,
  allowed_max_grade text,
  reason text not null,
  source text not null check (source in ('admin', 'monitor')),
  decided_by uuid references public.profiles(id) on delete set null,
  decided_at timestamptz not null default now()
);
create index if not exists tutor_offering_decisions_tutor on public.tutor_offering_decisions (tutor_id, subject_key, decided_at);
create index if not exists tutor_offering_decisions_case on public.tutor_offering_decisions (case_id);
create index if not exists tutor_offering_decisions_by on public.tutor_offering_decisions (decided_by);

alter table public.tutor_offering_status enable row level security;
alter table public.tutor_offering_decisions enable row level security;
revoke all on public.tutor_offering_status, public.tutor_offering_decisions from anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 2. What the booking checks read
-- hidden: suspended or removed (no new bookings in any grade, not shown on the public page)
create or replace function public.offering_hidden(p_tutor uuid, p_key text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.tutor_offering_status s where s.tutor_id = p_tutor and s.subject_key = p_key and s.status in ('suspended', 'removed'));
$$;
revoke all on function public.offering_hidden(uuid, text) from public;
grant execute on function public.offering_hidden(uuid, text) to anon, authenticated, service_role;

-- blocked for a grade: hidden, or restricted and the grade is outside the allowed range. A grade that is not on the list is not blocked by a restriction
-- (the request check already treats an unknown grade as "not checked").
create or replace function public.offering_blocked(p_tutor uuid, p_key text, p_grade text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.tutor_offering_status s
     where s.tutor_id = p_tutor and s.subject_key = p_key
       and (s.status in ('suspended', 'removed')
            or (s.status = 'restricted' and public.grade_order(p_grade) is not null
                and (public.grade_order(p_grade) < public.grade_order(s.allowed_min_grade) or public.grade_order(p_grade) > public.grade_order(s.allowed_max_grade)))));
$$;
revoke all on function public.offering_blocked(uuid, text, text) from public, anon, authenticated;

-- the grades a family may be offered: the approved range cut down to what a restriction allows (null, null when nothing is left)
create or replace function public.offering_effective_range(p_tutor uuid, p_key text, p_min text, p_max text)
returns table (mn text, mx text)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  s public.tutor_offering_status%rowtype;
  v_lo integer;
  v_hi integer;
begin
  select * into s from public.tutor_offering_status x where x.tutor_id = p_tutor and x.subject_key = p_key;
  if not found or s.status in ('active', 'under_review') then
    return query select p_min, p_max;
    return;
  end if;
  if s.status in ('suspended', 'removed') then
    return query select null::text, null::text;
    return;
  end if;
  v_lo := greatest(public.grade_order(p_min), public.grade_order(s.allowed_min_grade));
  v_hi := least(public.grade_order(p_max), public.grade_order(s.allowed_max_grade));
  if v_lo is null or v_hi is null or v_lo > v_hi then
    return query select null::text, null::text;
    return;
  end if;
  return query select (select g.name from public.grade_levels g where g.sort_order = v_lo), (select g.name from public.grade_levels g where g.sort_order = v_hi);
end;
$$;
revoke all on function public.offering_effective_range(uuid, text, text, text) from public, anon, authenticated;

-- the tutor has at least one approved subject that is not hidden (used only for a request that names no subject)
create or replace function public.tutor_has_bookable_offering(p_tutor uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.tutor_subject_competencies c
                  where c.tutor_id = p_tutor and c.verification_status = 'verified' and not public.offering_hidden(c.tutor_id, c.subject_key));
$$;
revoke all on function public.tutor_has_bookable_offering(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 3. Changing a status: one internal function (decision log row, status row, one notice), two public wrappers for admins
create or replace function public.apply_offering_status(
  p_tutor uuid, p_key text, p_status text, p_min text, p_max text, p_reason text,
  p_case uuid, p_source text, p_decision text, p_notice text default null)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old text;
  v_name text;
  v_oid uuid;
  v_body text;
begin
  if p_status not in ('active', 'under_review', 'restricted', 'suspended', 'removed') then
    raise exception 'Unknown status';
  end if;
  if p_status = 'restricted' and (public.grade_order(p_min) is null or public.grade_order(p_max) is null or public.grade_order(p_min) > public.grade_order(p_max)) then
    raise exception 'Choose the grades the tutor may still be booked for, the lower one first';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('offering:' || p_tutor::text || ':' || p_key, 0));
  select s.status into v_old from public.tutor_offering_status s where s.tutor_id = p_tutor and s.subject_key = p_key;
  v_old := coalesce(v_old, 'active');
  select x.n, x.o into v_name, v_oid from (
    select c.subject_name as n, c.offering_id as o, 1 as r from public.tutor_subject_competencies c where c.tutor_id = p_tutor and c.subject_key = p_key
    union all
    select h.subject_name, h.offering_id, 2 from public.tutor_subject_offering_history h where h.tutor_id = p_tutor and h.subject_key = p_key
  ) x order by x.r limit 1;
  v_name := coalesce(v_name, (select s.subject_name from public.tutor_offering_status s where s.tutor_id = p_tutor and s.subject_key = p_key), p_key);

  insert into public.tutor_offering_status (tutor_id, subject_key, offering_id, subject_name, status, allowed_min_grade, allowed_max_grade, reason, decided_by, decided_at)
  values (p_tutor, p_key, v_oid, v_name, p_status,
          case when p_status = 'restricted' then p_min end, case when p_status = 'restricted' then p_max end,
          p_reason, case when p_source = 'admin' then auth.uid() end, now())
  on conflict (tutor_id, subject_key) do update
     set status = excluded.status, allowed_min_grade = excluded.allowed_min_grade, allowed_max_grade = excluded.allowed_max_grade,
         reason = excluded.reason, decided_by = excluded.decided_by, decided_at = excluded.decided_at,
         offering_id = coalesce(excluded.offering_id, public.tutor_offering_status.offering_id), subject_name = excluded.subject_name;

  insert into public.tutor_offering_decisions (tutor_id, subject_key, subject_name, case_id, decision, from_status, to_status, allowed_min_grade, allowed_max_grade, reason, source, decided_by)
  values (p_tutor, p_key, v_name, p_case, p_decision, v_old, p_status,
          case when p_status = 'restricted' then p_min end, case when p_status = 'restricted' then p_max end,
          p_reason, p_source, case when p_source = 'admin' then auth.uid() end);

  -- ONE bell notice for the event, in plain words: the fixed sentence for a change of status, or the sentence the caller chose
  v_body := coalesce(p_notice,
    case when v_old is distinct from p_status then
      case p_status
        when 'under_review' then 'Tutorlage is looking at your recent ' || v_name || ' lessons. You can keep taking bookings while we do. We will tell you what we decide.'
        when 'restricted' then 'You can take new bookings for ' || v_name || ' for ' || p_min || ' to ' || p_max || ' only. Lessons that are already agreed are not affected.'
        when 'suspended' then 'You can''t take new bookings for ' || v_name || ' for now. Lessons that are already agreed are not affected. Tutorlage will be in touch about the next steps.'
        when 'removed' then v_name || ' has been taken off what you offer. Lessons that are already agreed are not affected.'
        else v_name || ' is open for new bookings again.'
      end
    end);
  if v_body is not null then
    insert into public.notifications (profile_id, type, title, body) values (p_tutor, 'subject_status', 'Update on ' || v_name, v_body);
  end if;
  return v_old;
end;
$$;
revoke all on function public.apply_offering_status(uuid, text, text, text, text, text, uuid, text, text, text) from public, anon, authenticated;

-- an admin sets the status of one subject directly (a decision that is not tied to a flag: lifting a suspension, a removal, a restriction)
create or replace function public.admin_set_offering_status(p_tutor uuid, p_subject_key text, p_status text, p_min text, p_max text, p_reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can change a subject status' using errcode = '42501';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 10 then
    raise exception 'Say what was decided and why (at least 10 characters)';
  end if;
  if p_status = 'removed' and not public.admin_role_in(array['super_admin']) then
    raise exception 'Only a super admin can remove a subject' using errcode = '42501';
  end if;
  if not exists (select 1 from public.tutor_profiles where id = p_tutor) then
    raise exception 'No such tutor';
  end if;
  perform public.apply_offering_status(p_tutor, public.subject_key(p_subject_key), p_status, p_min, p_max, btrim(p_reason), null, 'admin', 'set_' || p_status);
  perform public.log_admin_event(case when p_status = 'active' then 'tutor_approved' else 'tutor_rejected' end, 'tutor_offering_status', p_tutor,
                                 jsonb_build_object('subject_key', public.subject_key(p_subject_key), 'status', p_status));
end;
$$;
revoke all on function public.admin_set_offering_status(uuid, text, text, text, text, text) from public, anon;
grant execute on function public.admin_set_offering_status(uuid, text, text, text, text, text) to authenticated;

-- an admin reads one tutor's statuses and the log of decisions (the history stays visible)
create or replace function public.admin_tutor_offering_status(p_tutor uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can see this' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'statuses', coalesce((select jsonb_agg(to_jsonb(s) - 'offering_id' order by s.subject_name) from public.tutor_offering_status s where s.tutor_id = p_tutor), '[]'::jsonb),
    'decisions', coalesce((select jsonb_agg(to_jsonb(d) order by d.decided_at desc) from public.tutor_offering_decisions d where d.tutor_id = p_tutor), '[]'::jsonb));
end;
$$;
revoke all on function public.admin_tutor_offering_status(uuid) from public, anon;
grant execute on function public.admin_tutor_offering_status(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 4. The public read of the subjects: a suspended or removed subject is not shown (the tutor still sees all their own rows)
drop policy if exists "Public can view verified tutor competencies" on public.tutor_subject_competencies;
create policy "Public can view verified tutor competencies" on public.tutor_subject_competencies for select
  using ((verification_status = 'verified'::public.verification_status and not public.offering_hidden(tutor_id, subject_key)) or (auth.uid() = tutor_id));

-- ---------------------------------------------------------------------------------------------------------
-- 5. The booking functions are changed IN PLACE: the live definition is read, a few exact pieces are replaced, and each piece must be found
--    exactly as many times as expected (otherwise the whole migration stops and nothing changes). Run twice, it changes nothing the second time.
create or replace function public.patch_function_text(p_sig regprocedure, p_marker text, p_old text[], p_new text[], p_count integer[])
returns void
language plpgsql
set search_path = public
as $$
declare
  v_def text := pg_get_functiondef(p_sig);
  i integer;
  v_found integer;
begin
  if position(p_marker in v_def) > 0 then
    return;   -- already changed
  end if;
  for i in 1 .. array_length(p_old, 1) loop
    v_found := (length(v_def) - length(replace(v_def, p_old[i], ''))) / length(p_old[i]);
    if v_found <> p_count[i] then
      raise exception 'patch of % piece %: expected % place(s), found %', p_sig::text, i, p_count[i], v_found;
    end if;
    v_def := replace(v_def, p_old[i], p_new[i]);
  end loop;
  execute v_def;
end;
$$;

-- 5a. the request check: a blocked offering counts as not approved (the family sees the same sentence as for any other subject the tutor cannot take),
--     and, behind the switch, a request with no subject needs a tutor with a bookable subject
select public.patch_function_text('public.tutor_qualify_problem(uuid, text, text, uuid, uuid)'::regprocedure, 'offering_blocked',
  array[
    $p$  if v_subject = '' then
    return null;          -- no subject asked for: nothing to check
  end if;
$p$,
    $p$c.verification_status = 'verified'$p$],
  array[
    $p$  if v_subject = '' then
    if public.empty_subject_gate_on() and not public.tutor_has_bookable_offering(p_tutor) then
      return 'not_approved';
    end if;
    return null;          -- no subject asked for: nothing more to check
  end if;
$p$,
    $p$c.verification_status = 'verified' and not public.offering_blocked(c.tutor_id, c.subject_key, p_grade)$p$],
  array[1, 3]);

-- 5b. the insert check (the tutor-page booking and "book again" both pass it): the subject and grade of the enrolment must not be blocked
select public.patch_function_text('public.addressed_request_problem(uuid, uuid, uuid, text, uuid, uuid)'::regprocedure, 'offering_blocked',
  array[
    $p$  v_subject text;
begin
$p$,
    $p$    select subject_name into v_subject from public.student_subject_enrollments where id = p_enrollment;$p$,
    $p$lower(c.subject_name) = lower(v_subject) and c.verification_status = 'verified'$p$,
    $p$  if p_institution is not null and v_tutor.institution_id is not null and p_institution <> v_tutor.institution_id then$p$],
  array[
    $p$  v_subject text;
  v_grade text;
begin
$p$,
    $p$    select subject_name, grade_level into v_subject, v_grade from public.student_subject_enrollments where id = p_enrollment;$p$,
    $p$lower(c.subject_name) = lower(v_subject) and c.verification_status = 'verified' and not public.offering_blocked(c.tutor_id, c.subject_key, v_grade)$p$,
    $p$  if v_subject is null and public.empty_subject_gate_on() and not public.tutor_has_bookable_offering(p_tutor) then
    return 'That tutor can''t take this request right now. You can send it to any available tutor.';
  end if;

  if p_institution is not null and v_tutor.institution_id is not null and p_institution <> v_tutor.institution_id then$p$],
  array[1, 1, 1, 1]);

-- 5c. the monthly-plan request
select public.patch_function_text('public.request_custom_plan(uuid, uuid, uuid, text, date, timestamp with time zone[], integer, text, text, text)'::regprocedure, 'offering_blocked',
  array[$p$c.verification_status = 'verified' and c.subject_name = v_subject$p$],
  array[$p$c.verification_status = 'verified' and c.subject_name = v_subject and not public.offering_blocked(c.tutor_id, c.subject_key, v_grade)$p$],
  array[1]);

-- 5d. the public page: the subjects a family sees are the approved ones cut down to what the status allows
select public.patch_function_text('public.public_tutor_page(text)'::regprocedure, 'offering_effective_range',
  array[$p$(select distinct c.subject_name, c.min_grade_level, c.max_grade_level from public.tutor_subject_competencies c where c.tutor_id = v_tutor and c.verification_status = 'verified') x$p$],
  array[$p$(select distinct c.subject_name, e.mn as min_grade_level, e.mx as max_grade_level from public.tutor_subject_competencies c cross join lateral public.offering_effective_range(c.tutor_id, c.subject_key, c.min_grade_level, c.max_grade_level) e where c.tutor_id = v_tutor and c.verification_status = 'verified' and e.mn is not null) x$p$],
  array[1]);

drop function public.patch_function_text(regprocedure, text, text[], text[], integer[]);
