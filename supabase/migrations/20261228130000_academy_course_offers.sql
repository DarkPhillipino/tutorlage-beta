-- Tutorlage Academy, D19: offers and enrolment entitlements (PM line 215 step 2). SWITCHED OFF in effect: no offer exists until the CEO creates one,
-- and nothing in the lesson, booking or wallet code reads these tables. Not applied to any database by this commit.
--
-- WHAT IT IS. Foundations stay free for ever and never have an offer. The eight Advanced courses (at01 to at08) may have a versioned offer: FREE by default,
-- with a price and currency only if the CEO later sets them (this file invents no price, no "paid" label and seeds no offer). Access to a course is a separate
-- thing from finishing it: an ENROLMENT ENTITLEMENT. A free enrolment, an admin grant or a purchase creates an entitlement only. It never creates a completion,
-- never changes teaching_stage and never moves a level. Revoking or refunding sets the entitlement to revoked/refunded and never touches completion evidence.
--
-- WHAT IS ADDED: academy_course_offers, academy_enrolments; tutor calls my_academy_offers, my_academy_enrol (free offers only), my_academy_enrolments;
-- admin calls admin_academy_offers, admin_academy_save_offer, admin_academy_set_offer_status, admin_academy_grant_enrolment, admin_academy_revoke_enrolment;
-- academy_course_access_ok(tutor, course) (READ-ONLY helper, not yet called by the course screens: see the report); academy_record_purchase (internal, no caller
-- has execute: a future payment step calls it, today only the rolled-back test does, with a mock reference).
-- RULES KEPT: no payment screen anywhere (no function here calls a provider, the wallet or a ledger); nothing on the lesson-booking path reads these tables;
-- an offer cannot be paid without a price and currency; a revoked entitlement does not erase completions, attempts or the teaching stage.
-- UNDO: drop the functions named above, then academy_enrolments and academy_course_offers.

create table if not exists public.academy_course_offers (
  id uuid primary key default gen_random_uuid(),
  course_code text not null check (course_code ~ '^at0[1-8]$'),     -- Foundations are free for ever: no offer for f01 to f06
  version integer not null check (version > 0),
  price_model text not null default 'free' check (price_model in ('free', 'paid')),
  price_cents integer check (price_cents is null or price_cents > 0),
  currency text check (currency is null or currency ~ '^[A-Z]{3}$'),
  status text not null default 'draft' check (status in ('draft', 'active', 'retired')),
  note text,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  decided_by uuid references public.profiles(id) on delete set null,
  decided_at timestamptz,
  unique (course_code, version),
  constraint academy_offer_free_has_no_price check (price_model <> 'free' or (price_cents is null and currency is null)),
  constraint academy_offer_paid_has_price check (price_model <> 'paid' or (price_cents is not null and currency is not null))
);
create unique index if not exists academy_offer_one_active on public.academy_course_offers (course_code) where status = 'active';

create table if not exists public.academy_enrolments (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  course_code text not null check (course_code ~ '^at0[1-8]$'),
  offer_id uuid references public.academy_course_offers(id) on delete set null,
  source text not null check (source in ('free', 'admin_grant', 'purchase')),
  status text not null default 'active' check (status in ('active', 'revoked', 'refunded')),
  payment_reference text,                                -- a future payment step's reference; empty for free and admin grants
  reason text,
  granted_by uuid references public.profiles(id) on delete set null,
  granted_at timestamptz not null default now(),
  ended_at timestamptz,
  end_reason text,
  constraint academy_enrolment_reference_only_for_purchase check (source = 'purchase' or payment_reference is null),
  constraint academy_enrolment_purchase_has_reference check (source <> 'purchase' or char_length(btrim(coalesce(payment_reference, ''))) >= 3),
  constraint academy_enrolment_end_is_complete check (status = 'active' or (ended_at is not null and char_length(btrim(coalesce(end_reason, ''))) >= 3))
);
create unique index if not exists academy_enrolment_one_active on public.academy_enrolments (tutor_id, course_code) where status = 'active';
create index if not exists academy_enrolments_course on public.academy_enrolments (course_code, status);

alter table public.academy_course_offers enable row level security;
alter table public.academy_enrolments enable row level security;
revoke all on public.academy_course_offers, public.academy_enrolments from public, anon, authenticated, service_role;

