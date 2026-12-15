-- SAFEGUARDING PHASE 5c (plan D11; CEO spec s44 to s47, s69): the tutor's "report a recipient concern" in a lesson room, the incident, the admin queue,
-- and the rating hold. Not behind a switch: a concern can be reported whenever there is a lesson.
--   * only the lesson's own tutor reports it, from 15 minutes before the start until 48 hours after the end;
--   * the lesson's room closes at once. The session is not a tutor cancellation, nothing about the tutor's reliability or pay changes by itself;
--   * the rating of that lesson does not count towards the tutor's level while the incident holds it (review_is_valid_rated);
--   * until the incident is resolved the lesson is not marked complete, by the tutor or automatically, so it is not paid out either. A refund is made
--     with the existing admin refund before resolving; nothing new is decided about money here;
--   * an officer records the outcome; the family is told nothing automatically.
-- UNDO: drop the functions and two tables below, restore review_is_valid_rated from 20261223110100_valid_rated_lesson.sql, and restore
--   complete_session and auto_complete_sessions from the schema backup taken before this file.

create table if not exists public.safeguarding_incidents (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.sessions(id) on delete cascade,
  tutor_id uuid not null,
  purchaser_id uuid,
  recipient_id uuid,
  incident_type text not null check (incident_type in ('different_person', 'age_requirements', 'unauthorised_person', 'identity_unconfirmed', 'other')),
  description text check (length(description) <= 2000),
  reported_at timestamptz not null default now(),
  lesson_ended_at timestamptz,
  status text not null default 'OPEN' check (status in ('OPEN', 'UNDER_REVIEW', 'INFORMATION_REQUIRED', 'TEMPORARY_RESTRICTION', 'RESOLVED', 'ESCALATED')),
  assigned_admin uuid,
  resolution text,
  resolved_at timestamptz,
  rating_held boolean not null default true,
  unique (session_id, tutor_id)
);
create table if not exists public.safeguarding_incident_events (
  id bigint generated always as identity primary key,
  incident_id uuid not null references public.safeguarding_incidents(id) on delete cascade,
  at timestamptz not null default now(),
  actor uuid,
  status text not null,
  note text
);
alter table public.safeguarding_incidents enable row level security;
alter table public.safeguarding_incident_events enable row level security;
revoke all on public.safeguarding_incidents, public.safeguarding_incident_events from public, anon, authenticated, service_role;

create or replace function public.report_lesson_recipient_concern(p_session uuid, p_type text, p_description text default null)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  s record;
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  select id, tutor_id, student_id, booked_by_profile_id, status, scheduled_start, duration_hours into s from public.sessions where id = p_session for update;
  if s.id is null or s.tutor_id is distinct from auth.uid() then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  if p_type is null or p_type not in ('different_person', 'age_requirements', 'unauthorised_person', 'identity_unconfirmed', 'other') then
    raise exception 'Choose what the concern is' using errcode = '22023';
  end if;
  if length(coalesce(p_description, '')) > 2000 then
    raise exception 'Keep the explanation under 2000 characters' using errcode = '22023';
  end if;
  if s.status in ('cancelled_by_tutor', 'cancelled_by_student')
     or now() < s.scheduled_start - interval '15 minutes'
     or now() > s.scheduled_start + (s.duration_hours * interval '1 hour') + interval '48 hours' then
    raise exception 'A concern is reported around the lesson itself. Write to support@tutorlage.com about an older one.' using errcode = '55000';
  end if;
  select id into v_id from public.safeguarding_incidents where session_id = p_session and tutor_id = s.tutor_id;
  if v_id is not null then
    insert into public.safeguarding_incident_events (incident_id, actor, status, note)
    values (v_id, auth.uid(), 'OPEN', 'Reported again: ' || p_type || coalesce('. ' || nullif(btrim(p_description), ''), ''));
  else
    insert into public.safeguarding_incidents (session_id, tutor_id, purchaser_id, recipient_id, incident_type, description)
    values (p_session, s.tutor_id, s.booked_by_profile_id, s.student_id, p_type, nullif(btrim(p_description), ''))
    returning id into v_id;
    insert into public.safeguarding_incident_events (incident_id, actor, status) values (v_id, auth.uid(), 'OPEN');
  end if;
  update public.video_rooms set ended_at = now() where session_id = p_session and ended_at is null;
  if found then
    update public.safeguarding_incidents set lesson_ended_at = coalesce(lesson_ended_at, now()) where id = v_id;
  end if;
  -- no names and no free text in the alert: the queue holds them
  perform public.notify_active_admins('safeguarding_incident', 'A tutor reported a lesson concern',
    'Open Safeguarding incidents now. Session ' || p_session || '.', p_session);
  return v_id;
end;
$$;
revoke all on function public.report_lesson_recipient_concern(uuid, text, text) from public, anon;
grant execute on function public.report_lesson_recipient_concern(uuid, text, text) to authenticated;

