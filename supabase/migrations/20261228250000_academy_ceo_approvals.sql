-- ACADEMY D30 (PM line 220, 19 Dec 2026): the CEO's recorded decisions of 2026-12-19, "approved by the CEO". EVERYTHING STAYS OFF: academy_enabled is not touched and stays false, so nothing below
-- changes what any tutor, learner, reviewer or booking sees or does until the CEO turns the Academy on.
--   1. academy_consent_texts (NEW, versioned): the approved consent text A (required, the recorded demonstration) and B (optional, reviewer training) as VERSION 1, status 'active'.
--      Text A carries the CEO's one change: the "live-scenario route" sentence is replaced by "The recorded demonstration is a required part of the assessment.", and that sentence is also
--      stored as booking_notice, to be shown on the practical-booking screen BEFORE the tutor starts. A second change (PM line 221): the contact
--      placeholder is the site's address, support@tutorlage.com. Text C (a learner or guardian agreeing that a real lesson is observed) is NOT approved and NOT built.
--   2. The retention schedule as the active version of the standard values (version 1; periods UNCHANGED): 180 days after the final decision, +30 days when an appeal or investigation is open,
--      3 years for scores and decisions, a 5-minute viewing link. recording_retention_days loses its "PROPOSAL" note; three keys are added to version 1 (no existing value changes).
--   3. The two approval switches recorded TRUE: academy_consent_text_approved, academy_retention_schedule_approved (they only open the practical upload/booking functions, which themselves
--      need academy_enabled; they also count toward academy_gate_readiness()).
--   4. The Tier 4 rule (course AT-08 passed + teaching stage Established) made the ACTIVE rule in academy_progression_policies, audit trail "activated 2026-12-19 by the PM on the CEO's
--      instruction". academy_tier4_gate_on stays OFF and its readiness guard is unchanged. Because the migration has no signed-in person, an active rule may now carry an approval note
--      instead of an approving profile (the table check is widened by that one alternative; every rule approved on the screen still records the approving administrator).
--   5. academy_recorded_decisions (NEW): one plain row per decision above, with the date and "approved by the CEO", so the CEO can read what was decided without finding a switch.
--   6. my_academy_consent_texts() (NEW, callable): hands the practical-booking / upload screens the approved wording and version (not available while academy_enabled is off).
--      register_my_academy_demonstration() now accepts only the active text's version ('v1'); any other version string is refused as consent_needed.
-- NOT built: the upload route and bucket, playback, the learner/guardian consent request (text C). NOT changed: reviewer authorisation, the three-reviewer guard, every other switch.
-- UNDO: set the two settings back to false; update academy_progression_policies set status = 'proposed' ... where target_tier = 4 and version = 1 (and clear approval_note);
--       re-create register_my_academy_demonstration from 20261228180000; drop function my_academy_consent_texts; drop tables academy_consent_texts and academy_recorded_decisions.

-- 1. the consent texts, versioned -----------------------------------------------------------------------------------------------------------------
create table if not exists public.academy_consent_texts (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('demonstration', 'reviewer_training')),
  version integer not null check (version > 0),
  heading text not null,
  short_text text not null,
  tick_text text not null,
  details jsonb not null default '[]'::jsonb check (jsonb_typeof(details) = 'array'),
  booking_notice text,
  required boolean not null,
  status text not null default 'active' check (status in ('active', 'retired')),
  approved_on date not null,
  approved_by_label text not null,
  approval_note text,
  created_at timestamptz not null default now(),
  unique (kind, version)
);
create unique index if not exists academy_consent_one_active on public.academy_consent_texts (kind) where status = 'active';
alter table public.academy_consent_texts enable row level security;
revoke all on public.academy_consent_texts from public, anon, authenticated, service_role;

