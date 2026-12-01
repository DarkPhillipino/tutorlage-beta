-- 30 Nov 2026 (PM line 125; plan item D3): ONE UPLOAD FOR EDUCATION STUDENTS. PREPARED ONLY, and switched off (signup_study_proof_counts_as_results) until the
-- CEO says yes.
--
-- Switched on: a tutor on the beginner path who says they are studying to teach no longer has to upload school results as well. Their proof of study (which an
-- applicant studying to teach must give already, and a person must accept: reasons study_proof_missing / study_proof_not_verified) also counts as the results
-- record. "Last year's proof is accepted until 31 March" is a rule the officer applies when reading the document: the database holds no year for a file.
-- Nothing else changes: the ID and police rules, the automatic checks (a proof of study still waits for a person), levels, subjects, and everyone else.
-- Rollback: Drake/programmer/rollbacks/20261208100000_student_one_upload_ROLLBACK.sql
insert into public.system_settings (setting_key, setting_value, description) values
  ('signup_study_proof_counts_as_results', 'false'::jsonb,
   'Sign-up: true = a beginner who is studying to teach uploads one document, their proof of study, which also counts as the results record (this year''s; last year''s until 31 March, checked by the officer). false = school results are asked for as well.')
on conflict (setting_key) do nothing;

-- The site and the admin app ask this to show the right list.
create or replace function public.signup_one_upload_open() returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select s.setting_value #>> '{}' from public.system_settings s where s.setting_key = 'signup_study_proof_counts_as_results') = 'true', false);
$$;
revoke all on function public.signup_one_upload_open() from public, anon, service_role;
grant execute on function public.signup_one_upload_open() to authenticated;

create or replace function public.tutor_study_proof_is_results(p_tutor uuid) returns boolean language sql stable security definer set search_path = public as $$
  select public.signup_one_upload_open()
     and exists (select 1 from public.tutor_onboarding o where o.tutor_id = p_tutor and o.track = 'beginner' and o.studying_to_teach);
$$;
revoke all on function public.tutor_study_proof_is_results(uuid) from public, anon, authenticated, service_role;

-- PATCHES, each in place: the old words must occur exactly once (spacing aside) or the file stops and changes nothing; a re-run is a no-op.
create or replace function public.one_upload_patch(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql set search_path = public as $$
declare
  v_def text := replace(pg_get_functiondef(p_fn), E'\r\n', E'\n');
  v_new text := btrim(replace(p_new, E'\r\n', E'\n'), E' \n');
  v_find text := regexp_replace(regexp_replace(btrim(replace(p_old, E'\r\n', E'\n'), E' \n'), '([].^$*+?(){}|\\[])', '\\\1', 'g'), '\s+', '\\s+', 'g');
  v_n integer;
begin
  if position(v_new in v_def) > 0 then
    return;
  end if;
  select count(*)::integer into v_n from regexp_matches(v_def, v_find, 'g');
  if v_n <> 1 then
    raise exception 'one upload: % : expected once, found % : %', p_fn, v_n, p_old;
  end if;
  execute regexp_replace(v_def, v_find, replace(v_new, '\', '\\'));
end;
$$;
revoke all on function public.one_upload_patch(regprocedure, text, text) from public, anon, authenticated, service_role;

select public.one_upload_patch('public.tutor_readiness(uuid)',
$o$if v_track in ('beginner', 'experienced') then$o$,
$n$if v_track in ('beginner', 'experienced') and not public.tutor_study_proof_is_results(p_tutor) then  -- ONE UPLOAD: a student's proof of study stands for the results$n$);

select public.one_upload_patch('public.tutor_onboarding_finished(uuid)',
$o$and exists (select 1 from public.tutor_verification_documents d
                  where d.tutor_id = p_tutor and d.status::text is distinct from 'rejected'
                    and d.document_type::text = case o.track when 'beginner' then 'subject_results' else 'proof_of_experience' end)$o$,
$n$and (public.tutor_study_proof_is_results(p_tutor)  /* ONE UPLOAD */ or exists (select 1 from public.tutor_verification_documents d
                  where d.tutor_id = p_tutor and d.status::text is distinct from 'rejected'
                    and d.document_type::text = case o.track when 'beginner' then 'subject_results' else 'proof_of_experience' end))$n$);

drop function public.one_upload_patch(regprocedure, text, text);