create or replace function public.admin_safeguarding_incidents()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public.safeguarding_require('decide');   -- not the screening representative: a concern names the learner
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', i.id, 'session_id', i.session_id, 'type', i.incident_type, 'description', i.description,
             'reported_at', i.reported_at, 'lesson_ended_at', i.lesson_ended_at, 'lesson_start', s.scheduled_start,
             'status', i.status, 'resolution', i.resolution, 'resolved_at', i.resolved_at, 'rating_held', i.rating_held,
             'tutor_id', i.tutor_id, 'tutor', t.full_name, 'recipient', r.full_name, 'purchaser', p.full_name,
             'events', coalesce((select jsonb_agg(jsonb_build_object('at', e.at, 'status', e.status, 'note', e.note,
                                          'by', nullif(btrim(concat_ws(' ', a.first_name, a.surname)), '')) order by e.id)
                                   from public.safeguarding_incident_events e left join public.admin_profiles a on a.id = e.actor
                                  where e.incident_id = i.id), '[]'::jsonb))
           order by (i.status = 'RESOLVED'), i.reported_at desc)
      from public.safeguarding_incidents i
      join public.sessions s on s.id = i.session_id
      left join public.profiles t on t.id = i.tutor_id
      left join public.profiles r on r.id = i.recipient_id
      left join public.profiles p on p.id = i.purchaser_id), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_safeguarding_incidents() from public, anon;
grant execute on function public.admin_safeguarding_incidents() to authenticated;

create or replace function public.admin_update_safeguarding_incident(p_incident uuid, p_status text, p_note text, p_rating_counts boolean default false)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  i public.safeguarding_incidents;
begin
  perform public.safeguarding_require('decide');
  select * into i from public.safeguarding_incidents where id = p_incident for update;
  if i.id is null then
    raise exception 'invalid_field: incident' using errcode = '22023';
  end if;
  if p_status is null or p_status not in ('OPEN', 'UNDER_REVIEW', 'INFORMATION_REQUIRED', 'TEMPORARY_RESTRICTION', 'RESOLVED', 'ESCALATED') then
    raise exception 'invalid_field: status' using errcode = '22023';
  end if;
  if length(btrim(coalesce(p_note, ''))) < 10 then
    raise exception 'invalid_field: note' using errcode = '22023';
  end if;
  update public.safeguarding_incidents
     set status = p_status, assigned_admin = auth.uid(),
         resolution = case when p_status = 'RESOLVED' then btrim(p_note) else null end,
         resolved_at = case when p_status = 'RESOLVED' then now() else null end,
         rating_held = not (p_status = 'RESOLVED' and coalesce(p_rating_counts, false))
   where id = i.id;
  insert into public.safeguarding_incident_events (incident_id, actor, status, note) values (i.id, auth.uid(), p_status, btrim(p_note));
  if p_status = 'RESOLVED' and coalesce(p_rating_counts, false) then
    perform public.fn_recalculate_tutor_tier(i.tutor_id);
  end if;
end;
$$;
revoke all on function public.admin_update_safeguarding_incident(uuid, text, text, boolean) from public, anon;
grant execute on function public.admin_update_safeguarding_incident(uuid, text, text, boolean) to authenticated;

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
       and not exists (select 1 from public.safeguarding_incidents n where n.session_id = se.id and n.tutor_id = rv.tutor_id and n.rating_held)
       and (public.session_has_room_evidence(se.id) or exists (select 1 from public.session_admin_confirmations c where c.session_id = se.id))
  ), false);
$$;

-- A lesson with an open concern waits for the officer.
create or replace function public.safeguarding_incident_open(p_session uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.safeguarding_incidents n where n.session_id = p_session and n.status <> 'RESOLVED');
$$;
revoke all on function public.safeguarding_incident_open(uuid) from public, anon, authenticated;

do $patch$
declare
  v_def text;
  p record;
begin
  for p in
    select * from (values
      ('public.complete_session(uuid)'::regprocedure,
       $o$  if v_session.status <> 'scheduled' then$o$,
       $n$  if public.safeguarding_incident_open(p_session_id) then
    raise exception 'This lesson is being reviewed after your report. It can be completed once Tutorlage has finished the review.';
  end if;
  if v_session.status <> 'scheduled' then$n$),
      ('public.auto_complete_sessions()'::regprocedure,
       $o$    where se.status = 'scheduled'
$o$,
       $n$    where se.status = 'scheduled'
      and not public.safeguarding_incident_open(se.id)
$n$)) as x(sig, old, new)
  loop
    v_def := replace(pg_get_functiondef(p.sig), E'\r\n', E'\n');
    if position('safeguarding_incident_open' in v_def) = 0 then
      if (length(v_def) - length(replace(v_def, p.old, ''))) / length(p.old) <> 1 then
        raise exception 'patch of %: expected 1 place', p.sig::text;
      end if;
      execute replace(v_def, p.old, p.new);
    end if;
  end loop;
end
$patch$;
