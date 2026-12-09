-- 9 Dec 2026 (CEO, PM line 160: Advanced and Expert stay off the price page until somebody is on them, and show by themselves when somebody is).
-- The price page used to count every tutor_profiles row in a hidden tier, which also counted a seeded test account (4D, no lessons). This adds:
--   NEW table    tier_reveal_exclusions   profile_id + reason: tutor accounts that must never make a tier appear (test figures). No policy, no right for
--                                         any API role; only the function below reads it. Seeded with the one 4D test account found on production on 9 Dec.
--   NEW function tutors_in_tiers()       what a learner may call: for each tier, how many REAL tutors are in it, a number and nothing about a person.
--                                         Real = verified, not declined, and not a review/Demo account, not staff on the online-payment test, not an admin
--                                         account, not in paying_customer_exclusions (the CEO's own accounts) and not in tier_reveal_exclusions: the same
--                                         exclusions as the paying-customer count (20261118160000) plus the one table above.
-- Nothing existing is changed. A page that cannot call the function keeps the hidden tiers hidden (the safe side).
-- Rollback: Drake/programmer/rollbacks/20261221110000_tutors_in_tiers_for_reveal_ROLLBACK.sql
create table if not exists public.tier_reveal_exclusions (
  profile_id uuid primary key references public.tutor_profiles(id) on delete cascade,
  reason text not null,
  added_at timestamptz not null default now()
);
alter table public.tier_reveal_exclusions enable row level security;
revoke all on table public.tier_reveal_exclusions from public, anon, authenticated, service_role;

insert into public.tier_reveal_exclusions (profile_id, reason)
select t.id, 'Test account at 4D with no lessons (CEO, 2 Dec 2026: only Amira, Odi and Lineo are real tutors)'
  from public.tutor_profiles t
 where t.id = 'ee09e8be-adb6-4fd6-8122-f53f98e5b6d5'
on conflict (profile_id) do nothing;

create or replace function public.tutors_in_tiers()
returns table (tier_id integer, tutors integer)
language sql
stable
security definer
set search_path = public
as $$
  select t.current_tier_id, count(*)::integer
    from public.tutor_profiles t
   where t.current_tier_id is not null
     and t.is_verified
     and t.declined_at is null
     and not exists (select 1 from public.review_accounts r where r.user_id = t.id)
     and not exists (select 1 from public.wallet_online_staff s where s.profile_id = t.id)
     and not exists (select 1 from public.admin_profiles a where a.id = t.id)
     and not exists (select 1 from public.paying_customer_exclusions x where x.profile_id = t.id)
     and not exists (select 1 from public.tier_reveal_exclusions e where e.profile_id = t.id)
   group by t.current_tier_id;
$$;
revoke all on function public.tutors_in_tiers() from public;
grant execute on function public.tutors_in_tiers() to anon, authenticated;
