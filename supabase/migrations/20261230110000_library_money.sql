-- Tutorlage Library, foundations 2 of 3 (L3 subscription, L5 ledger): money, on a MOCK provider only.
-- No webhook route, no real provider, no price, no payout. The ledger is append-only, in integer cents with a currency; a correction is a new, linked line.

create table if not exists public.library_ledger (
  id uuid primary key default gen_random_uuid(),
  entry_no bigint generated always as identity,
  kind text not null check (kind in ('gross', 'publisher_share', 'platform_share', 'ad_revenue', 'adjustment')),
  state text not null check (state in ('estimated', 'recognised', 'paid')),
  order_id uuid references public.library_orders(id) on delete restrict,
  publisher_id uuid references public.library_publishers(id) on delete restrict,
  work_id uuid references public.library_works(id) on delete restrict,
  agreement_id uuid references public.library_agreements(id) on delete restrict,
  amount_cents bigint not null check (amount_cents <> 0),      -- negative only for a reversal or an adjustment
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  reverses uuid references public.library_ledger(id) on delete restrict,
  idempotency_key text not null unique check (char_length(idempotency_key) between 3 and 260),
  note text,
  created_at timestamptz not null default now(),
  constraint library_ledger_negative_is_linked check (amount_cents > 0 or reverses is not null or kind = 'adjustment')
);
create index if not exists library_ledger_order on public.library_ledger (order_id);
create index if not exists library_ledger_publisher on public.library_ledger (publisher_id, currency);
alter table public.library_ledger enable row level security;
revoke all on public.library_ledger from public, anon, authenticated, service_role;

create or replace function public.library_ledger_append_only()
returns trigger language plpgsql set search_path = public as $$
begin
  raise exception 'ledger_is_append_only: add a reversing line' using errcode = '55000';
end;
$$;
drop trigger if exists library_ledger_no_change on public.library_ledger;
create trigger library_ledger_no_change before update or delete on public.library_ledger for each row execute function public.library_ledger_append_only();
drop trigger if exists library_ledger_no_truncate on public.library_ledger;
create trigger library_ledger_no_truncate before truncate on public.library_ledger for each statement execute function public.library_ledger_append_only();

-- who may pay: a signed-in adult. A missing date of birth is not an adult.
create or replace function public.library_require_adult_reader()
returns uuid language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := auth.uid();
begin
  if v_me is null or not public.library_switch('library_enabled') then
    raise exception 'library_not_available' using errcode = '55000';
  end if;
  if not exists (select 1 from public.profiles p where p.id = v_me and p.date_of_birth is not null and p.date_of_birth <= (current_date - interval '18 years')::date) then
    raise exception 'adult_needed_to_pay' using errcode = '42501';
  end if;
  return v_me;
end;
$$;
revoke all on function public.library_require_adult_reader() from public, anon, authenticated, service_role;

