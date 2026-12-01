-- 1 Dec 2026 (PM line 127): TUTORS' OWN CODES OPEN. APPLY ON FRIDAY NIGHT, 4 Dec 2026, after 20261210100000, 110000 and 120000, once the site is live.
-- Off again at any time with the same setting set to false: families who joined keep their discount.
-- Rollback: Drake/programmer/rollbacks/20261210130000_open_tutor_codes_ROLLBACK.sql
update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'tutor_codes_open';
