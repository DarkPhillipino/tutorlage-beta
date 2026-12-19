-- Tutorlage Library, foundations 3 of 3 for readers (L4 reader and mock ads, L6 ranking, S1 metadata search). Every function refuses while library_enabled is off.
-- There is no public route: these are for signed-in people only, and no screen of the site calls them yet.

create or replace function public.library_is_staff(p_roles text[])
returns boolean language sql stable security definer set search_path = public as $$
  select public.admin_role_in(array['super_admin'])
      or exists (select 1 from public.library_staff s join public.admin_profiles a on a.id = s.profile_id and a.is_active where s.profile_id = auth.uid() and s.role = any (p_roles));
$$;
revoke all on function public.library_is_staff(text[]) from public, anon;
grant execute on function public.library_is_staff(text[]) to authenticated;

create table if not exists public.library_page_grants (
  id uuid primary key default gen_random_uuid(),
  reader_id uuid not null references public.profiles(id) on delete cascade,
  page_id uuid not null references public.library_edition_pages(id) on delete cascade,
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists library_page_grants_reader on public.library_page_grants (reader_id, page_id, created_at);

create table if not exists public.library_reading_state (
  reader_id uuid not null references public.profiles(id) on delete cascade,
  work_id uuid not null references public.library_works(id) on delete cascade,
  edition_id uuid not null references public.library_editions(id) on delete cascade,
  page_number integer not null check (page_number > 0),
  updated_at timestamptz not null default now(),
  primary key (reader_id, work_id)
);

create table if not exists public.library_bookmarks (
  id uuid primary key default gen_random_uuid(),
  reader_id uuid not null references public.profiles(id) on delete cascade,
  edition_id uuid not null references public.library_editions(id) on delete cascade,
  page_number integer not null check (page_number > 0),
  note text check (char_length(note) <= 300),
  created_at timestamptz not null default now(),
  unique (reader_id, edition_id, page_number)
);

-- no reader id on purpose: an advertisement record must not follow a person (readers include children)
create table if not exists public.library_ad_events (
  id uuid primary key default gen_random_uuid(),
  placement text not null check (placement in ('header', 'footer')),
  provider text not null default 'mock' check (provider = 'mock'),
  edition_id uuid not null references public.library_editions(id) on delete cascade,
  publisher_id uuid not null references public.library_publishers(id) on delete restrict,
  served_at timestamptz not null default now(),
  impression_at timestamptz,
  click_at timestamptz
);

alter table public.library_page_grants enable row level security;
alter table public.library_reading_state enable row level security;
alter table public.library_bookmarks enable row level security;
alter table public.library_ad_events enable row level security;
revoke all on public.library_page_grants, public.library_reading_state, public.library_bookmarks, public.library_ad_events from public, anon, authenticated, service_role;

create or replace function public.library_require_reader()
returns uuid language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not public.library_switch('library_enabled') then
    raise exception 'library_not_available' using errcode = '55000';
  end if;
  return auth.uid();
end;
$$;

-- recommended = a label from the latest score of each reviewer: average 3 or more, nothing under 2; Tutorlage's own titles need two reviewers. Never a sale, never a rank input by itself.
create or replace function public.library_recommended(p_edition uuid)
returns boolean language sql stable security definer set search_path = public as $$
  with latest as (
    select distinct on (r.reviewer_id) r.* from public.library_reviews r where r.edition_id = p_edition order by r.reviewer_id, r.created_at desc
  )
  select coalesce(avg((l.accuracy + l.curriculum_fit + l.clarity + l.practice + l.accessibility)::numeric / 5) >= 3
                  and min(least(l.accuracy, l.curriculum_fit, l.clarity, l.practice, l.accessibility)) >= 2
                  and count(*) >= case when (select p.kind from public.library_editions e join public.library_works w on w.id = e.work_id
                                              join public.library_publishers p on p.id = w.publisher_id where e.id = p_edition) = 'first_party' then 2 else 1 end, false)
    from latest l;
$$;

-- L6: the ORGANIC order. It reads titles, editions and editorial scores and nothing about money, ownership, size or promotion.
-- A query word counts once, at the best place it appears (title 4, subject or grade 3, keywords, authors or subtitle 2, description 1), so repeating a word adds nothing.
create or replace function public.library_rank(p_query text, p_subject text, p_grade text, p_language text)
returns table (work_id uuid, edition_id uuid, relevance numeric, quality numeric, title_exact boolean)
language sql stable security definer set search_path = public as $$
  with terms as (
    select to_tsquery('simple', t || case when char_length(t) >= 4 then ':*' else '' end) as q
      from (select distinct t from regexp_split_to_table(lower(left(coalesce(p_query, ''), 200)), '[^[:alnum:]]+') t where char_length(t) >= 2 limit 8) words
  ), books as (
    select w.id as work_id, e.id as edition_id, w.title,
           to_tsvector('simple', w.title) as v_title,
           to_tsvector('simple', w.subject || ' ' || coalesce(w.grade_level, '')) as v_subject,
           to_tsvector('simple', array_to_string(w.keywords, ' ') || ' ' || array_to_string(w.authors, ' ') || ' ' || coalesce(w.subtitle, '')) as v_other,
           to_tsvector('simple', coalesce(w.description, '')) as v_about
      from public.library_works w
      join public.library_editions e on e.work_id = w.id and e.status = 'published'
     where not public.library_taken_down(w.id) and public.library_floor_ok(e.id)
       and (p_subject is null or lower(w.subject) = lower(p_subject))
       and (p_grade is null or w.grade_level = p_grade)
       and (p_language is null or w.language = p_language)
  ), scored as (
    select b.work_id, b.edition_id, b.title,
           coalesce((select sum(greatest(case when b.v_title @@ t.q then 4 else 0 end, case when b.v_subject @@ t.q then 3 else 0 end,
                                         case when b.v_other @@ t.q then 2 else 0 end, case when b.v_about @@ t.q then 1 else 0 end)) from terms t), 0)::numeric as relevance
      from books b
  )
  select s.work_id, s.edition_id, s.relevance,
         -- not yet reviewed sits in the middle of the scale: unknown is not bad
         coalesce((select round(avg((x.accuracy + x.curriculum_fit + x.clarity + x.practice + x.accessibility)::numeric / 5), 3)
                     from (select distinct on (r.reviewer_id) r.* from public.library_reviews r where r.edition_id = s.edition_id order by r.reviewer_id, r.created_at desc) x), 2.0),
         lower(btrim(s.title)) = lower(btrim(coalesce(p_query, '')))
    from scored s
   where s.relevance > 0 or not exists (select 1 from terms);
$$;

-- what a title is and what can be done with it, for one reader (shared by search and the book page)
create or replace function public.library_card(p_reader uuid, p_edition uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('work_id', w.id, 'edition_id', e.id, 'title', w.title, 'subtitle', w.subtitle, 'authors', to_jsonb(w.authors), 'subject', w.subject,
           'grade_level', w.grade_level, 'language', w.language, 'edition_label', e.label,
           'access', public.library_access(p_reader, e.id),
           'in_subscription', coalesce(a.mode_subscription, false) and exists (select 1 from public.library_offers o where o.work_id = w.id and o.kind = 'subscription' and o.status = 'active'),
           'sale', case when coalesce(a.mode_sale, false) then (select jsonb_build_object('price_cents', o.price_cents, 'currency', o.currency)
                                                                  from public.library_offers o where o.work_id = w.id and o.kind = 'sale' and o.status = 'active') end,
           'reviewed', exists (select 1 from public.library_reviews r where r.edition_id = e.id),
           'recommended', public.library_recommended(e.id))
    from public.library_editions e
    join public.library_works w on w.id = e.work_id
    left join public.library_agreements a on a.publisher_id = w.publisher_id and a.status = 'signed'
   where e.id = p_edition;
$$;
revoke all on function public.library_require_reader(), public.library_recommended(uuid), public.library_rank(text, text, text, text), public.library_card(uuid, uuid)
  from public, anon, authenticated, service_role;

create or replace function public.library_search(p_query text default null, p_subject text default null, p_grade text default null, p_language text default null, p_limit integer default 20)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.library_require_reader();
begin
  return coalesce((
    select jsonb_agg(public.library_card(v_me, x.edition_id) order by x.n)
      from (select r.edition_id, row_number() over (order by r.title_exact desc, r.relevance desc, r.quality desc, w.title, r.work_id) as n
              from public.library_rank(p_query, p_subject, p_grade, p_language) r join public.library_works w on w.id = r.work_id) x
     where x.n <= least(greatest(coalesce(p_limit, 20), 1), 50)), '[]'::jsonb);
end;
$$;

-- the book page: metadata and the list of sections. No page text.
create or replace function public.library_book(p_edition uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := public.library_require_reader();
  v_e public.library_editions;
  v_w public.library_works;
  v_access text;
begin
  select * into v_e from public.library_editions e where e.id = p_edition;
  v_access := public.library_access(v_me, p_edition);
  -- an edition that is no longer the published one is shown only to someone who holds it; a taken-down or withdrawn one to nobody
  if v_e.id is null or public.library_taken_down(v_e.work_id) or (v_e.status <> 'published' and v_access = 'none') or (v_e.status = 'published' and not public.library_floor_ok(v_e.id) and v_access = 'none') then
    raise exception 'no_such_book' using errcode = '22023';
  end if;
  select * into v_w from public.library_works w where w.id = v_e.work_id;
  return public.library_card(v_me, p_edition) || jsonb_build_object('description', v_w.description, 'page_count', v_e.page_count,
    'publisher', (select p.legal_name from public.library_publishers p where p.id = v_w.publisher_id),
    'preview_pages', coalesce((select a.preview_pages from public.library_agreements a where a.publisher_id = v_w.publisher_id and a.status = 'signed'), 0),
    'resume_page', (select s.page_number from public.library_reading_state s where s.reader_id = v_me and s.work_id = v_w.id and s.edition_id = p_edition),
    'sections', coalesce((select jsonb_agg(jsonb_build_object('page_number', g.page_number, 'section_id', g.section_id, 'heading', g.heading) order by g.page_number)
                            from public.library_edition_pages g where g.edition_id = p_edition and g.heading is not null), '[]'::jsonb),
    'bookmarks', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'page_number', b.page_number, 'note', b.note) order by b.page_number)
                             from public.library_bookmarks b where b.reader_id = v_me and b.edition_id = p_edition), '[]'::jsonb));
