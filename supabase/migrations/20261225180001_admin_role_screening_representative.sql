-- SAFEGUARDING PHASE 3 (14 Dec 2026, PM line 200 (d)): a new staff role, in a file of its own because Postgres cannot use a new enum value in the
-- transaction that adds it. Nobody is given it by this file.
alter type public.admin_role add value if not exists 'screening_representative';
