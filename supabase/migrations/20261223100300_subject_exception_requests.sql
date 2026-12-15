-- 2026-12-09, Recruitment standards, stage 1, part 4 of 5 (PM line 169 (g), spec section 1.2): the exception request workflow.
-- NOT applied until a PM publish line. Proof: supabase/tests/recruitment_exceptions.sql.
--
-- A tutor below 70% (or a current student with no completed qualification) may ask, for ONE subject and the grades they name, to be
-- approved on other evidence (tertiary modules, tutoring experience, awards, accredited training...). The subject stays unbookable until an
-- officer approves it; approval is for that subject and those grades only; nothing is approved from the written explanation alone.
-- `admin_review_tutor_subject` and the pre-approval stay only as ways a decision becomes `verified` (the approval gate in 20261223100400
-- checks them); this table is the request, its documents and its history. `subject_exception_events` is the history (submitted, more
-- information asked, approved with limits, rejected, withdrawn, revoked), one row per step, never changed.

create table if not exists public.subject_exception_requests (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  subject_name text not null references public.subjects(name) on update cascade,
  curriculum public.curriculum_type not null default 'caps',
  min_grade_level text not null,
  max_grade_level text not null,
  explanation text not null,
  document_ids uuid[] not null default '{}',
  source text not null default 'tutor' check (source in ('tutor', 'admin_preapproval')),
  status text not null default 'submitted' check (status in ('submitted', 'more_info_requested', 'approved', 'rejected', 'withdrawn')),
  submitted_at timestamptz not null default now(),
  decided_by uuid references public.profiles(id) on delete set null,
  decided_at timestamptz,
  decision_reason text,
  granted_min_grade text,
  granted_max_grade text,
  revoked_at timestamptz,
  revoked_by uuid references public.profiles(id) on delete set null,
  revoke_reason text,
  competency_id uuid references public.tutor_subject_competencies(id) on delete set null
);
create index if not exists subject_exception_requests_tutor on public.subject_exception_requests (tutor_id, status);
create index if not exists subject_exception_requests_decided_by on public.subject_exception_requests (decided_by);
create index if not exists subject_exception_requests_revoked_by on public.subject_exception_requests (revoked_by);
create index if not exists subject_exception_requests_competency on public.subject_exception_requests (competency_id);
-- one open request per tutor, subject and curriculum
create unique index if not exists subject_exception_requests_one_open on public.subject_exception_requests (tutor_id, subject_name, curriculum)
  where status in ('submitted', 'more_info_requested');

create table if not exists public.subject_exception_events (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.subject_exception_requests(id) on delete cascade,
  at timestamptz not null default now(),
  actor_id uuid references public.profiles(id) on delete set null,
  event text not null check (event in ('submitted', 'more_info_requested', 'more_info_sent', 'approved', 'rejected', 'withdrawn', 'revoked', 'amended')),
  note text
);
create index if not exists subject_exception_events_request on public.subject_exception_events (request_id, at);
create index if not exists subject_exception_events_actor on public.subject_exception_events (actor_id);

alter table public.subject_exception_requests enable row level security;
alter table public.subject_exception_events enable row level security;
revoke all on public.subject_exception_requests, public.subject_exception_events from anon, authenticated;
grant select on public.subject_exception_requests, public.subject_exception_events to authenticated;
drop policy if exists "Tutor or admin reads exception requests" on public.subject_exception_requests;
create policy "Tutor or admin reads exception requests" on public.subject_exception_requests for select to authenticated
  using (tutor_id = (select auth.uid()) or public.is_active_admin());
drop policy if exists "Tutor or admin reads exception events" on public.subject_exception_events;
create policy "Tutor or admin reads exception events" on public.subject_exception_events for select to authenticated
  using (public.is_active_admin() or exists (select 1 from public.subject_exception_requests r where r.id = request_id and r.tutor_id = (select auth.uid())));

