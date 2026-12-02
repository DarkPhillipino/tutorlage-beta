-- ONE TERMS NOTICE IN THE BELL (PM line 151, fault 6, 2 Dec 2026). Every time the Terms or Privacy Policy version changed, every account got another
-- bell notice "We updated our Terms and Privacy Policy" and the old ones stayed: after a week of releases the list held the same notice four times
-- and the badge counted them all. Now a new version REPLACES the account's earlier notice of this kind, so there is only ever the newest one.
--
-- 1. notify_policy_version_changed(): before it adds the new notice it deletes the older notices of this kind (every account). The notice made in
--    this same transaction is kept, so a statement that changes both versions at once still gives each account ONE notice, as before.
-- 2. tidy_terms_notices(): one-off clean-up of what is already there: for each account only the NEWEST notice of this kind is kept (read or not).
--    It runs once at the end of this file. Closed to every API role (only this file and the database owner can run it).
-- Nothing else changes: other kinds of notice, acceptances, the versions themselves. The deleted rows are old duplicates of a notice whose words have not
-- changed; export them first if a copy is wanted (see the report). Undo: Drake/programmer/rollbacks/20261219100000_one_terms_notice_ROLLBACK.sql (puts
-- the function back as it was; the deleted duplicates are not brought back). Test: supabase/tests/one_terms_notice.sql (rolled back).

create or replace function public.notify_policy_version_changed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.setting_key not in ('current_terms_version', 'current_privacy_version') then
    return new;
  end if;
  if new.setting_value is not distinct from old.setting_value then
    return new;
  end if;
  -- the new notice replaces the old one (PM line 151, fault 6); what was made in this transaction stays
  delete from public.notifications n
  where n.type = 'terms_updated' and n.created_at <> now();
  insert into public.notifications (profile_id, type, title, body)
  select p.id,
         'terms_updated',
         'We updated our Terms and Privacy Policy',
         'Tap to read them. You do not need to do anything: if you keep using Tutorlage you accept the new version, and if you do not agree you can close your account.'
  from public.profiles p
  -- created_at is the transaction's time, so a second changed key in the same statement or transaction adds nothing.
  where not exists (
    select 1 from public.notifications n
    where n.profile_id = p.id and n.type = 'terms_updated' and n.created_at = now()
  );
  return new;
end;
$$;

revoke all on function public.notify_policy_version_changed() from public, anon, authenticated;

create or replace function public.tidy_terms_notices()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_gone integer;
begin
  delete from public.notifications n
  where n.type = 'terms_updated'
    and exists (
      select 1 from public.notifications m
      where m.profile_id = n.profile_id and m.type = 'terms_updated'
        and (m.created_at > n.created_at or (m.created_at = n.created_at and m.id > n.id))
    );
  get diagnostics v_gone = row_count;
  return v_gone;
end;
$$;

revoke all on function public.tidy_terms_notices() from public, anon, authenticated;

select public.tidy_terms_notices();
