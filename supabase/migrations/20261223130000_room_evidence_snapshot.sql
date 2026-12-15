-- RECRUITMENT STANDARDS, STAGE 4, part 1 (PM line 173 (C) 1): THE ROOM EVIDENCE SNAPSHOT. Additive. NOT applied until a PM publish line.
--
-- The problem (stage 3 report, section 6): a rated lesson counts only if the tutor and one other person were both admitted to the lesson's own room. That
-- proof lived only in `video_room_members`, and the daily clean-up deletes a room 30 days after it ended or expired, so the proof of an older lesson
-- disappears with the room. Today only 2 of 14 completed lessons on production still show it.
--
-- The fix: the moment somebody is admitted to a SESSION's room, the first admission of the tutor and the first admission of anybody else are written to a
-- row of their own, `session_room_evidence`, one per session. The row belongs to the session (deleted only with it, by the retention job), not to the room,
-- so the room clean-up cannot remove it. It is written by a trigger on the member table, so no function that admits people has to change, and it can never
-- stop a person from entering a lesson (the trigger swallows its own errors and raises a warning). Nobody outside can read or write it.
--   * "Admitted" is exactly what the old test used: `admitted_at is not null`. A person waiting at the door writes nothing. Leaving and coming back keeps
--     the first time. A guardian counts as the other person, as before. A room that belongs to no session (an instant call) writes nothing.
--   * `session_has_room_evidence` reads the snapshot first and the live room as before, so it can only say true more often, never less, and for any lesson
--     whose room still exists it says exactly what it said.
--   * Backfill: every room that still exists is written once, by the same rule. A lesson whose room is already gone cannot be recovered; it stays on the
--     officer's "lessons without evidence" list and an officer confirms it by hand, as in stage 2. Lessons held outside our room never write evidence.
-- Nothing here changes what a family or a tutor sees, and nothing is switched: the snapshot is data only. The valid-rated-lesson tests read it only when the
-- engine or the monitor are ON. UNDO: drop trigger fn_room_evidence_snapshot on video_room_members, restore the older body of session_has_room_evidence
-- (20261223110100), drop table session_room_evidence.

create table if not exists public.session_room_evidence (
  session_id uuid primary key references public.sessions(id) on delete cascade,
  tutor_admitted_at timestamptz,
  other_profile_id uuid,
  other_admitted_at timestamptz,
  recorded_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.session_room_evidence enable row level security;
revoke all on public.session_room_evidence from public, anon, authenticated;

-- the trigger: one upsert per admission, first time kept
create or replace function public.fn_room_evidence_snapshot()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_session uuid;
  v_tutor uuid;
begin
  if new.admitted_at is null then
    return new;
  end if;
  begin
    select vr.session_id, se.tutor_id into v_session, v_tutor
      from public.video_rooms vr
      join public.sessions se on se.id = vr.session_id
     where vr.id = new.room_id;
    if v_session is null then
      return new;
    end if;
    if new.profile_id = v_tutor then
      insert into public.session_room_evidence as e (session_id, tutor_admitted_at)
      values (v_session, new.admitted_at)
      on conflict (session_id) do update
        set tutor_admitted_at = coalesce(e.tutor_admitted_at, excluded.tutor_admitted_at), updated_at = now();
    else
      insert into public.session_room_evidence as e (session_id, other_profile_id, other_admitted_at)
      values (v_session, new.profile_id, new.admitted_at)
      on conflict (session_id) do update
        set other_profile_id = case when e.other_admitted_at is null then excluded.other_profile_id else e.other_profile_id end,
            other_admitted_at = coalesce(e.other_admitted_at, excluded.other_admitted_at), updated_at = now();
    end if;
  exception when others then
    -- never keep a person out of a lesson because the proof could not be written
    raise warning 'room evidence not written for room %: %', new.room_id, sqlerrm;
  end;
  return new;
end;
$$;
revoke all on function public.fn_room_evidence_snapshot() from public, anon, authenticated;

drop trigger if exists trg_room_evidence_snapshot on public.video_room_members;
create trigger trg_room_evidence_snapshot
  after insert or update of admitted_at on public.video_room_members
  for each row execute function public.fn_room_evidence_snapshot();

-- backfill: every room that still exists, by the same rule (callable again, changes nothing the second time)
create or replace function public.backfill_session_room_evidence()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  n integer;
begin
  insert into public.session_room_evidence as e (session_id, tutor_admitted_at, other_profile_id, other_admitted_at)
  select se.id,
         min(m.admitted_at) filter (where m.profile_id = se.tutor_id),
         (array_agg(m.profile_id order by m.admitted_at) filter (where m.profile_id <> se.tutor_id))[1],
         min(m.admitted_at) filter (where m.profile_id <> se.tutor_id)
    from public.sessions se
    join public.video_rooms vr on vr.session_id = se.id
    join public.video_room_members m on m.room_id = vr.id and m.admitted_at is not null
   group by se.id
  on conflict (session_id) do update
    set tutor_admitted_at = coalesce(e.tutor_admitted_at, excluded.tutor_admitted_at),
        other_profile_id = case when e.other_admitted_at is null then excluded.other_profile_id else e.other_profile_id end,
        other_admitted_at = coalesce(e.other_admitted_at, excluded.other_admitted_at),
        updated_at = now()
    where (e.tutor_admitted_at is null and excluded.tutor_admitted_at is not null) or (e.other_admitted_at is null and excluded.other_admitted_at is not null);
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke all on function public.backfill_session_room_evidence() from public, anon, authenticated;

select public.backfill_session_room_evidence();

-- the test: the snapshot first, then the live room exactly as before (so the answer can only become true more often)
create or replace function public.session_has_room_evidence(p_session uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
           select 1 from public.session_room_evidence e
            where e.session_id = p_session and e.tutor_admitted_at is not null and e.other_admitted_at is not null
         )
      or exists (
           select 1
             from public.sessions se
             join public.video_rooms vr on vr.session_id = se.id
            where se.id = p_session
              and exists (select 1 from public.video_room_members tm where tm.room_id = vr.id and tm.profile_id = se.tutor_id and tm.admitted_at is not null)
              and exists (select 1 from public.video_room_members om where om.room_id = vr.id and om.profile_id <> se.tutor_id and om.admitted_at is not null)
         );
$$;
revoke all on function public.session_has_room_evidence(uuid) from public, anon, authenticated;
