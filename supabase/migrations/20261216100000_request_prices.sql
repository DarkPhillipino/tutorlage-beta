-- THE TUTOR'S PRICE ON REQUESTS, AND A PRICE THE FAMILY NAMES (PM line 128 F4; Economist report of 30 Nov, C1 rules 1 to 3). NOT APPLIED to production.
-- Both parts are off by default, and each also needs the price slider (which needs commission to the cent).
--   price_on_requests_enabled: a request addressed to one tutor (not only a booking from their page) costs the tutor's own price, where they chose one at the
--     level asked for.
--   family_price_enabled: on a request that a tutor has to accept, the family may name a whole-rand price an hour, from the lowest level price (R50) up to
--     what the request would cost without naming one. A tutor accepts it or leaves it. Never on a booking from a tutor's page or a monthly plan (those are
--     confirmed without the tutor accepting). No discount code comes off a named price. The commission follows the price, as for any price below the level's.
--
--   NEW settings  price_on_requests_enabled, family_price_enabled (both false)
--   NEW           session_requests.family_price_rand; functions price_on_requests_on, family_price_on, family_price_range, request_price_options,
--                 family_named_requests, request_keep_family_price (trigger zz_request_keep_family_price)
--   CHANGED       guard_session_request_insert, promo_take_use, resend_request_to_anyone, resend_request_without_card
-- Undo: Drake/programmer/rollbacks/20261216100000_request_prices_ROLLBACK.sql. Test: supabase/tests/request_prices.sql.

insert into public.system_settings (setting_key, setting_value, description) values
  ('price_on_requests_enabled', 'false'::jsonb, 'A request addressed to one tutor costs the tutor''s own price, where they chose one. Needs the price slider.'),
  ('family_price_enabled', 'false'::jsonb, 'A family may name its own price an hour (from R50) on a request a tutor has to accept. Needs the price slider.')
on conflict (setting_key) do nothing;

alter table public.session_requests add column if not exists family_price_rand integer check (family_price_rand > 0);

-- The three below are asked by guard_session_request_insert, which runs with the family's own rights.
create or replace function public.price_on_requests_on()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select s.setting_value = 'true'::jsonb from public.system_settings s where s.setting_key = 'price_on_requests_enabled'), false)
     and public.price_slider_on();
$$;
revoke all on function public.price_on_requests_on() from public, anon;
grant execute on function public.price_on_requests_on() to authenticated;

create or replace function public.family_price_on()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select s.setting_value = 'true'::jsonb from public.system_settings s where s.setting_key = 'family_price_enabled'), false)
     and public.price_slider_on();
$$;
revoke all on function public.family_price_on() from public, anon;
grant execute on function public.family_price_on() to authenticated;

-- For a request at a level, to one tutor or to anyone: the lowest price that can be named, what it costs without naming one, and the tutor's own price where
-- that is what it costs. No row for an unknown level.
create or replace function public.family_price_range(p_level text, p_tutor uuid)
returns table (floor_rand integer, ceiling_rand integer, tutor_price integer)
language sql
stable
security definer
set search_path = public
as $$
  select (select ceil(min(p.price))::integer from public.price_slider_points() p), floor(coalesce(o.own, s.max_allowed_rate))::integer, o.own::integer
    from public.sub_tier_definitions s
    cross join lateral (select case when p_tutor is not null and public.price_on_requests_on() then public.tutor_chosen_price(p_tutor, s.id) end as own) o
   where s.id = p_level and s.max_allowed_rate is not null;
$$;
revoke all on function public.family_price_range(text, uuid) from public, anon;
grant execute on function public.family_price_range(text, uuid) to authenticated;

