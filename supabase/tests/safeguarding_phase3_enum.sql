-- SAFEGUARDING PHASE 3 (PM line 200 (d)): rolled-back proof of the three staff role migrations 20261225180000 to 20261225180002.
-- scripts/run-rolled-back-test.mjs refuses enum migrations, so this file holds their statements itself (one each, copied word for word).
-- Run it as it is on dev: it always ends in an exception, so nothing is kept. A new enum value cannot be USED in the transaction that
-- adds it, so this proof only adds and reads labels; safeguarding_phase3.sql tests the behaviour with stand-in roles.
do $enum$
declare
  v_before text[]; v_after text[]; v_new text[];
begin
  select array_agg(enumlabel::text order by enumsortorder) into v_before from pg_enum where enumtypid = 'public.admin_role'::regtype;
  execute $q$alter type public.admin_role add value if not exists 'safeguarding_reviewer'$q$;
  execute $q$alter type public.admin_role add value if not exists 'screening_representative'$q$;
  execute $q$alter type public.admin_role add value if not exists 'compliance_administrator'$q$;
  select array_agg(enumlabel::text order by enumsortorder) into v_after from pg_enum where enumtypid = 'public.admin_role'::regtype;
  select array_agg(x order by x) into v_new from unnest(v_after) x where x <> all (v_before);
  raise exception E'SAFEGUARDING PHASE 3 ROLE PROOF (rolled back): added: %; before: %; admins holding a new role: %',
    coalesce(array_to_string(v_new, ', '), 'none'), array_to_string(v_before, ', '),
    (select count(*) from public.admin_profiles a where a.admin_role::text in ('safeguarding_reviewer', 'screening_representative', 'compliance_administrator'));
end
$enum$;
