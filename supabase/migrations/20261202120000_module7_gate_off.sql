-- CEO, 29 Nov 2026: Module 7 is not finished and was meant for tutors, not teachers; do not use it as a gate until January 2027 or later.
-- Subject approval no longer waits for it. To turn the rule on again (only on the CEO's word): put the setting 'module7_gate_on' to true.
-- APPLIED to production by the PM on 29 Nov 2026 about 19:42 (recorded there as 20261129174200 module7_gate_off). This file is that change.
create or replace function public.subject_approval_blocker(p_tutor uuid)
 returns text
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select case
    when not coalesce((select s.setting_value #>> '{}' = 'true' from public.system_settings s where s.setting_key = 'module7_gate_on'), false) then null
    when public.tier1_training_complete(p_tutor) or public.module7_exemption_active(p_tutor) then null
    else 'This tutor has not finished Module 7 and accepted the Tutor Code of Conduct yet, so a subject cannot be approved.' end;
$function$;
insert into public.system_settings (setting_key, setting_value, description)
values ('module7_gate_on', 'false'::jsonb, 'Whether subject approval waits for Module 7. Off by the CEO, 29 Nov 2026, until January 2027 or later.')
on conflict (setting_key) do nothing;
