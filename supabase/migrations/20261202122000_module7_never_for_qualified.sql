-- QUALIFIED TEACHERS ARE NEVER ASKED FOR MODULE 7, also once the module is finished and the rule is on (CEO, 29 Nov 2026; PM line 120). NOT APPLIED.
-- "Qualified" is a VERIFIED credential of a qualified educator: a teaching degree (any number of years), SACE registration, subject leader, examination
-- marker or moderator. A student teacher's and a higher certificate's credential do not count. The Terms are unchanged.

create or replace function public.tutor_is_qualified_educator(p_tutor uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  select exists (select 1 from public.tutor_credentials c where c.tutor_id = p_tutor and c.status = 'verified'
    and c.credential_code in ('teaching_degree', 'teaching_degree_2y', 'teaching_degree_3y', 'teaching_degree_4y', 'sace_registered_teacher',
                              'sace_fet_subject_teacher', 'subject_leader', 'exam_marker', 'exam_moderator_examiner'));
$f$;
revoke all on function public.tutor_is_qualified_educator(uuid) from public, anon, authenticated, service_role;

create or replace function public.module7_offered_for(p_tutor uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  select coalesce((select s.setting_value #>> '{}' = 'true' from public.system_settings s where s.setting_key = 'module7_gate_on'), false)
     and not coalesce(public.tutor_is_qualified_educator(p_tutor), false);
$f$;
revoke all on function public.module7_offered_for(uuid) from public, anon, authenticated, service_role;

create or replace function public.subject_approval_blocker(p_tutor uuid)
 returns text
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select case
    when not public.module7_offered_for(p_tutor) then null
    when public.tier1_training_complete(p_tutor) or public.module7_exemption_active(p_tutor) then null
    else 'This tutor has not finished Module 7 and accepted the Tutor Code of Conduct yet, so a subject cannot be approved.' end;
$function$;
revoke all on function public.subject_approval_blocker(uuid) from public, anon, authenticated, service_role;