-- the gate's question: is there an approved, not revoked exception covering this exact subject, curriculum and grade range?
create or replace function public.exception_covers(p_tutor uuid, p_subject text, p_curriculum text, p_min text, p_max text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.subject_exception_requests r
    where r.tutor_id = p_tutor and r.subject_name = p_subject and r.curriculum::text = p_curriculum
      and r.status = 'approved' and r.revoked_at is null
      and public.grade_order(coalesce(r.granted_min_grade, r.min_grade_level)) <= public.grade_order(p_min)
      and public.grade_order(coalesce(r.granted_max_grade, r.max_grade_level)) >= public.grade_order(p_max)
  );
$$;
revoke all on function public.exception_covers(uuid, text, text, text, text) from public, anon, authenticated;

-- the tutor asks (or sends more information when asked: the same call updates the open request)
create or replace function public.tutor_submit_subject_exception(p_subject text, p_curriculum text, p_min_grade text, p_max_grade text,
                                                                 p_explanation text, p_documents uuid[] default '{}')
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_subject text;
  v_curriculum public.curriculum_type;
  v_expl text := nullif(btrim(coalesce(p_explanation, '')), '');
  v_docs uuid[] := coalesce(p_documents, '{}');
  v_open public.subject_exception_requests%rowtype;
  v_id uuid;
begin
  if auth.uid() is null or not exists (select 1 from public.tutor_profiles where id = auth.uid()) then
    raise exception 'Only tutor accounts can ask for an exception' using errcode = '42501';
  end if;
  select s.name into v_subject from public.subjects s where s.name = btrim(coalesce(p_subject, ''));
  if v_subject is null then
    raise exception 'Choose the subject from the list';
  end if;
  select e.enumlabel::public.curriculum_type into v_curriculum from pg_enum e
   where e.enumtypid = 'public.curriculum_type'::regtype and e.enumlabel = lower(btrim(coalesce(p_curriculum, '')));
  if v_curriculum is null or v_curriculum::text = 'tertiary' then
    raise exception 'Choose a school curriculum; Tutorlage offers lessons for Grade R to Grade 12 only';
  end if;
  if public.grade_order(p_min_grade) is null or public.grade_order(p_max_grade) is null or public.grade_order(p_min_grade) > public.grade_order(p_max_grade)
     or public.grade_order(p_min_grade) < public.grade_order('Grade R') or public.grade_order(p_max_grade) > public.grade_order('Grade 12') then
    raise exception 'Choose grades from Grade R to Grade 12, the lower one first';
  end if;
  if v_expl is null or char_length(v_expl) < 30 or char_length(v_expl) > 2000 then
    raise exception 'Explain in 30 to 2000 characters why you can teach this subject';
  end if;
  if coalesce(array_length(v_docs, 1), 0) > 10
     or exists (select 1 from unnest(v_docs) x(id) where not exists (select 1 from public.tutor_verification_documents d where d.id = x.id and d.tutor_id = auth.uid() and d.status::text <> 'rejected')) then
    raise exception 'Attach only your own documents (up to 10)';
  end if;
  -- a tutor who already qualifies for the subject is never asked for extra evidence
  if public.subject_mark_ok(auth.uid(), v_subject) or public.tutor_has_exempting_qualification(auth.uid()) then
    raise exception 'You already qualify to offer this subject; you do not need an exception';
  end if;
  select * into v_open from public.subject_exception_requests
   where tutor_id = auth.uid() and subject_name = v_subject and curriculum = v_curriculum and status in ('submitted', 'more_info_requested') for update;
  if found then
    update public.subject_exception_requests
       set min_grade_level = p_min_grade, max_grade_level = p_max_grade, explanation = v_expl, document_ids = v_docs, status = 'submitted'
     where id = v_open.id;
    insert into public.subject_exception_events (request_id, actor_id, event, note)
    values (v_open.id, auth.uid(), case when v_open.status = 'more_info_requested' then 'more_info_sent' else 'amended' end, v_expl);
    return v_open.id;
  end if;
  insert into public.subject_exception_requests (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, explanation, document_ids)
  values (auth.uid(), v_subject, v_curriculum, p_min_grade, p_max_grade, v_expl, v_docs)
  returning id into v_id;
  insert into public.subject_exception_events (request_id, actor_id, event, note) values (v_id, auth.uid(), 'submitted', v_expl);
  return v_id;
