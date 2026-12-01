-- A TUTOR CHANGES THEIR PRICE AT MOST ONCE IN 30 DAYS (PM line 128 F9; Economist report of 30 Nov, C1 rule 6: otherwise cutting the price beats using a
-- code). NOT APPLIED to production; it has no effect while the price slider is off.
--
-- A return to the level price counts as a change. Asking for the price already in force changes nothing. The top of the slider IS the level price (it is kept
-- as "no price of their own", so it follows the level). The next change is allowed from the South African day 30 days after the last one, and the refusal
-- and the screen say that date. A level change by Tutorlage is not a price change.
--
--   NEW setting  tutor_price_change_days (30; 0 switches the limit off)
--   CHANGED      my_price_options (adds change_days and change_from), set_my_price
-- Undo: Drake/programmer/rollbacks/20261214100000_price_change_limit_ROLLBACK.sql. Test: supabase/tests/price_change_limit.sql.

insert into public.system_settings (setting_key, setting_value, description) values
  ('tutor_price_change_days', '30'::jsonb, 'A tutor may change their own price once in this many days (a return to the level price counts). 0: no limit.')
on conflict (setting_key) do nothing;

-- The first South African day on which this tutor may change again; empty where they may change today.
create or replace function public.tutor_price_change_from(p_tutor uuid)
returns date
language sql
stable
security definer
set search_path = public
as $$
  select x.next_day
    from (select (c.changed_at at time zone 'Africa/Johannesburg')::date + greatest(public.wallet_int_setting('tutor_price_change_days', 30), 0) as next_day
            from public.tutor_chosen_prices c where c.tutor_id = p_tutor) x
   where x.next_day > (now() at time zone 'Africa/Johannesburg')::date;
$$;
revoke all on function public.tutor_price_change_from(uuid) from public, anon, authenticated;

create or replace function public.my_price_options()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  t record;
  v_min numeric;
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  select tp.is_verified, tp.current_sub_tier_id as level, s.max_allowed_rate as max into t
    from public.tutor_profiles tp left join public.sub_tier_definitions s on s.id = tp.current_sub_tier_id where tp.id = auth.uid();
  select min(p.price) into v_min from public.price_slider_points() p;
  if not public.price_slider_on() or t.level is null or not coalesce(t.is_verified, false) or t.max is null or t.max <= v_min then
    return jsonb_build_object('open', false);
  end if;
  return jsonb_build_object('open', true, 'level', t.level, 'min', trim_scale(v_min), 'max', trim_scale(t.max),
    'chosen', (select c.price_rand from public.tutor_chosen_prices c where c.tutor_id = auth.uid() and c.price_rand between v_min and t.max),
    'points', (select jsonb_agg(jsonb_build_object('price', trim_scale(p.price), 'rand', trim_scale(p.rand)) order by p.price) from public.price_slider_points() p where p.price <= t.max),
    'change_days', greatest(public.wallet_int_setting('tutor_price_change_days', 30), 0),
    'change_from', public.tutor_price_change_from(auth.uid()));
end;
$$;
revoke all on function public.my_price_options() from public, anon;
grant execute on function public.my_price_options() to authenticated;

create or replace function public.set_my_price(p_price integer)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  o jsonb;
  v_now integer;
  v_new integer;
  v_from date;
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  perform 1 from public.tutor_profiles where id = auth.uid() for update;
  o := public.my_price_options();
  if not (o ->> 'open')::boolean then
    raise exception 'Setting your own price is not open' using errcode = '55000';
  end if;
  if p_price is not null and (p_price < (o ->> 'min')::numeric or p_price > (o ->> 'max')::numeric) then
    raise exception 'Choose a price from R% to R%', o ->> 'min', o ->> 'max' using errcode = '22023';
  end if;
  v_new := case when p_price < (o ->> 'max')::numeric then p_price end;   -- the top of the slider is the level price
  select c.price_rand into v_now from public.tutor_chosen_prices c where c.tutor_id = auth.uid();
  if v_now is distinct from v_new then
    v_from := public.tutor_price_change_from(auth.uid());
    if v_from is not null then
      raise exception 'You can change your price once in % days. You can change it again from %.', o ->> 'change_days', to_char(v_from, 'FMDD FMMonth YYYY')
        using errcode = '55000', detail = 'price_change_too_soon', hint = v_from::text;
    end if;
    insert into public.tutor_chosen_prices (tutor_id, price_rand) values (auth.uid(), v_new)
    on conflict (tutor_id) do update set price_rand = excluded.price_rand, changed_at = now();
  end if;
  return public.my_price_options();
end;
$$;
revoke all on function public.set_my_price(integer) from public, anon;
grant execute on function public.set_my_price(integer) to authenticated;