insert into public.academy_consent_texts (kind, version, heading, short_text, tick_text, details, booking_notice, required, approved_on, approved_by_label, approval_note)
select 'demonstration', 1, 'Record your teaching demonstration',
  'You will record a few minutes of you teaching, as if to a learner. Only the reviewers who score it can watch it. You can ask us to delete it at any time.',
  'I agree that Tutorlage may record and keep my teaching demonstration for scoring, as explained below.',
  jsonb_build_array(
    jsonb_build_object('title', 'What we record', 'text', 'Your voice, your screen or whiteboard, and your face only if you choose to show it. You choose what is in the frame. Do not show a real learner or share any real learner''s name, school or details. Use the practice learner we give you.'),
    jsonb_build_object('title', 'Why', 'text', 'So authorised reviewers can score your teaching against the published rubric (0 to 4 on each competency), and so a second reviewer or an appeal can look at the same thing.'),
    jsonb_build_object('title', 'Who can watch', 'text', 'Only reviewers who are authorised for your subject and level and who are scoring or reviewing your result, and the super administrator. Nobody else. The video is stored privately; each viewing link works for 5 minutes, and every viewing is logged with who and when. You can ask to see the log of who watched yours.'),
    jsonb_build_object('title', 'How long we keep it', 'text', 'The video is deleted 180 days after the final decision on your result. If you have an appeal or an investigation open, deletion waits until it closes, plus 30 days. After deletion we keep your scores, the reviewers'' evidence notes and the decision, because they are the record of the decision; they are kept while your account exists and for 3 years after it closes.'),
    jsonb_build_object('title', 'Delete it sooner', 'text', 'Ask us from the Academy page at any time and we delete the video, unless an appeal or investigation is open. Deleting it does not change your result or reopen the decision.'),
    jsonb_build_object('title', 'Withdrawing your consent', 'text', 'You can withdraw at any time. Withdrawal stops any new recording. If a decision depends on a video that is deleted, the decision stays on the record, and you can take a new practical when you are ready.'),
    jsonb_build_object('title', 'What it is NOT', 'text', 'This recording is not shown to learners or parents, is not used in marketing, is not used to train any AI system, and is not shared with another company.'),
    jsonb_build_object('title', 'AI', 'text', 'An AI tool may give you practice feedback on a practice recording. It never scores your demonstration for the decision and never decides your result.'),
    jsonb_build_object('title', 'Passing or failing', 'text', 'Your result is decided by your scores under the published standard. The recorded demonstration is a required part of the assessment.'),
    jsonb_build_object('title', 'Your rights', 'text', 'You may ask to see, correct or delete the personal information we hold about you. Contact: support@tutorlage.com. The Privacy Policy explains the rest.')),
  'The recorded demonstration is a required part of the assessment.',
  true, date '2026-12-19', 'the CEO',
  'Approved by the CEO in chat on 2026-12-19, as written in the PM log file "2026-12-18 Academy recording consent text - draft for the CEO", with two changes: the live-scenario route sentence replaced by the required-demonstration sentence (shown on the practical-booking screen before the tutor starts), and the contact placeholder replaced by support@tutorlage.com (PM line 221).'
 where not exists (select 1 from public.academy_consent_texts t where t.kind = 'demonstration');

insert into public.academy_consent_texts (kind, version, heading, short_text, tick_text, details, booking_notice, required, approved_on, approved_by_label, approval_note)
select 'reviewer_training', 1, 'Help us train our reviewers (optional)',
  'Optional. May we use your demonstration, with your name removed, to help train and check our reviewers? Saying no changes nothing about your result.',
  'Yes, you may keep my demonstration for reviewer training for as long as it is useful, and I know I can withdraw.',
  jsonb_build_array(
    jsonb_build_object('title', 'More', 'text', 'Your name and details are removed from anything shown. Only reviewers in training and calibration see it. If you withdraw, we remove it within 30 days; ratings already agreed, with no name on them, may stay. This tick is never required and is never pre-ticked.')),
  null, false, date '2026-12-19', 'the CEO',
  'Approved by the CEO in chat on 2026-12-19, as written in the PM log file "2026-12-18 Academy recording consent text - draft for the CEO". Optional, a separate tick, never pre-ticked.'
 where not exists (select 1 from public.academy_consent_texts t where t.kind = 'reviewer_training');

-- 2. the retention schedule, as the active version of the standard values (version 1, periods unchanged) ----------------------------------------------
insert into public.academy_standard_values (version, key, value, note) values
  (1, 'recording_retention_appeal_extra_days', '30', 'Retention schedule, approved by the CEO 2026-12-19: days a recording is kept after an appeal or investigation closes'),
  (1, 'score_retention_years', '3', 'Retention schedule, approved by the CEO 2026-12-19: scores, evidence notes and decisions are kept while the account exists and this many years after it closes'),
  (1, 'recording_link_minutes', '5', 'Retention schedule, approved by the CEO 2026-12-19: how long one private viewing link works; every viewing is logged')
on conflict do nothing;
update public.academy_standard_values set note = 'Retention schedule, approved by the CEO 2026-12-19 (periods unchanged): days a recording is kept after the final decision'
 where version = 1 and key = 'recording_retention_days' and note like 'PROPOSAL%';
update public.academy_standard_versions set note = note || ' Retention schedule approved by the CEO on 2026-12-19, periods unchanged.'
 where version = 1 and note not like '%approved by the CEO%';

-- 3. the two approval switches, recorded TRUE (academy_enabled is NOT touched) ------------------------------------------------------------------------
update public.system_settings
   set setting_value = 'true'::jsonb,
       description = description || ' Recorded TRUE on 2026-12-19, approved by the CEO.'
 where setting_key in ('academy_consent_text_approved', 'academy_retention_schedule_approved') and description not like '%approved by the CEO%';