end;
$$;
revoke all on function public.tutor_submit_subject_exception(text, text, text, text, text, uuid[]) from public, anon;
grant execute on function public.tutor_submit_subject_exception(text, text, text, text, text, uuid[]) to authenticated;

create or replace function public.tutor_withdraw_subject_exception(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.subject_exception_requests set status = 'withdrawn', decided_at = now()
   where id = p_id and tutor_id = auth.uid() and status in ('submitted', 'more_info_requested');
  if not found then
    raise exception 'There is no open request to withdraw';
  end if;
  insert into public.subject_exception_events (request_id, actor_id, event) values (p_id, auth.uid(), 'withdrawn');
end;
$$;
revoke all on function public.tutor_withdraw_subject_exception(uuid) from public, anon;
grant execute on function public.tutor_withdraw_subject_exception(uuid) to authenticated;

-- the officer's decision: approve (for that subject and those grades or fewer), reject, or ask for more
create or replace function public.admin_decide_subject_exception(p_id uuid, p_decision text, p_reason text,
                                                                 p_granted_min text default null, p_granted_max text default null)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  r public.subject_exception_requests%rowtype;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_min text;
  v_max text;
  v_blocker text;
  v_comp uuid;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can decide an exception' using errcode = '42501';
  end if;
  if p_decision not in ('approve', 'reject', 'more_info') then
    raise exception 'Choose approve, reject or ask for more';
  end if;
  select * into r from public.subject_exception_requests where id = p_id for update;
  if not found then
    raise exception 'No such request';
  end if;
  if r.status not in ('submitted', 'more_info_requested') then
    raise exception 'This request has already been decided';
  end if;
  if p_decision <> 'approve' and v_reason is null then
    raise exception 'Say why (the tutor sees this)';
  end if;

  if p_decision = 'approve' then
    v_blocker := public.subject_approval_blocker(r.tutor_id);
    if v_blocker is not null then
      raise exception '%', v_blocker;
    end if;
    v_min := coalesce(nullif(btrim(coalesce(p_granted_min, '')), ''), r.min_grade_level);
    v_max := coalesce(nullif(btrim(coalesce(p_granted_max, '')), ''), r.max_grade_level);
    if public.grade_order(v_min) is null or public.grade_order(v_max) is null or public.grade_order(v_min) > public.grade_order(v_max)
       or public.grade_order(v_min) < public.grade_order(r.min_grade_level) or public.grade_order(v_max) > public.grade_order(r.max_grade_level) then
      raise exception 'Approve the grades asked for, or fewer of them, the lower one first';
    end if;
    update public.subject_exception_requests
       set status = 'approved', decided_by = auth.uid(), decided_at = now(), decision_reason = v_reason, granted_min_grade = v_min, granted_max_grade = v_max
     where id = p_id;
    insert into public.subject_exception_events (request_id, actor_id, event, note)
    values (p_id, auth.uid(), 'approved', coalesce(v_reason, '') || case when (v_min, v_max) is distinct from (r.min_grade_level, r.max_grade_level) then ' Limited to ' || v_min || ' to ' || v_max || '.' else '' end);
    -- the decision becomes "verified" on the tutor's profile for exactly that subject and those grades (the gate sees the approved request)
    select id into v_comp from public.tutor_subject_competencies where tutor_id = r.tutor_id and subject_name = r.subject_name and curriculum = r.curriculum for update;
    if found then
      update public.tutor_subject_competencies set verification_status = 'verified', min_grade_level = v_min, max_grade_level = v_max, updated_at = now() where id = v_comp;
    else
      insert into public.tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status)
      values (r.tutor_id, r.subject_name, r.curriculum, v_min, v_max, 'verified') returning id into v_comp;
    end if;
    update public.subject_exception_requests set competency_id = v_comp where id = p_id;
    insert into public.tutor_subject_reviews (competency_id, reviewed_by, reviewed_at, review_note, criteria_met)
    values (v_comp, auth.uid(), now(), 'Approved on an exception request. ' || coalesce(v_reason, ''), '{}')
    on conflict (competency_id) do update
      set reviewed_by = excluded.reviewed_by, reviewed_at = excluded.reviewed_at, review_note = excluded.review_note, criteria_met = excluded.criteria_met;
    perform public.log_admin_event('tutor_approved', 'subject_exception_requests', p_id,
      jsonb_build_object('kind', 'subject_exception_approved', 'tutor_id', r.tutor_id, 'subject', r.subject_name, 'curriculum', r.curriculum,
                         'min_grade', v_min, 'max_grade', v_max, 'reason', v_reason));
  elsif p_decision = 'reject' then
    update public.subject_exception_requests set status = 'rejected', decided_by = auth.uid(), decided_at = now(), decision_reason = v_reason where id = p_id;
    insert into public.subject_exception_events (request_id, actor_id, event, note) values (p_id, auth.uid(), 'rejected', v_reason);
    perform public.log_admin_event('tutor_rejected', 'subject_exception_requests', p_id,
      jsonb_build_object('kind', 'subject_exception_rejected', 'tutor_id', r.tutor_id, 'subject', r.subject_name, 'reason', v_reason));
  else
    update public.subject_exception_requests set status = 'more_info_requested', decision_reason = v_reason where id = p_id;
    insert into public.subject_exception_events (request_id, actor_id, event, note) values (p_id, auth.uid(), 'more_info_requested', v_reason);
  end if;

  if not public.profile_is_on_safety_hold(r.tutor_id) and p_decision <> 'approve' then
    insert into public.notifications (profile_id, type, title, body)
    values (r.tutor_id, 'subject_exception_decided',
            case p_decision when 'reject' then 'Your ' || r.subject_name || ' request was not approved' else 'We need more for your ' || r.subject_name || ' request' end,
            v_reason);
  end if;
  return p_id;
