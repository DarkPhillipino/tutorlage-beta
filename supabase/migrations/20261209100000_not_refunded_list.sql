-- 30 Nov 2026 (PM line 125, left over from item 1 of the 28 Nov work order): the family's "Cancelled" list says which lessons were cancelled on the day and NOT
-- refunded. One read-only question; no table, rule or money changes. PREPARED ONLY.
-- Rollback: Drake/programmer/rollbacks/20261209100000_not_refunded_list_ROLLBACK.sql
create or replace function public.my_unrefunded_cancellations(p_sessions uuid[])
returns table (session_id uuid)
language plpgsql stable security definer set search_path = public as $f$
#variable_conflict use_column
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if coalesce(array_length(p_sessions, 1), 0) > 500 then
    raise exception 'Too many sessions at once' using errcode = '22023';
  end if;
  return query
    select s.id
      from public.late_cancellations l
      join public.sessions s on s.id = l.session_id
     where l.session_id = any (p_sessions) and l.excused_at is null  -- excused: the money went back, so nothing is said
       and (auth.uid() in (l.payer_id, s.student_id, s.booked_by_profile_id) or public.can_act_for_learner(s.student_id));
end;
$f$;
revoke all on function public.my_unrefunded_cancellations(uuid[]) from public, anon;
grant execute on function public.my_unrefunded_cancellations(uuid[]) to authenticated;
