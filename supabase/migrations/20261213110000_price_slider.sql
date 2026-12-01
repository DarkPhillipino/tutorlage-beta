-- THE PRICE SLIDER, to the rand (PM line 128 F2, second file; design accepted in line 140; Economist report of 30 Nov, C1, C2 and C5). SWITCHED OFF.
-- NOT APPLIED to production. It replaces the unpublished build of 29 Nov (20261201110000_tutor_price_slider), which slid the percentage.
--
-- A verified tutor may set any whole rand from the lowest level price up to their own level's price. OUR RAND (not the percentage) slides evenly between
-- the two nearest level points, a point being a level price and our rand there (the price at the lowest share charged at it). The price decides our
-- commission: a request whose price is the tutor's own keeps that, also when it is sent again. It applies to lessons booked from the tutor's own page
-- (single lessons and monthly plans). Requests a family sends by price level are unchanged. A lesson already asked for keeps its price.
--
-- It works only while BOTH tutor_price_slider_enabled and commission_in_cents_enabled are true (credit and commission must be to the cent).
--
--   NEW setting  tutor_price_slider_enabled (false)
--   NEW table    tutor_chosen_prices (closed to the app; a row is never deleted: back to the level price is an empty price with a new changed_at)
--   NEW column   session_requests.own_price (set when the request is made; nobody using the app can write it)
--   CHANGED      the functions listed in the patch block at the end (each change is marked F2s), and nothing else in them
-- NOT to be switched on before: Terms Part A section 6 and Part B no longer say Tutorlage sets each price, and the commission by price is in the Terms.
-- Undo: Drake/programmer/rollbacks/20261213110000_price_slider_ROLLBACK.sql. Test: supabase/tests/tutor_price_slider.sql.

insert into public.system_settings (setting_key, setting_value, description) values
  ('tutor_price_slider_enabled', 'false'::jsonb,
   'Tutors may set their own price from the lowest level price up to their level''s price, for lessons booked from their page; our rand slides between the level points. Works only while commission_in_cents_enabled is also true. OFF until the PM says; needs new Terms wording first.')
on conflict (setting_key) do nothing;

create table if not exists public.tutor_chosen_prices (
  tutor_id uuid primary key references public.tutor_profiles (id) on delete cascade,
  price_rand integer check (price_rand > 0),   -- empty: the level price
  changed_at timestamptz not null default now()
);
alter table public.tutor_chosen_prices enable row level security;
revoke all on public.tutor_chosen_prices from public, anon, authenticated;

alter table public.session_requests add column if not exists own_price boolean not null default false;

create or replace function public.price_slider_on()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select s.setting_value = 'true'::jsonb from public.system_settings s where s.setting_key = 'tutor_price_slider_enabled'), false)
     and public.commission_in_cents_on();
$$;
revoke all on function public.price_slider_on() from public, anon, authenticated;

-- The level points: each level price and our rand at it (the lowest share where two levels cost the same).
create or replace function public.price_slider_points()
returns table (price numeric, rand numeric)
language sql
stable
security definer
set search_path = public
as $$
  select s.max_allowed_rate::numeric, s.max_allowed_rate::numeric * min(s.commission_rate_pct)::numeric / 100
    from public.sub_tier_definitions s
   where s.max_allowed_rate > 0 and s.commission_rate_pct is not null
   group by s.max_allowed_rate order by 1;
$$;
revoke all on function public.price_slider_points() from public, anon, authenticated;

-- An hourly price kept inside the points. Empty for an empty price.
create or replace function public.price_slider_hour(p_price numeric)
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select case when p_price is not null then least(greatest(p_price, min(p.price)), max(p.price)) end from public.price_slider_points() p;
$$;
revoke all on function public.price_slider_hour(numeric) from public, anon, authenticated;

