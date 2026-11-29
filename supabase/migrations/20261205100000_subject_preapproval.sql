-- THE ADMIN CAN APPROVE A SUBJECT FOR A TUTOR IN ADVANCE (CEO, 29 Nov 2026, "also allow the admin the ability to pre aprove subjects"; PM lines 116 and
-- 119). NOT APPLIED to production.
-- A verification officer or super admin adds a subject (curriculum, subject, grade range) for a tutor and approves it at once, whether or not the tutor
-- declared it. A short reason, or the tutor's document it rests on, is required. The subject is verified immediately; families see it only where they
-- see the tutor at all (a verified profile: identity and police clearance rules are unchanged). No training condition. The tutor is told and can remove
-- it; the admin can withdraw it. Who, when and why are kept here, in the subject's review note and in the activity log.

create table if not exists public.admin_subject_preapprovals (
  id uuid primary key default gen_random_uuid(),
  -- no keys on purpose: the record stays after the subject is removed, and the nightly deletion of old tutor records checks the keys on documents
  competency_id uuid not null,
  tutor_id uuid not null,
  subject_name text not null,
  curriculum public.curriculum_type not null,
  min_grade_level text not null,
  max_grade_level text not null,
  reason text check (char_length(reason) between 10 and 500),
  document_id uuid,
  created_the_subject boolean not null,
  previous_status public.verification_status,
  previous_min text,
  previous_max text,
  approved_by uuid not null,
  approved_at timestamptz not null default now(),
  withdrawn_by uuid,
  withdrawn_at timestamptz,
  withdraw_reason text,
  removed_by_tutor_at timestamptz    -- (a reason or a document is required by the function; closing an account removes the words)
);
create index if not exists admin_subject_preapprovals_tutor_idx on public.admin_subject_preapprovals (tutor_id, approved_at desc);
create index if not exists admin_subject_preapprovals_competency_idx on public.admin_subject_preapprovals (competency_id);
alter table public.admin_subject_preapprovals enable row level security;
revoke all on public.admin_subject_preapprovals from public, anon, authenticated, service_role;

create or replace function public.preapproval_admin_ok()
returns boolean language sql stable security definer set search_path = public as $f$
  select public.is_active_admin() and public.admin_role_in(array['verification_officer', 'super_admin']);
$f$;
revoke all on function public.preapproval_admin_ok() from public, anon, authenticated, service_role;

create or replace function public.admin_preapprove_subject(p_tutor uuid, p_curriculum text, p_subject text, p_min_grade text, p_max_grade text, p_reason text, p_document uuid default null)
returns uuid language plpgsql volatile security definer set search_path = public as $f$
declare
  v_curriculum public.curriculum_type;
  v_subject text;
  v_min text; v_max text; v_min_n integer; v_max_n integer;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_doc text;
  c public.tutor_subject_competencies%rowtype;
  v_comp uuid; v_id uuid; v_created boolean; v_verified boolean; v_note text; v_range text;
