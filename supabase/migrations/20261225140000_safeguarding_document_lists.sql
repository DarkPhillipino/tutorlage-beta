-- SAFEGUARDING PHASE 2 (PM line 187 (b)), migration 15: a safeguarding file (a row of tutor_verification_documents WITH a case_id)
-- changes no gate, approval, list or count. The API cannot see those rows (the restrictive policy in migration 12), but these SECURITY
-- DEFINER functions read the table directly, so each of their untyped document reads gets "and <alias>.case_id is null":
--   admin_dashboard_numbers, admin_verification_board, admin_verification_queue, admin_recruitment_funnel  (admin counts and queues)
--   tutor_readiness, scan_approval_problems                                                             (approval: "another document waits")
--   tutor_machine_check_rows                                                                            (machine checks: the file list and the
--                                                                                                        two "same file" counts, so an ID used
--                                                                                                        again as a certified copy raises no flag)
--   admin_review_document                                                                               (the old review screen cannot accept
--                                                                                                        or turn down a safeguarding file)
-- Functions that read only named old types (identity, police, study proof, the third slot) are left alone: a safeguarding file never
-- has those types. With no safeguarding file in the table (both switches OFF, as today) every output is unchanged.
-- Each piece is replaced only where it occurs exactly as counted on dev, which phase 1 brought level with production (else this fails).

create or replace function public.patch_function_text(p_sig regprocedure, p_marker text, p_old text[], p_new text[], p_count integer[])
returns void
language plpgsql
set search_path = public
as $$
declare
  v_def text := pg_get_functiondef(p_sig);
  i integer;
  v_found integer;
begin
  if position(p_marker in v_def) > 0 then
    return;   -- already changed
  end if;
  for i in 1 .. array_length(p_old, 1) loop
    v_found := (length(v_def) - length(replace(v_def, p_old[i], ''))) / length(p_old[i]);
    if v_found <> p_count[i] then
      raise exception 'patch of % piece %: expected % place(s), found %', p_sig::text, i, p_count[i], v_found;
    end if;
    v_def := replace(v_def, p_old[i], p_new[i]);
  end loop;
  execute v_def;
end;
$$;

-- 1. Admin counts and queues
select public.patch_function_text('public.admin_dashboard_numbers()'::regprocedure, 'case_id',
  array[$p$from public.tutor_verification_documents d where d.tutor_id = tp.id$p$],
  array[$p$from public.tutor_verification_documents d where d.tutor_id = tp.id and d.case_id is null$p$],
  array[4]);

select public.patch_function_text('public.admin_verification_board()'::regprocedure, 'case_id',
  array[$p$from public.tutor_verification_documents d where d.tutor_id = tp.id$p$],
  array[$p$from public.tutor_verification_documents d where d.tutor_id = tp.id and d.case_id is null$p$],
  array[5]);

select public.patch_function_text('public.admin_verification_queue()'::regprocedure, 'case_id',
  array[$p$from public.tutor_verification_documents d where d.tutor_id = tp.id$p$],
  array[$p$from public.tutor_verification_documents d where d.tutor_id = tp.id and d.case_id is null$p$],
  array[2]);

select public.patch_function_text('public.admin_recruitment_funnel(date, date, text, text, text)'::regprocedure, 'case_id',
  array[$p$from public.tutor_verification_documents d where d.tutor_id = a.id$p$],
  array[$p$from public.tutor_verification_documents d where d.tutor_id = a.id and d.case_id is null$p$],
  array[1]);

-- 2. Approval: a safeguarding file waiting is not "another document waits" and not "a person is looking"
select public.patch_function_text('public.tutor_readiness(uuid)'::regprocedure, 'case_id',
  array[$p$where x.tutor_id = p_tutor and x.status::text in ('pending', 'under_review') and not (x.document_type::text = any (v_slots))$p$],
  array[$p$where x.tutor_id = p_tutor and x.case_id is null and x.status::text in ('pending', 'under_review') and not (x.document_type::text = any (v_slots))$p$],
  array[1]);

select public.patch_function_text('public.scan_approval_problems(uuid)'::regprocedure, 'case_id',
  array[$p$and x.document_type::text not in ('identity_doc', 'police_clearance', coalesce(v_third, ''))) then$p$,
        $p$where x.tutor_id = p_tutor and x.status::text = 'under_review') then$p$],
  array[$p$and x.document_type::text not in ('identity_doc', 'police_clearance', coalesce(v_third, '')) and x.case_id is null) then$p$,
        $p$where x.tutor_id = p_tutor and x.status::text = 'under_review' and x.case_id is null) then$p$],
  array[1, 1]);

-- 3. Machine checks
select public.patch_function_text('public.tutor_machine_check_rows(uuid)'::regprocedure, 'case_id',
  array[$p$     where x.tutor_id = p_tutor and x.status::text <> 'rejected'
     order by x.uploaded_at, x.id$p$,
        $p$     where x2.tutor_id <> p_tutor$p$,
        $p$     where x2.tutor_id = p_tutor and x2.id <> d.id$p$],
  array[$p$     where x.tutor_id = p_tutor and x.status::text <> 'rejected' and x.case_id is null
     order by x.uploaded_at, x.id$p$,
        $p$     where x2.tutor_id <> p_tutor and x2.case_id is null$p$,
        $p$     where x2.tutor_id = p_tutor and x2.id <> d.id and x2.case_id is null$p$],
  array[1, 1, 1]);

-- 4. The old review screen: a safeguarding file is "No such document" there (it is reviewed on the case screens, phase 4)
select public.patch_function_text('public.admin_review_document(uuid, text, text, date)'::regprocedure, 'case_id',
  array[$p$from public.tutor_verification_documents d where d.id = p_document for update;$p$],
  array[$p$from public.tutor_verification_documents d where d.id = p_document and d.case_id is null for update;$p$],
  array[1]);

drop function public.patch_function_text(regprocedure, text, text[], text[], integer[]);
