-- COMMUNITY COUNTS (startup-positioning release 2, stage D; plan sections 6 and 11.3; PM line 195, 14 Dec 2026). Adds only; nothing existing is changed.
--
--   NEW  table     public.community_events         one line per counted step: fixed words and numbers only (event, page group, broad role, component
--                                                  version, first source kind and tag, the chosen card, device class), the random browser number the other
--                                                  counts use, and the event's own id. No account, name, e-mail, address, message or typed text has a column.
--   NEW  function  log_community_event(jsonb)      signed-out allowed; ignores anything of the wrong shape; never raises; a repeated event id is kept once.
--   NEW  function  admin_community_summary(date, date)   admins only; totals only (never a person or a browser number).
--   NEW  function  delete_old_community_events() + daily job: lines older than 13 months are removed, as for the recruitment counts.
--
-- A browser can only add counts, and the adds are capped per browser and per hour. The counts say what was seen and clicked; a sent suggestion itself is
-- in platform_suggestions, which is the record to trust for how many were sent.

create table if not exists public.community_events (
  id bigint generated always as identity primary key,
  event_id uuid not null unique,
  created_at timestamptz not null default now(),
  event_name text not null check (event_name in (
    'startup_section_viewed', 'startup_story_clicked', 'suggestion_box_viewed', 'support_journey_viewed', 'support_action_selected',
    'platform_share_initiated', 'platform_link_copied', 'feedback_submitted', 'feature_suggestion_submitted', 'changelog_viewed', 'changelog_entry_opened')),
  visitor_id uuid not null,
  page text not null check (page in ('home', 'about', 'support', 'updates', 'learn', 'teach', 'other')),
  role text not null check (role in ('visitor', 'learner', 'parent', 'tutor')),
  component_version smallint not null check (component_version between 1 and 999),
  source_kind text check (source_kind in ('tag', 'tutor', 'google', 'search', 'whatsapp', 'social', 'site', 'direct')),
  campaign_tag text check (campaign_tag ~ '^[a-z0-9_-]{1,32}$'),
  action text check (action in ('spread_word', 'share_feedback', 'learn_with_us', 'recommend_tutor', 'suggest_feature', 'follow_progress')),
  device text check (device in ('mobile', 'tablet', 'desktop'))
);
create index if not exists community_events_created_idx on public.community_events (created_at);
create index if not exists community_events_visitor_idx on public.community_events (visitor_id, created_at);

alter table public.community_events enable row level security;
revoke all on public.community_events from public, anon, authenticated, service_role;

-- One count from a browser. Shape is checked here as well as by the table, so a bad line is dropped quietly instead of raising. Limits: 60 lines per
-- browser number per hour, and at most 5000 new browser numbers per hour over all browsers (a script inventing numbers cannot fill the table).
create or replace function public.log_community_event(p_event jsonb)
returns void language plpgsql volatile security definer set search_path = public as $f$
declare
  v_id uuid; v_visitor uuid;
  v_name text := p_event ->> 'event_name';
  v_page text := p_event ->> 'page';
  v_role text := p_event ->> 'role';
  v_version text := p_event ->> 'component_version';
  v_src text := nullif(p_event ->> 'source_kind', '');
  v_tag text := nullif(lower(btrim(coalesce(p_event ->> 'campaign_tag', ''))), '');
  v_action text := nullif(p_event ->> 'action', '');
  v_dev text := nullif(p_event ->> 'device', '');
  uuid_re constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