end;
$$;
revoke all on function public.admin_decide_subject_exception(uuid, text, text, text, text) from public, anon;
grant execute on function public.admin_decide_subject_exception(uuid, text, text, text, text) to authenticated;

-- a later change of mind: the exception ends, and the subject approved only because of it goes back to waiting
create or replace function public.admin_revoke_subject_exception(p_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  r public.subject_exception_requests%rowtype;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if not public.is_active_admin() or not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can revoke an exception' using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'Say why (it is kept in the history)';
  end if;
  select * into r from public.subject_exception_requests where id = p_id for update;
  if not found or r.status <> 'approved' or r.revoked_at is not null then
    raise exception 'There is no approved exception to revoke';
  end if;
  update public.subject_exception_requests set revoked_at = now(), revoked_by = auth.uid(), revoke_reason = v_reason where id = p_id;
  insert into public.subject_exception_events (request_id, actor_id, event, note) values (p_id, auth.uid(), 'revoked', v_reason);
  perform public.log_admin_event('tutor_rejected', 'subject_exception_requests', p_id,
    jsonb_build_object('kind', 'subject_exception_revoked', 'tutor_id', r.tutor_id, 'subject', r.subject_name, 'reason', v_reason));
  perform public.revert_subjects_without_route(r.tutor_id);
end;
$$;
revoke all on function public.admin_revoke_subject_exception(uuid, text) from public, anon;
grant execute on function public.admin_revoke_subject_exception(uuid, text) to authenticated;
