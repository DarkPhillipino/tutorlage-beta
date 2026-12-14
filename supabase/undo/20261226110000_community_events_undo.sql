-- Undo of 20261226110000_community_events.sql. Removes the daily job, the three functions and the table. THE COUNTS COLLECTED SO FAR ARE DELETED with
-- the table; copy them out first if they are wanted. A site already published keeps working without it: its counting calls fail quietly.
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('delete-old-community-events') where exists (select 1 from cron.job where jobname = 'delete-old-community-events');
  end if;
end $$;
drop function if exists public.log_community_event(jsonb);
drop function if exists public.admin_community_summary(date, date);
drop function if exists public.delete_old_community_events();
drop table if exists public.community_events;