-- read-only: may this tutor open this Advanced course? Yes when no ACTIVE paid offer exists for it (free by default), or the tutor holds an active entitlement.
create or replace function public.academy_course_access_ok(p_tutor uuid, p_code text)
returns boolean language sql stable security definer set search_path = public as $$
  select not exists (select 1 from public.academy_course_offers o where o.course_code = p_code and o.status = 'active' and o.price_model = 'paid')
      or exists (select 1 from public.academy_enrolments e where e.tutor_id = p_tutor and e.course_code = p_code and e.status = 'active')
$$;
revoke all on function public.academy_course_access_ok(uuid, text) from public, anon, authenticated, service_role;

-- INTERNAL: the one place a purchase becomes an entitlement. No caller has execute. It creates the entitlement and nothing else: no completion, no stage, no level.
create or replace function public.academy_record_purchase(p_tutor uuid, p_offer uuid, p_payment_reference text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_offer public.academy_course_offers;
  v_id uuid;
begin
  select * into v_offer from public.academy_course_offers o where o.id = p_offer;
  if v_offer.id is null or v_offer.status <> 'active' or v_offer.price_model <> 'paid' then
    raise exception 'offer_not_for_sale' using errcode = '55000';
  end if;
  insert into public.academy_enrolments (tutor_id, course_code, offer_id, source, payment_reference)
  values (p_tutor, v_offer.course_code, v_offer.id, 'purchase', p_payment_reference)
  on conflict (tutor_id, course_code) where status = 'active' do nothing
  returning id into v_id;
  return v_id;     -- null when the tutor already held an active entitlement: a repeated payment event changes nothing
end;
$$;
revoke all on function public.academy_record_purchase(uuid, uuid, text) from public, anon, authenticated, service_role;

-- 1. what the tutor can do --------------------------------------------------------------------------------------------------------------------
-- Offers are shown only while the Academy is on; no price is shown anywhere unless the CEO has set one.
create or replace function public.my_academy_offers()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.academy_caller_tutor();
begin
  if not public.academy_switch('academy_enabled') then
    return '[]'::jsonb;
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('course_code', o.course_code, 'price_model', o.price_model, 'price_cents', o.price_cents, 'currency', o.currency,
           'enrolled', exists (select 1 from public.academy_enrolments e where e.tutor_id = v_me and e.course_code = o.course_code and e.status = 'active')) order by o.course_code)
         from public.academy_course_offers o where o.status = 'active'), '[]'::jsonb);
end;
$$;
revoke all on function public.my_academy_offers() from public, anon;
grant execute on function public.my_academy_offers() to authenticated;

-- a tutor can enrol themselves only in a FREE offer. A paid offer needs a purchase (not built) or an admin grant.
create or replace function public.my_academy_enrol(p_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
  v_offer public.academy_course_offers;
  v_id uuid;
begin
  if not public.academy_switch('academy_enabled') then
    raise exception 'academy_not_available' using errcode = '55000';
  end if;
  select * into v_offer from public.academy_course_offers o where o.course_code = p_code and o.status = 'active';
  if v_offer.id is null then
    raise exception 'no_offer' using errcode = '22023';
  end if;
  if v_offer.price_model <> 'free' then
    raise exception 'payment_not_available' using errcode = '55000';
  end if;
  insert into public.academy_enrolments (tutor_id, course_code, offer_id, source, granted_by)
  values (v_me, p_code, v_offer.id, 'free', v_me)
  on conflict (tutor_id, course_code) where status = 'active' do nothing
  returning id into v_id;
  return jsonb_build_object('course_code', p_code, 'enrolled', true, 'new', v_id is not null);
end;
$$;
revoke all on function public.my_academy_enrol(text) from public, anon;
grant execute on function public.my_academy_enrol(text) to authenticated;

create or replace function public.my_academy_enrolments()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.academy_caller_tutor();
begin
  if not public.academy_switch('academy_enabled') then
    return '[]'::jsonb;
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('course_code', e.course_code, 'source', e.source, 'status', e.status, 'granted_at', e.granted_at) order by e.granted_at)
                     from public.academy_enrolments e where e.tutor_id = v_me), '[]'::jsonb);
end;
$$;
revoke all on function public.my_academy_enrolments() from public, anon;
grant execute on function public.my_academy_enrolments() to authenticated;

-- 2. what the admin app can do ----------------------------------------------------------------------------------------------------------------
create or replace function public.admin_academy_offers()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.admin_role_in(array['super_admin', 'verification_officer']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'course_code', o.course_code, 'version', o.version, 'price_model', o.price_model, 'price_cents', o.price_cents,
           'currency', o.currency, 'status', o.status, 'note', o.note,
           'enrolments_active', (select count(*) from public.academy_enrolments e where e.offer_id = o.id and e.status = 'active'),
           'enrolments_ended', (select count(*) from public.academy_enrolments e where e.offer_id = o.id and e.status <> 'active')) order by o.course_code, o.version desc)
         from public.academy_course_offers o), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_academy_offers() from public, anon;
