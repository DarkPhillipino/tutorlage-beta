-- Rolled-back test of 20261228160000_academy_cost_entries.sql (Tutorlage Academy, D22). Made-up people, made-up course content, made-up amounts.
-- Chain: the level/assessment migrations a database lacks, then the Academy files 100000 to 160000, then this file.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  ad uuid := gen_random_uuid(); vo uuid := gen_random_uuid(); fin uuid := gen_random_uuid(); stu uuid := gen_random_uuid();
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); tc uuid := gen_random_uuid();
  m1 date := date_trunc('month', current_date)::date; d1 date := current_date;
  e1 uuid; e2 uuid; e3 uuid; e4 uuid; att uuid; j jsonb; zar jsonb; usd jsonb; n_ledger int; n_prices text; nfail int; nlines int; v text;
begin
  execute $mk$
    create function pg_temp.chk(p_id text, p_label text, p_got text, p_want text) returns text language sql as $f$
      select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null')
             || case when p_got is not distinct from p_want then ' ok' else ' FAIL (want ' || coalesce(p_want, 'null') || ')' end || E'\n'
    $f$ $mk$;
  execute $mk$
    create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
    declare v text;
    begin
      perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true);
      set local role authenticated;
      begin
        execute p_sql into v;
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return coalesce(v, 'null');
      exception when others then
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return 'ERR: ' || split_part(sqlerrm, ':', 1);
      end;
    end $f$ $mk$;
  execute $mk$
    create function pg_temp.run_anon(p_sql text) returns text language plpgsql as $f$
    declare v text;
    begin
      perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
      set local role anon;
      begin
        execute p_sql into v;
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return coalesce(v, 'null');
      exception when others then
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return 'ERR: ' || split_part(sqlerrm, ':', 1);
      end;
    end $f$ $mk$;
  execute $mk$
    create function pg_temp.payload(p_code text, p_ver int) returns jsonb language sql as $f$
      select jsonb_build_object('course_code', p_code, 'version', p_ver, 'title', 'Test course ' || p_code, 'minutes', 60, 'can_test_out', false, 'requires_safeguarding', false,
        'units', jsonb_build_array(jsonb_build_object('sequence', 1, 'title', 'Unit 1', 'content', 'content 1', 'minutes', 10),
                                   jsonb_build_object('sequence', 2, 'title', 'Unit 2', 'content', 'content 2', 'minutes', 10)),
        'items',
          (select jsonb_agg(jsonb_build_object('code', p_code || '-' || f || '-' || lpad(n::text, 2, '0'), 'form', f, 'objective', 'o' || ((n + 1) / 2),
                  'competency', 'diagnostic_judgement', 'critical', n = 1, 'question', 'Q ' || f || n, 'options', jsonb_build_array('right', 'wrong1', 'wrong2'), 'explanation', 'Because.'))
             from unnest(array['A', 'B']) f, generate_series(1, 10) n)
          || (select jsonb_agg(jsonb_build_object('code', p_code || '-D-' || lpad(n::text, 2, '0'), 'form', 'D', 'objective', 'o1',
                  'competency', 'assessment_literacy', 'critical', false, 'question', 'QD' || n, 'options', jsonb_build_array('right', 'wrong1', 'wrong2'), 'explanation', 'Because.'))
             from generate_series(1, 3) n)
          || (select jsonb_agg(jsonb_build_object('code', p_code || '-R-' || lpad(n::text, 2, '0'), 'form', 'R', 'objective', 'o' || ((n + 1) / 2),
                  'competency', 'assessment_literacy', 'critical', false, 'question', 'QR' || n, 'options', jsonb_build_array('right', 'wrong1', 'wrong2'), 'explanation', 'Because.'))
             from generate_series(1, 10) n),
        'remediation', (select jsonb_agg(jsonb_build_object('objective', 'o' || n, 'title', 'Card o' || n, 'content', 'Do this.')) from generate_series(1, 5) n))
    $f$ $mk$;
  execute $mk$
    create function pg_temp.complete(p_tutor uuid, p_code text, p_ver int, p_practical boolean) returns void language plpgsql as $f$
    declare v_att uuid;
    begin
      insert into public.academy_course_attempts (tutor_id, course_code, version, route, form, items, submitted_at, score, total, critical_passed, passed)
      values (p_tutor, p_code, p_ver, 'course', 'A', '[]'::jsonb, now(), 10, 10, true, true) returning id into v_att;
      insert into public.academy_course_completions (tutor_id, course_code, version, attempt_id, route, practical_passed_at)
      values (p_tutor, p_code, p_ver, v_att, 'course', case when p_practical then now() end);
    end $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (ad, z, 'authenticated', 'authenticated', 'acad.d22.ad.' || ad || '@example.invalid', jsonb_build_object('first_name', 'Ada', 'date_of_birth', adult), '{}'),
    (vo, z, 'authenticated', 'authenticated', 'acad.d22.vo.' || vo || '@example.invalid', jsonb_build_object('first_name', 'Vic', 'date_of_birth', adult), '{}'),
    (fin, z, 'authenticated', 'authenticated', 'acad.d22.fi.' || fin || '@example.invalid', jsonb_build_object('first_name', 'Finn', 'date_of_birth', adult), '{}'),
    (stu, z, 'authenticated', 'authenticated', 'acad.d22.st.' || stu || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Stu', 'date_of_birth', adult), '{}'),
    (ta, z, 'authenticated', 'authenticated', 'acad.d22.ta.' || ta || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tia', 'date_of_birth', adult), '{}'),
    (tb, z, 'authenticated', 'authenticated', 'acad.d22.tb.' || tb || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tom', 'date_of_birth', adult), '{}'),
    (tc, z, 'authenticated', 'authenticated', 'acad.d22.tc.' || tc || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tess', 'date_of_birth', adult), '{}');
  insert into public.admin_profiles (id, first_name, surname, email, admin_role) values
    (ad, 'Ada', 'Admin', 'acad.d22.ad.' || ad || '@example.invalid', 'super_admin'),
    (vo, 'Vic', 'Officer', 'acad.d22.vo.' || vo || '@example.invalid', 'verification_officer'),
    (fin, 'Finn', 'Finance', 'acad.d22.fi.' || fin || '@example.invalid', 'finance_manager');
  perform pg_temp.run_as(ad, format('select public.admin_academy_load_course(%L::jsonb)::text', pg_temp.payload('at08', 1)::text));

  -- 1. nothing is invented --------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('C1', 'no cost entry exists and the summary has no currency rows', (select count(*)::text from public.academy_cost_entries) || ' ' || jsonb_array_length((pg_temp.run_as(fin, format('select public.admin_academy_cost_summary(%L, %L)::text', m1, d1))::jsonb) -> 'by_currency')::text, '0 0');
  r := r || pg_temp.chk('C1b', '...and the enrolment count is a real zero', ((pg_temp.run_as(fin, format('select public.admin_academy_cost_summary(%L, %L)::text', m1, d1))::jsonb) -> 'counts' ->> 'enrolments'), '0');

  -- 2. who may enter, void, read ----------------------------------------------------------------------------------------------------------------------
  v := format('select public.admin_academy_add_cost(%L, %L, ''ZAR'', ''platform'', 100000, ''Hosting invoice INV-001 for the month'')::text', m1, d1);
  r := r || pg_temp.chk('C2', 'an officer, a student, a tutor and anonymous cannot enter a cost', pg_temp.run_as(vo, v) || ' | ' || pg_temp.run_as(stu, v) || ' | ' || pg_temp.run_as(ta, v) || ' | ' || pg_temp.run_anon(v),
                        'ERR: not allowed | ERR: not allowed | ERR: not allowed | ERR: permission denied for function admin_academy_add_cost');
  r := r || pg_temp.chk('C2b', 'an officer, a student and anonymous cannot read the list or the summary', pg_temp.run_as(vo, 'select public.admin_academy_costs()::text') || ' | ' || pg_temp.run_as(stu, format('select public.admin_academy_cost_summary(%L, %L)::text', m1, d1)) || ' | ' || pg_temp.run_anon('select public.admin_academy_costs()::text'),
                        'ERR: not allowed | ERR: not allowed | ERR: permission denied for function admin_academy_costs');
  -- 3. validation ---------------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('C3', 'a zero or negative amount is refused', pg_temp.run_as(fin, format('select public.admin_academy_add_cost(%L, %L, ''ZAR'', ''platform'', 0, ''Hosting invoice INV-001 for the month'')::text', m1, d1)) || ' ' || pg_temp.run_as(fin, format('select public.admin_academy_add_cost(%L, %L, ''ZAR'', ''platform'', -5, ''Hosting invoice INV-001 for the month'')::text', m1, d1)), 'ERR: invalid_field ERR: invalid_field');
  r := r || pg_temp.chk('C3b', 'a bad currency, a bad category, a short note and a reversed period are refused', pg_temp.run_as(fin, format('select public.admin_academy_add_cost(%L, %L, ''RAND'', ''platform'', 5, ''Hosting invoice INV-001 for the month'')::text', m1, d1)) || ' ' ||
                        pg_temp.run_as(fin, format('select public.admin_academy_add_cost(%L, %L, ''ZAR'', ''cost per productive tutor'', 5, ''Hosting invoice INV-001 for the month'')::text', m1, d1)) || ' ' ||
                        pg_temp.run_as(fin, format('select public.admin_academy_add_cost(%L, %L, ''ZAR'', ''platform'', 5, ''short'')::text', m1, d1)) || ' ' ||
                        pg_temp.run_as(fin, format('select public.admin_academy_add_cost(%L, %L, ''ZAR'', ''platform'', 5, ''Hosting invoice INV-001 for the month'')::text', d1, d1 - 1)),
                        'ERR: invalid_field ERR: invalid_field ERR: invalid_field ERR: invalid_field');
  r := r || pg_temp.chk('C3c', 'nothing was stored by the refused calls', (select count(*)::text from public.academy_cost_entries), '0');

  -- 4. real entries, a month of Academy activity ------------------------------------------------------------------------------------------------------
  e1 := pg_temp.run_as(fin, format('select public.admin_academy_add_cost(%L, %L, ''zar'', ''platform'', 100000, ''Hosting invoice INV-001 for the month'')::text', m1, d1))::uuid;
  e2 := pg_temp.run_as(ad, format('select public.admin_academy_add_cost(%L, %L, ''ZAR'', ''reviewers'', 50000, ''Reviewer fees, ledger line 12 for the month'')::text', m1, d1))::uuid;
  e3 := pg_temp.run_as(fin, format('select public.admin_academy_add_cost(%L, %L, ''USD'', ''content_development'', 20000, ''Design tool subscription, receipt 77 for the month'')::text', m1, d1))::uuid;
  r := r || pg_temp.chk('C4', 'finance and a super admin can enter; the currency is stored in capitals', (select string_agg(currency || ':' || category || ':' || amount_cents, ' ' order by amount_cents) from public.academy_cost_entries), 'USD:content_development:20000 ZAR:reviewers:50000 ZAR:platform:100000');
  -- activity: 3 enrolments, 2 completions (one with the practical scored), progressions (2 ELIGIBLE snapshots for ONE tutor, 1 not eligible)
  perform pg_temp.run_as(ad, format('select public.admin_academy_grant_enrolment(%L, ''at08'', ''granted for the cost test, one'')::text', ta));
  perform pg_temp.run_as(ad, format('select public.admin_academy_grant_enrolment(%L, ''at08'', ''granted for the cost test, two'')::text', tb));
  perform pg_temp.run_as(ad, format('select public.admin_academy_grant_enrolment(%L, ''at08'', ''granted for the cost test, three'')::text', tc));
  perform pg_temp.complete(ta, 'at08', 1, true);
  perform pg_temp.complete(tb, 'at08', 1, false);
  insert into public.academy_tier_eligibility_snapshots (tutor_id, target_tier, policy_id, outcome, reasons) values
    (ta, 4, null, 'ELIGIBLE', '[]'::jsonb), (ta, 4, null, 'ELIGIBLE', '[]'::jsonb), (tb, 4, null, 'INELIGIBLE_REQUIRED_COURSE', '[]'::jsonb);
  select count(*)::text into v from public.wallet_ledger;
  n_ledger := v::int;
  n_prices := (select md5(string_agg(t::text, '|' order by t.id)) from public.sub_tier_definitions t);
  j := pg_temp.run_as(fin, format('select public.admin_academy_cost_summary(%L, %L)::text', m1, d1))::jsonb;
  r := r || pg_temp.chk('C5', 'the three counts: enrolments, completions (and those with the practical scored), approved progressions (one tutor, counted once)',
                        (j -> 'counts' ->> 'enrolments') || ' ' || (j -> 'counts' ->> 'completions') || ' ' || (j -> 'counts' ->> 'completions_with_practical_scored') || ' ' || (j -> 'counts' ->> 'approved_progressions'), '3 2 1 1');
  select x into zar from jsonb_array_elements(j -> 'by_currency') x where x ->> 'currency' = 'ZAR';
  select x into usd from jsonb_array_elements(j -> 'by_currency') x where x ->> 'currency' = 'USD';
  r := r || pg_temp.chk('C5b', 'ZAR: entered 150000; per enrolment, per completion, per approved progression, each on its own line', (zar ->> 'entered_cost_cents') || ' ' || (zar ->> 'per_enrolment_cents') || ' ' || (zar ->> 'per_completion_cents') || ' ' || (zar ->> 'per_approved_progression_cents'), '150000 50000 75000 150000');
  r := r || pg_temp.chk('C5c', 'USD is its own row, rounded to whole cents, never added to ZAR', (usd ->> 'entered_cost_cents') || ' ' || (usd ->> 'per_enrolment_cents') || ' ' || (usd ->> 'per_completion_cents') || ' ' || (usd ->> 'per_approved_progression_cents') || ' rows=' || jsonb_array_length(j -> 'by_currency'), '20000 6667 10000 20000 rows=2');
  r := r || pg_temp.chk('C5d', 'the cost is shown by category', (zar -> 'by_category' ->> 'platform') || ' ' || (zar -> 'by_category' ->> 'reviewers'), '100000 50000');
  r := r || pg_temp.chk('C5e', 'each currency row carries exactly these keys: no combined figure', (select string_agg(k, ',' order by k) from jsonb_object_keys(zar) k),
                        'by_category,currency,entered_cost_cents,entries,per_approved_progression_cents,per_completion_cents,per_enrolment_cents');

  -- 5. a count of zero gives "not available", never zero ---------------------------------------------------------------------------------------------
  e4 := pg_temp.run_as(fin, 'select public.admin_academy_add_cost(''2020-01-01'', ''2020-01-31'', ''ZAR'', ''platform'', 10000, ''Hosting invoice from an empty month, INV-000'')::text')::uuid;
  j := pg_temp.run_as(fin, 'select public.admin_academy_cost_summary(''2020-01-01'', ''2020-01-31'')::text')::jsonb;
  r := r || pg_temp.chk('C6', 'a month with cost and no activity: counts 0, every per-figure null (not 0)', (j -> 'counts' ->> 'enrolments') || ' ' || ((j -> 'by_currency' -> 0 ->> 'entered_cost_cents')) || ' ' ||
                        (j -> 'by_currency' -> 0 -> 'per_enrolment_cents')::text || ' ' || (j -> 'by_currency' -> 0 -> 'per_completion_cents')::text || ' ' || (j -> 'by_currency' -> 0 -> 'per_approved_progression_cents')::text, '0 10000 null null null');
  j := pg_temp.run_as(fin, format('select public.admin_academy_cost_summary(%L, %L)::text', m1, d1))::jsonb;
  r := r || pg_temp.chk('C6b', 'the 2020 entry is outside this month: this month''s ZAR total is unchanged', (select x ->> 'entered_cost_cents' from jsonb_array_elements(j -> 'by_currency') x where x ->> 'currency' = 'ZAR'), '150000');
  r := r || pg_temp.chk('C6c', 'a reversed or missing range is refused', pg_temp.run_as(fin, format('select public.admin_academy_cost_summary(%L, %L)::text', d1, d1 - 1)) || ' ' || pg_temp.run_as(fin, 'select public.admin_academy_cost_summary(null, null)::text'), 'ERR: invalid_field ERR: invalid_field');

  -- 6. void, never edit, never delete ------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('C7', 'a void needs a reason', pg_temp.run_as(fin, format('select public.admin_academy_void_cost(%L, ''x'')::text', e1)), 'ERR: invalid_field');
  r := r || pg_temp.chk('C7b', 'an officer cannot void', pg_temp.run_as(vo, format('select public.admin_academy_void_cost(%L, ''entered twice by mistake'')::text', e1)), 'ERR: not allowed');
  perform pg_temp.run_as(fin, format('select public.admin_academy_void_cost(%L, ''entered twice by mistake'')::text', e1));
  j := pg_temp.run_as(ad, format('select public.admin_academy_cost_summary(%L, %L)::text', m1, d1))::jsonb;
  r := r || pg_temp.chk('C7c', 'a voided entry leaves the sums: ZAR is now 50000 and per enrolment 16667', (select (x ->> 'entered_cost_cents') || ' ' || (x ->> 'per_enrolment_cents') from jsonb_array_elements(j -> 'by_currency') x where x ->> 'currency' = 'ZAR'), '50000 16667');
  r := r || pg_temp.chk('C7d', '...but it stays in the list, marked voided with its reason', (select (x ->> 'voided') || ' ' || (x ->> 'void_reason') from jsonb_array_elements(pg_temp.run_as(fin, format('select public.admin_academy_costs(%L, %L)::text', m1, d1))::jsonb) x where (x ->> 'id')::uuid = e1), 'true entered twice by mistake');
  r := r || pg_temp.chk('C7e', 'a second void finds nothing open', pg_temp.run_as(fin, format('select public.admin_academy_void_cost(%L, ''voiding it a second time'')::text', e1)), 'ERR: no open entry');
  begin
    update public.academy_cost_entries set amount_cents = 1 where id = e2;
    r := r || 'C8 amount edit: NOT REFUSED FAIL' || E'\n';
  exception when others then
    r := r || pg_temp.chk('C8', 'an entered amount cannot be edited (void and re-enter)', split_part(sqlerrm, ':', 1), 'a cost entry cannot be edited; void it with a reason and enter the corrected figure');
  end;
  begin
    update public.academy_cost_entries set note = 'a rewritten note that changes the story' where id = e1;
    r := r || 'C8b edit of a voided entry: NOT REFUSED FAIL' || E'\n';
  exception when others then
    r := r || pg_temp.chk('C8b', 'a voided entry cannot be edited either', split_part(sqlerrm, ':', 1), 'a cost entry cannot be edited; void it with a reason and enter the corrected figure');
  end;
  begin
    delete from public.academy_cost_entries where id = e2;
    r := r || 'C8c delete: NOT REFUSED FAIL' || E'\n';
  exception when others then
    r := r || pg_temp.chk('C8c', 'an entry cannot be deleted', split_part(sqlerrm, ':', 1), 'a cost entry is voided with a reason, never deleted');
  end;

  -- 7. read-only and no wrong words -------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('C9', 'the summary touched no wallet ledger and no level price', ((select count(*) from public.wallet_ledger) = n_ledger and (select md5(string_agg(t::text, '|' order by t.id)) from public.sub_tier_definitions t) = n_prices)::text, 'true');
  r := r || pg_temp.chk('C9b', 'no function of this file, and no summary, says "cost per productive tutor"', (select count(*)::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like '%academy%cost%' and p.prosrc ilike '%productive%')
                        || ' ' || (j::text ilike '%productive%')::text, '0 false');
  r := r || pg_temp.chk('C9c', 'the cost table cannot be read directly by anyone', pg_temp.run_as(fin, 'select count(*)::text from public.academy_cost_entries') || ' | ' || pg_temp.run_as(ad, 'select count(*)::text from public.academy_cost_entries') || ' | ' || pg_temp.run_anon('select count(*)::text from public.academy_cost_entries'),
                        'ERR: permission denied for table academy_cost_entries | ERR: permission denied for table academy_cost_entries | ERR: permission denied for table academy_cost_entries');

  nlines := (length(r) - length(replace(r, E'\n', '')));
  nfail := (length(r) - length(replace(r, 'FAIL', ''))) / 4;
  perform set_config('test.report', E'ACADEMY COST ENTRIES PROOF\n' || r || nlines || ' lines, ' || nfail || ' FAIL' || E'\n', true);
end $$;
