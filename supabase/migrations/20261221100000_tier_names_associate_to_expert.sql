-- 9 Dec 2026 (CEO, PM line 160: "name the levels starting from associate, established, advanced and expert being the highest").
-- The four tiers get their public names. Names only: no price, commission, rule or quote changes. Everything on the site reads the name from
-- this column (the price page, the tutor's request list, the tutor's page, the admin Levels screen), so nothing else has to change.
-- Rollback: Drake/programmer/rollbacks/20261221100000_tier_names_associate_to_expert_ROLLBACK.sql
update public.tier_definitions set public_name = 'Associate'   where id = 1;
update public.tier_definitions set public_name = 'Established' where id = 2;
update public.tier_definitions set public_name = 'Advanced'    where id = 3;
update public.tier_definitions set public_name = 'Expert'      where id = 4;