grant execute on function public.admin_academy_offers() to authenticated;

-- a new DRAFT offer version. Free by default; a price needs a currency. Nothing is offered until it is made active.
create or replace function public.admin_academy_save_offer(p_code text, p_price_cents integer default null, p_currency text default null, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  insert into public.academy_course_offers (course_code, version, price_model, price_cents, currency, status, note, created_by)
  values (p_code, coalesce((select max(o.version) from public.academy_course_offers o where o.course_code = p_code), 0) + 1,
          case when p_price_cents is null then 'free' else 'paid' end, p_price_cents, upper(p_currency), 'draft', nullif(btrim(p_note), ''), auth.uid())
  returning id into v_id;
  return v_id;
exception when check_violation then
  raise exception 'invalid_field: an offer is for one of at01 to at08; a price needs a currency like ZAR and must be above zero' using errcode = '22023';
end;
$$;
revoke all on function public.admin_academy_save_offer(text, integer, text, text) from public, anon;
grant execute on function public.admin_academy_save_offer(text, integer, text, text) to authenticated;

create or replace function public.admin_academy_set_offer_status(p_id uuid, p_status text, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare v_offer public.academy_course_offers;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then
    raise exception 'invalid_field: say why in a sentence' using errcode = '22023';
  end if;
  select * into v_offer from public.academy_course_offers o where o.id = p_id for update;
  if v_offer.id is null then
    raise exception 'unknown offer' using errcode = '22023';
  end if;
  if p_status = 'active' and v_offer.status = 'draft' then
    update public.academy_course_offers set status = 'retired', decided_by = auth.uid(), decided_at = now(), note = coalesce(note, '') || ' [replaced by version ' || v_offer.version || ']'
     where course_code = v_offer.course_code and status = 'active';
    update public.academy_course_offers set status = 'active', decided_by = auth.uid(), decided_at = now(), note = btrim(p_reason) where id = p_id;
  elsif p_status = 'retired' and v_offer.status <> 'retired' then
    -- retiring an offer ends nothing: entitlements already granted stay active until they are revoked on purpose
    update public.academy_course_offers set status = 'retired', decided_by = auth.uid(), decided_at = now(), note = btrim(p_reason) where id = p_id;
  else
    raise exception 'invalid_field: a draft can become active, an offer can be retired' using errcode = '22023';
  end if;
end;
$$;
revoke all on function public.admin_academy_set_offer_status(uuid, text, text) from public, anon;
grant execute on function public.admin_academy_set_offer_status(uuid, text, text) to authenticated;

create or replace function public.admin_academy_grant_enrolment(p_tutor uuid, p_code text, p_reason text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then
    raise exception 'invalid_field: say why in a sentence' using errcode = '22023';
  end if;
  insert into public.academy_enrolments (tutor_id, course_code, offer_id, source, reason, granted_by)
  values (p_tutor, p_code, (select o.id from public.academy_course_offers o where o.course_code = p_code and o.status = 'active'), 'admin_grant', btrim(p_reason), auth.uid())
  on conflict (tutor_id, course_code) where status = 'active' do nothing
  returning id into v_id;
  return v_id;
exception when check_violation or foreign_key_violation then
  raise exception 'invalid_field: an enrolment is for a tutor and one of at01 to at08' using errcode = '22023';
end;
$$;
revoke all on function public.admin_academy_grant_enrolment(uuid, text, text) from public, anon;
grant execute on function public.admin_academy_grant_enrolment(uuid, text, text) to authenticated;

-- revoke or refund: ends the ACCESS only. Completions, attempts, evidence and the teaching stage are not touched.
create or replace function public.admin_academy_revoke_enrolment(p_id uuid, p_refunded boolean, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then
    raise exception 'invalid_field: say why in a sentence' using errcode = '22023';
  end if;
  update public.academy_enrolments set status = case when p_refunded then 'refunded' else 'revoked' end, ended_at = now(), end_reason = btrim(p_reason)
   where id = p_id and status = 'active';
  if not found then
    raise exception 'no active enrolment' using errcode = '22023';
  end if;
end;
$$;
revoke all on function public.admin_academy_revoke_enrolment(uuid, boolean, text) from public, anon;
grant execute on function public.admin_academy_revoke_enrolment(uuid, boolean, text) to authenticated;
