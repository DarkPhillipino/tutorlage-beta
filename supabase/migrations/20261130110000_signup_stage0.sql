-- SIGN-UP AUTOMATION, STAGE 0 (CEO, 28 Nov 2026; plan "Project manager/PM log/Signup automation (28 Nov 2026)/00"). NOT APPLIED to production.
--   1. A tutor's phone number from sign-up is kept on their profile (it was dropped), and filled in for the tutors who signed up before.
--   2. "Are you studying to teach?": the answer is recorded, and a tutor who says yes cannot be approved without proof of study.
--   3. The tutor is told, in the app, when a document, a subject or the application is accepted or not.
-- Apply after 20261130100000_p4_lockout.sql (that file refuses to run once tutor_readiness has been changed here).
-- Undo: Drake/programmer/rollbacks/20261130110000_signup_stage0_ROLLBACK.sql. Test: supabase/tests/signup_stage0.sql.

-- ---- 1. the phone number ---------------------------------------------------------------------------------------------------------------
create or replace function public.tutor_phone_from_signup()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.profiles p
     set phone_number = left(btrim(coalesce(nullif(btrim(u.phone), ''), u.raw_user_meta_data ->> 'phone_number')), 30)
    from auth.users u
   where p.id = new.id and u.id = new.id
     and coalesce(btrim(p.phone_number), '') = ''
     and coalesce(nullif(btrim(u.phone), ''), nullif(btrim(u.raw_user_meta_data ->> 'phone_number'), '')) is not null;
  return null;
exception when others then
  return null;   -- a phone number must never stop a sign-up
end;
$$;
revoke all on function public.tutor_phone_from_signup() from public, anon, authenticated;

drop trigger if exists trg_tutor_phone_from_signup on public.tutor_profiles;
create trigger trg_tutor_phone_from_signup after insert on public.tutor_profiles
  for each row execute function public.tutor_phone_from_signup();

-- The tutors who signed up before: the number they typed, from their own sign-up data. A number already on the profile is never replaced.
update public.profiles p
   set phone_number = left(btrim(u.raw_user_meta_data ->> 'phone_number'), 30)
  from auth.users u, public.tutor_profiles t
 where t.id = p.id and u.id = p.id
   and coalesce(btrim(p.phone_number), '') = ''
   and nullif(btrim(u.raw_user_meta_data ->> 'phone_number'), '') is not null;

-- ---- 2. studying to teach --------------------------------------------------------------------------------------------------------------
-- null: not asked (everyone who signed up before this).
alter table public.tutor_onboarding add column if not exists studying_to_teach boolean;

