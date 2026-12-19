-- ACADEMY D28 (PM line 219 decision 3, item (a)): the tutor's appeal page shows the STATED REASON of the decision, never a reviewer's private notes.
-- The reason of a restriction or suspension is the note the deciding person wrote for the record in admin_academy_decide_stage (basis ->> 'reason'): it is the one
-- sentence the tutor is entitled to know. What stays hidden from the tutor: evidence notes, review notes, spot-check notes, the name of anyone, the appeal's decision note.
-- Only my_academy_stage_appeal() changes: it also returns 'reason' and 'decided_on' while the stage is restricted or suspended (null otherwise).
-- Everything stays OFF: the function still answers {available:false} while academy_enabled is off. Nothing else changes.
-- UNDO: re-create my_academy_stage_appeal() from 20261228220000.
create or replace function public.my_academy_stage_appeal()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
  s public.tutor_teaching_stage;
  v_days integer := coalesce((public.academy_standard_value('stage_appeal_days') #>> '{}')::integer, 30);
  a public.academy_stage_appeals;
begin
  if not public.academy_switch('academy_enabled') then return jsonb_build_object('available', false); end if;
  select * into s from public.tutor_teaching_stage x where x.tutor_id = v_me;
  select * into a from public.academy_stage_appeals x where x.tutor_id = v_me order by x.created_at desc limit 1;
  return jsonb_build_object('available', true, 'stage', coalesce(s.stage, 'not_started'),
    'can_appeal', coalesce(s.stage in ('restricted', 'suspended') and s.changed_at >= now() - make_interval(days => v_days)
                  and not exists (select 1 from public.academy_stage_appeals x where x.tutor_id = v_me and x.decision_at = s.changed_at), false),
    'window_ends', case when s.stage in ('restricted', 'suspended') then s.changed_at + make_interval(days => v_days) end,
    'decided_on', case when s.stage in ('restricted', 'suspended') then s.changed_at end,
    'reason', case when s.stage in ('restricted', 'suspended') then s.basis ->> 'reason' end,
    'appeal', case when a.id is null then null else jsonb_build_object('status', a.status, 'outcome', a.outcome, 'asked_at', a.created_at, 'decided_at', a.decided_at) end);
end;
$$;
revoke all on function public.my_academy_stage_appeal() from public, anon;
grant execute on function public.my_academy_stage_appeal() to authenticated;