-- 4. the Tier 4 rule becomes the active rule -------------------------------------------------------------------------------------------------------
alter table public.academy_progression_policies add column if not exists approval_note text;
alter table public.academy_progression_policies drop constraint if exists academy_policy_active_is_approved;
alter table public.academy_progression_policies add constraint academy_policy_active_is_approved check (status <> 'active' or (
  (approved_by is not null or char_length(btrim(coalesce(approval_note, ''))) >= 10) and approved_at is not null and effective_from is not null
  and char_length(btrim(coalesce(reason, ''))) >= 10));
update public.academy_progression_policies
   set status = 'active', approved_at = timestamptz '2026-12-19 00:00:00+02', effective_from = timestamptz '2026-12-19 00:00:00+02',
       approval_note = 'activated 2026-12-19 by the PM on the CEO''s instruction',
       reason = 'Tier 4 needs the Advanced course AT-08 passed and teaching stage Established. Approved by the CEO 2026-12-19; activated 2026-12-19 by the PM on the CEO''s instruction.'
 where target_tier = 4 and version = 1 and status = 'proposed'
   and required_course_codes = array['at08'] and required_teaching_stage = 'established'
   and not exists (select 1 from public.academy_progression_policies p where p.target_tier = 4 and p.status = 'active');

-- 5. the decisions, written down plainly -------------------------------------------------------------------------------------------------------------
create table if not exists public.academy_recorded_decisions (
  id bigint generated always as identity primary key,
  topic text not null unique,
  decided_on date not null,
  decision text not null,
  approved_by_label text not null,
  recorded_by_label text not null,
  created_at timestamptz not null default now()
);
alter table public.academy_recorded_decisions enable row level security;
revoke all on public.academy_recorded_decisions from public, anon, authenticated, service_role;
insert into public.academy_recorded_decisions (topic, decided_on, decision, approved_by_label, recorded_by_label) values
  ('consent_text_demonstration', date '2026-12-19', 'Consent text A (required, the recorded teaching demonstration) approved as version 1, with the sentence "The recorded demonstration is a required part of the assessment." shown on the practical-booking screen before the tutor starts.', 'the CEO', 'the PM, in the Academy release'),
  ('consent_text_reviewer_training', date '2026-12-19', 'Consent text B (optional, use of a demonstration to train reviewers) approved as version 1.', 'the CEO', 'the PM, in the Academy release'),
  ('retention_schedule', date '2026-12-19', 'Recording retention approved, periods unchanged: 180 days after the final decision, +30 days after an appeal or investigation closes, 3 years for scores and decisions after the account closes.', 'the CEO', 'the PM, in the Academy release'),
  ('tier4_rule', date '2026-12-19', 'The Tier 4 rule (course AT-08 passed and teaching stage Established) is the active rule; the Tier 4 gate switch stays off.', 'the CEO', 'the PM, in the Academy release'),
  ('consent_text_lesson_observation', date '2026-12-19', 'Text C (a learner or guardian agreeing that a real lesson is observed) is NOT approved and NOT built.', 'the CEO', 'the PM, in the Academy release')
on conflict (topic) do nothing;

-- 6. the tutor's call for the wording and the version ---------------------------------------------------------------------------------------------------
create or replace function public.my_academy_consent_texts()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.academy_caller_tutor();
begin
  if not public.academy_switch('academy_enabled') then return jsonb_build_object('available', false); end if;
  return jsonb_build_object('available', true, 'texts', coalesce((
    select jsonb_agg(jsonb_build_object('kind', t.kind, 'version', 'v' || t.version, 'required', t.required, 'heading', t.heading, 'short', t.short_text,
                                        'tick', t.tick_text, 'details', t.details, 'booking_notice', t.booking_notice) order by t.required desc, t.kind)
      from public.academy_consent_texts t where t.status = 'active'), '[]'::jsonb));
end;
$$;
revoke all on function public.my_academy_consent_texts() from public, anon;
grant execute on function public.my_academy_consent_texts() to authenticated;

-- the registered consent must be the active text's version (before: any non-empty word)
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
  if p_consent_version is null or char_length(btrim(p_consent_version)) not between 1 and 40
     or not exists (select 1 from public.academy_consent_texts t where t.kind = 'demonstration' and t.status = 'active' and 'v' || t.version = btrim(p_consent_version)) then
    raise exception 'consent_needed' using errcode = '22023';
  end if;
  update public.academy_practical_submissions set status = 'ready', upload_path = p_path, consent_version = btrim(p_consent_version), consented_at = now() where id = s.id;
  perform public.academy_practical_audit_add(v_me, s.id, 'upload_registered');
end;
$$;
revoke all on function public.register_my_academy_demonstration(uuid, text, text) from public, anon;
grant execute on function public.register_my_academy_demonstration(uuid, text, text) to authenticated;