end;
$$;

-- may an advertisement be shown to this reader on this edition? Only subscription reading, with the switch on and the publisher's agreement allowing it.
create or replace function public.library_ads_allowed(p_reader uuid, p_edition uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.library_switch('library_ads_enabled')
     and public.library_access(p_reader, p_edition) = 'ad_supported'
     and exists (select 1 from public.library_editions e join public.library_works w on w.id = e.work_id
                   join public.library_agreements a on a.publisher_id = w.publisher_id and a.status = 'signed' and a.ads_allowed where e.id = p_edition);
$$;
revoke all on function public.library_ads_allowed(uuid, uuid) from public, anon, authenticated, service_role;

create or replace function public.library_open_page(p_edition uuid, p_page integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.library_require_reader();
  v_access text;
  v_page public.library_edition_pages;
  v_e public.library_editions;
  v_preview integer;
begin
  v_access := public.library_access(v_me, p_edition);
  if v_access = 'none' then raise exception 'no_access' using errcode = '42501'; end if;
  select * into v_e from public.library_editions e where e.id = p_edition;
  select coalesce(max(a.preview_pages), 0) into v_preview from public.library_works w
    join public.library_agreements a on a.publisher_id = w.publisher_id and a.status = 'signed' where w.id = v_e.work_id;
  if v_access = 'preview' and p_page > v_preview then raise exception 'no_access' using errcode = '42501'; end if;
  select * into v_page from public.library_edition_pages g where g.edition_id = p_edition and g.page_number = p_page;
  if v_page.id is null then raise exception 'no_page' using errcode = '22023'; end if;
  if v_page.image_path is not null then
    delete from public.library_page_grants where reader_id = v_me and created_at < now() - interval '1 day';
    insert into public.library_page_grants (reader_id, page_id) values (v_me, v_page.id);
  end if;
  if v_access <> 'preview' then
    insert into public.library_reading_state (reader_id, work_id, edition_id, page_number) values (v_me, v_e.work_id, p_edition, p_page)
    on conflict (reader_id, work_id) do update set edition_id = excluded.edition_id, page_number = excluded.page_number, updated_at = now();
  end if;
  return jsonb_build_object('access', v_access, 'ads', public.library_ads_allowed(v_me, p_edition), 'page_number', v_page.page_number, 'page_count', v_e.page_count,
    'preview_pages', v_preview, 'section_id', v_page.section_id, 'heading', v_page.heading, 'body', v_page.body,
    'image', case when v_page.image_path is not null then jsonb_build_object('bucket', 'library-pages', 'path', v_page.image_path, 'seconds', 60) end);
end;
$$;

-- the MOCK advertisement. Fails closed: anything not allowed gives an empty list, never an error.
create or replace function public.library_ad_slots(p_edition uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_publisher uuid;
  v_place text;
  v_id uuid;
  v_out jsonb := '[]'::jsonb;
begin
  if auth.uid() is null or not public.library_ads_allowed(auth.uid(), p_edition) then return v_out; end if;
  select w.publisher_id into v_publisher from public.library_editions e join public.library_works w on w.id = e.work_id where e.id = p_edition;
  foreach v_place in array array['header', 'footer'] loop
    insert into public.library_ad_events (placement, edition_id, publisher_id) values (v_place, p_edition, v_publisher) returning id into v_id;
    v_out := v_out || jsonb_build_object('event_id', v_id, 'placement', v_place, 'provider', 'mock', 'text', 'Made-up advertisement, for testing');
  end loop;
  return v_out;
end;
$$;

-- an impression or a click is counted once for each advertisement served
create or replace function public.library_record_ad_event(p_event_id uuid, p_kind text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or not public.library_switch('library_ads_enabled') then return false; end if;
  if p_kind = 'impression' then
    update public.library_ad_events set impression_at = now() where id = p_event_id and impression_at is null and served_at > now() - interval '1 hour';
  elsif p_kind = 'click' then
    update public.library_ad_events set click_at = now() where id = p_event_id and click_at is null and served_at > now() - interval '1 day';
  else
    return false;
  end if;
  return found;
end;
$$;

create or replace function public.library_add_bookmark(p_edition uuid, p_page integer, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_me uuid := public.library_require_reader(); v_id uuid;
begin
  if public.library_access(v_me, p_edition) not in ('ad_free', 'ad_supported') then raise exception 'no_access' using errcode = '42501'; end if;
  if not exists (select 1 from public.library_edition_pages g where g.edition_id = p_edition and g.page_number = p_page) then raise exception 'no_page' using errcode = '22023'; end if;
  insert into public.library_bookmarks (reader_id, edition_id, page_number, note) values (v_me, p_edition, p_page, nullif(left(btrim(coalesce(p_note, '')), 300), ''))
  on conflict (reader_id, edition_id, page_number) do update set note = excluded.note returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.library_remove_bookmark(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not allowed' using errcode = '42501'; end if;
  delete from public.library_bookmarks where id = p_id and reader_id = auth.uid();
end;
$$;

-- what this reader holds and was reading
create or replace function public.library_my_shelf()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.library_require_reader();
begin
  return jsonb_build_object(
    'owned', coalesce((select jsonb_agg(public.library_card(v_me, t.edition_id) order by t.granted_at desc) from public.library_entitlements t
                        where t.reader_id = v_me and t.status = 'active' and public.library_access(v_me, t.edition_id) <> 'none'), '[]'::jsonb),
    'reading', coalesce((select jsonb_agg(public.library_card(v_me, s.edition_id) || jsonb_build_object('page_number', s.page_number) order by s.updated_at desc)
                          from public.library_reading_state s where s.reader_id = v_me and public.library_access(v_me, s.edition_id) <> 'none'), '[]'::jsonb),
    'subscription', (select jsonb_build_object('state', s.state, 'current_period_end', s.current_period_end) from public.library_subscriptions s
                      where s.reader_id = v_me and s.state <> 'checkout_created' order by s.updated_at desc limit 1),
    'plans', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'price_cents', p.price_cents, 'currency', p.currency, 'interval', p.billing_interval) order by p.price_cents)
                        from public.library_plans p where p.status = 'active' and p.effective_from <= now()), '[]'::jsonb));
end;
$$;

revoke all on function public.library_search(text, text, text, text, integer), public.library_book(uuid), public.library_open_page(uuid, integer), public.library_ad_slots(uuid),
  public.library_record_ad_event(uuid, text), public.library_add_bookmark(uuid, integer, text), public.library_remove_bookmark(uuid), public.library_my_shelf() from public, anon, service_role;
grant execute on function public.library_search(text, text, text, text, integer), public.library_book(uuid), public.library_open_page(uuid, integer), public.library_ad_slots(uuid),
  public.library_record_ad_event(uuid, text), public.library_add_bookmark(uuid, integer, text), public.library_remove_bookmark(uuid), public.library_my_shelf() to authenticated;

-- page pictures: a private bucket of its own (D25). A reader gets one only within a minute of opening that page themselves.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('library-pages', 'library-pages', false, 5242880, array['image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do nothing;

create or replace function public.library_may_read_page(p_name text)
returns boolean language sql volatile security definer set search_path = public as $$
  select exists (select 1 from public.library_page_grants g join public.library_edition_pages p on p.id = g.page_id
                  where g.reader_id = auth.uid() and p.image_path = p_name and g.created_at > clock_timestamp() - interval '1 minute'
                    and public.library_access(g.reader_id, p.edition_id) <> 'none');
$$;
revoke all on function public.library_may_read_page(text) from public, anon;
grant execute on function public.library_may_read_page(text) to authenticated;

drop policy if exists "Library pages: a reader reads a page just opened" on storage.objects;
create policy "Library pages: a reader reads a page just opened" on storage.objects for select to authenticated
  using (bucket_id = 'library-pages' and public.library_may_read_page(name));
drop policy if exists "Library pages: an editor adds" on storage.objects;
create policy "Library pages: an editor adds" on storage.objects for insert to authenticated
  with check (bucket_id = 'library-pages' and public.library_is_staff(array['editor']));
drop policy if exists "Library pages: an editor reads" on storage.objects;
create policy "Library pages: an editor reads" on storage.objects for select to authenticated
  using (bucket_id = 'library-pages' and public.library_is_staff(array['editor']));
