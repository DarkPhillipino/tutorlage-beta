-- UNDO of migration 20261226100000_suggestion_categories.sql. Not a migration: run it by hand (SQL editor) only if the change must be removed.
-- FIRST publish a site that no longer calls send_platform_suggestion (without it the box says suggestions are not open) and close the new admin app.
-- It deletes the categories, pages, reference codes, related issues and resolved times for good. No suggestion is removed: one marked 'deferred' or
-- 'investigating' is set back to 'read'.
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('delete-old-suggestions') where exists (select 1 from cron.job where jobname = 'delete-old-suggestions');
  end if;
end $$;
drop function if exists public.delete_old_platform_suggestions();
drop function if exists public.admin_set_suggestion_issue(uuid, text);
drop function if exists public.send_platform_suggestion(text, text, text);

update public.platform_suggestions set status = 'read' where status in ('deferred', 'investigating');
alter table public.platform_suggestions drop constraint if exists platform_suggestions_status_values;
alter table public.platform_suggestions add constraint platform_suggestions_status_values check (status in ('new', 'read', 'planned', 'done', 'dismissed'));
drop index if exists public.platform_suggestions_reference_idx;

-- the insert check as it was (20261109054516)
create or replace function public.platform_suggestions_before_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
  v_recent integer;
  c_limit constant integer := 5;
begin
  select p.role::text into v_role from public.profiles p where p.id = new.user_id;
  if v_role is null then
    raise exception 'We could not find your account. Please sign in again.' using errcode = '23503';
  end if;

  new.body := btrim(coalesce(new.body, ''), E' \t\r\n');
  if char_length(new.body) < 1 then
    raise exception 'Please write your suggestion first.' using errcode = '22023';
  end if;
  if char_length(new.body) > 1000 then
    raise exception 'Please keep your suggestion to 1,000 characters or fewer.' using errcode = '22023';
  end if;

  -- At most 5 in any 24 hours per person. The lock makes two sends at the same moment count one after the other.
  perform pg_advisory_xact_lock(hashtextextended('platform_suggestions:' || new.user_id::text, 0));
  select count(*) into v_recent from public.platform_suggestions s
  where s.user_id = new.user_id and s.created_at > now() - interval '24 hours';
  if v_recent >= c_limit then
    raise exception 'You can send up to 5 suggestions a day. Please try again tomorrow.' using errcode = '54000';
  end if;

  -- What the database decides, whatever the caller sent.
  new.role := v_role;
  new.status := 'new';
  new.admin_note := null;
  new.handled_at := null;
  new.handled_by := null;
  new.created_at := now();
  return new;
end;
$$;
revoke all on function public.platform_suggestions_before_insert() from public, anon, authenticated, service_role;

alter table public.platform_suggestions
  drop column if exists category,
  drop column if exists route,
  drop column if exists reference,
  drop column if exists related_issue,
  drop column if exists resolved_at;

-- the admin's write as it was (20261105120000)
create or replace function public.admin_handle_suggestion(p_id uuid, p_status text, p_note text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  r public.platform_suggestions;
begin
  if auth.uid() is null or not public.is_active_admin() then
    raise exception 'Only an active admin can handle suggestions' using errcode = '42501';
  end if;
  if p_status is null or p_status not in ('new', 'read', 'planned', 'done', 'dismissed') then
    raise exception 'Choose a status: new, read, planned, done or dismissed' using errcode = '22023';
  end if;
  if v_note is not null and char_length(v_note) > 1000 then
    raise exception 'The note can be 1,000 characters at most' using errcode = '22023';
  end if;
  update public.platform_suggestions
  set status = p_status,
      admin_note = v_note,
      handled_at = case when p_status = 'new' then null else now() end,
      handled_by = case when p_status = 'new' then null else auth.uid() end
  where id = p_id
  returning * into r;
  if not found then
    raise exception 'No such suggestion' using errcode = 'P0002';
  end if;
  return jsonb_build_object('id', r.id, 'status', r.status, 'admin_note', r.admin_note, 'handled_at', r.handled_at, 'handled_by', r.handled_by);
end;
$$;
revoke all on function public.admin_handle_suggestion(uuid, text, text) from public, anon;
grant execute on function public.admin_handle_suggestion(uuid, text, text) to authenticated;