create or replace function public.library_start_purchase(p_edition uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.library_require_adult_reader();
  v_edition public.library_editions;
  v_offer public.library_offers;
  v_agreement uuid;
  v_id uuid;
begin
  select * into v_edition from public.library_editions e where e.id = p_edition and e.status = 'published';
  if v_edition.id is null or public.library_taken_down(v_edition.work_id) or not public.library_floor_ok(v_edition.id) then
    raise exception 'not_for_sale' using errcode = '55000';
  end if;
  select a.id into v_agreement from public.library_works w
    join public.library_publishers p on p.id = w.publisher_id and p.status = 'active'
    join public.library_agreements a on a.publisher_id = p.id and a.status = 'signed' and a.mode_sale
   where w.id = v_edition.work_id;
  select * into v_offer from public.library_offers o where o.work_id = v_edition.work_id and o.kind = 'sale' and o.status = 'active';
  if v_agreement is null or v_offer.id is null then
    raise exception 'not_for_sale' using errcode = '55000';
  end if;
  if exists (select 1 from public.library_entitlements t where t.reader_id = v_me and t.edition_id = p_edition and t.status = 'active') then
    raise exception 'already_owned' using errcode = '55000';
  end if;
  insert into public.library_orders (reader_id, kind, work_id, edition_id, offer_id, agreement_id, amount_cents, currency)
  values (v_me, 'sale', v_edition.work_id, p_edition, v_offer.id, v_agreement, v_offer.price_cents, v_offer.currency) returning id into v_id;
  return jsonb_build_object('order_id', v_id, 'amount_cents', v_offer.price_cents, 'currency', v_offer.currency, 'provider', 'mock');
end;
$$;

create or replace function public.library_start_subscription(p_plan uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.library_require_adult_reader();
  v_plan public.library_plans;
  v_id uuid;
begin
  select * into v_plan from public.library_plans p where p.id = p_plan and p.status = 'active' and p.effective_from <= now();
  if v_plan.id is null then raise exception 'no_plan' using errcode = '55000'; end if;
  if exists (select 1 from public.library_subscriptions s where s.reader_id = v_me and s.state in ('active', 'cancellation_scheduled') and s.current_period_end > now()) then
    raise exception 'already_subscribed' using errcode = '55000';
  end if;
  insert into public.library_orders (reader_id, kind, plan_id, amount_cents, currency) values (v_me, 'subscription', p_plan, v_plan.price_cents, v_plan.currency) returning id into v_id;
  insert into public.library_subscriptions (reader_id, plan_id, order_id) values (v_me, p_plan, v_id);
  return jsonb_build_object('order_id', v_id, 'amount_cents', v_plan.price_cents, 'currency', v_plan.currency, 'provider', 'mock');
end;
$$;

-- cancelling renewal keeps what is already paid for, to the end of the period
create or replace function public.library_cancel_my_subscription()
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s public.library_subscriptions;
begin
  if auth.uid() is null then raise exception 'not allowed' using errcode = '42501'; end if;
  update public.library_subscriptions set state = 'cancellation_scheduled', updated_at = now()
   where reader_id = auth.uid() and state = 'active' returning * into v_s;
  if v_s.id is null then raise exception 'nothing_to_cancel' using errcode = '55000'; end if;
  return jsonb_build_object('ends_at', v_s.current_period_end);
end;
$$;

-- INTERNAL, the one place a provider's message changes anything. No role may execute it: a future server webhook would be given the right in its own change.
-- Idempotent by (provider, event id); a message that arrives late never takes back a later state; the amount and currency must match the order.
create or replace function public.library_apply_payment_event(p_provider text, p_event_id text, p_order uuid, p_type text, p_amount_cents integer, p_currency text, p_occurred_at timestamptz)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_order public.library_orders;
  v_sub public.library_subscriptions;
  v_event uuid;
  v_publisher uuid;
  v_bps integer;
  v_share bigint;
  v_gross bigint;
  v_share_total bigint;
  v_back bigint;
  v_key text;
  v_end timestamptz;
  v_out text := 'applied';
begin
  if p_type not in ('pending', 'paid', 'renewed', 'failed', 'refunded', 'disputed', 'cancel_scheduled', 'expired') or p_occurred_at is null then
    raise exception 'unknown_event' using errcode = '22023';
  end if;
  select * into v_order from public.library_orders o where o.id = p_order for update;
  if v_order.id is null or v_order.provider <> p_provider then raise exception 'unknown_order' using errcode = '22023'; end if;
  insert into public.library_payment_events (provider, event_id, order_id, event_type, amount_cents, currency, occurred_at)
  values (p_provider, p_event_id, p_order, p_type, p_amount_cents, p_currency, p_occurred_at)
  on conflict (provider, event_id) do nothing returning id into v_event;
  if v_event is null then return 'duplicate'; end if;
  if v_order.kind = 'subscription' then
    select * into v_sub from public.library_subscriptions s where s.order_id = p_order for update;
  end if;
  if v_order.work_id is not null then
    select w.publisher_id into v_publisher from public.library_works w where w.id = v_order.work_id;
  end if;

  if p_type in ('paid', 'renewed') then
    if p_amount_cents is distinct from v_order.amount_cents or p_currency is distinct from v_order.currency then
      v_out := 'amount_mismatch';
    elsif v_order.status in ('refunded', 'disputed') or (p_type = 'renewed' and v_order.kind <> 'subscription') then
      v_out := 'ignored';
    else
      update public.library_orders set status = 'paid', paid_at = coalesce(paid_at, p_occurred_at) where id = p_order;
      v_key := case when p_type = 'renewed' then 'renewal:' || p_provider || ':' || p_event_id else 'order:' || p_order::text end;
      insert into public.library_ledger (kind, state, order_id, publisher_id, work_id, agreement_id, amount_cents, currency, idempotency_key)
      values ('gross', 'recognised', p_order, v_publisher, v_order.work_id, v_order.agreement_id, v_order.amount_cents, v_order.currency, 'gross:' || v_key)
      on conflict (idempotency_key) do nothing;
      if found then
        -- a publisher share is written only when the signed agreement holds a figure; nothing is assumed
        select a.publisher_share_bps into v_bps from public.library_agreements a where a.id = v_order.agreement_id;
        if v_bps is not null then
          v_share := (v_order.amount_cents::bigint * v_bps) / 10000;
          if v_share > 0 then
            insert into public.library_ledger (kind, state, order_id, publisher_id, work_id, agreement_id, amount_cents, currency, idempotency_key)
            values ('publisher_share', 'recognised', p_order, v_publisher, v_order.work_id, v_order.agreement_id, v_share, v_order.currency, 'publisher:' || v_key);
          end if;
          if v_order.amount_cents - v_share > 0 then
            insert into public.library_ledger (kind, state, order_id, publisher_id, work_id, agreement_id, amount_cents, currency, idempotency_key)
            values ('platform_share', 'recognised', p_order, v_publisher, v_order.work_id, v_order.agreement_id, v_order.amount_cents - v_share, v_order.currency, 'platform:' || v_key);
          end if;
        end if;
      end if;
      if v_order.kind = 'sale' then
        if v_order.reader_id is not null then
          insert into public.library_entitlements (reader_id, work_id, edition_id, source, order_id)
          values (v_order.reader_id, v_order.work_id, v_order.edition_id, 'purchase', p_order)
          on conflict (reader_id, edition_id) where status = 'active' do nothing;
        end if;
      else
        select p_occurred_at + case pl.billing_interval when 'year' then interval '1 year' else interval '1 month' end into v_end
          from public.library_plans pl where pl.id = v_order.plan_id;
        update public.library_subscriptions
           set state = case when state = 'cancellation_scheduled' and p_type = 'paid' then state else 'active' end,
               current_period_end = greatest(coalesce(current_period_end, v_end), v_end),
               last_event_at = greatest(coalesce(last_event_at, p_occurred_at), p_occurred_at), updated_at = now()
         where order_id = p_order;
      end if;
    end if;

  elsif p_type in ('pending', 'failed') then
    if v_order.status in ('checkout_created', 'pending') then
      update public.library_orders set status = p_type where id = p_order;
      update public.library_subscriptions set state = p_type, updated_at = now() where order_id = p_order and state in ('checkout_created', 'pending');
    elsif p_type = 'failed' and v_sub.id is not null and v_order.status = 'paid' and p_occurred_at > v_sub.last_event_at then
      update public.library_subscriptions set state = 'failed', updated_at = now(), last_event_at = p_occurred_at where id = v_sub.id and state in ('active', 'cancellation_scheduled');
    else
      v_out := 'ignored';
    end if;

  elsif p_type in ('refunded', 'disputed') then
    select coalesce(sum(l.amount_cents) filter (where l.kind = 'gross'), 0), coalesce(sum(l.amount_cents) filter (where l.kind = 'publisher_share'), 0)
      into v_gross, v_share_total from public.library_ledger l where l.order_id = p_order;
    v_back := coalesce(p_amount_cents, v_gross);
    if v_gross = 0 then
      -- the money was never recorded here (the message overtook the payment): nothing to reverse, and the payment must not grant later
      update public.library_orders set status = p_type where id = p_order;
      update public.library_subscriptions set state = p_type, updated_at = now() where order_id = p_order;
      v_out := 'closed_without_money';
    elsif p_currency is distinct from v_order.currency or v_back <= 0 or v_back > v_gross then
      v_out := 'amount_mismatch';
    else
      v_share := case when v_share_total = 0 then 0 when v_back = v_gross then v_share_total else (v_share_total * v_back) / v_gross end;
      insert into public.library_ledger (kind, state, order_id, publisher_id, work_id, agreement_id, amount_cents, currency, reverses, idempotency_key, note)
      select o.kind, 'recognised', p_order, o.publisher_id, o.work_id, o.agreement_id,
             -(case o.kind when 'gross' then v_back when 'publisher_share' then v_share else v_back - v_share end), o.currency, o.id,
             'back:' || p_provider || ':' || p_event_id || ':' || o.kind, p_type
        from (select distinct on (l.kind) l.* from public.library_ledger l where l.order_id = p_order and l.reverses is null order by l.kind, l.entry_no desc) o
       where (case o.kind when 'gross' then v_back when 'publisher_share' then v_share when 'platform_share' then case when v_share_total > 0 or exists (
                select 1 from public.library_ledger x where x.order_id = p_order and x.kind = 'platform_share') then v_back - v_share else 0 end else 0 end) > 0;
      if v_back = v_gross then
        update public.library_orders set status = p_type where id = p_order;
        update public.library_entitlements set status = 'refunded', ended_at = now(), reason = p_type where order_id = p_order and status = 'active';
        update public.library_subscriptions set state = p_type, updated_at = now() where order_id = p_order;
      end if;
    end if;

  elsif p_type = 'cancel_scheduled' then
    update public.library_subscriptions set state = 'cancellation_scheduled', last_event_at = p_occurred_at, updated_at = now()
     where order_id = p_order and state = 'active' and p_occurred_at >= coalesce(last_event_at, p_occurred_at);
    if not found then v_out := 'ignored'; end if;

  else   -- expired
    update public.library_subscriptions set state = 'expired', last_event_at = p_occurred_at, updated_at = now()
     where order_id = p_order and state in ('active', 'cancellation_scheduled') and p_occurred_at > coalesce(last_event_at, 'epoch'::timestamptz);
    if not found then v_out := 'ignored'; end if;
  end if;

  update public.library_payment_events set outcome = v_out where id = v_event;
  return v_out;
end;
$$;

revoke all on function public.library_apply_payment_event(text, text, uuid, text, integer, text, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.library_start_purchase(uuid), public.library_start_subscription(uuid), public.library_cancel_my_subscription() from public, anon, service_role;
grant execute on function public.library_start_purchase(uuid), public.library_start_subscription(uuid), public.library_cancel_my_subscription() to authenticated;
