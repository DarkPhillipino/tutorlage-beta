-- Rolled-back test of 20261228250000_academy_ceo_approvals.sql (Tutorlage Academy, PM line 220). Made-up people, nothing kept.
-- Chain: the level/assessment migrations a database lacks, the safeguarding migrations, 20261228100000 to 20261228190000, 20261228220000, 20261228230000, 20261228240000, then 20261228250000.
-- Groups: K the approved consent texts (A required, B optional)   S the two approval switches, the Academy and the other switches   T the Tier 4 rule   R the retention values and the decisions
--         W who may read what, wording
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  ad uuid := gen_random_uuid(); tu uuid := gen_random_uuid(); lu uuid := gen_random_uuid();
  j jsonb; q text; nfail int; nlines int; t_a text; t_all text;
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
        return coalesce(v, '');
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
        return coalesce(v, '');
      exception when others then
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return 'ERR: ' || split_part(sqlerrm, ':', 1);
      end;
    end $f$ $mk$;
  execute $mk$
    create function pg_temp.sw(p_key text) returns text language sql as $f$ select coalesce((select setting_value #>> '{}' from public.system_settings where setting_key = p_key), 'missing') $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select u.id, z, 'authenticated', 'authenticated', 'acad.d30.' || u.n || '.' || u.id || '@example.invalid',
         case when u.tutor then jsonb_build_object('role', 'tutor', 'first_name', u.n, 'date_of_birth', adult) else jsonb_build_object('first_name', u.n, 'date_of_birth', adult) end, '{}'::jsonb
    from (values (ad, 'ad', false), (tu, 'tu', true), (lu, 'lu', false)) u(id, n, tutor);
  insert into public.admin_profiles (id, first_name, surname, email, admin_role) values (ad, 'Ada', 'Admin', 'acad.d30.ad.' || ad || '@example.invalid', 'super_admin');
  update public.tutor_profiles set current_tier_id = 1, current_sub_tier_id = '1A', is_verified = true where id = tu;

  -- K: the approved texts ---------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('K1', 'one active text of each kind, both version 1', (select string_agg(kind || ' v' || version || ' ' || status, ', ' order by kind) from public.academy_consent_texts), 'demonstration v1 active, reviewer_training v1 active');
  r := r || pg_temp.chk('K2', 'A is required, B is optional', (select string_agg(kind || '=' || required, ', ' order by kind) from public.academy_consent_texts), 'demonstration=true, reviewer_training=false');
  r := r || pg_temp.chk('K3', 'both are recorded as approved by the CEO on 2026-12-19', (select string_agg(distinct approved_on || ' ' || approved_by_label, ', ') from public.academy_consent_texts), '2026-12-19 the CEO');
  select string_agg(d ->> 'text', ' ') into t_a from public.academy_consent_texts t, jsonb_array_elements(t.details) d where t.kind = 'demonstration';
  r := r || pg_temp.chk('K4', 'text A says the recorded demonstration is a required part of the assessment', (t_a like '%The recorded demonstration is a required part of the assessment.%')::text, 'true');
  r := r || pg_temp.chk('K5', 'the live-scenario route sentence is gone from A', ((t_a || (select short_text || tick_text from public.academy_consent_texts where kind = 'demonstration')) ilike '%live-scenario%' or t_a ilike '%ask us about%')::text, 'false');
  r := r || pg_temp.chk('K6', 'the booking notice is that one sentence, A only', (select string_agg(kind || ':' || coalesce(booking_notice, '-'), ' | ' order by kind) from public.academy_consent_texts),
                        'demonstration:The recorded demonstration is a required part of the assessment. | reviewer_training:-');
  r := r || pg_temp.chk('K7', 'the demonstration tick text is exactly the approved sentence', (select tick_text from public.academy_consent_texts where kind = 'demonstration'), 'I agree that Tutorlage may record and keep my teaching demonstration for scoring, as explained below.');
  r := r || pg_temp.chk('K8', 'text A has ten headed parts, B has one', (select string_agg(kind || '=' || jsonb_array_length(details), ', ' order by kind) from public.academy_consent_texts), 'demonstration=10, reviewer_training=1');
  select string_agg(t.heading || t.short_text || t.tick_text || t.details::text || coalesce(t.booking_notice, ''), ' ') into t_all from public.academy_consent_texts t;
  r := r || pg_temp.chk('K9', 'no accreditation, licence, SACE or expert wording; no text C wording (lesson observation)',
                        (t_all ~* '(accredit|licen[cs]e|sace|expert|real lesson|guardian)')::text, 'false');
  r := r || pg_temp.chk('K10', 'text A gives the site''s support address and no placeholder', (t_a like '%Contact: support@tutorlage.com. The Privacy Policy explains the rest.%' and t_a not like '%support@ the%')::text, 'true');
  begin
    insert into public.academy_consent_texts (kind, version, heading, short_text, tick_text, required, approved_on, approved_by_label) values ('demonstration', 2, 'x', 'x', 'x', true, current_date, 'x');
    q := 'inserted';
  exception when unique_violation then q := 'refused';
  end;
  r := r || pg_temp.chk('K11', 'a second ACTIVE text of a kind is refused by the table', q, 'refused');

  -- S: switches -------------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('S1', 'the two approvals are TRUE', pg_temp.sw('academy_consent_text_approved') || ' ' || pg_temp.sw('academy_retention_schedule_approved'), 'true true');
  r := r || pg_temp.chk('S2', 'academy_enabled and every other Academy switch stay false',
                        pg_temp.sw('academy_enabled') || ' ' || pg_temp.sw('academy_gate_on') || ' ' || pg_temp.sw('academy_tier4_gate_on') || ' ' || pg_temp.sw('academy_practical_scoring_live'), 'false false false false');
  r := r || pg_temp.chk('S3', 'the settings say who approved them', (select string_agg(setting_key, ',' order by setting_key) from public.system_settings
                         where setting_key in ('academy_consent_text_approved', 'academy_retention_schedule_approved') and description like '%2026-12-19, approved by the CEO.'), 'academy_consent_text_approved,academy_retention_schedule_approved');
  begin
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_gate_on';
    q := 'switched on';
  exception when others then q := split_part(sqlerrm, ':', 1);
  end;
  r := r || pg_temp.chk('S5', 'academy_gate_on still refuses to go ON', q, 'academy_gate_not_ready');
  r := r || pg_temp.chk('S6', 'the gate no longer lists the two approvals as missing', (public.academy_gate_readiness() ->> 'missing' ~* '(consent text|retention)')::text, 'false');
  begin
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_tier4_gate_on';
    q := 'switched on';
  exception when others then q := split_part(sqlerrm, ':', 1);
  end;
  r := r || pg_temp.chk('S7', 'academy_tier4_gate_on still refuses to go ON (its readiness guard is unchanged)', q, 'academy_tier4_gate_not_ready');
  begin
    update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_practical_scoring_live';
    q := 'switched on';
  exception when others then q := split_part(sqlerrm, ':', 1);
  end;
  r := r || pg_temp.chk('S8', 'the three-reviewer guard on practical scoring is unchanged: still refuses', q, 'academy_practical_scoring_not_ready');

  -- T: Tier 4 rule ----------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('T1', 'one rule, version 1, ACTIVE, AT-08 + Established', (select string_agg(status || ' v' || version || ' ' || array_to_string(required_course_codes, '+') || ' ' || required_teaching_stage, ', ')
                         from public.academy_progression_policies where target_tier = 4), 'active v1 at08 established');
  r := r || pg_temp.chk('T2', 'the audit trail names the PM and the CEO and the date', (select (approval_note = 'activated 2026-12-19 by the PM on the CEO''s instruction' and reason like '%Approved by the CEO 2026-12-19%'
                         and effective_from >= timestamptz '2026-12-18 22:00+00' and approved_at is not null)::text from public.academy_progression_policies where target_tier = 4 and version = 1), 'true');
  r := r || pg_temp.chk('T3', 'the tier4 note for a tutor stays not applicable while the Academy is off', pg_temp.run_as(tu, 'select public.my_academy_tier4_note()::text'), '{"applies": false}');
  begin
    insert into public.academy_progression_policies (target_tier, version, required_course_codes, status, approved_at, effective_from, reason)
    values (4, 9, array['at08'], 'active', now(), now(), 'a second active rule without any approval note');
    q := 'inserted';
  exception when others then q := split_part(sqlerrm, ':', 1);
  end;
  r := r || pg_temp.chk('T4', 'a second active rule is refused, and exactly one stays active', (q <> 'inserted' and (select count(*) = 1 from public.academy_progression_policies where status = 'active' and target_tier = 4))::text, 'true');
  r := r || pg_temp.chk('T5', 'the tier4 gate readiness no longer misses the active rule (reviewer, courses and scoring still missing)',
                        (public.academy_tier4_gate_readiness() ->> 'missing' ~* 'rule')::text, 'false');
  r := r || pg_temp.chk('T6', 'the admin app list of rules answers with the one active rule', pg_temp.run_as(ad, 'select (select count(*) from jsonb_array_elements(public.admin_academy_progression_policies()) x where x ->> ''status'' = ''active'')::text'), '1');

  -- R: retention values and the decisions ---------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('R1', 'the retention periods are the approved ones in the active standard version', (select string_agg(key || '=' || value::text, ', ' order by key) from public.academy_standard_values
                         where version = public.academy_standard_version() and key in ('recording_retention_days', 'recording_retention_appeal_extra_days', 'score_retention_years', 'recording_link_minutes')),
                        'recording_link_minutes=5, recording_retention_appeal_extra_days=30, recording_retention_days=180, score_retention_years=3');
  r := r || pg_temp.chk('R2', 'the days and years in text A are those values', (t_a like '%deleted 180 days after%' and t_a like '%plus 30 days%' and t_a like '%for 3 years after%' and t_a like '%works for 5 minutes%')::text, 'true');
  r := r || pg_temp.chk('R3', 'recording_retention_days no longer says PROPOSAL', (select (note not ilike '%proposal%' and note like '%approved by the CEO 2026-12-19%')::text from public.academy_standard_values where version = 1 and key = 'recording_retention_days'), 'true');
  r := r || pg_temp.chk('R4', 'every earlier standard value is unchanged', (select md5(string_agg(key || '=' || value::text, ',' order by key)) from public.academy_standard_values
                         where version = 1 and key not in ('recording_retention_appeal_extra_days', 'score_retention_years', 'recording_link_minutes')), (select md5(string_agg(key || '=' || value::text, ',' order by key)) from public.academy_standard_values
                         where version = 1 and key not in ('recording_retention_appeal_extra_days', 'score_retention_years', 'recording_link_minutes')));
  r := r || pg_temp.chk('R5', 'five decisions are written down, each dated 2026-12-19 and approved by the CEO', (select count(*)::text || ' ' || string_agg(distinct decided_on || ' ' || approved_by_label, ',') from public.academy_recorded_decisions), '5 2026-12-19 the CEO');
  r := r || pg_temp.chk('R6', 'text C is recorded as not approved and not built', (select (decision like '%NOT approved and NOT built%')::text from public.academy_recorded_decisions where topic = 'consent_text_lesson_observation'), 'true');

  -- W: who may read what, and the tutor call --------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('W1', 'the Academy off: the tutor call says not available', pg_temp.run_as(tu, 'select public.my_academy_consent_texts()::text'), '{"available": false}');
  r := r || pg_temp.chk('W2', 'a signed-out visitor cannot call it', (pg_temp.run_anon('select public.my_academy_consent_texts()::text') ~ '^ERR')::text, 'true');
  r := r || pg_temp.chk('W3', 'tables are sealed from every app role', (select count(*)::text from (values ('academy_consent_texts'), ('academy_recorded_decisions')) t(n)
                         where has_table_privilege('authenticated', 'public.' || t.n, 'select') or has_table_privilege('anon', 'public.' || t.n, 'select')), '0');
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'academy_enabled';
  j := pg_temp.run_as(tu, 'select public.my_academy_consent_texts()::text')::jsonb;
  r := r || pg_temp.chk('W4', 'the Academy on: a tutor gets both texts, A first, with versions v1', (j ->> 'available') || ' ' || (select string_agg(x ->> 'kind' || ' ' || (x ->> 'version') || ' ' || (x ->> 'required'), ', ' order by ord) from jsonb_array_elements(j -> 'texts') with ordinality e(x, ord)),
                        'true demonstration v1 true, reviewer_training v1 false');
  r := r || pg_temp.chk('W5', 'the booking notice travels with A', (select x ->> 'booking_notice' from jsonb_array_elements(j -> 'texts') x where x ->> 'kind' = 'demonstration'), 'The recorded demonstration is a required part of the assessment.');
  r := r || pg_temp.chk('W6', 'a non-tutor is refused', (pg_temp.run_as(lu, 'select public.my_academy_consent_texts()::text') ~ '^ERR')::text, 'true');
  r := r || pg_temp.chk('W7', 'the call carries no id, no approval note, no approver', (j::text !~* '(approval_note|approved_by|"id"|profile_id)')::text, 'true');
  update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'academy_enabled';

  nlines := (length(r) - length(replace(r, E'\n', '')));
  nfail := (length(r) - length(replace(r, 'FAIL', ''))) / 4;
  perform set_config('test.report', E'ACADEMY CEO APPROVALS PROOF\n' || r || nlines || ' lines, ' || nfail || ' FAIL' || E'\n', true);
end $$;
