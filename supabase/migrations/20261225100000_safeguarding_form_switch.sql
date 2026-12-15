-- SAFEGUARDING PHASE 2 (PM line 187), migration 1: the second switch, `safeguarding_form_open`.
--
-- * Seeded FALSE. Only a super admin may change it (the existing `system_settings_role_guard` allows nobody else to change a key that does
--   not start with "wallet_").
-- * ON shows the tutor's safeguarding area and the five-step form, and allows document upload and authorisation.
-- * It changes NO gate, booking, approval, list or public page: those follow `safeguarding_enforcement_on` alone (phase 1).
-- * Turning it on is a publish item and needs the CEO's yes through the PM (PM line 187 (b)). Rollback = set it back to false.
--
-- Additive only. Nothing existing is changed by this file.

insert into public.system_settings (setting_key, setting_value, description)
values ('safeguarding_form_open', 'false'::jsonb,
        'Safeguarding phase 2 (PM line 187). OFF: no safeguarding area, no form, no safeguarding upload. ON: the tutor sees the safeguarding area and the five-step form, and may upload safeguarding documents and accept the authorisation. It changes no gate, booking, approval, list or public page (those follow safeguarding_enforcement_on alone). Turning it on needs the CEO''s yes through the PM; rollback = false.')
on conflict (setting_key) do nothing;

create or replace function public.safeguarding_form_open()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.setting_is_on('safeguarding_form_open');
$$;
revoke all on function public.safeguarding_form_open() from public;
-- The tutor dashboard and the server read it to decide whether to show or accept anything; it is a yes/no with nothing private in it.
grant execute on function public.safeguarding_form_open() to anon, authenticated, service_role;