-- What the request screen asks. Closed: the price shown stays the level price and no price can be named.
create or replace function public.request_price_options(p_level text, p_tutor uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  r record;
  v_named boolean;
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  select * into r from public.family_price_range(p_level, p_tutor);
  if not found then
    return jsonb_build_object('open', false);
  end if;
  v_named := public.family_price_on() and r.ceiling_rand > r.floor_rand;
  if r.tutor_price is null and not v_named then
    return jsonb_build_object('open', false);
  end if;
  return jsonb_build_object('open', true, 'tutor_price', r.tutor_price, 'named', v_named, 'min', r.floor_rand, 'max', r.ceiling_rand);
end
$$;
revoke all on function public.request_price_options(text, uuid) from public, anon;
grant execute on function public.request_price_options(text, uuid) to authenticated;

-- Which of the requests the calling tutor can accept carry a price the family named.
create or replace function public.family_named_requests()
returns table (id uuid, price_rand integer)
language sql
stable
security definer
set search_path = public
as $$
  select r.id, r.family_price_rand from public.session_requests r
   where r.family_price_rand is not null and r.status = 'pending' and r.id in (select q.id from public.available_requests_for_tutor() q);
$$;
revoke all on function public.family_named_requests() from public, anon;
grant execute on function public.family_named_requests() to authenticated;

create or replace function public.request_keep_family_price()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user in ('authenticated', 'anon') then
    new.family_price_rand := old.family_price_rand;
  end if;
  return new;
end
$$;
revoke all on function public.request_keep_family_price() from public, anon, authenticated;
drop trigger if exists zz_request_keep_family_price on public.session_requests;
create trigger zz_request_keep_family_price before update on public.session_requests
  for each row execute function public.request_keep_family_price();

do $f4$
declare
  f record;
  c record;
  v_def text;
  v_start text;
  v_role text;
begin
  create temporary table if not exists tl_patches_f4 (fn text, n integer, old text, new text, grants text[]) on commit drop;
  delete from tl_patches_f4;
  insert into tl_patches_f4 values
      ($p$public.guard_session_request_insert()$p$, 1, $p$  v_problem text;
$p$, $p$  v_problem text;
  v_named record;  /* F4 */
$p$, null::text[]),
      ($p$public.guard_session_request_insert()$p$, 2, $p$  if coalesce(new.via_tutor_page, false) and new.requested_tutor_id is not null and new.min_sub_tier_id is not null then  /* F2s: the tutor's own price on their page */
$p$, $p$  if (coalesce(new.via_tutor_page, false) or public.price_on_requests_on() /* F4: also on a request addressed to them */) and new.requested_tutor_id is not null and new.min_sub_tier_id is not null then  /* F2s: the tutor's own price on their page */
$p$, null::text[]),
      ($p$public.guard_session_request_insert()$p$, 3, $p$  new.currency_code := trim(v_currency);
$p$, $p$  if new.family_price_rand is not null then  /* F4: a price the family names, on a request a tutor accepts or leaves */
    if not public.family_price_on() then
      raise exception 'Naming your own price is not open';
    end if;
    if coalesce(new.via_tutor_page, false) or new.min_sub_tier_id is null then
      raise exception 'You can name a price only on a request that a tutor has to accept';
    end if;
    select * into v_named from public.family_price_range(new.min_sub_tier_id, new.requested_tutor_id);
    if new.family_price_rand < v_named.floor_rand or new.family_price_rand > v_named.ceiling_rand then
      raise exception 'Name a price from R% to R% an hour', v_named.floor_rand, v_named.ceiling_rand;
    end if;
    if new.family_price_rand = v_named.ceiling_rand then
      new.family_price_rand := null;   -- what the request costs anyway
    else
      new.charged_amount := round(new.family_price_rand * new.duration_hours);
    end if;
  end if;
  new.currency_code := trim(v_currency);
$p$, null::text[]),
      ($p$public.promo_take_use(uuid, uuid, integer)$p$, 1, $p$  perform 1 from public.profiles where id = p_payer for update;
$p$, $p$  perform 1 from public.profiles where id = p_payer for update;
  if exists (select 1 from public.session_requests r where r.id = p_request and r.family_price_rand is not null) then  /* F4 */
    return 0;  -- no discount code comes off a price the family named
  end if;
$p$, null::text[]),
      ($p$public.resend_request_to_anyone(uuid)$p$, 1, $p$    card_check_refund_status, resent_from
  ) values (
$p$, $p$    card_check_refund_status, resent_from, family_price_rand /* F4 */
  ) values (
$p$, null::text[]),
      ($p$public.resend_request_to_anyone(uuid)$p$, 2, $p$    'carried over from the first request', v_req.id
$p$, $p$    'carried over from the first request', v_req.id, v_req.family_price_rand /* F4 */
$p$, null::text[]),
      ($p$public.resend_request_without_card(uuid)$p$, 1, $p$    free_session, paid_from_wallet, wallet_hold_rand
  ) values (
$p$, $p$    free_session, paid_from_wallet, wallet_hold_rand, family_price_rand /* F4 */
  ) values (
$p$, null::text[]),
      ($p$public.resend_request_without_card(uuid)$p$, 2, $p$    v_req.free_session, not v_req.free_session, v_amount
$p$, $p$    v_req.free_session, not v_req.free_session, v_amount, v_req.family_price_rand /* F4 */
$p$, null::text[]);
  for f in select p.fn, min(p.grants) as grants from tl_patches_f4 p group by p.fn order by p.fn loop
    v_def := pg_get_functiondef(f.fn::regprocedure);
    v_start := v_def;
    for c in select * from tl_patches_f4 p where p.fn = f.fn order by p.n  loop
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
  drop table tl_patches_f4;
end
$f4$;
