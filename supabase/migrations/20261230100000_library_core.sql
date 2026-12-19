-- Tutorlage Library, foundations 1 of 3 (PM lines 216 and 222; plan "Academy and Library" section 5, L1, L2, L8, L9): the records and the one access rule.
-- The Library is a separate product (D25): its own tables, staff role, storage bucket and search. Nothing here reads an academy_* table and no academy function reads these.
-- EVERYTHING IS OFF: library_enabled and library_ads_enabled are false, there is no public route, no price, no plan, no real publisher and no title.
-- No browser role has any right on a library_* table: every read and write goes through a function that checks the caller.
-- UNDO: drop the library_* functions and tables, delete the two settings and the bucket (nothing else is changed).

insert into public.system_settings (setting_key, setting_value, description) values
  ('library_enabled', 'false'::jsonb, 'The Library (textbooks). Off: every reader function refuses.'),
  ('library_ads_enabled', 'false'::jsonb, 'Advertisements in the Library reader. Off: no ad is ever requested. Only a made-up (mock) ad provider exists.')
on conflict (setting_key) do nothing;

create or replace function public.library_switch(p_key text)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select (s.setting_value #>> '{}')::boolean from public.system_settings s where s.setting_key = p_key), false);
$$;
revoke all on function public.library_switch(text) from public, anon, authenticated, service_role;

-- 1. people ------------------------------------------------------------------------------------------------------------------------------------
create table if not exists public.library_staff (
  profile_id uuid primary key references public.admin_profiles(id) on delete cascade,
  role text not null check (role in ('editor', 'finance')),
  added_by uuid,
  added_at timestamptz not null default now()
);

create table if not exists public.library_publishers (
  id uuid primary key default gen_random_uuid(),
  legal_name text not null check (char_length(btrim(legal_name)) between 2 and 200),
  kind text not null default 'third_party' check (kind in ('third_party', 'first_party')),
  contact_name text,
  contact_email text,
  authority_note text,                          -- what shows the contact may act for the publisher
  authority_confirmed_at timestamptz,
  authority_confirmed_by uuid,
  status text not null default 'active' check (status in ('active', 'suspended')),
  created_by uuid,
  created_at timestamptz not null default now()
);

-- the rights agreement: every mode is ticked separately, a signed version never changes (L1: no implicit modes)
create table if not exists public.library_agreements (
  id uuid primary key default gen_random_uuid(),
  publisher_id uuid not null references public.library_publishers(id) on delete restrict,
  version integer not null check (version > 0),
  mode_subscription boolean not null default false,
  mode_sale boolean not null default false,
  mode_listing boolean not null default false,
  preview_pages integer not null default 0 check (preview_pages between 0 and 50),
  ads_allowed boolean not null default false,
  publisher_share_bps integer check (publisher_share_bps between 0 and 10000),   -- empty until the CEO sets one: no share is assumed
  territory text not null default 'ZA',
  document_reference text,
  signed_on date,
  status text not null default 'draft' check (status in ('draft', 'signed', 'ended')),
  ended_at timestamptz,
  end_reason text,
  created_by uuid,
  created_at timestamptz not null default now(),
  unique (publisher_id, version),
  constraint library_agreement_signed_is_complete check (status = 'draft' or (signed_on is not null and char_length(btrim(coalesce(document_reference, ''))) >= 3))
);
create unique index if not exists library_agreement_one_signed on public.library_agreements (publisher_id) where status = 'signed';

-- 2. titles ------------------------------------------------------------------------------------------------------------------------------------
create table if not exists public.library_works (
  id uuid primary key default gen_random_uuid(),
  publisher_id uuid not null references public.library_publishers(id) on delete restrict,
  title text not null check (char_length(btrim(title)) between 2 and 200),
  subtitle text check (char_length(subtitle) <= 200),
  authors text[] not null default '{}' check (cardinality(authors) <= 12),
  subject text not null check (char_length(btrim(subject)) between 2 and 80),
  grade_level text check (char_length(grade_level) <= 40),
  language text not null default 'en' check (language ~ '^[a-z]{2,3}$'),
  description text check (char_length(description) <= 2000),
  keywords text[] not null default '{}' check (cardinality(keywords) <= 15),
  created_by uuid,
  created_at timestamptz not null default now()
);

-- an edition is a version of the content. A new file is a new edition; nothing is overwritten (L8).
create table if not exists public.library_editions (
  id uuid primary key default gen_random_uuid(),
  work_id uuid not null references public.library_works(id) on delete restrict,
  version integer not null check (version > 0),
  label text not null check (char_length(btrim(label)) between 1 and 80),
  isbn text check (char_length(isbn) <= 20),
  provenance text not null check (char_length(btrim(provenance)) >= 10),       -- who wrote it, who owns the images and excerpts, AI help if any
  change_summary text,
  content_checksum text check (content_checksum ~ '^[0-9a-f]{64}$'),
  page_count integer not null default 0 check (page_count >= 0),
  status text not null default 'draft' check (status in ('draft', 'approved', 'published', 'superseded', 'withdrawn')),
  published_at timestamptz,
  published_by uuid,
  publish_note text,                                                          -- the CEO's yes, as the publisher of record wrote it down
  ended_at timestamptz,
  end_reason text,
  created_by uuid,
  created_at timestamptz not null default now(),
  unique (work_id, version)
);
create unique index if not exists library_edition_one_published on public.library_editions (work_id) where status = 'published';

-- every page keeps its own id and a section id from the first day, so page search can be added later without renumbering (S1 to S2)
create table if not exists public.library_edition_pages (
  id uuid primary key default gen_random_uuid(),
  edition_id uuid not null references public.library_editions(id) on delete cascade,
  page_number integer not null check (page_number > 0),
  section_id text not null check (section_id ~ '^[a-z0-9][a-z0-9.\-]{0,59}$'),
  heading text check (char_length(heading) <= 200),
  body text check (char_length(body) <= 20000),
  image_path text check (char_length(image_path) <= 300),
  unique (edition_id, page_number),
  constraint library_page_has_content check ((body is not null) <> (image_path is not null))
);

-- 3. quality: the yes/no floor, and the editorial scores (L6) ------------------------------------------------------------------------------------
create table if not exists public.library_eligibility_checks (
  id uuid primary key default gen_random_uuid(),
  edition_id uuid not null references public.library_editions(id) on delete cascade,
  rights_recorded boolean not null,
  lawful_suitable boolean not null,
  reads_on_phone boolean not null,
  metadata_matches boolean not null,
  no_learner_data boolean not null,
  note text,
  checked_by uuid,
  checked_at timestamptz not null default clock_timestamp()
);
create index if not exists library_eligibility_edition on public.library_eligibility_checks (edition_id, checked_at desc);

create table if not exists public.library_reviews (
  id uuid primary key default gen_random_uuid(),
  edition_id uuid not null references public.library_editions(id) on delete cascade,
  reviewer_id uuid not null,
  accuracy smallint not null check (accuracy between 0 and 4),
  curriculum_fit smallint not null check (curriculum_fit between 0 and 4),
  clarity smallint not null check (clarity between 0 and 4),
  practice smallint not null check (practice between 0 and 4),
  accessibility smallint not null check (accessibility between 0 and 4),
  reason text not null check (char_length(btrim(reason)) >= 20),
  declared_interest text,
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists library_reviews_edition on public.library_reviews (edition_id, reviewer_id, created_at desc);

-- 4. offers, plans and what a reader holds -------------------------------------------------------------------------------------------------------
create table if not exists public.library_offers (
  id uuid primary key default gen_random_uuid(),
  work_id uuid not null references public.library_works(id) on delete restrict,
  kind text not null check (kind in ('subscription', 'sale')),
  price_cents integer check (price_cents > 0),
  currency text check (currency ~ '^[A-Z]{3}$'),
  agreement_id uuid references public.library_agreements(id) on delete restrict,
  status text not null default 'draft' check (status in ('draft', 'active', 'retired')),
  created_by uuid,
  created_at timestamptz not null default now(),
  decided_by uuid,
  decided_at timestamptz,
  reason text,
  constraint library_offer_sale_has_price check (kind <> 'sale' or (price_cents is not null and currency is not null)),
  constraint library_offer_subscription_has_no_price check (kind <> 'subscription' or (price_cents is null and currency is null))
);
create unique index if not exists library_offer_one_active on public.library_offers (work_id, kind) where status = 'active';

-- no row is created here: no price exists until the CEO sets one
create table if not exists public.library_plans (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 2 and 80),
  price_cents integer not null check (price_cents > 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  billing_interval text not null check (billing_interval in ('month', 'year')),
  tax_note text,
  effective_from timestamptz not null default now(),
  status text not null default 'draft' check (status in ('draft', 'active', 'retired')),
  created_by uuid,
  created_at timestamptz not null default now()
);

create table if not exists public.library_orders (
  id uuid primary key default gen_random_uuid(),
  reader_id uuid references public.profiles(id) on delete set null,           -- the money record stays when the account is closed
  kind text not null check (kind in ('sale', 'subscription')),
  work_id uuid references public.library_works(id) on delete restrict,
  edition_id uuid references public.library_editions(id) on delete restrict,
  offer_id uuid references public.library_offers(id) on delete restrict,
  plan_id uuid references public.library_plans(id) on delete restrict,
  agreement_id uuid references public.library_agreements(id) on delete restrict,   -- the contract version in force when it was made
  amount_cents integer not null check (amount_cents > 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  provider text not null default 'mock' check (provider = 'mock'),            -- no real payment provider: adding one is its own change
  status text not null default 'checkout_created' check (status in ('checkout_created', 'pending', 'paid', 'failed', 'refunded', 'disputed')),
  created_at timestamptz not null default now(),
  paid_at timestamptz,
  constraint library_order_shape check ((kind = 'sale' and edition_id is not null and work_id is not null and plan_id is null) or (kind = 'subscription' and plan_id is not null and edition_id is null))
);
create index if not exists library_orders_reader on public.library_orders (reader_id);

create table if not exists public.library_payment_events (
  id uuid primary key default gen_random_uuid(),
  provider text not null,
  event_id text not null check (char_length(event_id) between 1 and 200),
  order_id uuid references public.library_orders(id) on delete restrict,
  event_type text not null,
  amount_cents integer,
  currency text,
  occurred_at timestamptz not null,
  outcome text not null default 'received',
  received_at timestamptz not null default now(),
  unique (provider, event_id)
);

create table if not exists public.library_subscriptions (
  id uuid primary key default gen_random_uuid(),
  reader_id uuid not null references public.profiles(id) on delete cascade,
  plan_id uuid not null references public.library_plans(id) on delete restrict,
  order_id uuid not null unique references public.library_orders(id) on delete restrict,
  state text not null default 'checkout_created' check (state in ('checkout_created', 'pending', 'active', 'cancellation_scheduled', 'expired', 'failed', 'refunded', 'disputed')),
  current_period_end timestamptz,
  last_event_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists library_subscription_one_live on public.library_subscriptions (reader_id) where state in ('active', 'cancellation_scheduled');

create table if not exists public.library_entitlements (
  id uuid primary key default gen_random_uuid(),
  reader_id uuid not null references public.profiles(id) on delete cascade,
  work_id uuid not null references public.library_works(id) on delete restrict,
  edition_id uuid not null references public.library_editions(id) on delete restrict,
  source text not null check (source in ('purchase', 'grant')),
  order_id uuid references public.library_orders(id) on delete restrict,
  status text not null default 'active' check (status in ('active', 'revoked', 'refunded')),
  reason text,
  granted_by uuid,
  granted_at timestamptz not null default now(),
  ended_at timestamptz,
  constraint library_entitlement_purchase_has_order check ((source = 'purchase') = (order_id is not null))
);
create unique index if not exists library_entitlement_one_active on public.library_entitlements (reader_id, edition_id) where status = 'active';

create table if not exists public.library_takedowns (
  id uuid primary key default gen_random_uuid(),
  work_id uuid not null references public.library_works(id) on delete restrict,
  status text not null default 'open' check (status in ('open', 'upheld', 'rejected', 'lifted')),
  complainant text,
  complaint text not null check (char_length(btrim(complaint)) >= 10),
  opened_by uuid,
  opened_at timestamptz not null default now(),
  decided_by uuid,
  decided_at timestamptz,
  decision_note text
);
create index if not exists library_takedowns_work on public.library_takedowns (work_id, status);

-- 5. guards: published content does not change; a signed agreement does not change --------------------------------------------------------------
create or replace function public.library_guard_edition()
returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if old.status <> 'draft' then raise exception 'edition_is_kept: only a draft can be removed' using errcode = '55000'; end if;
    return old;
  end if;
  if old.status <> 'draft' and (new.work_id, new.version, new.label, new.isbn, new.provenance, new.content_checksum, new.page_count)
       is distinct from (old.work_id, old.version, old.label, old.isbn, old.provenance, old.content_checksum, old.page_count) then
    raise exception 'edition_is_frozen: make a new edition' using errcode = '55000';
  end if;
  if new.status is distinct from old.status and not (
        (old.status = 'draft' and new.status = 'approved') or (old.status = 'approved' and new.status in ('draft', 'published'))
     or (old.status = 'published' and new.status in ('superseded', 'withdrawn')) or (old.status = 'superseded' and new.status = 'withdrawn')) then
    raise exception 'edition_status_not_allowed' using errcode = '55000';
  end if;
  return new;
end;
$$;
drop trigger if exists library_editions_guard on public.library_editions;
create trigger library_editions_guard before update or delete on public.library_editions for each row execute function public.library_guard_edition();

create or replace function public.library_guard_page()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_status text;
begin
  select e.status into v_status from public.library_editions e where e.id = case when tg_op = 'DELETE' then old.edition_id else new.edition_id end;
  if v_status is not null and v_status <> 'draft' then
    raise exception 'edition_is_frozen: make a new edition' using errcode = '55000';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$$;
revoke all on function public.library_guard_page() from public, anon, authenticated, service_role;
drop trigger if exists library_pages_guard on public.library_edition_pages;
create trigger library_pages_guard before insert or update or delete on public.library_edition_pages for each row execute function public.library_guard_page();

create or replace function public.library_guard_agreement()
returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if old.status <> 'draft' then raise exception 'agreement_is_kept' using errcode = '55000'; end if;
    return old;
  end if;
  if old.status <> 'draft' and (new.publisher_id, new.version, new.mode_subscription, new.mode_sale, new.mode_listing, new.preview_pages, new.ads_allowed,
        new.publisher_share_bps, new.territory, new.document_reference, new.signed_on)
       is distinct from (old.publisher_id, old.version, old.mode_subscription, old.mode_sale, old.mode_listing, old.preview_pages, old.ads_allowed,
        old.publisher_share_bps, old.territory, old.document_reference, old.signed_on) then
    raise exception 'agreement_is_frozen: sign a new version' using errcode = '55000';
  end if;
  if new.status is distinct from old.status and not ((old.status = 'draft' and new.status = 'signed') or (old.status = 'signed' and new.status = 'ended')) then
    raise exception 'agreement_status_not_allowed' using errcode = '55000';
  end if;
  return new;
end;
$$;
drop trigger if exists library_agreements_guard on public.library_agreements;
create trigger library_agreements_guard before update or delete on public.library_agreements for each row execute function public.library_guard_agreement();

-- 6. the one access rule (L2) --------------------------------------------------------------------------------------------------------------------
create or replace function public.library_taken_down(p_work uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.library_takedowns t where t.work_id = p_work and t.status in ('open', 'upheld'));
$$;

create or replace function public.library_floor_ok(p_edition uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select c.rights_recorded and c.lawful_suitable and c.reads_on_phone and c.metadata_matches and c.no_learner_data
                     from public.library_eligibility_checks c where c.edition_id = p_edition order by c.checked_at desc limit 1), false);
$$;

-- 'ad_free' | 'ad_supported' | 'preview' | 'none'. The order is the rule: takedown, then what was bought or granted, then subscription, then preview, else nothing.
create or replace function public.library_access(p_reader uuid, p_edition uuid)
returns text language plpgsql stable security definer set search_path = public as $$
declare
  v_edition public.library_editions;
  v_agreement public.library_agreements;
begin
  if p_reader is null or not public.library_switch('library_enabled') then return 'none'; end if;
  select * into v_edition from public.library_editions e where e.id = p_edition;
  if v_edition.id is null or v_edition.status in ('draft', 'approved', 'withdrawn') then return 'none'; end if;
  if public.library_taken_down(v_edition.work_id) then return 'none'; end if;
  if exists (select 1 from public.library_entitlements t where t.reader_id = p_reader and t.edition_id = p_edition and t.status = 'active') then
    return 'ad_free';
  end if;
  if v_edition.status <> 'published' or not public.library_floor_ok(p_edition) then return 'none'; end if;
  select a.* into v_agreement from public.library_works w
    join public.library_publishers p on p.id = w.publisher_id and p.status = 'active'
    join public.library_agreements a on a.publisher_id = p.id and a.status = 'signed'
   where w.id = v_edition.work_id;
  if v_agreement.id is null then return 'none'; end if;
  if v_agreement.mode_subscription
     and exists (select 1 from public.library_offers o where o.work_id = v_edition.work_id and o.kind = 'subscription' and o.status = 'active')
     -- the state word alone opens nothing: a lost cancellation message must not leave a book open for ever
     and exists (select 1 from public.library_subscriptions s where s.reader_id = p_reader and s.state in ('active', 'cancellation_scheduled') and s.current_period_end > now()) then
    return 'ad_supported';
  end if;
  if v_agreement.preview_pages > 0 then return 'preview'; end if;
  return 'none';
end;
$$;
revoke all on function public.library_taken_down(uuid), public.library_floor_ok(uuid), public.library_access(uuid, uuid) from public, anon, authenticated, service_role;

alter table public.library_staff enable row level security;
alter table public.library_publishers enable row level security;
alter table public.library_agreements enable row level security;
alter table public.library_works enable row level security;
alter table public.library_editions enable row level security;
alter table public.library_edition_pages enable row level security;
alter table public.library_eligibility_checks enable row level security;
alter table public.library_reviews enable row level security;
alter table public.library_offers enable row level security;
alter table public.library_plans enable row level security;
alter table public.library_orders enable row level security;
alter table public.library_payment_events enable row level security;
alter table public.library_subscriptions enable row level security;
alter table public.library_entitlements enable row level security;
alter table public.library_takedowns enable row level security;
revoke all on public.library_staff, public.library_publishers, public.library_agreements, public.library_works, public.library_editions, public.library_edition_pages,
  public.library_eligibility_checks, public.library_reviews, public.library_offers, public.library_plans, public.library_orders, public.library_payment_events,
  public.library_subscriptions, public.library_entitlements, public.library_takedowns from public, anon, authenticated, service_role;
