-- Tutorlage Academy, phase 1C: practical scoring (PM line 217 item (b), line 208 item 3). NOT APPLIED. Everything OFF.
-- What this adds:
--   * academy_practical_submissions   one booked or uploaded practical per course completion (a live scenario or a recorded demonstration)
--   * academy_practical_reviews/scores  a review is ONE reviewer's rubric: 0 to 4 over the 11 competencies, an evidence note on each; append-only
--   * academy_practical_decisions     the recorded outcome; ratings of record are never averaged
--   * academy_practical_appeals       one appeal per submission, taken by a reviewer who took no part
--   * academy_practical_audit         who looked at what (a reader of both scores can never score that submission)
--   * four standard values (sample rate, first-N, disagreement gap, appeal window), versioned with the rest of the standard
--   * practical_passed_at is written ONLY by admin_academy_decide_practical and admin_academy_decide_appeal (proof: a source scan in the test)
--   * the switch academy_practical_scoring_live can only be set true when three authorised, benchmark-passed reviewers exist
-- Not touched: prices, levels, ladder F, commission, /teach, Module 7, the safeguarding tables. No AI decides anything: every score and decision is a human's.
-- Rubric anchors (the written examples for 0 to 4) are reviewer-only material and are NOT here; this file holds the structure only.
-- UNDO: drop the trigger academy_practical_scoring_switch_guard, the functions named here, the six academy_practical_* tables and the four standard values.

-- 0. standard values (pilot settings, versioned with the rest of the standard) ---------------------------------------------------------------
insert into public.academy_standard_values (version, key, value, note) values
  (1, 'practical_double_score_pct', '25', 'PROPOSAL: share of practicals (chosen by a fixed rule on the submission id, not by anyone) that two reviewers score blind'),
  (1, 'practical_double_score_first_n', '10', 'PROPOSAL: the first practicals ever are ALL scored blind by two reviewers; any practical whose first score has a competency below the minimum is always scored by a second'),
  (1, 'practical_disagreement_diff', '2', 'PROPOSAL: two scores disagree when a competency differs by this many points or more, or one is at the minimum and the other is not'),
  (1, 'practical_appeal_days', '30', 'PROPOSAL: days after a not-yet decision in which the tutor may appeal')
on conflict do nothing;

-- 1. tables --------------------------------------------------------------------------------------------------------------------------------------
create table if not exists public.academy_practical_submissions (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  completion_id uuid not null references public.academy_course_completions(id) on delete cascade,
  course_code text not null,
  kind text not null check (kind in ('demonstration', 'live_scenario')),
  subject_key text,
  curriculum text,
  grade text,
  status text not null check (status in ('booked', 'awaiting_upload', 'ready', 'in_review', 'disagreement', 'decided', 'withdrawn')),
  double_scored boolean not null default false,       -- fixed when it is booked, by a rule on its id: nobody picks which practicals are double scored
  booked_for timestamptz,
  upload_path text check (upload_path is null or char_length(upload_path) between 5 and 300),
  consent_version text check (consent_version is null or char_length(btrim(consent_version)) between 1 and 40),
  consented_at timestamptz,
  outcome text check (outcome in ('passed', 'not_yet')),
  weak_competencies text[] not null default '{}',
  standard_version integer references public.academy_standard_versions(version),
  created_at timestamptz not null default now(),
  decided_at timestamptz
);
create index if not exists academy_practical_sub_tutor on public.academy_practical_submissions (tutor_id, created_at desc);
create index if not exists academy_practical_sub_status on public.academy_practical_submissions (status);
create index if not exists academy_practical_sub_completion on public.academy_practical_submissions (completion_id);

create table if not exists public.academy_practical_reviews (
  id uuid primary key default gen_random_uuid(),
  submission_id uuid not null references public.academy_practical_submissions(id) on delete cascade,
  reviewer_id uuid not null references public.admin_profiles(id) on delete restrict,
  role text not null check (role in ('first', 'second', 'tiebreak', 'appeal')),
  all_met boolean not null,                            -- every one of the 11 at or above the minimum; never an average
  submitted_at timestamptz not null default now(),
  unique (submission_id, reviewer_id)
);
create index if not exists academy_practical_reviews_reviewer on public.academy_practical_reviews (reviewer_id);

create table if not exists public.academy_practical_scores (
  review_id uuid not null references public.academy_practical_reviews(id) on delete cascade,
  competency text not null check (competency in ('subject_accuracy', 'explanation', 'diagnostic_judgement', 'questioning', 'lesson_design', 'scaffolding',
    'feedback', 'adaptive_teaching', 'assessment_literacy', 'inclusive_communication', 'ethics_safeguarding')),
  rating smallint not null check (rating between 0 and 4),
  note text not null check (char_length(btrim(note)) >= 10),
  primary key (review_id, competency)
);

