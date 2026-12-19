-- ACADEMY, Part B (PM line 222, 19 Dec 2026): the recorded demonstration and the live scenario, end to end. NOT APPLIED. Everything OFF.
-- What this adds:
--   1. Bucket academy-demonstrations: private; mp4, webm, mov; 250 MB a file (the project's own global upload limit also applies).
--   2. A tutor uploads ONE file at a time straight to that bucket, only for their own demonstration that is waiting for it (storage rule), then registers it with consent
--      text A (required) and optionally text B. Text B is stored, and can be withdrawn.
--   3. Watching: admin_academy_open_recording() checks who is asking, writes one line in academy_recording_views, and only then can storage make a link (the link lasts 5 minutes).
--      The tutor can see when theirs was watched, and ask for it to be deleted.
--   4. Deletion by the schedule the CEO approved: 180 days after the final decision; while an appeal or an investigation is open it waits, plus 30 days; sooner on the tutor's request, on
--      withdrawal and when the account is closed; kept for reviewer training only while consent B stands; scores and decisions 3 years after the account closes. Files are removed by the
--      queue the Worker already runs (account_closure_tasks), so server/closeAccount.ts must know the bucket (deploy the Worker BEFORE applying).
--   5. A practical is passed only when BOTH parts are passed: the recorded demonstration (the CEO: a required part of the assessment) and the live scenario. Before this file either one alone did it.
--   6. Bells: a live scenario was booked; its time has come; a practical has all its reviews and waits for a decision. The tutor is told when the call link is set.
-- Not touched: prices, levels, ladder F, commission, /teach, Module 7, safeguarding tables, any switch. Lesson recording and consent text C are not built.
-- UNDO: unschedule the two jobs; drop the two policies on storage.objects, the academy_recording_views table and the functions new here; re-create the replaced functions from
--       20261228180000 / 20261228240000 / 20261228250000; drop the added columns. The bucket is emptied and removed in the dashboard (SQL cannot remove files).

-- 0. limits, as data ---------------------------------------------------------------------------------------------------------------------------------
insert into public.academy_standard_values (version, key, value, note) values
  (1, 'recording_max_mb', '250', 'PM line 222: largest demonstration video. Lower it here if the storage project''s global upload limit is lower.'),
  (1, 'recording_max_minutes', '10', 'PM line 222: longest demonstration video (checked in the browser)')
on conflict do nothing;

-- 1. the private bucket ------------------------------------------------------------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('academy-demonstrations', 'academy-demonstrations', false, 262144000, array['video/mp4', 'video/webm', 'video/quicktime'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

-- 2. what a submission now records -------------------------------------------------------------------------------------------------------------------
alter table public.academy_practical_submissions
  add column if not exists training_consent_version text,
  add column if not exists training_consented_at timestamptz,
  add column if not exists training_withdrawn_at timestamptz,
  add column if not exists meeting_link text check (meeting_link is null or (meeting_link ~ '^https://[^[:space:]]+$' and char_length(meeting_link) between 12 and 500)),
  add column if not exists recording_bytes bigint,
  add column if not exists recording_delete_requested_at timestamptz,
  add column if not exists recording_blocked_seen_at timestamptz,
  add column if not exists recording_delete_queued_at timestamptz,
  add column if not exists recording_deleted_at timestamptz,
  add column if not exists recording_delete_reason text check (recording_delete_reason is null or recording_delete_reason in ('retention', 'tutor_request', 'withdrawn', 'account_closed'));

alter table public.academy_practical_audit drop constraint if exists academy_practical_audit_action_check;
alter table public.academy_practical_audit add constraint academy_practical_audit_action_check check (action in
  ('booked', 'withdrawn', 'upload_registered', 'viewed_scores', 'scored', 'decided', 'appealed', 'appeal_claimed', 'appeal_decided',
   'delete_requested', 'training_agreed', 'training_withdrawn', 'link_set'));

-- who watched which recording, and when. One line per opening; never changed.
create table if not exists public.academy_recording_views (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  viewer_id uuid not null,
  viewer_role text not null check (viewer_role in ('reviewer', 'super_admin')),
  submission_id uuid not null references public.academy_practical_submissions(id) on delete cascade,
  path text not null
);
create index if not exists academy_recording_views_sub on public.academy_recording_views (submission_id, at desc);
create index if not exists academy_recording_views_viewer on public.academy_recording_views (viewer_id, path, at desc);
drop trigger if exists academy_recording_views_no_update on public.academy_recording_views;
create trigger academy_recording_views_no_update before update on public.academy_recording_views for each row execute function public.academy_practical_no_update();
alter table public.academy_recording_views enable row level security;
revoke all on public.academy_recording_views from public, anon, authenticated, service_role;

-- 3. storage rules -----------------------------------------------------------------------------------------------------------------------------------
-- <tutor id>/<submission id>-<8 letters or digits>.<mp4|webm|mov>, only while that demonstration of theirs is waiting for its file, at most 5 tries a submission.
create or replace function public.academy_may_upload_recording(p_name text)
returns boolean language sql stable security definer set search_path = public as $$
  select auth.uid() is not null
     and public.academy_switch('academy_enabled') and public.academy_switch('academy_consent_text_approved') and public.academy_switch('academy_retention_schedule_approved')
     and exists (
       select 1 from public.academy_practical_submissions s
        where s.tutor_id = auth.uid() and s.kind = 'demonstration' and s.status = 'awaiting_upload'
          and p_name ~ ('^' || s.tutor_id::text || '/' || s.id::text || '-[a-z0-9]{8}\.(mp4|webm|mov)$')
          and (select count(*) from storage.objects o where o.bucket_id = 'academy-demonstrations' and o.name like s.tutor_id::text || '/' || s.id::text || '-%') < 5);
$$;
revoke all on function public.academy_may_upload_recording(text) from public, anon;
grant execute on function public.academy_may_upload_recording(text) to authenticated;

-- an administrator may have a link made only right after admin_academy_open_recording() wrote their own line for that exact file
create or replace function public.academy_may_read_recording(p_name text)
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_active_admin() and exists (
    select 1 from public.academy_recording_views v where v.viewer_id = auth.uid() and v.path = p_name and v.at > now() - interval '1 minute');
$$;
revoke all on function public.academy_may_read_recording(text) from public, anon;
grant execute on function public.academy_may_read_recording(text) to authenticated;

drop policy if exists "Academy recordings: tutor uploads for a waiting demonstration" on storage.objects;
create policy "Academy recordings: tutor uploads for a waiting demonstration" on storage.objects for insert to authenticated
  with check (bucket_id = 'academy-demonstrations' and public.academy_may_upload_recording(name));
drop policy if exists "Academy recordings: admin reads after a logged opening" on storage.objects;
create policy "Academy recordings: admin reads after a logged opening" on storage.objects for select to authenticated
  using (bucket_id = 'academy-demonstrations' and public.academy_may_read_recording(name));

-- 4. the tutor's side --------------------------------------------------------------------------------------------------------------------------------
-- booking: one open booking per PART; a part already passed cannot be booked again
create or replace function public.book_my_academy_practical(p_course text, p_kind text, p_subject_key text, p_curriculum text, p_grade text, p_when timestamptz default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
  v_comp public.academy_course_completions;
  v_id uuid;
  v_max integer := coalesce((public.academy_standard_value('reassess_max_booked_per_week') #>> '{}')::integer, 3);
begin
  if not public.academy_switch('academy_enabled') then raise exception 'academy_not_available' using errcode = '55000'; end if;
  if p_kind not in ('demonstration', 'live_scenario') then raise exception 'bad_kind' using errcode = '22023'; end if;
  if p_kind = 'live_scenario' and (p_when is null or p_when <= now()) then raise exception 'booking_needs_a_future_time' using errcode = '22023'; end if;
  if p_kind = 'demonstration' and not (public.academy_switch('academy_consent_text_approved') and public.academy_switch('academy_retention_schedule_approved')) then
    raise exception 'upload_not_open' using errcode = '55000';
  end if;
  v_comp := public.academy_valid_completion(v_me, p_course, false);
  if v_comp.id is null then raise exception 'course_not_completed' using errcode = '55000'; end if;
  if v_comp.practical_passed_at is not null then raise exception 'already_passed' using errcode = '55000'; end if;
  if exists (select 1 from public.academy_practical_submissions s where s.completion_id = v_comp.id and s.kind = p_kind and s.outcome = 'passed') then
    raise exception 'part_already_passed' using errcode = '55000';
  end if;
  if exists (select 1 from public.academy_practical_submissions s where s.completion_id = v_comp.id and s.kind = p_kind and s.status not in ('decided', 'withdrawn')) then
    raise exception 'practical_already_open' using errcode = '55000';
  end if;
  -- two parts a practical, so the weekly limit counts each part on its own
  if (select count(*) from public.academy_practical_submissions s where s.tutor_id = v_me and s.kind = p_kind and s.created_at > now() - interval '7 days') >= v_max then
    raise exception 'weekly_booking_limit' using errcode = '55000';
  end if;
  insert into public.academy_practical_submissions (tutor_id, completion_id, course_code, kind, subject_key, curriculum, grade, status, booked_for, standard_version)
  values (v_me, v_comp.id, v_comp.course_code, p_kind, nullif(btrim(p_subject_key), ''), nullif(btrim(p_curriculum), ''), nullif(btrim(p_grade), ''),
          case when p_kind = 'demonstration' then 'awaiting_upload' else 'booked' end, case when p_kind = 'live_scenario' then p_when end, public.academy_standard_version())
  returning id into v_id;
  update public.academy_practical_submissions set double_scored = public.academy_practical_sampled(v_id) where id = v_id;
  perform public.academy_practical_audit_add(v_me, v_id, 'booked');
  perform public.academy_log(v_me, 'assessment_booked', v_comp.course_code);
  return v_id;
end;
$$;
revoke all on function public.book_my_academy_practical(text, text, text, text, text, timestamptz) from public, anon;
grant execute on function public.book_my_academy_practical(text, text, text, text, text, timestamptz) to authenticated;

-- the uploaded file is registered: it must be in the bucket, under this submission's own name; consent A is required, B optional
drop function if exists public.register_my_academy_demonstration(uuid, text, text);
create or replace function public.register_my_academy_demonstration(p_submission uuid, p_path text, p_consent_version text, p_training_version text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_me uuid := public.academy_caller_tutor(); s public.academy_practical_submissions; v_bytes bigint; v_found boolean;
begin
  if not public.academy_switch('academy_enabled') then raise exception 'academy_not_available' using errcode = '55000'; end if;
  if not (public.academy_switch('academy_consent_text_approved') and public.academy_switch('academy_retention_schedule_approved')) then
    raise exception 'upload_not_open' using errcode = '55000';
  end if;
  select * into s from public.academy_practical_submissions x where x.id = p_submission and x.tutor_id = v_me for update;
  if s.id is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if s.kind <> 'demonstration' or s.status <> 'awaiting_upload' then raise exception 'not_awaiting_upload' using errcode = '55000'; end if;
  if p_path is null or p_path !~ ('^' || v_me::text || '/' || s.id::text || '-[a-z0-9]{8}\.(mp4|webm|mov)$') then raise exception 'bad_path' using errcode = '22023'; end if;
  if p_consent_version is null or not exists (select 1 from public.academy_consent_texts t where t.kind = 'demonstration' and t.status = 'active' and 'v' || t.version = btrim(p_consent_version)) then
    raise exception 'consent_needed' using errcode = '22023';
  end if;
  if p_training_version is not null and not exists (select 1 from public.academy_consent_texts t where t.kind = 'reviewer_training' and t.status = 'active' and 'v' || t.version = btrim(p_training_version)) then
    raise exception 'consent_needed' using errcode = '22023';
  end if;
  select true, nullif(o.metadata ->> 'size', '')::bigint into v_found, v_bytes from storage.objects o where o.bucket_id = 'academy-demonstrations' and o.name = p_path;
  if v_found is not true then raise exception 'file_not_uploaded' using errcode = '55000'; end if;
  update public.academy_practical_submissions
     set status = 'ready', upload_path = p_path, recording_bytes = v_bytes, consent_version = btrim(p_consent_version), consented_at = now(),
         training_consent_version = btrim(p_training_version), training_consented_at = case when p_training_version is not null then now() end, training_withdrawn_at = null
   where id = s.id;
  perform public.academy_practical_audit_add(v_me, s.id, 'upload_registered');
  if p_training_version is not null then perform public.academy_practical_audit_add(v_me, s.id, 'training_agreed'); end if;
end;
$$;
revoke all on function public.register_my_academy_demonstration(uuid, text, text, text) from public, anon;
grant execute on function public.register_my_academy_demonstration(uuid, text, text, text) to authenticated;

-- consent B can be given or taken back afterwards
create or replace function public.set_my_academy_training_consent(p_submission uuid, p_agree boolean)
returns void language plpgsql security definer set search_path = public as $$
declare v_me uuid := public.academy_caller_tutor(); s public.academy_practical_submissions; v_ver text;
begin
  select * into s from public.academy_practical_submissions x where x.id = p_submission and x.tutor_id = v_me for update;
  if s.id is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if coalesce(p_agree, false) then
    if not public.academy_switch('academy_enabled') then raise exception 'academy_not_available' using errcode = '55000'; end if;
    if s.kind <> 'demonstration' or s.upload_path is null or s.recording_delete_requested_at is not null or s.recording_delete_queued_at is not null or s.recording_deleted_at is not null then
      raise exception 'recording_not_available' using errcode = '55000';
    end if;
    select 'v' || t.version into v_ver from public.academy_consent_texts t where t.kind = 'reviewer_training' and t.status = 'active';
    if v_ver is null then raise exception 'consent_needed' using errcode = '22023'; end if;
    update public.academy_practical_submissions set training_consent_version = v_ver, training_consented_at = now(), training_withdrawn_at = null where id = s.id;
    perform public.academy_practical_audit_add(v_me, s.id, 'training_agreed');
  elsif s.training_consented_at is not null and s.training_withdrawn_at is null then
    -- taking consent back is never blocked by a switch
    update public.academy_practical_submissions set training_withdrawn_at = now() where id = s.id;
    perform public.academy_practical_audit_add(v_me, s.id, 'training_withdrawn');
  end if;
end;
$$;
revoke all on function public.set_my_academy_training_consent(uuid, boolean) from public, anon;
grant execute on function public.set_my_academy_training_consent(uuid, boolean) to authenticated;

-- "Delete it sooner": asked at any time, carried out by the nightly job (after any appeal or investigation). Before a decision it also withdraws that attempt.
create or replace function public.delete_my_academy_recording(p_submission uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_me uuid := public.academy_caller_tutor(); s public.academy_practical_submissions;
begin
  select * into s from public.academy_practical_submissions x where x.id = p_submission and x.tutor_id = v_me for update;
  if s.id is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if s.upload_path is null or s.recording_delete_requested_at is not null or s.recording_delete_queued_at is not null or s.recording_deleted_at is not null then
    raise exception 'recording_not_available' using errcode = '55000';
  end if;
  update public.academy_practical_submissions
     set recording_delete_requested_at = now(),
         training_withdrawn_at = case when training_consented_at is not null then coalesce(training_withdrawn_at, now()) end,
         status = case when status = 'decided' then status else 'withdrawn' end
   where id = s.id;
  perform public.academy_practical_audit_add(v_me, s.id, 'delete_requested');
end;
$$;
revoke all on function public.delete_my_academy_recording(uuid) from public, anon;
grant execute on function public.delete_my_academy_recording(uuid) to authenticated;

-- when mine was watched. Roles only: reviewers' names are not shown on the screen (a tutor may ask support).
create or replace function public.my_academy_recording_views(p_submission uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.academy_caller_tutor();
begin
  if not exists (select 1 from public.academy_practical_submissions s where s.id = p_submission and s.tutor_id = v_me) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('at', v.at, 'who', v.viewer_role) order by v.at desc)
                     from public.academy_recording_views v where v.submission_id = p_submission), '[]'::jsonb);
end;
$$;
revoke all on function public.my_academy_recording_views(uuid) from public, anon;
grant execute on function public.my_academy_recording_views(uuid) to authenticated;

-- an appeal needs the recording: once its deletion was asked for, the result can no longer be appealed (the screen says so before the tutor deletes)
create or replace function public.appeal_my_academy_practical(p_submission uuid, p_reason text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
  s public.academy_practical_submissions;
  v_id uuid;
  v_days integer := coalesce((public.academy_standard_value('practical_appeal_days') #>> '{}')::integer, 30);
begin
  if not public.academy_switch('academy_enabled') then raise exception 'academy_not_available' using errcode = '55000'; end if;
  select * into s from public.academy_practical_submissions x where x.id = p_submission and x.tutor_id = v_me for update;
  if s.id is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if s.status <> 'decided' or s.outcome <> 'not_yet' then raise exception 'nothing_to_appeal' using errcode = '55000'; end if;
  if s.decided_at < now() - make_interval(days => v_days) then raise exception 'appeal_window_closed' using errcode = '55000'; end if;
  if exists (select 1 from public.academy_practical_appeals a where a.submission_id = s.id) then raise exception 'already_appealed' using errcode = '55000'; end if;
  if s.recording_delete_requested_at is not null or s.recording_delete_queued_at is not null or s.recording_deleted_at is not null then
    raise exception 'recording_deleted' using errcode = '55000';
  end if;
  if p_reason is null or char_length(btrim(p_reason)) not between 20 and 2000 then raise exception 'reason_needed' using errcode = '22023'; end if;
  insert into public.academy_practical_appeals (submission_id, tutor_id, reason) values (s.id, v_me, btrim(p_reason)) returning id into v_id;
  perform public.academy_practical_audit_add(v_me, s.id, 'appealed');
  return v_id;
end;
$$;
revoke all on function public.appeal_my_academy_practical(uuid, text) from public, anon;
grant execute on function public.appeal_my_academy_practical(uuid, text) to authenticated;

-- the tutor's own list (never a reviewer's name, note or score)
create or replace function public.my_academy_practicals()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
  v_days integer := coalesce((public.academy_standard_value('practical_appeal_days') #>> '{}')::integer, 30);
begin
  if not public.academy_switch('academy_enabled') then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', s.id, 'course_code', s.course_code, 'kind', s.kind, 'status', s.status, 'booked_for', s.booked_for, 'created_at', s.created_at,
      'outcome', s.outcome, 'weak_competencies', to_jsonb(s.weak_competencies), 'decided_at', s.decided_at,
      'meeting_link', s.meeting_link,
      'has_recording', s.upload_path is not null and s.recording_deleted_at is null,
      'delete_requested', s.recording_delete_requested_at is not null,
      'recording_deleted_at', s.recording_deleted_at,
      'training_agreed', s.training_consented_at is not null and s.training_withdrawn_at is null,
      'can_appeal', (s.status = 'decided' and s.outcome = 'not_yet' and s.decided_at >= now() - make_interval(days => v_days)
                     and s.recording_delete_requested_at is null and s.recording_delete_queued_at is null and s.recording_deleted_at is null
                     and not exists (select 1 from public.academy_practical_appeals a where a.submission_id = s.id)),
      'appeal', (select jsonb_build_object('status', a.status, 'outcome', a.outcome) from public.academy_practical_appeals a where a.submission_id = s.id))
    order by s.created_at desc) from public.academy_practical_submissions s where s.tutor_id = v_me), '[]'::jsonb);
end;
$$;
revoke all on function public.my_academy_practicals() from public, anon;
grant execute on function public.my_academy_practicals() to authenticated;

-- everything the practical screen needs in one call
create or replace function public.my_academy_practical_screen()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.academy_caller_tutor();
begin
  if not public.academy_switch('academy_enabled') then return jsonb_build_object('available', false); end if;
  return jsonb_build_object(
    'available', true,
    'upload_open', public.academy_switch('academy_consent_text_approved') and public.academy_switch('academy_retention_schedule_approved'),
    'max_mb', coalesce((public.academy_standard_value('recording_max_mb') #>> '{}')::integer, 250),
    'max_minutes', coalesce((public.academy_standard_value('recording_max_minutes') #>> '{}')::integer, 10),
    'consent', (public.my_academy_consent_texts() -> 'texts'),
    -- the tutor's own subjects, so a booking carries what a reviewer must cover
    'subjects', coalesce((
      select jsonb_agg(jsonb_build_object('key', public.subject_key(t.subject_name), 'name', t.subject_name, 'curriculum', t.curriculum::text,
                 'grades', coalesce((select jsonb_agg(g.name order by g.sort_order) from public.grade_levels g
                                      where g.sort_order between public.grade_order(t.min_grade_level) and public.grade_order(t.max_grade_level)), '[]'::jsonb))
               order by t.subject_name, t.curriculum::text)
        from public.tutor_subject_competencies t where t.tutor_id = v_me), '[]'::jsonb),
    'courses', coalesce((
      select jsonb_agg(jsonb_build_object(
          'code', c.code,
          'title', coalesce((select v.title from public.academy_course_versions v where v.course_code = c.code and v.status = 'APPROVED' order by v.version desc limit 1), c.code),
          'practical_passed', (c.comp).practical_passed_at is not null,
          'demonstration_passed', exists (select 1 from public.academy_practical_submissions s where s.completion_id = (c.comp).id and s.kind = 'demonstration' and s.outcome = 'passed'),
          'live_passed', exists (select 1 from public.academy_practical_submissions s where s.completion_id = (c.comp).id and s.kind = 'live_scenario' and s.outcome = 'passed')
        ) order by c.code)
        from (select k.code, public.academy_valid_completion(v_me, k.code, false) as comp
                from (select distinct x.course_code as code from public.academy_course_completions x where x.tutor_id = v_me) k) c
       where (c.comp).id is not null), '[]'::jsonb),
    'practicals', public.my_academy_practicals());
end;
$$;
revoke all on function public.my_academy_practical_screen() from public, anon;
grant execute on function public.my_academy_practical_screen() to authenticated;

-- 5. the reviewer's side -----------------------------------------------------------------------------------------------------------------------------
-- open a recording: the super administrator; or a reviewer covering this scope who took part, holds its appeal, or can still score or decide it. Every opening is one line.
create or replace function public.admin_academy_open_recording(p_submission uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_practical_admin();
  v_super boolean := public.admin_role_in(array['super_admin']);
  s public.academy_practical_submissions;
begin
  select * into s from public.academy_practical_submissions x where x.id = p_submission;
  if s.id is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if s.kind <> 'demonstration' or s.upload_path is null or s.recording_delete_requested_at is not null or s.recording_delete_queued_at is not null or s.recording_deleted_at is not null then
    raise exception 'recording_not_available' using errcode = '55000';
  end if;
  if not v_super then
    if not public.academy_switch('academy_practical_scoring_live') then raise exception 'scoring_not_live' using errcode = '55000'; end if;
    perform public.academy_practical_reviewer();
    if s.tutor_id = v_me then raise exception 'conflict_of_interest' using errcode = '42501'; end if;
    if not public.academy_reviewer_covers_all(v_me, s.subject_key, s.curriculum, s.grade) then raise exception 'outside_authorisation' using errcode = '42501'; end if;
    if not (s.status in ('ready', 'in_review', 'disagreement')
            or exists (select 1 from public.academy_practical_reviews r where r.submission_id = s.id and r.reviewer_id = v_me)
            or exists (select 1 from public.academy_practical_appeals a where a.submission_id = s.id and a.reviewer_id = v_me and a.status = 'claimed')) then
      raise exception 'not_yours_to_watch' using errcode = '42501';
    end if;
  end if;
  insert into public.academy_recording_views (viewer_id, viewer_role, submission_id, path)
  values (v_me, case when v_super then 'super_admin' else 'reviewer' end, s.id, s.upload_path);
  return jsonb_build_object('bucket', 'academy-demonstrations', 'path', s.upload_path,
                            'seconds', coalesce((public.academy_standard_value('recording_link_minutes') #>> '{}')::integer, 5) * 60);
end;
$$;
revoke all on function public.admin_academy_open_recording(uuid) from public, anon;
grant execute on function public.admin_academy_open_recording(uuid) to authenticated;

-- live scenarios still to come or waiting for their first score, so a reviewer can send the call link (no tutor identity)
create or replace function public.admin_academy_live_scenarios()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.academy_practical_admin(); v_super boolean := public.admin_role_in(array['super_admin']);
begin
  if not v_super then perform public.academy_practical_reviewer(); end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'course_code', s.course_code, 'subject_key', s.subject_key, 'curriculum', s.curriculum, 'grade', s.grade,
                                                       'booked_for', s.booked_for, 'meeting_link', s.meeting_link) order by s.booked_for)
                     from public.academy_practical_submissions s
                    where s.kind = 'live_scenario' and s.status = 'booked' and s.tutor_id <> v_me
                      and (v_super or public.academy_reviewer_covers_all(v_me, s.subject_key, s.curriculum, s.grade))), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_academy_live_scenarios() from public, anon;
grant execute on function public.admin_academy_live_scenarios() to authenticated;

create or replace function public.admin_academy_set_meeting_link(p_submission uuid, p_link text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_practical_admin();
  v_super boolean := public.admin_role_in(array['super_admin']);
  s public.academy_practical_submissions;
begin
  if not v_super then perform public.academy_practical_reviewer(); end if;
  if p_link is null or btrim(p_link) !~ '^https://[^[:space:]]+$' or char_length(btrim(p_link)) not between 12 and 500 then raise exception 'link_must_be_https' using errcode = '22023'; end if;
  select * into s from public.academy_practical_submissions x where x.id = p_submission for update;
  if s.id is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if s.kind <> 'live_scenario' or s.status <> 'booked' then raise exception 'not_an_open_booking' using errcode = '55000'; end if;
  if s.tutor_id = v_me then raise exception 'conflict_of_interest' using errcode = '42501'; end if;
  if not v_super and not public.academy_reviewer_covers_all(v_me, s.subject_key, s.curriculum, s.grade) then raise exception 'outside_authorisation' using errcode = '42501'; end if;
  update public.academy_practical_submissions set meeting_link = btrim(p_link) where id = s.id;
  perform public.academy_practical_audit_add(v_me, s.id, 'link_set');
  if public.academy_switch('academy_enabled') then
    insert into public.notifications (profile_id, type, title, body)
    values (s.tutor_id, 'academy_live_link', 'Your live scenario has a call link', 'Open Foundations of teaching, then your practical, to see the link and the time.');
  end if;
end;
$$;
revoke all on function public.admin_academy_set_meeting_link(uuid, text) from public, anon;
grant execute on function public.admin_academy_set_meeting_link(uuid, text) to authenticated;

-- 6. passed means BOTH parts passed (the only place practical_passed_at is written) ---------------------------------------------------------------------
create or replace function public.academy_practical_record_pass(p_completion uuid, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare v_tutor uuid;
begin
  update public.academy_course_completions set practical_passed_at = coalesce(practical_passed_at, now()), practical_note = p_note
   where id = p_completion
     and exists (select 1 from public.academy_practical_submissions s where s.completion_id = p_completion and s.kind = 'demonstration' and s.outcome = 'passed')
     and exists (select 1 from public.academy_practical_submissions s where s.completion_id = p_completion and s.kind = 'live_scenario' and s.outcome = 'passed')
   returning tutor_id into v_tutor;
  if v_tutor is not null then
    perform public.academy_refresh_foundations(v_tutor);
  end if;
end;
$$;
revoke all on function public.academy_practical_record_pass(uuid, text) from public, anon, authenticated, service_role;

-- 7. bells -------------------------------------------------------------------------------------------------------------------------------------------
create or replace function public.academy_practical_waiting_bell(p_submission uuid)
returns void language plpgsql security definer set search_path = public as $$
declare s public.academy_practical_submissions; r uuid; n integer;
begin
  if not public.academy_switch('academy_enabled') or not public.academy_switch('academy_practical_scoring_live') then return; end if;
  select * into s from public.academy_practical_submissions x where x.id = p_submission;
  if s.id is null or not (s.status in ('ready', 'in_review', 'disagreement') or (s.status = 'booked' and s.kind = 'live_scenario' and s.booked_for <= now())) then return; end if;
  select count(*) into n from public.academy_practical_reviews x where x.submission_id = s.id and x.role <> 'appeal';
  -- the same need as the queue: a first review, a second (double scored, or the first did not meet everything), a tie-break after a disagreement
  if not (n = 0
          or (n = 1 and (s.double_scored or exists (select 1 from public.academy_practical_reviews x where x.submission_id = s.id and x.role = 'first' and not x.all_met)))
          or (n = 2 and s.status = 'disagreement')) then return; end if;
  for r in select m from public.academy_live_reviewers() m
            where m <> s.tutor_id
              and not exists (select 1 from public.academy_practical_reviews x where x.submission_id = s.id and x.reviewer_id = m)
              and not exists (select 1 from public.academy_practical_audit a where a.submission_id = s.id and a.actor = m and a.action = 'viewed_scores')
              and public.academy_reviewer_covers_all(m, s.subject_key, s.curriculum, s.grade) loop
    perform public.academy_reviewer_bell(r, 'academy_review_waiting', 'A practical is waiting for your review', 'Open the practical queue in the admin app.');
  end loop;
end;
$$;
revoke all on function public.academy_practical_waiting_bell(uuid) from public, anon, authenticated, service_role;

-- every review is in and a decision is wanted: the same test as admin_academy_practical_to_decide()
create or replace function public.academy_practical_decision_bell(p_submission uuid)
returns void language plpgsql security definer set search_path = public as $$
declare s public.academy_practical_submissions; r uuid; n integer;
begin
  if not public.academy_switch('academy_enabled') or not public.academy_switch('academy_practical_scoring_live') then return; end if;
  select * into s from public.academy_practical_submissions x where x.id = p_submission;
  if s.id is null or s.status <> 'in_review' then return; end if;
  select count(*) into n from public.academy_practical_reviews x where x.submission_id = s.id and x.role <> 'appeal';
  if not ((n = 1 and not s.double_scored and exists (select 1 from public.academy_practical_reviews x where x.submission_id = s.id and x.role = 'first' and x.all_met)) or n >= 2) then return; end if;
  for r in select m from public.academy_live_reviewers() m where m <> s.tutor_id and public.academy_reviewer_covers_all(m, s.subject_key, s.curriculum, s.grade) loop
    perform public.academy_reviewer_bell(r, 'academy_decision_waiting', 'A practical is waiting for a decision', 'Every review is in. Open the practical queue in the admin app.');
  end loop;
end;
$$;
revoke all on function public.academy_practical_decision_bell(uuid) from public, anon, authenticated, service_role;

create or replace function public.academy_practical_submission_bell()
returns trigger language plpgsql security definer set search_path = public as $$
declare r uuid;
begin
  if new.status in ('ready', 'disagreement') and (tg_op = 'INSERT' or old.status is distinct from new.status) then
    perform public.academy_practical_waiting_bell(new.id);
  elsif tg_op = 'UPDATE' and new.status = 'in_review' then
    perform public.academy_practical_decision_bell(new.id);
  elsif tg_op = 'INSERT' and new.status = 'booked' and new.kind = 'live_scenario' and public.academy_switch('academy_enabled') then
    for r in select m from public.academy_live_reviewers() m where m <> new.tutor_id and public.academy_reviewer_covers_all(m, new.subject_key, new.curriculum, new.grade) loop
      perform public.academy_reviewer_bell(r, 'academy_live_booked', 'A live scenario was booked', 'Send the tutor a call link: open the practical queue in the admin app.');
    end loop;
  end if;
  return new;
end;
$$;
revoke all on function public.academy_practical_submission_bell() from public, anon, authenticated;

-- a booked time arriving changes no row, so a small job looks every 15 minutes
create or replace function public.academy_live_scenario_due_bells()
returns integer language plpgsql security definer set search_path = public as $$
declare v_id uuid; n integer := 0;
begin
  for v_id in select s.id from public.academy_practical_submissions s
               where s.kind = 'live_scenario' and s.status = 'booked' and s.booked_for <= now() and s.booked_for > now() - interval '7 days' loop
    perform public.academy_practical_waiting_bell(v_id);
    n := n + 1;
  end loop;
  return n;
end;
$$;
revoke all on function public.academy_live_scenario_due_bells() from public, anon, authenticated, service_role;

-- 8. deletion by the schedule ------------------------------------------------------------------------------------------------------------------------
create or replace function public.academy_recording_retention_job()
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_run uuid := gen_random_uuid();
  v_days integer := coalesce((public.academy_standard_value('recording_retention_days') #>> '{}')::integer, 180);
  v_extra integer := coalesce((public.academy_standard_value('recording_retention_appeal_extra_days') #>> '{}')::integer, 30);
  v_years integer := coalesce((public.academy_standard_value('score_retention_years') #>> '{}')::integer, 3);
  s record;
  a public.academy_practical_appeals;
  v_reason text;
  v_closed boolean;
  v_path text;
  n_queued integer := 0; n_gone integer := 0; n_waiting integer := 0; n_orphans integer := 0; n_records integer := 0;
begin
  -- an attempt still open for a closed account is withdrawn
  update public.academy_practical_submissions x set status = 'withdrawn'
   where x.status in ('booked', 'awaiting_upload', 'ready', 'in_review', 'disagreement')
     and exists (select 1 from public.account_tombstones t where t.profile_id = x.tutor_id);

  for s in select * from public.academy_practical_submissions x where x.upload_path is not null and x.recording_deleted_at is null order by x.created_at limit 500 loop
    if s.recording_delete_queued_at is not null then
      if not exists (select 1 from storage.objects o where o.bucket_id = 'academy-demonstrations' and o.name = s.upload_path) then
        update public.academy_practical_submissions set recording_deleted_at = now() where id = s.id;
        n_gone := n_gone + 1;
      elsif s.recording_delete_queued_at < now() - interval '2 days' then
        perform public.closure_enqueue_files(v_run, s.tutor_id, 'academy-demonstrations', array[s.upload_path]);
        update public.academy_practical_submissions set recording_delete_queued_at = now() where id = s.id;
        n_queued := n_queued + 1;
      end if;
      continue;
    end if;

    select * into a from public.academy_practical_appeals x where x.submission_id = s.id;
    v_closed := exists (select 1 from public.account_tombstones t where t.profile_id = s.tutor_id);
    v_reason := case
      when v_closed then 'account_closed'
      when s.recording_delete_requested_at is not null then 'tutor_request'
      when s.status = 'withdrawn' then 'withdrawn'
      when s.status = 'decided'
           and s.decided_at < now() - make_interval(days => v_days)
           and (a.id is null or a.decided_at is null or a.decided_at < now() - make_interval(days => v_extra))
           and (s.training_consented_at is null or s.training_withdrawn_at is not null) then 'retention'
    end;
    if v_reason is null then continue; end if;
    -- an appeal still open, or an investigation, holds everything; after an investigation closes, 30 more days
    if a.id is not null and a.status <> 'decided' then n_waiting := n_waiting + 1; continue; end if;
    if public.retention_person_blocked(s.tutor_id) then
      update public.academy_practical_submissions set recording_blocked_seen_at = now() where id = s.id;
      n_waiting := n_waiting + 1; continue;
    end if;
    if s.recording_blocked_seen_at is not null and s.recording_blocked_seen_at > now() - make_interval(days => v_extra) then n_waiting := n_waiting + 1; continue; end if;
    perform public.closure_enqueue_files(v_run, s.tutor_id, 'academy-demonstrations', array[s.upload_path]);
    update public.academy_practical_submissions set recording_delete_queued_at = now(), recording_delete_reason = v_reason where id = s.id;
    n_queued := n_queued + 1;
  end loop;

  -- files that never became a submission (a failed or abandoned upload): removed after a day
  for s in select o.name from storage.objects o
            where o.bucket_id = 'academy-demonstrations' and o.created_at < now() - interval '1 day'
              and not exists (select 1 from public.academy_practical_submissions x where x.upload_path = o.name)
              and not exists (select 1 from public.account_closure_tasks t where t.status in ('pending', 'claimed') and t.kind = 'storage_remove'
                               and t.payload ->> 'bucket' = 'academy-demonstrations' and t.payload -> 'paths' ? o.name)
            limit 200 loop
    v_path := s.name;
    if split_part(v_path, '/', 1) !~ '^[0-9a-f-]{36}$' then continue; end if;
    perform public.closure_enqueue_files(v_run, split_part(v_path, '/', 1)::uuid, 'academy-demonstrations', array[v_path]);
    n_orphans := n_orphans + 1;
  end loop;

  -- scores, notes and decisions: 3 years after the account closed
  for s in select x.id, x.tutor_id from public.academy_practical_submissions x
             join public.account_tombstones t on t.profile_id = x.tutor_id
            where t.closed_at < now() - make_interval(years => v_years) and (x.upload_path is null or x.recording_deleted_at is not null)
            limit 500 loop
    if public.retention_person_blocked(s.tutor_id) then n_waiting := n_waiting + 1; continue; end if;
    delete from public.academy_practical_submissions where id = s.id;
    n_records := n_records + 1;
  end loop;

  if n_queued + n_orphans > 0 then
    begin
      perform public.closure_wake_worker();
    exception when others then
      raise notice 'the Worker could not be woken: %', sqlerrm;
    end;
  end if;
  return jsonb_build_object('queued', n_queued, 'confirmed_gone', n_gone, 'waiting', n_waiting, 'orphans', n_orphans, 'records_deleted', n_records);
end;
$$;
revoke all on function public.academy_recording_retention_job() from public, anon, authenticated, service_role;

do $cron$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('academy-recording-retention', '50 3 * * *', 'select public.academy_recording_retention_job();');
    perform cron.schedule('academy-live-scenario-due', '*/15 * * * *', 'select public.academy_live_scenario_due_bells();');
  end if;
end;
$cron$;
