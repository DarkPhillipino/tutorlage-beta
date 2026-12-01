-- VERIFIED BY SCAN OR BY PERSON (CEO, 28 Nov 2026): "tutors verified by scan and tutor verified by person, those verified by scan are allowed to operate
-- on the platform but only online, those verified by person are allowed to do both online and in person."
--
-- WHAT THIS DOES
--   * Every verified tutor has one kind: 'person' (a person on the company's side approved them) or 'scan' (the automatic checks approved them).
--     Every tutor verified today becomes 'person'. Any approval made by a person, however it is made, is stamped 'person'; only the scan approval of the
--     next migration can stamp 'scan'. A tutor who stops being verified loses the kind.
--   * ONLINE ONLY FOR 'scan': the admin approval flag for direct contact and in-person lessons (20261128190000, monthly plans) is offered only for a
--     tutor verified by person, cannot be switched on for anyone else, and the database refuses an in-person plan or request for anyone else.
--   * A verification officer or super admin can change a verified tutor's kind, with a written reason that is audited.
--
-- Needs 20261128190000_monthly_plans.sql. Nothing a family or tutor sees changes for the tutors verified today.
-- Undo: Drake/programmer/rollbacks/20261129100000_verification_kinds_ROLLBACK.sql

create table if not exists public.tutor_verification_kinds (
  tutor_id uuid primary key references public.tutor_profiles(id) on delete cascade,
  kind text not null check (kind in ('scan', 'person')),
  set_at timestamptz not null default now(),
  set_by uuid,                                             -- the admin; null for the scan approval and for the tutors verified before this migration
  note text check (length(note) <= 500)
);
alter table public.tutor_verification_kinds enable row level security;
revoke all on public.tutor_verification_kinds from public, anon, authenticated, service_role;

insert into public.tutor_verification_kinds (tutor_id, kind, note)
select tp.id, 'person', 'Verified before the two kinds existed'
  from public.tutor_profiles tp where tp.is_verified
on conflict (tutor_id) do nothing;

-- The stamp. 'scan' only while the scan approval itself is running (a transaction-local flag no app role can set through the API).
create or replace function public.stamp_verification_kind()
returns trigger language plpgsql security definer set search_path = public as $f$
begin
  if coalesce(new.is_verified, false) then
    if tg_op = 'INSERT' or not coalesce(old.is_verified, false) then
      insert into public.tutor_verification_kinds (tutor_id, kind, set_by)
      values (new.id,
              case when coalesce(current_setting('tutorlage.scan_approval', true), '') = new.id::text then 'scan' else 'person' end,
              case when coalesce(current_setting('tutorlage.scan_approval', true), '') = new.id::text then null else auth.uid() end)
      on conflict (tutor_id) do update set kind = excluded.kind, set_by = excluded.set_by, set_at = now(), note = null;
    end if;
  else
    delete from public.tutor_verification_kinds where tutor_id = new.id;
  end if;
  return null;
end
$f$;
revoke all on function public.stamp_verification_kind() from public, anon, authenticated, service_role;
drop trigger if exists stamp_verification_kind on public.tutor_profiles;
create trigger stamp_verification_kind after insert or update of is_verified on public.tutor_profiles
  for each row execute function public.stamp_verification_kind();

-- 'scan', 'person', or null for a tutor who is not verified. A verified tutor without a row (it cannot happen through the trigger) counts as 'scan',
-- the narrower one.
create or replace function public.tutor_verified_kind(p_tutor uuid)
returns text language sql stable security definer set search_path = public as $f$
  select case when coalesce(tp.is_verified, false) then coalesce(k.kind, 'scan') end
    from public.tutor_profiles tp left join public.tutor_verification_kinds k on k.tutor_id = tp.id
   where tp.id = p_tutor;
$f$;
revoke all on function public.tutor_verified_kind(uuid) from public, anon, authenticated, service_role;

-- The tutor's own screen may ask.
create or replace function public.my_verification_kind()
returns text language sql stable security definer set search_path = public as $f$
  select case when auth.uid() is null then null else public.tutor_verified_kind(auth.uid()) end;
$f$;
revoke all on function public.my_verification_kind() from public, anon;
grant execute on function public.my_verification_kind() to authenticated;

-- ---- online only for 'scan' ------------------------------------------------------------------------------------------------------------------------
-- The one approval flag covers direct contact and in-person lessons (PM line 93), so it is offered only to a tutor verified by person.
create or replace function public.tutor_contact_allowed(p_tutor uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  select exists (select 1 from public.tutor_contact_approvals a where a.tutor_id = p_tutor and a.approved)
     and coalesce(public.tutor_verified_kind(p_tutor) = 'person', false)
     and coalesce((select (c.setting_value #>> '{}') >= (s.setting_value #>> '{}')
                     from public.system_settings s, public.system_settings c
                    where s.setting_key = 'direct_contact_since_terms_version' and c.setting_key = 'current_terms_version'
                      and coalesce(s.setting_value #>> '{}', '') <> ''), false);
$f$;
revoke all on function public.tutor_contact_allowed(uuid) from public, anon, authenticated, service_role;

create or replace function public.admin_set_tutor_contact_approval(p_tutor uuid, p_approved boolean)
returns jsonb language plpgsql security definer set search_path = public as $f$
begin
  if auth.uid() is null or not public.settings_is_super_admin() then
    raise exception 'Super admins only' using errcode = '42501';
  end if;
  if p_approved is null or not exists (select 1 from public.tutor_profiles where id = p_tutor) then
    raise exception 'That tutor does not exist.' using errcode = '22023';
  end if;
  if p_approved and public.tutor_verified_kind(p_tutor) is distinct from 'person' then
    raise exception 'Only a tutor verified by person can be approved for direct contact and in-person lessons.' using errcode = '22023';
  end if;
  insert into public.tutor_contact_approvals (tutor_id, approved, changed_at, changed_by) values (p_tutor, p_approved, now(), auth.uid())
  on conflict (tutor_id) do update set approved = excluded.approved, changed_at = now(), changed_by = auth.uid();
  return jsonb_build_object('tutor_id', p_tutor, 'approved', p_approved, 'offered', public.tutor_contact_allowed(p_tutor));
end
$f$;

-- A second lock on the rows themselves: no in-person plan or custom request for a tutor not verified by person, whatever wrote it.
create or replace function public.guard_in_person_by_person()
returns trigger language plpgsql security definer set search_path = public as $f$
begin
  if new.mode = 'in_person' and (tg_op = 'INSERT' or new.mode is distinct from old.mode or new.tutor_id is distinct from old.tutor_id)
     and public.tutor_verified_kind(new.tutor_id) is distinct from 'person' then
    raise exception 'This tutor teaches online only.' using errcode = '22023';
  end if;
  return new;
end
$f$;
revoke all on function public.guard_in_person_by_person() from public, anon, authenticated, service_role;
drop trigger if exists guard_in_person_by_person on public.lesson_plans;
create trigger guard_in_person_by_person before insert or update on public.lesson_plans
  for each row execute function public.guard_in_person_by_person();
drop trigger if exists guard_in_person_by_person on public.lesson_plan_requests;
create trigger guard_in_person_by_person before insert or update on public.lesson_plan_requests
  for each row execute function public.guard_in_person_by_person();

-- ---- the admin app ---------------------------------------------------------------------------------------------------------------------------------
create or replace function public.admin_verification_kinds()
returns table (tutor_id uuid, kind text, set_at timestamptz, set_by_person boolean, contact_approved boolean)
language plpgsql stable security definer set search_path = public as $f$
#variable_conflict use_column
begin
  if auth.uid() is null or not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  return query
    select tp.id, public.tutor_verified_kind(tp.id), k.set_at, k.set_by is not null,
           exists (select 1 from public.tutor_contact_approvals a where a.tutor_id = tp.id and a.approved)
      from public.tutor_profiles tp left join public.tutor_verification_kinds k on k.tutor_id = tp.id
     where tp.is_verified;
end
$f$;
revoke all on function public.admin_verification_kinds() from public, anon;
grant execute on function public.admin_verification_kinds() to authenticated;

create or replace function public.admin_set_verification_kind(p_tutor uuid, p_kind text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  v_reason text := btrim(coalesce(p_reason, ''));
  v_old text;
begin
  if auth.uid() is null or not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can change how a tutor is verified' using errcode = '42501';
  end if;
  if p_kind is null or p_kind not in ('scan', 'person') then
    raise exception 'Choose by scan or by person' using errcode = '22023';
  end if;
  if length(v_reason) < 10 or length(v_reason) > 500 then
    raise exception 'Give the reason (10 to 500 characters), for example how you met or checked the tutor' using errcode = '22023';
  end if;
  perform 1 from public.tutor_profiles where id = p_tutor for update;
  v_old := public.tutor_verified_kind(p_tutor);
  if v_old is null then
    raise exception 'Only a verified tutor has a kind of verification' using errcode = '22023';
  end if;
  if v_old = p_kind then
    return jsonb_build_object('kind', p_kind, 'changed', false);
  end if;
  insert into public.tutor_verification_kinds (tutor_id, kind, set_by, note) values (p_tutor, p_kind, auth.uid(), v_reason)
  on conflict (tutor_id) do update set kind = excluded.kind, set_by = excluded.set_by, set_at = now(), note = excluded.note;
  perform public.log_admin_event('tutor_approved', 'tutor_profiles', p_tutor,
    jsonb_build_object('change', 'verification_kind', 'from', v_old, 'to', p_kind, 'reason', v_reason));
  return jsonb_build_object('kind', p_kind, 'changed', true);
end
$f$;
revoke all on function public.admin_set_verification_kind(uuid, text, text) from public, anon;
grant execute on function public.admin_set_verification_kind(uuid, text, text) to authenticated;
