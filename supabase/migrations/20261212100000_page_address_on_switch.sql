-- PM line 138 (a), 1 Dec 2026: a verified tutor with a level but no page address could not switch their public page on.
-- WHY: release 3 gave pages an address of their own (tutor_page_addresses), filled from the codes of the day. An address is made afterwards only when a tutor is
-- verified, or is given a company code (automatic codes are off). A tutor verified earlier without a code had no address, so my_public_profile() answered
-- can_be_public = false, the Teaching page showed no switch, and nothing would ever give the address.
-- CHANGED my_public_profile(): can_be_public no longer needs an address (verified and a level families see are enough); 'code' stays null until one is given.
-- CHANGED set_my_public_profile(true): gives the address (ensure_tutor_page_address, from the tutor's name) at the moment the tutor switches the page on.
-- Nobody's page is switched on by this file and no address is made by it. Switching off makes no address.
-- Undo: Drake/programmer/rollbacks/20261212100000_page_address_on_switch_ROLLBACK.sql. Test: supabase/tests/page_address_on_switch.sql.

create or replace function public.my_public_profile()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $function$
declare
  v_code text;
  v_ok boolean;
  v_on boolean;
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  if not exists (select 1 from public.tutor_profiles tp where tp.id = auth.uid()) then return jsonb_build_object('is_tutor', false); end if;
  select a.address into v_code from public.tutor_page_addresses a where a.tutor_id = auth.uid();
  select exists (select 1 from public.tutor_profiles tp where tp.id = auth.uid() and tp.is_verified and tp.current_sub_tier_id not in ('4C', '4D')) into v_ok;
  select coalesce((select x.is_public from public.tutor_public_profile x where x.tutor_id = auth.uid()), false) into v_on;
  -- a page is only live where it has an address to open it with
  return jsonb_build_object('is_tutor', true, 'code', v_code, 'can_be_public', v_ok, 'is_public', v_on and v_ok and v_code is not null);
end;
$function$;

create or replace function public.set_my_public_profile(p_public boolean)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_me jsonb;
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  v_me := public.my_public_profile();
  if coalesce((v_me ->> 'is_tutor')::boolean, false) is not true then raise exception 'Only a tutor has a public page' using errcode = '42501'; end if;
  if p_public is true then
    if coalesce((v_me ->> 'can_be_public')::boolean, false) is not true then
      raise exception 'Your page can be switched on once you are approved';
    end if;
    if public.ensure_tutor_page_address(auth.uid()) is null then
      raise exception 'Your page address could not be made';
    end if;
    insert into public.tutor_public_profile (tutor_id, is_public, consent_at, withdrawn_at, basis, basis_at, updated_at)
    values (auth.uid(), true, now(), null, 'switched on by the tutor, after the tick', now(), now())
    on conflict (tutor_id) do update set is_public = true, consent_at = now(), withdrawn_at = null,
      basis = 'switched on by the tutor, after the tick', basis_at = now(), updated_at = now();
  else
    insert into public.tutor_public_profile (tutor_id, is_public, withdrawn_at, updated_at) values (auth.uid(), false, null, now())
    on conflict (tutor_id) do update set is_public = false, withdrawn_at = case when public.tutor_public_profile.is_public then now() else public.tutor_public_profile.withdrawn_at end, updated_at = now();
  end if;
end;
$function$;