create table if not exists public.academy_practical_decisions (
  id uuid primary key default gen_random_uuid(),
  submission_id uuid not null references public.academy_practical_submissions(id) on delete cascade,
  outcome text not null check (outcome in ('passed', 'not_yet')),
  basis text not null check (basis in ('single_review', 'two_reviews_agree', 'tiebreak', 'appeal')),
  ratings jsonb not null,                              -- the ratings of record, competency to rating
  weak_competencies text[] not null default '{}',
  decided_by uuid not null references public.admin_profiles(id) on delete restrict,
  note text not null check (char_length(btrim(note)) >= 10),
  standard_version integer references public.academy_standard_versions(version),
  decided_at timestamptz not null default now()
);
create index if not exists academy_practical_decisions_sub on public.academy_practical_decisions (submission_id);
create index if not exists academy_practical_decisions_by on public.academy_practical_decisions (decided_by);

create table if not exists public.academy_practical_appeals (
  id uuid primary key default gen_random_uuid(),
  submission_id uuid not null unique references public.academy_practical_submissions(id) on delete cascade,
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  reason text not null check (char_length(btrim(reason)) between 20 and 2000),
  status text not null default 'open' check (status in ('open', 'claimed', 'decided')),
  reviewer_id uuid references public.admin_profiles(id) on delete restrict,
  outcome text check (outcome in ('upheld', 'dismissed')),
  note text,
  created_at timestamptz not null default now(),
  decided_at timestamptz
);
create index if not exists academy_practical_appeals_tutor on public.academy_practical_appeals (tutor_id);
create index if not exists academy_practical_appeals_reviewer on public.academy_practical_appeals (reviewer_id);

create table if not exists public.academy_practical_audit (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid,
  submission_id uuid not null references public.academy_practical_submissions(id) on delete cascade,
  action text not null check (action in ('booked', 'withdrawn', 'upload_registered', 'viewed_scores', 'scored', 'decided', 'appealed', 'appeal_claimed', 'appeal_decided'))
);
create index if not exists academy_practical_audit_sub on public.academy_practical_audit (submission_id, actor);

-- a recorded review, score or decision is never changed
create or replace function public.academy_practical_no_update()
returns trigger language plpgsql set search_path = public as $$
begin
  raise exception 'append_only' using errcode = '55000';
end;
$$;
revoke all on function public.academy_practical_no_update() from public, anon, authenticated, service_role;
drop trigger if exists academy_practical_reviews_no_update on public.academy_practical_reviews;
create trigger academy_practical_reviews_no_update before update on public.academy_practical_reviews for each row execute function public.academy_practical_no_update();
drop trigger if exists academy_practical_scores_no_update on public.academy_practical_scores;
create trigger academy_practical_scores_no_update before update on public.academy_practical_scores for each row execute function public.academy_practical_no_update();
drop trigger if exists academy_practical_decisions_no_update on public.academy_practical_decisions;
create trigger academy_practical_decisions_no_update before update on public.academy_practical_decisions for each row execute function public.academy_practical_no_update();
drop trigger if exists academy_practical_audit_no_update on public.academy_practical_audit;
create trigger academy_practical_audit_no_update before update on public.academy_practical_audit for each row execute function public.academy_practical_no_update();

alter table public.academy_practical_submissions enable row level security;
alter table public.academy_practical_reviews enable row level security;
alter table public.academy_practical_scores enable row level security;
alter table public.academy_practical_decisions enable row level security;
alter table public.academy_practical_appeals enable row level security;
alter table public.academy_practical_audit enable row level security;
revoke all on public.academy_practical_submissions, public.academy_practical_reviews, public.academy_practical_scores, public.academy_practical_decisions,
  public.academy_practical_appeals, public.academy_practical_audit from public, anon, authenticated, service_role;

-- 2. internal helpers (no browser can call these) ------------------------------------------------------------------------------------------------
create or replace function public.academy_rubric_competencies()
returns text[] language sql immutable set search_path = public as $$
  select array['subject_accuracy', 'explanation', 'diagnostic_judgement', 'questioning', 'lesson_design', 'scaffolding', 'feedback', 'adaptive_teaching',
               'assessment_literacy', 'inclusive_communication', 'ethics_safeguarding']::text[]
$$;
revoke all on function public.academy_rubric_competencies() from public, anon, authenticated, service_role;

