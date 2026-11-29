-- WHILE THE MODULE 7 RULE IS OFF, NOTHING OFFERS, SHOWS OR DEMANDS THE MODULE (CEO, 29 Nov 2026; PM line 119). NOT APPLIED to production.
-- One place says whether Module 7 is offered; the site and the admin app ask it, and the tutor's route message no longer demands the module while it
-- is not offered. Stored training records are kept. The automatic matriculant grant is unchanged.

create or replace function public.module7_offered_for(p_tutor uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  select coalesce((select s.setting_value #>> '{}' = 'true' from public.system_settings s where s.setting_key = 'module7_gate_on'), false);
$f$;
revoke all on function public.module7_offered_for(uuid) from public, anon, authenticated, service_role;

-- For the person asking (a signed-out visitor too: the founding page words it).
create or replace function public.module7_offered()
returns boolean language sql stable security definer set search_path = public as $f$
  select public.module7_offered_for(auth.uid());
$f$;
revoke all on function public.module7_offered() from public, service_role;
grant execute on function public.module7_offered() to anon, authenticated;

create or replace function public.admin_module7_offered(p_tutor uuid default null)
returns boolean language plpgsql stable security definer set search_path = public as $f$
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  return public.module7_offered_for(p_tutor);
end
$f$;
revoke all on function public.admin_module7_offered(uuid) from public, anon, service_role;
grant execute on function public.admin_module7_offered(uuid) to authenticated;

-- The tutor's route message (documents route and the full route) names the module only where it is offered.
do $patch$
declare
  v_def text := replace(pg_get_functiondef('public.tier1_status(text)'::regprocedure), E'\r\n', E'\n');
  c record;
begin
  if position('module7_offered_for' in v_def) > 0 then
    return;  -- already patched
  end if;
  for c in select * from (values
    ($o$v_reason := 'Next, finish Module 7 (safeguarding) and agree to the code of conduct.';$o$,
     $n$v_reason := case when public.module7_offered_for(v_tutor) then 'Next, finish Module 7 (safeguarding) and agree to the code of conduct.'
                       else 'Your results are checked. Tutorlage approves the subject from your teaching profile and tells you when it is done.' end;$n$),
    ($o$v_reason := 'First, finish the training: all seven modules.';$o$,
     $n$v_reason := case when public.module7_offered_for(v_tutor) then 'First, finish the training: all seven modules.'
                       else 'The training for this route is not open yet.' end;$n$)
  ) x(old, new)
  loop
    if (length(v_def) - length(replace(v_def, c.old, ''))) / length(c.old) <> 1 then
      raise exception 'module7_hidden: tier1_status: expected one "%"', c.old;
    end if;
    v_def := replace(v_def, c.old, c.new);
  end loop;
  execute v_def;
end
$patch$;