-- Our rand on a one-hour lesson at a price, unrounded: the point's own, or evenly between the two nearest points. Empty outside the points.
create or replace function public.price_slider_rand(p_price numeric)
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  with lo as (select p.price, p.rand from public.price_slider_points() p where p.price <= p_price order by p.price desc limit 1),
       hi as (select p.price, p.rand from public.price_slider_points() p where p.price >= p_price order by p.price limit 1)
  select case when hi.price = lo.price then lo.rand else lo.rand + (p_price - lo.price) * (hi.rand - lo.rand) / (hi.price - lo.price) end
    from lo, hi;
$$;
revoke all on function public.price_slider_rand(numeric) from public, anon, authenticated;

-- Our commission, unrounded, on a list amount, for a lesson whose own price is p_charged over p_hours: the amount's share is our rand at the hourly price
-- divided by that price. Multiplied before dividing, so a one-hour lesson gives exactly the rand at its price.
create or replace function public.price_slider_commission(p_list numeric, p_charged numeric, p_hours numeric)
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select p_list * public.price_slider_rand(x.hour) / x.hour
    from (select public.price_slider_hour(p_charged / nullif(p_hours, 0)) as hour) x;
$$;
revoke all on function public.price_slider_commission(numeric, numeric, numeric) from public, anon, authenticated;

-- The price a tutor chose, where it counts for a booking at this level: switched on, approved, their own level, and inside the range. The booking step
-- runs with the family's rights, so signed-in people may ask (the price is on the tutor's page).
create or replace function public.tutor_chosen_price(p_tutor uuid, p_level text)
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select c.price_rand::numeric
    from public.tutor_chosen_prices c
    join public.tutor_profiles t on t.id = c.tutor_id and t.is_verified and t.current_sub_tier_id = p_level
    join public.sub_tier_definitions s on s.id = t.current_sub_tier_id
   where c.tutor_id = p_tutor
     and public.price_slider_on()
     and c.price_rand <= s.max_allowed_rate
     and c.price_rand >= (select min(p.price) from public.price_slider_points() p);
$$;
revoke all on function public.tutor_chosen_price(uuid, text) from public, anon;
grant execute on function public.tutor_chosen_price(uuid, text) to authenticated;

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
    'points', (select jsonb_agg(jsonb_build_object('price', trim_scale(p.price), 'rand', trim_scale(p.rand)) order by p.price) from public.price_slider_points() p where p.price <= t.max));
end;
$$;
revoke all on function public.my_price_options() from public, anon;
grant execute on function public.my_price_options() to authenticated;

-- An empty price: back to the level price. The row stays, with the time of the change.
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
  select c.price_rand into v_now from public.tutor_chosen_prices c where c.tutor_id = auth.uid();
  if v_now is distinct from p_price then
    insert into public.tutor_chosen_prices (tutor_id, price_rand) values (auth.uid(), p_price)
    on conflict (tutor_id) do update set price_rand = excluded.price_rand, changed_at = now();
  end if;
  return public.my_price_options();
end;
$$;
revoke all on function public.set_my_price(integer) from public, anon;
grant execute on function public.set_my_price(integer) to authenticated;

-- Whether a request is at a tutor's own price is fixed when it is made, after the booking step has set the amount (the name sorts after it): a price that is
-- not the level's, while the slider is on, or the same request sent again. Such a request is always worked to the cent.
create or replace function public.request_set_own_price()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  new.own_price := new.min_sub_tier_id is not null and coalesce(new.duration_hours, 0) > 0
    and exists (select 1 from public.sub_tier_definitions s where s.id = new.min_sub_tier_id and new.charged_amount is distinct from round(s.max_allowed_rate * new.duration_hours))
    and (public.price_slider_on() or exists (select 1 from public.session_requests r where r.id = new.resent_from and r.own_price));
  if new.own_price then
    new.in_cents := true;
  end if;
  return new;
end
$$;
revoke all on function public.request_set_own_price() from public, anon, authenticated;
drop trigger if exists zz_request_set_own_price on public.session_requests;
create trigger zz_request_set_own_price before insert on public.session_requests for each row execute function public.request_set_own_price();

create or replace function public.request_keep_own_price()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user in ('authenticated', 'anon') then
    new.own_price := old.own_price;
  end if;
  return new;
