-- RECRUITMENT STANDARDS, STAGE 4, part 1b (found while building the room evidence fix; same kind of defect as 20261223100500). Additive. NOT applied until a PM
-- publish line, and it must be applied together with or after stages 2 to 4, never later than them.
--
-- THE DEFECT: the daily retention job's money-records category deletes old sessions and first checks, with `retention_assert_foreign_keys`, that the list of
-- tables pointing at `sessions` is exactly the list it knows. Stage 2 added three such links and stage 4 adds a fourth, none of them on the list:
--   session_admin_confirmations.session_id   on delete CASCADE   (an officer's confirmation of a lesson; goes with the lesson)
--   tutor_assessment_ratings.session_id      on delete SET NULL  (the audit trail keeps the rating line, loses only the pointer)
--   tutor_subject_ratings.session_id         on delete SET NULL  (same)
--   session_room_evidence.session_id         on delete CASCADE   (this stage's snapshot; goes with the lesson, never before it)
-- Once any of them is applied the guard refuses (the job's category fails every night and old sessions are never cleared). Proved on the development database
-- with a rolled-back guard run before this file was written.
-- The fix names the four links in the allow-list, on the LIVE text of retention_run_money_records() (so nothing else in it can drift), checks that the one
-- place to change was found exactly once, and still refuses any OTHER new link. Running it twice changes nothing.
-- UNDO: restore the list text without the four links named above.
do $retention$
declare
  v_def text := replace(pg_get_functiondef('public.retention_run_money_records()'::regprocedure), E'\r\n', E'\n');
  v_old constant text := '''video_rooms.session_id:c''';
  v_new constant text := '''video_rooms.session_id:c'', ''session_admin_confirmations.session_id:c'', ''tutor_assessment_ratings.session_id:n'', ''tutor_subject_ratings.session_id:n'', ''session_room_evidence.session_id:c''';
begin
  if position('session_room_evidence.session_id' in v_def) > 0 then
    return;  -- already patched
  end if;
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'retention_run_money_records: expected the sessions link list once, nothing changed';
  end if;
  execute replace(v_def, v_old, v_new);
end
$retention$;