begin
  if not public.preapproval_admin_ok() then
    raise exception 'Only a verification officer or a super admin can approve a subject in advance' using errcode = '42501';
  end if;
  select t.is_verified into v_verified from public.tutor_profiles t where t.id = p_tutor for update;
  if not found then
    raise exception 'No such tutor';
  end if;
  select e.enumlabel::public.curriculum_type into v_curriculum from pg_enum e join pg_type y on y.oid = e.enumtypid
   where y.typname = 'curriculum_type' and e.enumlabel = lower(btrim(coalesce(p_curriculum, '')));
  if v_curriculum is null then
    raise exception 'Choose the curriculum';
  end if;
  select s.name into v_subject from public.subjects s where lower(s.name) = lower(btrim(coalesce(p_subject, '')));
  if v_subject is null then
    raise exception 'Choose a subject from the list';
  end if;
  select g.name, g.sort_order into v_min, v_min_n from public.grade_levels g where lower(g.name) = lower(btrim(coalesce(p_min_grade, '')));
  select g.name, g.sort_order into v_max, v_max_n from public.grade_levels g where lower(g.name) = lower(btrim(coalesce(p_max_grade, '')));
  if v_min is null or v_max is null or v_min_n > v_max_n then
    raise exception 'Choose the grades, the lower one first';
  end if;
  if v_reason is not null and (char_length(v_reason) < 10 or char_length(v_reason) > 500) then
    raise exception 'The reason must be 10 to 500 characters';
  end if;
  if p_document is not null then
    select d.document_type::text into v_doc from public.tutor_verification_documents d where d.id = p_document and d.tutor_id = p_tutor and d.status::text <> 'rejected';
    if v_doc is null then
      raise exception 'That document is not one of this tutor''s accepted or waiting documents';
    end if;
  end if;
  if v_reason is null and p_document is null then
    raise exception 'Give a short reason, or choose the document this rests on';
  end if;

  -- the sign-up work's general "a subject was approved" notice stays quiet: this sends its own
  perform set_config('tutorlage.preapproval', 'on', true);
  select * into c from public.tutor_subject_competencies x where x.tutor_id = p_tutor and x.subject_name = v_subject and x.curriculum = v_curriculum for update;
  v_created := not found;
  if v_created then
    insert into public.tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status)
    values (p_tutor, v_subject, v_curriculum, v_min, v_max, 'verified') returning id into v_comp;
  else
    if c.verification_status = 'verified' then
      raise exception 'This subject is already approved for this tutor';
    end if;
    v_comp := c.id;
    update public.tutor_subject_competencies set verification_status = 'verified', min_grade_level = v_min, max_grade_level = v_max, updated_at = now() where id = v_comp;
  end if;
  perform set_config('tutorlage.preapproval', '', true);
  v_note := 'Approved in advance. ' || coalesce(v_reason, '') || case when p_document is not null then ' Rests on the tutor''s document: ' || replace(v_doc, '_', ' ') || '.' else '' end;
  insert into public.tutor_subject_reviews (competency_id, reviewed_by, reviewed_at, review_note, criteria_met) values (v_comp, auth.uid(), now(), btrim(v_note), '{}')
  on conflict (competency_id) do update set reviewed_by = excluded.reviewed_by, reviewed_at = excluded.reviewed_at, review_note = excluded.review_note, criteria_met = excluded.criteria_met;
  insert into public.admin_subject_preapprovals (competency_id, tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, reason, document_id, created_the_subject, previous_status, previous_min, previous_max, approved_by)
  values (v_comp, p_tutor, v_subject, v_curriculum, v_min, v_max, v_reason, p_document, v_created,
          case when v_created then null else c.verification_status end, case when v_created then null else c.min_grade_level end, case when v_created then null else c.max_grade_level end, auth.uid())
  returning id into v_id;
  perform public.log_admin_event('tutor_approved', 'tutor_subject_competencies', v_comp,
    jsonb_build_object('kind', 'subject_preapproved', 'tutor_id', p_tutor, 'subject', v_subject, 'curriculum', v_curriculum, 'min_grade', v_min, 'max_grade', v_max, 'reason', v_reason, 'document_id', p_document, 'preapproval_id', v_id));
  -- never a notice to a person on a safety hold
  if not public.profile_is_on_safety_hold(p_tutor) then
    v_range := case when v_min = v_max then v_min else v_min || ' to ' || v_max end;
    insert into public.notifications (profile_id, type, title, body) values (p_tutor, 'subject_preapproved', 'Tutorlage approved a subject for you',
      format('%s (%s, %s) is now approved on your teaching profile.%s If you do not want to teach it, remove it under Account, Teaching.', v_subject,
             case v_curriculum::text when 'caps' then 'CAPS' when 'ieb' then 'IEB' when 'cambridge' then 'Cambridge' when 'primary_caps' then 'Primary school CAPS' when 'tertiary' then 'Tertiary' else 'Other' end, v_range,
             case when coalesce(v_verified, false) then '' else ' Families will see it once your profile is verified (your ID and police clearance).' end));
  end if;
  return v_id;
end
$f$;

create or replace function public.admin_withdraw_preapproval(p_id uuid, p_reason text)
returns text language plpgsql volatile security definer set search_path = public as $f$
declare
  a public.admin_subject_preapprovals%rowtype;
  c public.tutor_subject_competencies%rowtype;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_result text := 'already_removed';