end
$$;
revoke all on function public.request_keep_own_price() from public, anon, authenticated;
drop trigger if exists zz_request_keep_own_price on public.session_requests;
create trigger zz_request_keep_own_price before update on public.session_requests for each row execute function public.request_keep_own_price();

-- ---- the functions that change, one piece at a time (each piece carries the mark F2s; running the file again changes nothing) -----------------------------
do $f2s$
declare
  f record;
  c record;
  v_def text;
  v_start text;
  v_role text;
begin
  create temporary table if not exists tl_patches_f2s (fn text, n integer, old text, new text, grants text[]) on commit drop;
  delete from tl_patches_f2s;
  insert into tl_patches_f2s values
      ($p$public.guard_session_request_insert()$p$, 1, $p$  new.charged_amount := round(v_price * new.duration_hours);  -- WALLET BOOKING rounding (CEO, 2 Nov 2026): whole rands, nearest rand
$p$, $p$  new.charged_amount := round(v_price * new.duration_hours);  -- WALLET BOOKING rounding (CEO, 2 Nov 2026): whole rands, nearest rand
  if coalesce(new.via_tutor_page, false) and new.requested_tutor_id is not null and new.min_sub_tier_id is not null then  /* F2s: the tutor's own price on their page */
    v_price := public.tutor_chosen_price(new.requested_tutor_id, new.min_sub_tier_id);
    if v_price is not null then
      new.charged_amount := round(v_price * new.duration_hours);
    end if;
  end if;
$p$, null::text[]),
      ($p$public.request_commission_pct(uuid, integer)$p$, 1, $p$  select coalesce(
    (select s.commission_rate_pct from public.session_requests r$p$, $p$  select coalesce(
    (select round(public.price_slider_commission(100, r.charged_amount, r.duration_hours), 2) from public.session_requests r where r.id = p_request_id and r.own_price),  /* F2s */
    (select s.commission_rate_pct from public.session_requests r$p$, null::text[]),
      ($p$public.request_commission_rand(uuid, integer, numeric, integer)$p$, 1, $p$  select round(p_list * public.request_commission_pct(r.id, p_tutor_tier) / 100, case when r.in_cents then 2 else p_places end)
$p$, $p$  select round(case when r.own_price then public.price_slider_commission(p_list, r.charged_amount, r.duration_hours)  /* F2s: the slid rand, not the rounded percentage */
                    else p_list * public.request_commission_pct(r.id, p_tutor_tier) / 100 end, case when r.in_cents then 2 else p_places end)
$p$, null::text[]),
      ($p$public.tutor_commission_rand(uuid, numeric)$p$, 1, $p$  select round(p_list * s.commission_rate_pct / 100, case when public.commission_in_cents_on() then 2 else 0 end)
$p$, $p$  select round(coalesce(public.price_slider_commission(p_list, public.tutor_chosen_price(p_tutor, s.id), 1), p_list * s.commission_rate_pct / 100) /* F2s */,
               case when public.commission_in_cents_on() then 2 else 0 end)
$p$, null::text[]),
      ($p$public.my_discount_codes()$p$, 1, $p$  v_price := round(t.max_allowed_rate)::integer;
$p$, $p$  v_price := round(coalesce(public.tutor_chosen_price(v_uid, (select x.current_sub_tier_id from public.tutor_profiles x where x.id = v_uid)), t.max_allowed_rate))::integer;  /* F2s */
$p$, null::text[]),
      ($p$public.tutor_code_preview(integer)$p$, 1, $p$  select round(s.max_allowed_rate)::integer, s.commission_rate_pct into v_price, v_pct
$p$, $p$  select round(coalesce(public.tutor_chosen_price(v_uid, s.id), s.max_allowed_rate))::integer /* F2s */, s.commission_rate_pct into v_price, v_pct
$p$, null::text[]),
      ($p$public.tutor_code_tell_short(uuid, integer, integer)$p$, 1, $p$  select round(s.max_allowed_rate)::integer, s.commission_rate_pct into v_price, v_pct
$p$, $p$  select round(coalesce(public.tutor_chosen_price(p_tutor, s.id), s.max_allowed_rate))::integer /* F2s */, s.commission_rate_pct into v_price, v_pct
$p$, null::text[]),
      ($p$public.public_tutor_page(text)$p$, 1, $p$  if v_level is null then return null; end if;
$p$, $p$  if v_level is null then return null; end if;
  v_price := coalesce(public.tutor_chosen_price(v_tutor, v_level), v_price);  /* F2s */
$p$, null::text[]),
      ($p$public.my_plan_settings()$p$, 1, $p$(select round(d.max_allowed_rate)::integer from$p$, $p$(select round(coalesce(public.tutor_chosen_price(x.id, d.id), d.max_allowed_rate))::integer /* F2s */ from$p$, null::text[]),
      ($p$public.request_custom_plan(uuid, uuid, uuid, text, date, timestamp with time zone[], integer, text, text, text)$p$, 1, $p$select round(s.max_allowed_rate)::integer into v_list from public.sub_tier_definitions s where s.id = v_level;$p$, $p$select round(coalesce(public.tutor_chosen_price(p_tutor, s.id), s.max_allowed_rate))::integer /* F2s */ into v_list from public.sub_tier_definitions s where s.id = v_level;$p$, null::text[]),
      ($p$public.accept_session_request(uuid)$p$, 1, $p$    select commission_rate_pct into v_commission from public.tier_definitions where id = coalesce(v_req.tier_id, v_tutor.current_tier_id);
  end if;
$p$, $p$    select commission_rate_pct into v_commission from public.tier_definitions where id = coalesce(v_req.tier_id, v_tutor.current_tier_id);
  end if;
  if v_req.own_price then v_commission := public.request_commission_pct(p_request_id, v_tutor.current_tier_id); end if;  /* F2s */
$p$, null::text[]),
      ($p$public.accept_session_request(uuid)$p$, 2, $p$    v_commission, v_req.charged_amount, round(v_req.charged_amount * (1 - v_commission / 100), 2),
$p$, $p$    v_commission, v_req.charged_amount, case when v_req.own_price then v_req.charged_amount - public.request_commission_rand(p_request_id, v_tutor.current_tier_id, v_req.charged_amount, 2)
                                             else round(v_req.charged_amount * (1 - v_commission / 100), 2) end /* F2s */,
$p$, null::text[]),
      ($p$public.available_requests_for_tutor()$p$, 1, $p$         s.commission_rate_pct,
$p$, $p$         case when r.own_price then public.request_commission_pct(r.id, tp.current_tier_id) else s.commission_rate_pct end /* F2s */,
$p$, null::text[]),
      ($p$public.available_requests_for_tutor()$p$, 2, $p$case when r.in_cents then trim_scale($p$, $p$case when r.in_cents or r.own_price /* F2s */ then trim_scale($p$, null::text[]);
  for f in select p.fn, min(p.grants) as grants from tl_patches_f2s p group by p.fn order by p.fn loop
    v_def := pg_get_functiondef(f.fn::regprocedure);
    v_start := v_def;
    for c in select * from tl_patches_f2s p where p.fn = f.fn order by p.n  loop
      if position(c.new in v_def) > 0 then
        continue;  -- already as wanted
      end if;
      if (length(v_def) - length(replace(v_def, c.old, ''))) / length(c.old) <> 1 then
        raise exception '% is not the expected version (change %): nothing changed', f.fn, c.n;
      end if;
      v_def := replace(v_def, c.old, c.new);
    end loop;
    if v_def = v_start then
      continue;
    end if;
    if f.grants is null then
      execute v_def;
    else
      -- the answer's shape changes, so the function is made again, and given exactly the rights it had
      execute 'drop function ' || f.fn;
      execute v_def;
      execute 'revoke all on function ' || f.fn || ' from public, anon, authenticated, service_role';
      foreach v_role in array f.grants loop
        execute 'grant execute on function ' || f.fn || ' to ' || quote_ident(v_role);
      end loop;
    end if;
  end loop;
  drop table tl_patches_f2s;
end
$f2s$;