create or replace function public.set_my_studying_to_teach(p_studying boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if p_studying is null then
    raise exception 'Answer yes or no' using errcode = '22023';
  end if;
  if exists (select 1 from public.tutor_profiles t where t.id = auth.uid() and t.is_verified) then
    raise exception 'You are already approved; add anything new under Teaching in your account' using errcode = '55000';
  end if;
  update public.tutor_onboarding set studying_to_teach = p_studying, updated_at = now() where tutor_id = auth.uid() and track is not null;
  if not found then
    raise exception 'Choose your tutor type first' using errcode = '55000';
  end if;
end;
$$;
revoke all on function public.set_my_studying_to_teach(boolean) from public, anon;
grant execute on function public.set_my_studying_to_teach(boolean) to authenticated;

-- True unless the tutor said they are studying to teach and no proof of it is on file (a rejected file does not count).
create or replace function public.tutor_study_proof_on_file(p_tutor uuid, p_accepted_only boolean default false)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select not coalesce((select o.studying_to_teach from public.tutor_onboarding o where o.tutor_id = p_tutor), false)
      or exists (select 1 from public.tutor_verification_documents d
                 where d.tutor_id = p_tutor and d.document_type::text in ('teaching_qualification', 'university_transcript')
                   and case when p_accepted_only then d.status::text = 'verified' else d.status::text is distinct from 'rejected' end);
$$;
revoke all on function public.tutor_study_proof_on_file(uuid, boolean) from public, anon, authenticated;

-- The reasons this and later stages add to tutor_readiness. Like the rest of that list they hold only an applicant who is not yet verified
-- and not one of the tutors from before sign-up existed.
create or replace function public.tutor_signup_reasons(p_tutor uuid, p_verified boolean, p_grandfathered boolean)
returns text[]
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_reasons text[] := '{}';
begin
  if coalesce(p_verified, false) or coalesce(p_grandfathered, false) then
    return v_reasons;
  end if;
  if not public.tutor_study_proof_on_file(p_tutor) then
    v_reasons := array_append(v_reasons, 'study_proof_missing');
  elsif not public.tutor_study_proof_on_file(p_tutor, true) then
    v_reasons := array_append(v_reasons, 'study_proof_not_verified');
  end if;
  return v_reasons;
end;
$$;
revoke all on function public.tutor_signup_reasons(uuid, boolean, boolean) from public, anon, authenticated;

-- Added to the readiness list and to "sign-up finished" by changing the one line in each, so whatever else those functions hold is kept.
do $mig$
declare
  c record;
  v_def text;
begin
  for c in select * from (values
    ('public.tutor_readiness(uuid)',
     'return jsonb_build_object(''ready'', coalesce(array_length(v_reasons, 1), 0) = 0',
     'v_reasons := v_reasons || public.tutor_signup_reasons(p_tutor, v_verified, v_grand);
  return jsonb_build_object(''ready'', coalesce(array_length(v_reasons, 1), 0) = 0'),
    ('public.tutor_onboarding_finished(uuid)',
     'from public.tutor_onboarding o where o.tutor_id = p_tutor), false)',
     'and public.tutor_study_proof_on_file(p_tutor)
    from public.tutor_onboarding o where o.tutor_id = p_tutor), false)')
  ) as x(fn, old, new)
  loop
    v_def := pg_get_functiondef(c.fn::regprocedure);
    if position('tutor_signup_reasons' in v_def) > 0 or position('tutor_study_proof_on_file' in v_def) > 0 then
      continue;   -- already applied
    end if;
    if (length(v_def) - length(replace(v_def, c.old, ''))) / length(c.old) <> 1 then
      raise exception '% is not the expected version: nothing changed', c.fn;
    end if;
    execute replace(v_def, c.old, c.new);
  end loop;
end
$mig$;

-- ---- 3. telling the tutor --------------------------------------------------------------------------------------------------------------
create or replace function public.tutor_document_label(p_type text)
returns text
language sql
immutable
as $$
  select case p_type
    when 'identity_doc' then 'ID or passport'
    when 'police_clearance' then 'police clearance certificate'
    when 'subject_results' then 'proof of results'
    when 'matric_certificate' then 'matric certificate'
    when 'university_transcript' then 'university transcript'
    when 'teaching_qualification' then 'teaching qualification or proof of study'
    when 'practicum_letter' then 'teaching practicum letter'
    when 'proof_of_experience' then 'proof of experience'
    when 'sace_certificate' then 'SACE certificate'
    when 'marking_appointment_letter' then 'exam marking letter'
    else 'document' end;
$$;
revoke all on function public.tutor_document_label(text) from public, anon, authenticated;

-- One place that writes these notices: never to a person on a safety hold (nothing may tip them off), and never able to stop the decision itself.
create or replace function public.tutor_notice(p_tutor uuid, p_type text, p_title text, p_body text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if public.profile_is_on_safety_hold(p_tutor) then
    return;
  end if;
  insert into public.notifications (profile_id, type, title, body) values (p_tutor, p_type, p_title, p_body);
exception when others then
  null;
end;
$$;
revoke all on function public.tutor_notice(uuid, text, text, text) from public, anon, authenticated, service_role;

create or replace function public.tutor_document_decision_notice()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_label text := public.tutor_document_label(new.document_type::text);
  v_why text := nullif(btrim(coalesce(new.admin_notes, '')), '');
begin
  if new.status::text = 'verified' then
    perform public.tutor_notice(new.tutor_id, 'document_verified', 'A document was accepted', 'Your ' || v_label || ' was checked and accepted.');
  elsif new.status::text = 'rejected' then
    perform public.tutor_notice(new.tutor_id, 'document_rejected', 'A document was not accepted',
      'Your ' || v_label || ' was not accepted.' || coalesce(' Reason: ' || rtrim(v_why, '.') || '.', '') || ' Add a new one on your Teach screen.');
  end if;
  return null;
end;
$$;
revoke all on function public.tutor_document_decision_notice() from public, anon, authenticated;

drop trigger if exists trg_tutor_document_decision_notice on public.tutor_verification_documents;
create trigger trg_tutor_document_decision_notice after update of status on public.tutor_verification_documents
  for each row when (new.status is distinct from old.status) execute function public.tutor_document_decision_notice();

create or replace function public.tutor_application_decision_notice()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.is_verified and not coalesce(old.is_verified, false) then
    perform public.tutor_notice(new.id, 'tutor_approved', 'You are approved to tutor',
      'Your application was approved. Check your subjects and your available hours on your Teach screen.');
  elsif new.onboarding_status::text = 'rejected' and old.onboarding_status::text is distinct from 'rejected' then
    perform public.tutor_notice(new.id, 'tutor_rejected', 'Your application was not approved',
      'Your tutor application was not approved. Write to support@tutorlage.com if you want to ask about it.');
  end if;
  return null;
end;
$$;
revoke all on function public.tutor_application_decision_notice() from public, anon, authenticated;

drop trigger if exists trg_tutor_application_decision_notice on public.tutor_profiles;
create trigger trg_tutor_application_decision_notice after update on public.tutor_profiles
  for each row when (new.is_verified is distinct from old.is_verified or new.onboarding_status is distinct from old.onboarding_status)
  execute function public.tutor_application_decision_notice();

-- Subjects are often decided several at once: one notice per tutor per decision, naming them.
create or replace function public.tutor_subject_decision_notice()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
begin
  -- A subject approved in advance, or such an approval withdrawn, sends its own notice (20261205100000_subject_preapproval).
  if coalesce(current_setting('tutorlage.preapproval', true), '') = 'on' then
    return null;
  end if;
  for r in
    select n.tutor_id, n.verification_status::text as decided, string_agg(distinct n.subject_name, ', ' order by n.subject_name) as names, count(distinct n.subject_name) as how_many
    from after_rows n
    join before_rows o on o.id = n.id
    where n.verification_status is distinct from o.verification_status and n.verification_status::text in ('verified', 'rejected')
    group by n.tutor_id, n.verification_status
  loop
    if r.decided = 'verified' then
      perform public.tutor_notice(r.tutor_id, 'subject_verified', case when r.how_many = 1 then 'A subject was approved' else 'Subjects were approved' end,
        'You can now be asked to tutor: ' || r.names || '.');
    else
      perform public.tutor_notice(r.tutor_id, 'subject_rejected', case when r.how_many = 1 then 'A subject was not approved' else 'Subjects were not approved' end,
        'Not approved: ' || r.names || '. See your Teach screen for what would show you can teach it.');
    end if;
  end loop;
  return null;
end;
$$;
revoke all on function public.tutor_subject_decision_notice() from public, anon, authenticated;

drop trigger if exists trg_tutor_subject_decision_notice on public.tutor_subject_competencies;
create trigger trg_tutor_subject_decision_notice after update on public.tutor_subject_competencies
  referencing old table as before_rows new table as after_rows
  for each statement execute function public.tutor_subject_decision_notice();
