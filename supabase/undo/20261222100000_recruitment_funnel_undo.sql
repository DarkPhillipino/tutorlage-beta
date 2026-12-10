-- UNDO of migration 20261222100000_recruitment_funnel.sql. Not a migration: run it by hand (SQL editor) only if the recruitment counting must be removed.
-- It deletes the counted lines for good. Before running it, publish an app version that no longer calls log_recruitment_event and
-- record_my_recruitment (or switch nothing: the app ignores a failed count, it only adds a 404 line to the browser console).
-- Nothing else in the database depends on these objects.
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('delete-old-recruitment-events') where exists (select 1 from cron.job where jobname = 'delete-old-recruitment-events');
  end if;
end $$;
drop trigger if exists close_account_recruitment on public.account_deletion_records;
drop function if exists public.close_account_recruitment();
drop function if exists public.delete_old_recruitment_events();
drop function if exists public.admin_recruitment_funnel(date, date, text, text, text);
drop function if exists public.record_my_recruitment(uuid);
drop function if exists public.log_recruitment_event(jsonb);
drop table if exists public.recruitment_accounts;
drop table if exists public.recruitment_events;