create or replace function public.academy_practical_min()
returns integer language sql stable security definer set search_path = public as $$
  select coalesce((public.academy_standard_value('practical_min_rating') #>> '{}')::integer, 3)
$$;
revoke all on function public.academy_practical_min() from public, anon, authenticated, service_role;

-- the caller must be an active admin; authority is NOT competence, the authorisation below is the second key
create or replace function public.academy_practical_admin()
returns uuid language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := auth.uid();
begin
  if v_me is null or not exists (select 1 from public.admin_profiles a where a.id = v_me and a.is_active) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return v_me;
end;
$$;
revoke all on function public.academy_practical_admin() from public, anon, authenticated, service_role;

-- the reviewer screens need an active admin who holds at least one live reviewer authorisation: an administrator without one is refused outright
create or replace function public.academy_practical_reviewer()
returns uuid language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.academy_practical_admin();
begin
  if not exists (select 1 from public.academy_reviewer_authorisations a where a.admin_id = v_me and a.revoked_at is null
                  and a.valid_from <= now() and (a.valid_to is null or a.valid_to > now())) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return v_me;
end;
$$;
revoke all on function public.academy_practical_reviewer() from public, anon, authenticated, service_role;

-- may this admin score ALL eleven competencies of this scope? (academic, pedagogical, or for ethics also a safeguarding reviewer; the super administrator's own included)
create or replace function public.academy_reviewer_covers_all(p_admin uuid, p_subject text, p_curriculum text, p_grade text)
returns boolean language sql stable security definer set search_path = public as $$
  select not exists (
    select 1 from unnest(public.academy_rubric_competencies()) k(c)
     where not (public.academy_reviewer_covers(p_admin, 'academic', p_subject, p_curriculum, p_grade, k.c)
             or public.academy_reviewer_covers(p_admin, 'pedagogical', p_subject, p_curriculum, p_grade, k.c)
             or (k.c = 'ethics_safeguarding' and public.academy_reviewer_covers(p_admin, 'safeguarding', p_subject, p_curriculum, p_grade, k.c))));
$$;
revoke all on function public.academy_reviewer_covers_all(uuid, text, text, text) from public, anon, authenticated, service_role;

-- which practicals are double scored: a fixed rule on the id, never a person's choice
create or replace function public.academy_practical_sampled(p_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select (select count(*) from public.academy_practical_submissions) <= coalesce((public.academy_standard_value('practical_double_score_first_n') #>> '{}')::integer, 10)
      or (abs(hashtext(p_id::text)::bigint) % 100) < coalesce((public.academy_standard_value('practical_double_score_pct') #>> '{}')::integer, 25)
$$;
revoke all on function public.academy_practical_sampled(uuid) from public, anon, authenticated, service_role;

create or replace function public.academy_practical_agree(p_a uuid, p_b uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select not exists (
    select 1 from public.academy_practical_scores a join public.academy_practical_scores b on b.competency = a.competency
     where a.review_id = p_a and b.review_id = p_b
       and (abs(a.rating - b.rating) >= coalesce((public.academy_standard_value('practical_disagreement_diff') #>> '{}')::integer, 2)
            or ((a.rating >= public.academy_practical_min()) <> (b.rating >= public.academy_practical_min()))));
$$;
revoke all on function public.academy_practical_agree(uuid, uuid) from public, anon, authenticated, service_role;

create or replace function public.academy_practical_ratings(p_review uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_object_agg(s.competency, s.rating), '{}'::jsonb) from public.academy_practical_scores s where s.review_id = p_review
$$;
revoke all on function public.academy_practical_ratings(uuid) from public, anon, authenticated, service_role;

create or replace function public.academy_practical_audit_add(p_actor uuid, p_submission uuid, p_action text)
returns void language sql security definer set search_path = public as $$
  insert into public.academy_practical_audit (actor, submission_id, action) values (p_actor, p_submission, p_action)
$$;
revoke all on function public.academy_practical_audit_add(uuid, uuid, text) from public, anon, authenticated, service_role;

-- the single place practical_passed_at is written: used by the two decision functions below and nowhere else
create or replace function public.academy_practical_record_pass(p_completion uuid, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare v_tutor uuid;
begin
  update public.academy_course_completions set practical_passed_at = coalesce(practical_passed_at, now()), practical_note = p_note
   where id = p_completion returning tutor_id into v_tutor;
  if v_tutor is not null then
    perform public.academy_refresh_foundations(v_tutor);
  end if;
end;
$$;
revoke all on function public.academy_practical_record_pass(uuid, text) from public, anon, authenticated, service_role;

-- 3. the switch: scoring cannot go live without three authorised, benchmark-passed reviewers (blind double scoring and an appeal need three people) -----
create or replace function public.academy_practical_scoring_readiness()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_missing text[] := '{}'; v_n integer;
begin
  select count(distinct a.admin_id) into v_n from public.academy_reviewer_authorisations a
   where a.revoked_at is null and a.benchmark_passed_at is not null and a.valid_from <= now() and (a.valid_to is null or a.valid_to > now())
     and a.reviewer_type in ('academic', 'pedagogical');
  if v_n < 3 then v_missing := v_missing || ('fewer than three authorised, benchmark-passed reviewers (' || v_n || ')')::text; end if;
  return jsonb_build_object('ready', cardinality(v_missing) = 0, 'missing', to_jsonb(v_missing));
end;
$$;
revoke all on function public.academy_practical_scoring_readiness() from public, anon, authenticated, service_role;
grant execute on function public.academy_practical_scoring_readiness() to service_role;

create or replace function public.academy_practical_scoring_switch_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.setting_key = 'academy_practical_scoring_live' and coalesce((new.setting_value #>> '{}')::boolean, false)
     and not coalesce((public.academy_practical_scoring_readiness() ->> 'ready')::boolean, false) then
    raise exception 'academy_practical_scoring_not_ready: %', public.academy_practical_scoring_readiness() ->> 'missing' using errcode = '55000';
  end if;
  return new;
end;
$$;
revoke all on function public.academy_practical_scoring_switch_guard() from public, anon, authenticated;
drop trigger if exists academy_practical_scoring_switch_guard on public.system_settings;
create trigger academy_practical_scoring_switch_guard before insert or update on public.system_settings
  for each row execute function public.academy_practical_scoring_switch_guard();

-- 4. the tutor's side -----------------------------------------------------------------------------------------------------------------------------
-- book a practical against a completed course: a live scenario (a date) or a recorded demonstration (the upload comes after, and only once both approvals are in)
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
  if exists (select 1 from public.academy_practical_submissions s where s.completion_id = v_comp.id and s.status not in ('decided', 'withdrawn')) then
    raise exception 'practical_already_open' using errcode = '55000';
  end if;
  if (select count(*) from public.academy_practical_submissions s where s.tutor_id = v_me and s.created_at > now() - interval '7 days') >= v_max then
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

-- the recorded demonstration is registered (the file itself goes to private storage through the server, which is a separate release)
create or replace function public.register_my_academy_demonstration(p_submission uuid, p_path text, p_consent_version text)
returns void language plpgsql security definer set search_path = public as $$
declare v_me uuid := public.academy_caller_tutor(); s public.academy_practical_submissions;
begin
  if not public.academy_switch('academy_enabled') then raise exception 'academy_not_available' using errcode = '55000'; end if;
  if not (public.academy_switch('academy_consent_text_approved') and public.academy_switch('academy_retention_schedule_approved')) then
    raise exception 'upload_not_open' using errcode = '55000';
  end if;
  select * into s from public.academy_practical_submissions x where x.id = p_submission and x.tutor_id = v_me for update;
  if s.id is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if s.kind <> 'demonstration' or s.status <> 'awaiting_upload' then raise exception 'not_awaiting_upload' using errcode = '55000'; end if;
  if p_path is null or p_path !~ ('^' || v_me::text || '/[A-Za-z0-9._-]{1,120}$') then raise exception 'bad_path' using errcode = '22023'; end if;
  if p_consent_version is null or char_length(btrim(p_consent_version)) not between 1 and 40 then raise exception 'consent_needed' using errcode = '22023'; end if;
  update public.academy_practical_submissions set status = 'ready', upload_path = p_path, consent_version = btrim(p_consent_version), consented_at = now() where id = s.id;
  perform public.academy_practical_audit_add(v_me, s.id, 'upload_registered');
end;
$$;
revoke all on function public.register_my_academy_demonstration(uuid, text, text) from public, anon;
grant execute on function public.register_my_academy_demonstration(uuid, text, text) to authenticated;

create or replace function public.cancel_my_academy_practical(p_submission uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_me uuid := public.academy_caller_tutor();
begin
  update public.academy_practical_submissions set status = 'withdrawn'
   where id = p_submission and tutor_id = v_me and status in ('booked', 'awaiting_upload');
  if not found then raise exception 'cannot_withdraw' using errcode = '55000'; end if;
  perform public.academy_practical_audit_add(v_me, p_submission, 'withdrawn');
end;
$$;
revoke all on function public.cancel_my_academy_practical(uuid) from public, anon;
grant execute on function public.cancel_my_academy_practical(uuid) to authenticated;

-- an appeal of a not-yet decision, inside the window, once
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
  if p_reason is null or char_length(btrim(p_reason)) not between 20 and 2000 then raise exception 'reason_needed' using errcode = '22023'; end if;
  insert into public.academy_practical_appeals (submission_id, tutor_id, reason) values (s.id, v_me, btrim(p_reason)) returning id into v_id;
  perform public.academy_practical_audit_add(v_me, s.id, 'appealed');
  return v_id;
end;
$$;
revoke all on function public.appeal_my_academy_practical(uuid, text) from public, anon;
grant execute on function public.appeal_my_academy_practical(uuid, text) to authenticated;

-- the tutor sees status, outcome, the competencies to work on and the appeal; never a reviewer's name, note or the other reviewer's scores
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
      'can_appeal', (s.status = 'decided' and s.outcome = 'not_yet' and s.decided_at >= now() - make_interval(days => v_days)
                     and not exists (select 1 from public.academy_practical_appeals a where a.submission_id = s.id)),
      'appeal', (select jsonb_build_object('status', a.status, 'outcome', a.outcome) from public.academy_practical_appeals a where a.submission_id = s.id))
    order by s.created_at desc) from public.academy_practical_submissions s where s.tutor_id = v_me), '[]'::jsonb);
end;
$$;
revoke all on function public.my_academy_practicals() from public, anon;
grant execute on function public.my_academy_practicals() to authenticated;

-- 5. the reviewer's side --------------------------------------------------------------------------------------------------------------------------
-- the caller's own queue: only what they are authorised for, only what they have not scored or looked at; no tutor identity
create or replace function public.admin_academy_practical_queue()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.academy_practical_reviewer();
begin
  if not public.academy_switch('academy_practical_scoring_live') then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', q.id, 'kind', q.kind, 'course_code', q.course_code, 'subject_key', q.subject_key, 'curriculum', q.curriculum, 'grade', q.grade,
                                        'booked_for', q.booked_for, 'role', q.role) order by q.created_at)
      from (
        select s.*, case n.c when 0 then 'first' when 1 then 'second' else 'tiebreak' end as role
          from public.academy_practical_submissions s
          cross join lateral (select count(*) as c from public.academy_practical_reviews r where r.submission_id = s.id and r.role <> 'appeal') n
         where s.tutor_id <> v_me
           and (s.status in ('ready', 'in_review', 'disagreement') or (s.status = 'booked' and s.kind = 'live_scenario' and s.booked_for <= now()))
           and (n.c = 0
                or (n.c = 1 and (s.double_scored or exists (select 1 from public.academy_practical_reviews r where r.submission_id = s.id and r.role = 'first' and not r.all_met)))
                or (n.c = 2 and s.status = 'disagreement'))
           and not exists (select 1 from public.academy_practical_reviews r where r.submission_id = s.id and r.reviewer_id = v_me)
           and not exists (select 1 from public.academy_practical_audit a where a.submission_id = s.id and a.actor = v_me and a.action = 'viewed_scores')
           and public.academy_reviewer_covers_all(v_me, s.subject_key, s.curriculum, s.grade)
      ) q), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_academy_practical_queue() from public, anon;
grant execute on function public.admin_academy_practical_queue() to authenticated;

-- the practicals that have every review they need and wait for a decision by an authorised reviewer (it shows no scores: the outcome comes from the rule)
create or replace function public.admin_academy_practical_to_decide()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.academy_practical_reviewer();
begin
  if not public.academy_switch('academy_practical_scoring_live') then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', q.id, 'kind', q.kind, 'course_code', q.course_code, 'subject_key', q.subject_key, 'curriculum', q.curriculum, 'grade', q.grade,
                                        'reviews', q.n) order by q.created_at)
      from (
        select s.id, s.kind, s.course_code, s.subject_key, s.curriculum, s.grade, s.created_at, n.c as n
          from public.academy_practical_submissions s
          cross join lateral (select count(*) as c from public.academy_practical_reviews r where r.submission_id = s.id and r.role <> 'appeal') n
         where s.tutor_id <> v_me and s.status = 'in_review'
           and ((n.c = 1 and not s.double_scored and exists (select 1 from public.academy_practical_reviews r where r.submission_id = s.id and r.role = 'first' and r.all_met)) or n.c >= 2)
           and public.academy_reviewer_covers_all(v_me, s.subject_key, s.curriculum, s.grade)
      ) q), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_academy_practical_to_decide() from public, anon;
grant execute on function public.admin_academy_practical_to_decide() to authenticated;

-- one review: eleven ratings 0 to 4, each with an evidence note. The answer says only which role the review took: it never says what anyone else scored.
create or replace function public.admin_academy_submit_practical_scores(p_submission uuid, p_ratings jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_practical_reviewer();
  s public.academy_practical_submissions;
  ap public.academy_practical_appeals;
  v_role text;
  v_n integer;
  v_first public.academy_practical_reviews;
  v_rev uuid;
  v_min integer := public.academy_practical_min();
  e jsonb;
  v_seen text[] := '{}';
  v_all boolean := true;
  v_rating integer;
begin
  if not public.academy_switch('academy_practical_scoring_live') then raise exception 'scoring_not_live' using errcode = '55000'; end if;
  select * into s from public.academy_practical_submissions x where x.id = p_submission for update;
  if s.id is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if s.tutor_id = v_me then raise exception 'conflict_of_interest' using errcode = '42501'; end if;
  if not public.academy_reviewer_covers_all(v_me, s.subject_key, s.curriculum, s.grade) then raise exception 'outside_authorisation' using errcode = '42501'; end if;
  if exists (select 1 from public.academy_practical_reviews r where r.submission_id = s.id and r.reviewer_id = v_me) then raise exception 'already_scored' using errcode = '55000'; end if;
  if exists (select 1 from public.academy_practical_audit a where a.submission_id = s.id and a.actor = v_me and a.action = 'viewed_scores') then raise exception 'saw_scores' using errcode = '55000'; end if;

  select * into ap from public.academy_practical_appeals a where a.submission_id = s.id and a.reviewer_id = v_me and a.status = 'claimed';
  if ap.id is not null then
    v_role := 'appeal';
  else
    if not (s.status in ('ready', 'in_review', 'disagreement') or (s.status = 'booked' and s.kind = 'live_scenario' and s.booked_for <= now())) then
      raise exception 'not_reviewable' using errcode = '55000';
    end if;
    select count(*) into v_n from public.academy_practical_reviews r where r.submission_id = s.id and r.role <> 'appeal';
    select * into v_first from public.academy_practical_reviews r where r.submission_id = s.id and r.role = 'first';
    if v_n = 0 then v_role := 'first';
    elsif v_n = 1 then
      if not (s.double_scored or not v_first.all_met) then raise exception 'second_review_not_needed' using errcode = '55000'; end if;
      v_role := 'second';
    elsif v_n = 2 then
      if s.status <> 'disagreement' then raise exception 'second_review_not_needed' using errcode = '55000'; end if;
      v_role := 'tiebreak';
    else
      raise exception 'review_complete' using errcode = '55000';
    end if;
  end if;

  -- the eleven ratings: exactly one per competency, whole numbers 0 to 4, an evidence note on each
  if p_ratings is null or jsonb_typeof(p_ratings) <> 'array' or jsonb_array_length(p_ratings) <> 11 then raise exception 'need_eleven_ratings' using errcode = '22023'; end if;
  for e in select x from jsonb_array_elements(p_ratings) x loop
    if jsonb_typeof(e) <> 'object' or not (e ->> 'competency' = any (public.academy_rubric_competencies())) or e ->> 'competency' = any (v_seen) then
      raise exception 'bad_competency' using errcode = '22023';
    end if;
    v_seen := v_seen || (e ->> 'competency');
    if jsonb_typeof(e -> 'rating') <> 'number' or (e ->> 'rating') !~ '^[0-4]$' then raise exception 'rating_must_be_0_to_4' using errcode = '22023'; end if;
    if jsonb_typeof(e -> 'note') <> 'string' or char_length(btrim(e ->> 'note')) < 10 then raise exception 'evidence_note_needed' using errcode = '22023'; end if;
    if (e ->> 'rating')::integer < v_min then v_all := false; end if;
  end loop;

  insert into public.academy_practical_reviews (submission_id, reviewer_id, role, all_met) values (s.id, v_me, v_role, v_all) returning id into v_rev;
  insert into public.academy_practical_scores (review_id, competency, rating, note)
  select v_rev, x ->> 'competency', (x ->> 'rating')::smallint, btrim(x ->> 'note') from jsonb_array_elements(p_ratings) x;

  if v_role = 'first' then
    update public.academy_practical_submissions set status = 'in_review' where id = s.id;
  elsif v_role = 'second' then
    update public.academy_practical_submissions set status = case when public.academy_practical_agree(v_first.id, v_rev) then 'in_review' else 'disagreement' end where id = s.id;
  elsif v_role = 'tiebreak' then
    update public.academy_practical_submissions set status = 'in_review' where id = s.id;
  end if;
  perform public.academy_practical_audit_add(v_me, s.id, 'scored');
  return jsonb_build_object('role', v_role);
end;
$$;
revoke all on function public.admin_academy_submit_practical_scores(uuid, jsonb) from public, anon;
grant execute on function public.admin_academy_submit_practical_scores(uuid, jsonb) to authenticated;

-- the decision, worked out from the humans' scores by the standard's rule; the outcome is never an average, never a machine's
create or replace function public.admin_academy_decide_practical(p_submission uuid, p_note text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_practical_reviewer();
  s public.academy_practical_submissions;
  v_min integer := public.academy_practical_min();
  v_reviews public.academy_practical_reviews[];
  v_n integer;
  v_basis text;
  v_ratings jsonb;
  v_weak text[];
  v_outcome text;
begin
  if not public.academy_switch('academy_practical_scoring_live') then raise exception 'scoring_not_live' using errcode = '55000'; end if;
  if p_note is null or char_length(btrim(p_note)) < 10 then raise exception 'note_needed' using errcode = '22023'; end if;
  select * into s from public.academy_practical_submissions x where x.id = p_submission for update;
  if s.id is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if s.tutor_id = v_me then raise exception 'conflict_of_interest' using errcode = '42501'; end if;
  if not public.academy_reviewer_covers_all(v_me, s.subject_key, s.curriculum, s.grade) then raise exception 'outside_authorisation' using errcode = '42501'; end if;
  if s.status not in ('in_review', 'disagreement') then raise exception 'not_ready_to_decide' using errcode = '55000'; end if;
  select array_agg(r order by r.submitted_at) into v_reviews from public.academy_practical_reviews r where r.submission_id = s.id and r.role <> 'appeal';
  v_n := coalesce(cardinality(v_reviews), 0);
  if v_n = 1 then
    if s.double_scored or not v_reviews[1].all_met then raise exception 'second_review_needed' using errcode = '55000'; end if;
    v_basis := 'single_review';
    v_ratings := public.academy_practical_ratings(v_reviews[1].id);
  elsif v_n = 2 then
    if not public.academy_practical_agree(v_reviews[1].id, v_reviews[2].id) then raise exception 'disagreement_open' using errcode = '55000'; end if;
    v_basis := 'two_reviews_agree';
    -- the lower of the two for each competency: a pass needs both reviewers' agreement on the competency, nothing is averaged
    select jsonb_object_agg(a.competency, least(a.rating, b.rating)) into v_ratings
      from public.academy_practical_scores a join public.academy_practical_scores b on b.competency = a.competency
     where a.review_id = v_reviews[1].id and b.review_id = v_reviews[2].id;
  elsif v_n = 3 then
    v_basis := 'tiebreak';
    v_ratings := public.academy_practical_ratings(v_reviews[3].id);
  else
    raise exception 'not_ready_to_decide' using errcode = '55000';
  end if;
  select coalesce(array_agg(k order by k), '{}') into v_weak from jsonb_each_text(v_ratings) t(k, val) where val::integer < v_min;
  v_outcome := case when cardinality(v_weak) = 0 then 'passed' else 'not_yet' end;

  insert into public.academy_practical_decisions (submission_id, outcome, basis, ratings, weak_competencies, decided_by, note, standard_version)
  values (s.id, v_outcome, v_basis, v_ratings, v_weak, v_me, btrim(p_note), public.academy_standard_version());
  update public.academy_practical_submissions set status = 'decided', outcome = v_outcome, weak_competencies = v_weak, decided_at = now() where id = s.id;
  if v_outcome = 'passed' then
    perform public.academy_practical_record_pass(s.completion_id, 'practical scored by authorised reviewers, ' || v_basis);
    perform public.academy_log(s.tutor_id, 'assessment_passed', s.course_code);
  else
    perform public.academy_log(s.tutor_id, 'assessment_failed', s.course_code);
  end if;
  perform public.academy_practical_audit_add(v_me, s.id, 'decided');
  return jsonb_build_object('outcome', v_outcome, 'basis', v_basis, 'weak_competencies', to_jsonb(v_weak));
end;
$$;
revoke all on function public.admin_academy_decide_practical(uuid, text) from public, anon;
grant execute on function public.admin_academy_decide_practical(uuid, text) to authenticated;

-- 6. oversight: the disagreement queue and an overview. Whoever opens a disagreement here can never score that submission. -----------------------
create or replace function public.admin_academy_practical_disagreements()
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me uuid := public.academy_practical_admin(); v_out jsonb;
begin
  if not public.admin_role_in(array['super_admin']) then raise exception 'not allowed' using errcode = '42501'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'course_code', s.course_code, 'subject_key', s.subject_key, 'curriculum', s.curriculum, 'grade', s.grade,
           'reviews', (select jsonb_agg(jsonb_build_object('role', r.role, 'reviewer_id', r.reviewer_id, 'ratings', public.academy_practical_ratings(r.id)) order by r.submitted_at)
                         from public.academy_practical_reviews r where r.submission_id = s.id and r.role <> 'appeal')) order by s.created_at), '[]'::jsonb)
    into v_out from public.academy_practical_submissions s where s.status = 'disagreement';
  insert into public.academy_practical_audit (actor, submission_id, action)
  select v_me, s.id, 'viewed_scores' from public.academy_practical_submissions s where s.status = 'disagreement';
  return v_out;
end;
$$;
revoke all on function public.admin_academy_practical_disagreements() from public, anon;
grant execute on function public.admin_academy_practical_disagreements() to authenticated;

create or replace function public.admin_academy_practical_overview()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.admin_role_in(array['super_admin', 'verification_officer']) then raise exception 'not allowed' using errcode = '42501'; end if;
  return jsonb_build_object(
    'scoring_live', public.academy_switch('academy_practical_scoring_live'),
    'readiness', public.academy_practical_scoring_readiness(),
    'by_status', coalesce((select jsonb_object_agg(x.status, x.n) from (select s.status, count(*) as n from public.academy_practical_submissions s group by s.status) x), '{}'::jsonb),
    'double_scored', (select count(*) from public.academy_practical_submissions s where s.double_scored),
    'disagreements_open', (select count(*) from public.academy_practical_submissions s where s.status = 'disagreement'),
    'appeals_open', (select count(*) from public.academy_practical_appeals a where a.status in ('open', 'claimed')),
    'upload_open', public.academy_switch('academy_consent_text_approved') and public.academy_switch('academy_retention_schedule_approved'));
end;
$$;
revoke all on function public.admin_academy_practical_overview() from public, anon;
grant execute on function public.admin_academy_practical_overview() to authenticated;

-- 7. appeals: a reviewer who took no part claims it, scores it as a fresh review, and decides it ----------------------------------------------------
create or replace function public.admin_academy_appeal_queue()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.academy_practical_reviewer();
begin
  if not public.academy_switch('academy_practical_scoring_live') then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('appeal_id', a.id, 'submission_id', s.id, 'course_code', s.course_code, 'kind', s.kind, 'subject_key', s.subject_key, 'curriculum', s.curriculum,
                                        'grade', s.grade, 'reason', a.reason, 'status', a.status,
                                        'scored', exists (select 1 from public.academy_practical_reviews r where r.submission_id = s.id and r.reviewer_id = v_me and r.role = 'appeal')) order by a.created_at)
      from public.academy_practical_appeals a join public.academy_practical_submissions s on s.id = a.submission_id
     where s.tutor_id <> v_me
       and ((a.status = 'claimed' and a.reviewer_id = v_me)
            or (a.status = 'open'
                and not exists (select 1 from public.academy_practical_reviews r where r.submission_id = s.id and r.reviewer_id = v_me)
                and not exists (select 1 from public.academy_practical_decisions d where d.submission_id = s.id and d.decided_by = v_me)
                and not exists (select 1 from public.academy_practical_audit u where u.submission_id = s.id and u.actor = v_me and u.action = 'viewed_scores')
                and public.academy_reviewer_covers_all(v_me, s.subject_key, s.curriculum, s.grade)))), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_academy_appeal_queue() from public, anon;
grant execute on function public.admin_academy_appeal_queue() to authenticated;

create or replace function public.admin_academy_claim_appeal(p_appeal uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_me uuid := public.academy_practical_reviewer(); a public.academy_practical_appeals; s public.academy_practical_submissions;
begin
  if not public.academy_switch('academy_practical_scoring_live') then raise exception 'scoring_not_live' using errcode = '55000'; end if;
  select * into a from public.academy_practical_appeals x where x.id = p_appeal for update;
  if a.id is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if a.status <> 'open' then raise exception 'appeal_not_open' using errcode = '55000'; end if;
  select * into s from public.academy_practical_submissions x where x.id = a.submission_id;
  if s.tutor_id = v_me then raise exception 'conflict_of_interest' using errcode = '42501'; end if;
  if exists (select 1 from public.academy_practical_reviews r where r.submission_id = s.id and r.reviewer_id = v_me)
     or exists (select 1 from public.academy_practical_decisions d where d.submission_id = s.id and d.decided_by = v_me)
     or exists (select 1 from public.academy_practical_audit u where u.submission_id = s.id and u.actor = v_me and u.action = 'viewed_scores') then
    raise exception 'took_part' using errcode = '55000';
  end if;
  if not public.academy_reviewer_covers_all(v_me, s.subject_key, s.curriculum, s.grade) then raise exception 'outside_authorisation' using errcode = '42501'; end if;
  update public.academy_practical_appeals set status = 'claimed', reviewer_id = v_me where id = a.id;
  perform public.academy_practical_audit_add(v_me, s.id, 'appeal_claimed');
end;
$$;
revoke all on function public.admin_academy_claim_appeal(uuid) from public, anon;
grant execute on function public.admin_academy_claim_appeal(uuid) to authenticated;

create or replace function public.admin_academy_decide_appeal(p_appeal uuid, p_note text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_practical_reviewer();
  a public.academy_practical_appeals;
  s public.academy_practical_submissions;
  v_rev public.academy_practical_reviews;
  v_min integer := public.academy_practical_min();
  v_ratings jsonb;
  v_weak text[];
  v_upheld boolean;
begin
  if not public.academy_switch('academy_practical_scoring_live') then raise exception 'scoring_not_live' using errcode = '55000'; end if;
  if p_note is null or char_length(btrim(p_note)) < 10 then raise exception 'note_needed' using errcode = '22023'; end if;
  select * into a from public.academy_practical_appeals x where x.id = p_appeal for update;
  if a.id is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if a.status <> 'claimed' or a.reviewer_id is distinct from v_me then raise exception 'not_your_appeal' using errcode = '42501'; end if;
  select * into s from public.academy_practical_submissions x where x.id = a.submission_id for update;
  select * into v_rev from public.academy_practical_reviews r where r.submission_id = s.id and r.reviewer_id = v_me and r.role = 'appeal';
  if v_rev.id is null then raise exception 'score_first' using errcode = '55000'; end if;
  v_ratings := public.academy_practical_ratings(v_rev.id);
  select coalesce(array_agg(k order by k), '{}') into v_weak from jsonb_each_text(v_ratings) t(k, val) where val::integer < v_min;
  v_upheld := cardinality(v_weak) = 0;
  insert into public.academy_practical_decisions (submission_id, outcome, basis, ratings, weak_competencies, decided_by, note, standard_version)
  values (s.id, case when v_upheld then 'passed' else 'not_yet' end, 'appeal', v_ratings, v_weak, v_me, btrim(p_note), public.academy_standard_version());
  update public.academy_practical_appeals set status = 'decided', outcome = case when v_upheld then 'upheld' else 'dismissed' end, note = btrim(p_note), decided_at = now() where id = a.id;
  if v_upheld then
    update public.academy_practical_submissions set outcome = 'passed', weak_competencies = '{}', decided_at = now() where id = s.id;
    perform public.academy_practical_record_pass(s.completion_id, 'practical passed on appeal by a reviewer who took no part');
    perform public.academy_log(s.tutor_id, 'assessment_passed', s.course_code);
  end if;
  perform public.academy_practical_audit_add(v_me, s.id, 'appeal_decided');
  return jsonb_build_object('outcome', case when v_upheld then 'upheld' else 'dismissed' end);
end;
$$;
revoke all on function public.admin_academy_decide_appeal(uuid, text) from public, anon;
grant execute on function public.admin_academy_decide_appeal(uuid, text) to authenticated;