begin
  if jsonb_typeof(p_event) is distinct from 'object' then return; end if;
  if coalesce(p_event ->> 'event_id', '') !~* uuid_re or coalesce(p_event ->> 'visitor_id', '') !~* uuid_re then return; end if;
  v_id := (p_event ->> 'event_id')::uuid;
  v_visitor := (p_event ->> 'visitor_id')::uuid;
  if v_name is null or v_name not in ('startup_section_viewed', 'startup_story_clicked', 'suggestion_box_viewed', 'support_journey_viewed', 'support_action_selected',
       'platform_share_initiated', 'platform_link_copied', 'feedback_submitted', 'feature_suggestion_submitted', 'changelog_viewed', 'changelog_entry_opened') then return; end if;
  if v_page is null or v_page not in ('home', 'about', 'support', 'updates', 'learn', 'teach', 'other') then return; end if;
  if v_role is null or v_role not in ('visitor', 'learner', 'parent', 'tutor') then return; end if;
  if v_version is null or v_version !~ '^[1-9][0-9]{0,2}$' then return; end if;
  if v_src is not null and v_src not in ('tag', 'tutor', 'google', 'search', 'whatsapp', 'social', 'site', 'direct') then v_src := null; end if;
  if v_tag is not null and v_tag !~ '^[a-z0-9_-]{1,32}$' then v_tag := null; end if;
  if v_dev is not null and v_dev not in ('mobile', 'tablet', 'desktop') then v_dev := null; end if;
  -- only the three "which card" events carry a card, and each of them must
  if v_name in ('support_action_selected', 'platform_share_initiated', 'platform_link_copied') then
    if v_action is null or v_action not in ('spread_word', 'share_feedback', 'learn_with_us', 'recommend_tutor', 'suggest_feature', 'follow_progress') then return; end if;
  else
    v_action := null;
  end if;
  if (select count(*) from public.community_events e where e.visitor_id = v_visitor and e.created_at > now() - interval '1 hour') >= 60 then return; end if;
  if not exists (select 1 from public.community_events e where e.visitor_id = v_visitor)
     and (select count(distinct e.visitor_id) from public.community_events e where e.created_at > now() - interval '1 hour') >= 5000 then return; end if;
  insert into public.community_events (event_id, event_name, visitor_id, page, role, component_version, source_kind, campaign_tag, action, device)
  values (v_id, v_name, v_visitor, v_page, v_role, v_version::smallint, v_src, v_tag, v_action, v_dev)
  on conflict (event_id) do nothing;
exception when others then
  return; -- counting never fails a page
end
$f$;

-- THE SUMMARY (admins only, totals only). Dates are South African days, both included; the last 28 days when none are given. Lines filed under a
-- campaign tag that starts "test" are left out, as in the recruitment report.
create or replace function public.admin_community_summary(p_from date default null, p_to date default null)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
declare
  v_to date := coalesce(p_to, (now() at time zone 'Africa/Johannesburg')::date);
  v_from date := coalesce(p_from, coalesce(p_to, (now() at time zone 'Africa/Johannesburg')::date) - 27);
  v_out jsonb;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if v_from > v_to or v_to - v_from > 400 then raise exception 'Choose a range of at most 400 days' using errcode = '22023'; end if;
  with ev as (
    select e.* from public.community_events e
     where e.created_at >= (v_from::timestamp at time zone 'Africa/Johannesburg')
       and e.created_at < ((v_to + 1)::timestamp at time zone 'Africa/Johannesburg')
       and coalesce(e.campaign_tag, '') not like 'test%'
  )
  select jsonb_build_object(
    'from', v_from, 'to', v_to,
    'counting_since', (select min(created_at) from public.community_events),
    'events', coalesce((select jsonb_agg(jsonb_build_object('event', k.event_name, 'times', k.n, 'browsers', k.b) order by k.event_name)
                          from (select event_name, count(*) as n, count(distinct visitor_id) as b from ev group by 1) k), '[]'::jsonb),
    'breakdown', coalesce((select jsonb_agg(jsonb_build_object('event', k.event_name, 'page', k.page, 'role', k.role, 'action', k.action, 'device', k.device,
                             'source', k.source_kind, 'tag', k.campaign_tag, 'version', k.component_version, 'times', k.n, 'browsers', k.b)
                             order by k.event_name, k.page, k.role, k.action, k.device, k.source_kind, k.campaign_tag, k.component_version)
                             from (select event_name, page, role, action, device, source_kind, campaign_tag, component_version, count(*) as n, count(distinct visitor_id) as b
                                     from ev group by 1, 2, 3, 4, 5, 6, 7, 8) k), '[]'::jsonb)
  ) into v_out;
  return v_out;
end
$f$;

create or replace function public.delete_old_community_events()
returns void language sql volatile security definer set search_path = public as $f$
  delete from public.community_events where created_at < now() - interval '13 months';
$f$;

revoke all on function public.log_community_event(jsonb) from public, service_role;
grant execute on function public.log_community_event(jsonb) to anon, authenticated;
revoke all on function public.admin_community_summary(date, date) from public, anon, service_role;
grant execute on function public.admin_community_summary(date, date) to authenticated;
revoke all on function public.delete_old_community_events() from public, anon, authenticated, service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('delete-old-community-events') where exists (select 1 from cron.job where jobname = 'delete-old-community-events');
    perform cron.schedule('delete-old-community-events', '44 1 * * *', 'select public.delete_old_community_events();');
  end if;
end $$;