begin
  if not public.preapproval_admin_ok() then
    raise exception 'Only a verification officer or a super admin can withdraw it' using errcode = '42501';
  end if;
  if v_reason is null or char_length(v_reason) < 10 or char_length(v_reason) > 500 then
    raise exception 'Give the reason (10 to 500 characters)';
  end if;
  select * into a from public.admin_subject_preapprovals x where x.id = p_id for update;
  if not found then
    raise exception 'No such approval';
  end if;
  if a.withdrawn_at is not null then
    raise exception 'This approval was already withdrawn';
  end if;
  select * into c from public.tutor_subject_competencies x where x.id = a.competency_id for update;
  if found and c.verification_status = 'verified' then
    if a.created_the_subject then
      delete from public.tutor_subject_competencies where id = c.id;
      v_result := 'removed';
    else
      update public.tutor_subject_competencies set verification_status = coalesce(a.previous_status, 'pending'), min_grade_level = coalesce(a.previous_min, min_grade_level),
             max_grade_level = coalesce(a.previous_max, max_grade_level), updated_at = now() where id = c.id;
      delete from public.tutor_subject_reviews where competency_id = c.id;
      v_result := 'back_to_waiting';
    end if;
  elsif found then
    v_result := 'not_approved_now';
  end if;
  update public.admin_subject_preapprovals set withdrawn_by = auth.uid(), withdrawn_at = now(), withdraw_reason = v_reason where id = p_id;
  perform public.log_admin_event('tutor_rejected', 'tutor_subject_competencies', a.competency_id,
    jsonb_build_object('kind', 'subject_preapproval_withdrawn', 'tutor_id', a.tutor_id, 'subject', a.subject_name, 'curriculum', a.curriculum, 'reason', v_reason, 'preapproval_id', p_id, 'result', v_result));
  if v_result in ('removed', 'back_to_waiting') and not public.profile_is_on_safety_hold(a.tutor_id) then
    insert into public.notifications (profile_id, type, title, body) values (a.tutor_id, 'subject_preapproval_withdrawn', 'A subject approval was withdrawn',
      format('Tutorlage withdrew its approval of %s on your teaching profile. Lessons already booked are not cancelled by this. Questions: support@tutorlage.com.', a.subject_name));
  end if;
  return v_result;
end
$f$;

create or replace function public.admin_tutor_preapprovals(p_tutor uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'subject', a.subject_name, 'curriculum', a.curriculum, 'min_grade', a.min_grade_level, 'max_grade', a.max_grade_level,
            'reason', a.reason, 'document_type', d.document_type, 'approved_at', a.approved_at, 'approved_by', nullif(btrim(concat_ws(' ', p.first_name, p.surname)), ''),
            'withdrawn_at', a.withdrawn_at, 'withdraw_reason', a.withdraw_reason, 'removed_by_tutor_at', a.removed_by_tutor_at, 'status_now', c.verification_status) order by a.approved_at desc)
     from public.admin_subject_preapprovals a
     left join public.admin_profiles p on p.id = a.approved_by
     left join public.tutor_verification_documents d on d.id = a.document_id
     left join public.tutor_subject_competencies c on c.id = a.competency_id
    where a.tutor_id = p_tutor), '[]'::jsonb);
end
$f$;

-- The tutor removing the subject is written on the record.
create or replace function public.note_preapproval_removed_by_tutor()
returns trigger language plpgsql security definer set search_path = public as $f$
begin
  if auth.uid() = old.tutor_id then
    update public.admin_subject_preapprovals set removed_by_tutor_at = now() where competency_id = old.id and withdrawn_at is null and removed_by_tutor_at is null;
  end if;
  return old;
end
$f$;
revoke all on function public.note_preapproval_removed_by_tutor() from public, anon, authenticated, service_role;
drop trigger if exists trg_preapproval_removed_by_tutor on public.tutor_subject_competencies;
create trigger trg_preapproval_removed_by_tutor after delete on public.tutor_subject_competencies
  for each row execute function public.note_preapproval_removed_by_tutor();

revoke all on function public.admin_preapprove_subject(uuid, text, text, text, text, text, uuid) from public, anon, service_role;
revoke all on function public.admin_withdraw_preapproval(uuid, text) from public, anon, service_role;
revoke all on function public.admin_tutor_preapprovals(uuid) from public, anon, service_role;
grant execute on function public.admin_preapprove_subject(uuid, text, text, text, text, text, uuid) to authenticated;
grant execute on function public.admin_withdraw_preapproval(uuid, text) to authenticated;
grant execute on function public.admin_tutor_preapprovals(uuid) to authenticated;

-- Closing an account removes the reasons (the approvals' record keeps subject, dates and who).
create or replace function public.close_account_preapprovals()
returns trigger language plpgsql security definer set search_path = public as $f$
declare n integer;
begin
  update public.admin_subject_preapprovals set reason = null, withdraw_reason = null
   where tutor_id = new.profile_id and (reason is not null or withdraw_reason is not null);
  get diagnostics n = row_count;
  if n > 0 then new.deleted := coalesce(new.deleted, '{}'::jsonb) || jsonb_build_object('subject_preapproval_reasons', n); end if;
  return new;
end
$f$;
revoke all on function public.close_account_preapprovals() from public, anon, authenticated, service_role;
drop trigger if exists close_account_preapprovals on public.account_deletion_records;
create trigger close_account_preapprovals before insert on public.account_deletion_records
  for each row execute function public.close_account_preapprovals();
