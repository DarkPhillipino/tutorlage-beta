-- RECRUITMENT STANDARDS, STAGE 2 (PM line 170 (g) 3; line 169 (j)). Additive; nothing here changes what a family or a tutor sees.
-- A VALID RATED LESSON is the unit the new level window counts. It needs ALL of:
--   * a real completed lesson (status completed; not the tutor's own free discount-code lesson, which the level maths already leaves out),
--   * a review of it by the lesson's own learner, written for the lesson's own tutor, with a rating from 1 to 5 (one review per lesson, enforced already),
--   * not invalidated by an admin (table below; an officer function for it comes with the disputes stage),
--   * ROOM EVIDENCE: the tutor and at least one other person were both admitted to the lesson's own video room (the same test that completes a lesson
--     early, 20261104120000), OR an officer confirmed the lesson by hand (table below).
-- A rating without evidence is stored and shown exactly as today; it is only neutral for the window and the subject counters, and it is listed for an officer.
-- The displayed average and the six level criteria keep today's calculation (only an admin invalidation can take a rating out of them, and only once the
-- engine switch is on).

create table if not exists public.session_admin_confirmations (
  session_id uuid primary key references public.sessions(id) on delete cascade,
  confirmed_by uuid references public.profiles(id) on delete set null,
  note text not null check (length(btrim(note)) >= 5),
  created_at timestamptz not null default now()
);
create index if not exists session_admin_confirmations_by on public.session_admin_confirmations (confirmed_by);
alter table public.session_admin_confirmations enable row level security;
revoke all on public.session_admin_confirmations from anon, authenticated;

create table if not exists public.review_invalidations (
  review_id uuid primary key references public.reviews(id) on delete cascade,
  invalidated_by uuid references public.profiles(id) on delete set null,
  reason text not null check (length(btrim(reason)) >= 5),
  created_at timestamptz not null default now()
);
create index if not exists review_invalidations_by on public.review_invalidations (invalidated_by);
alter table public.review_invalidations enable row level security;
revoke all on public.review_invalidations from anon, authenticated;

-- the tutor and somebody else were both admitted to this lesson's own room (the same test auto_complete_sessions() uses)
create or replace function public.session_has_room_evidence(p_session uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
      from public.sessions se
      join public.video_rooms vr on vr.session_id = se.id
     where se.id = p_session
       and exists (select 1 from public.video_room_members tm where tm.room_id = vr.id and tm.profile_id = se.tutor_id and tm.admitted_at is not null)
       and exists (select 1 from public.video_room_members om where om.room_id = vr.id and om.profile_id <> se.tutor_id and om.admitted_at is not null)
  );
$$;
revoke all on function public.session_has_room_evidence(uuid) from public, anon, authenticated;

-- one review is a valid rated lesson (true) or not (false)
create or replace function public.review_is_valid_rated(p_review uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select true
      from public.reviews rv
      join public.sessions se on se.id = rv.session_id
     where rv.id = p_review
       and se.status = 'completed'
       and se.tutor_id = rv.tutor_id and se.student_id = rv.student_id
       and rv.rating between 1 and 5
       and not (coalesce(se.gross_amount, 0) = 0 and coalesce(se.tutor_discount_rand, 0) > 0)
       and not exists (select 1 from public.review_invalidations i where i.review_id = rv.id)
       and (public.session_has_room_evidence(se.id) or exists (select 1 from public.session_admin_confirmations c where c.session_id = se.id))
  ), false);
$$;
revoke all on function public.review_is_valid_rated(uuid) from public, anon, authenticated;

-- officers: the rated lessons that have no evidence yet (stored and shown as today, neutral for the window), with who and which lesson
create or replace function public.admin_rated_lessons_without_evidence()
returns table (review_id uuid, session_id uuid, tutor_id uuid, rating integer, completed_at timestamptz, scheduled_start timestamptz)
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
  return query
    select rv.id, se.id, se.tutor_id, rv.rating, se.completed_at, se.scheduled_start
      from public.reviews rv
      join public.sessions se on se.id = rv.session_id
     where se.status = 'completed'
       and not public.review_is_valid_rated(rv.id)
       and not exists (select 1 from public.review_invalidations i where i.review_id = rv.id)
     order by se.completed_at nulls last
     limit 500;
end;
$$;
revoke all on function public.admin_rated_lessons_without_evidence() from public, anon;
grant execute on function public.admin_rated_lessons_without_evidence() to authenticated;

-- an officer confirms that a lesson really happened (a short note saying how they know); the level step is re-run for that tutor
create or replace function public.admin_confirm_lesson(p_session uuid, p_note text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tutor uuid;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can confirm a lesson' using errcode = '42501';
  end if;
  if length(btrim(coalesce(p_note, ''))) < 5 then
    raise exception 'Say how you know the lesson happened (at least 5 characters)';
  end if;
  select tutor_id into v_tutor from public.sessions where id = p_session and status = 'completed';
  if v_tutor is null then
    raise exception 'That is not a completed lesson';
  end if;
  insert into public.session_admin_confirmations (session_id, confirmed_by, note)
  values (p_session, auth.uid(), btrim(p_note))
  on conflict (session_id) do nothing;
  perform public.log_admin_event('tutor_approved', 'sessions', p_session, jsonb_build_object('confirmed_lesson', true, 'note', btrim(p_note)));
  perform public.fn_recalculate_tutor_tier(v_tutor);
end;
$$;
revoke all on function public.admin_confirm_lesson(uuid, text) from public, anon;
grant execute on function public.admin_confirm_lesson(uuid, text) to authenticated;
