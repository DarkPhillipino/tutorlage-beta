-- PUBLIC PAGES FOR LEVELS 4C AND 4D (CEO, 11 Dec 2026: "allow them to get a public page"). Until now a tutor at 4C or 4D could not have a public page: the switch
-- said "once you are approved" even when she was approved, and approval never switched her page on. This removes that one condition from the three functions
-- that held it, copied from production as they stand (11 Dec 2026). Nothing else in them changes. The family price list (available_price_levels) still leaves
-- 4C and 4D out: this is the public page only.
-- Then, as approval would have done: a verified 4C or 4D tutor who never had a page row gets her page switched on with the usual notice (on 11 Dec 2026 that is
-- one test account). A tutor who switched her page off keeps it off.
-- UNDO: put back "not in ('4C', '4D')" in my_public_profile and public_tutor_page, and "or new.current_sub_tier_id in ('4C', '4D')" in tutor_public_page_on_verified.

CREATE OR REPLACE FUNCTION public.my_public_profile()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_code text;
  v_ok boolean;
  v_on boolean;
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  if not exists (select 1 from public.tutor_profiles tp where tp.id = auth.uid()) then return jsonb_build_object('is_tutor', false); end if;
  select a.address into v_code from public.tutor_page_addresses a where a.tutor_id = auth.uid();
  select exists (select 1 from public.tutor_profiles tp where tp.id = auth.uid() and tp.is_verified) into v_ok;
  select coalesce((select x.is_public from public.tutor_public_profile x where x.tutor_id = auth.uid()), false) into v_on;
  -- a page is only live where it has an address to open it with
  return jsonb_build_object('is_tutor', true, 'code', v_code, 'can_be_public', v_ok, 'is_public', v_on and v_ok and v_code is not null);
end;
$function$;

CREATE OR REPLACE FUNCTION public.public_tutor_page(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_tutor uuid; v_code text; v_first text; v_level text; v_tier text; v_tier_id integer; v_line text; v_price numeric; v_cur text; v_hours text; v_basis jsonb; v_offer public.promo_codes;
begin
  select a.tutor_id, a.address into v_tutor, v_code from public.tutor_page_addresses a where a.address = public.promo_normalise(p_code);
  if v_tutor is null then return null; end if;
  if not exists (select 1 from public.tutor_public_profile x where x.tutor_id = v_tutor and x.is_public) then return null; end if;
  select s.id, t.public_name, t.id, t.positioning_quote, s.max_allowed_rate, trim(t.currency_code) into v_level, v_tier, v_tier_id, v_line, v_price, v_cur
    from public.tutor_profiles tp join public.sub_tier_definitions s on s.id = tp.current_sub_tier_id join public.tier_definitions t on t.id = s.tier_id where tp.id = v_tutor and tp.is_verified;
  if v_level is null then return null; end if;
  v_price := coalesce(public.tutor_chosen_price(v_tutor, v_level), v_price);  /* F2s */
  select coalesce(nullif(split_part(btrim(coalesce(p.full_name, '')), ' ', 1), ''), 'A Tutorlage tutor') into v_first from public.profiles p where p.id = v_tutor;
  v_hours := public.tutor_hours_in_words(v_tutor);
  v_basis := public.tutor_level_basis(v_tutor);
  -- The tier's line speaks of a record or a qualification: shown for the first tier, for a level reached by record, and where the tutor's own credential belongs to this tier.
  if not (v_tier_id = 1 or coalesce(v_basis ->> 'kind', '') = 'record' or coalesce((v_basis ->> 'tier_id')::integer, 0) = v_tier_id) then v_line := null; end if;
  v_offer := public.promo_find_open_code(public.promo_normalise(v_code));
  return jsonb_build_object('code', v_code, 'first_name', coalesce(public.display_name_part(v_first), 'A Tutorlage tutor'), 'level_id', v_level, 'level_name', v_tier, 'tier_line', v_line, 'price', v_price, 'currency', v_cur,
    'basis', v_basis - 'tier_id', 'discount', case when v_offer.id is null then null else jsonb_build_object('percent', v_offer.percent_off, 'lessons', v_offer.uses_per_account) end,
    'subjects', coalesce((select jsonb_agg(jsonb_build_object('subject', x.subject_name, 'min_grade', x.min_grade_level, 'max_grade', x.max_grade_level) order by x.subject_name, x.min_grade_level)
        from (select distinct c.subject_name, c.min_grade_level, c.max_grade_level from public.tutor_subject_competencies c where c.tutor_id = v_tutor and c.verification_status = 'verified') x), '[]'::jsonb),
    'hours', v_hours, 'taking_requests', v_hours is not null, 'books_on_confirm', public.tutor_books_on_confirm(v_tutor), 'plans', public.tutor_plan_on(v_tutor),
    'photo', (select ph.photo_data from public.tutor_photo ph where ph.tutor_id = v_tutor and ph.status = 'approved'));
end; $function$;

CREATE OR REPLACE FUNCTION public.tutor_public_page_on_verified()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_code text;
begin
  begin
    if new.current_sub_tier_id is null then return null; end if;
    v_code := public.ensure_tutor_page_address(new.id);
    if v_code is null then return null; end if;
    insert into public.tutor_public_profile (tutor_id, is_public, consent_at, withdrawn_at, basis, basis_at, updated_at)
    values (new.id, true, null, null, 'default on under Terms Part B (version 2026-11-24)', now(), now())
    on conflict (tutor_id) do nothing;
    if found then
      insert into public.notifications (profile_id, type, title, body)
      values (new.id, 'public_page_live', 'Your public tutor page is live',
              'Your public tutor page is live: https://tutorlage.com/t/' || v_code || '. Share it on your WhatsApp status. You can switch it off any time on your Teaching page.');
    end if;
  exception when others then
    null;   -- a public page is a convenience; an approval must never fail because of it
  end;
  return null;
end;
$function$;

-- What approval would have done (the trigger runs only when a tutor is first approved): for each verified 4C or 4D tutor with no page row yet, make her
-- address, switch her page on and tell her. Same words and basis as the trigger.
do $catchup$
declare t record; v_code text;
begin
  for t in select tp.id from public.tutor_profiles tp
            where tp.is_verified and tp.current_sub_tier_id in ('4C', '4D')
              and not exists (select 1 from public.tutor_public_profile x where x.tutor_id = tp.id) loop
    v_code := public.ensure_tutor_page_address(t.id);
    continue when v_code is null;
    insert into public.tutor_public_profile (tutor_id, is_public, consent_at, withdrawn_at, basis, basis_at, updated_at)
    values (t.id, true, null, null, 'default on under Terms Part B (version 2026-11-24)', now(), now())
    on conflict (tutor_id) do nothing;
    if found and not public.profile_is_on_safety_hold(t.id) then
      insert into public.notifications (profile_id, type, title, body)
      values (t.id, 'public_page_live', 'Your public tutor page is live',
              'Your public tutor page is live: https://tutorlage.com/t/' || v_code || '. Share it on your WhatsApp status. You can switch it off any time on your Teaching page.');
    end if;
  end loop;
end
$catchup$;
