-- Rolled-back test of 20261230100000 to 20261230130000 (Tutorlage Library foundations, PM lines 216 and 222). Made-up publishers, titles and people, undone with everything else.
-- Every line ends "ok" or "FAIL (want ...)". The runner (a generated DO block) raises the report at the end, which rolls everything back.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  child text := (current_date - interval '15 years')::date::text;
  ad uuid := gen_random_uuid(); ed uuid := gen_random_uuid(); ed2 uuid := gen_random_uuid(); fi uuid := gen_random_uuid(); rv uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid(); r2 uuid := gen_random_uuid(); r3 uuid := gen_random_uuid(); mi uuid := gen_random_uuid(); nd uuid := gen_random_uuid(); tu uuid := gen_random_uuid();
  p1 uuid; p2 uuid; p3 uuid; a1 uuid; a2 uuid; a3 uuid; a1b uuid;
  w1 uuid; w2 uuid; w3 uuid; w4 uuid; w5 uuid; e1 uuid; e2 uuid; e3 uuid; e4 uuid; e5 uuid; e1b uuid;
  o1 uuid; o1s uuid; o2 uuid; o3s uuid; o4s uuid; o5s uuid; pl uuid;
  ord1 uuid; ord2 uuid; sub1 uuid; sub2 uuid; ord5 uuid; td uuid;
  j jsonb; v text; before_rank text; q1 text; q2 text; t_at timestamptz := now();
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
    create function pg_temp.pay(p_ev text, p_order uuid, p_type text, p_amount integer, p_at timestamptz) returns text language sql volatile as $f$
      select public.library_apply_payment_event('mock', p_ev, p_order, p_type, p_amount, case when p_amount is null then null else 'ZAR' end, p_at)
    $f$ $mk$;
  -- the organic order for a query, as short names, so the order can be compared before and after money changes
  execute $mk$
    create function pg_temp.order_of(p_q text) returns text language sql as $f$
      select coalesce(string_agg(w.title, ' > ' order by r.title_exact desc, r.relevance desc, r.quality desc, w.title), '-')
        from public.library_rank(p_q, null, null, null) r join public.library_works w on w.id = r.work_id where w.title like 'Zq %'
    $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  select u, z, 'authenticated', 'authenticated', 'lib.' || u || '@example.invalid',
         jsonb_build_object('first_name', 'Lib', 'date_of_birth', d) || case when u = tu then jsonb_build_object('role', 'tutor') else '{}'::jsonb end, '{}'
    from (values (ad, adult), (ed, adult), (ed2, adult), (fi, adult), (rv, adult), (r1, adult), (r2, adult), (r3, adult), (mi, adult), (nd, adult), (tu, adult)) x(u, d);
  insert into public.admin_profiles (id, first_name, surname, email, admin_role) values
    (ad, 'Ada', 'Admin', 'lib.' || ad || '@example.invalid', 'super_admin'),
    (ed, 'Edi', 'Tor', 'lib.' || ed || '@example.invalid', 'support_agent'),
    (ed2, 'Eve', 'Second', 'lib.' || ed2 || '@example.invalid', 'support_agent'),
    (fi, 'Fin', 'Ance', 'lib.' || fi || '@example.invalid', 'support_agent'),
    (rv, 'Rev', 'Viewer', 'lib.' || rv || '@example.invalid', 'support_agent');
  insert into public.library_staff (profile_id, role) values (ed, 'editor'), (ed2, 'editor'), (fi, 'finance');
  set local session_replication_role = replica;
  update public.profiles set date_of_birth = null where id = nd;
  update public.profiles set date_of_birth = child::date where id = mi;
  set local session_replication_role = origin;

  -- 1. off means off; no table is open to anyone; only the named functions can be called
  r := r || pg_temp.chk('A1', 'both Library switches start off and no plan, publisher or title exists', (select string_agg(setting_value::text, ',' order by setting_key) from public.system_settings where setting_key like 'library\_%') || ' ' || ((select count(*) from public.library_plans) + (select count(*) from public.library_publishers) + (select count(*) from public.library_works))::text, 'false,false 0');
  r := r || pg_temp.chk('A2', 'search refuses while off', pg_temp.run_as(r1, 'select public.library_search(''algebra'')::text'), 'ERR: library_not_available');
  r := r || pg_temp.chk('A3', 'no browser or server role has any right on a library table', (select count(*)::text from pg_class c join pg_namespace n on n.oid = c.relnamespace, unnest(array['anon', 'authenticated', 'service_role']) role, unnest(array['select', 'insert', 'update', 'delete']) priv
        where n.nspname = 'public' and c.relname like 'library\_%' and c.relkind = 'r' and has_table_privilege(role, c.oid, priv)), '0');
  r := r || pg_temp.chk('A4', 'anonymous callers can execute no library function', (select count(*)::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public' and p.proname like '%library\_%' and p.prorettype <> 'trigger'::regtype and has_function_privilege('anon', p.oid, 'execute')), '0');
  r := r || pg_temp.chk('A5', 'the money function has no caller at all', (has_function_privilege('authenticated', 'public.library_apply_payment_event(text,text,uuid,text,integer,text,timestamptz)', 'execute') or has_function_privilege('service_role', 'public.library_apply_payment_event(text,text,uuid,text,integer,text,timestamptz)', 'execute'))::text, 'false');
  r := r || pg_temp.chk('A6', 'a signed-in person can execute only the reader, the two policy helpers and the admin functions (which check the caller)', (select coalesce(string_agg(p.proname, ',' order by p.proname), '') from pg_proc p join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public' and p.proname like 'library\_%' and p.prorettype <> 'trigger'::regtype and has_function_privilege('authenticated', p.oid, 'execute')),
        'library_ad_slots,library_add_bookmark,library_book,library_cancel_my_subscription,library_is_staff,library_may_read_page,library_my_shelf,library_open_page,library_record_ad_event,library_remove_bookmark,library_search,library_start_purchase,library_start_subscription');

  -- 2. the workspace (L9): each step leaves a record and nobody skips one
  p1 := pg_temp.run_as(ed, 'select public.admin_library_save_publisher(null, ''Zq Mock Press'', ''third_party'', ''A Contact'', ''c@example.invalid'', null, false)::text')::uuid;
  r := r || pg_temp.chk('B1', 'a tutor, and an admin with no Library role, are refused', pg_temp.run_as(tu, 'select public.admin_library_overview()::text') || ' ' || pg_temp.run_as(rv, 'select public.admin_library_overview()::text'), 'ERR: not allowed ERR: not allowed');
  a1 := pg_temp.run_as(ed, format('select public.admin_library_save_agreement(%L, true, true, false, 1, true, 6000, ''contract-zq-1'')::text', p1))::uuid;
  r := r || pg_temp.chk('B2', 'an editor cannot sign an agreement', pg_temp.run_as(ed, format('select public.admin_library_sign_agreement(%L, current_date)::text', a1)), 'ERR: not allowed');
  r := r || pg_temp.chk('B3', 'it cannot be signed while nothing shows the contact may act for the publisher', pg_temp.run_as(ad, format('select public.admin_library_sign_agreement(%L, current_date)::text', a1)), 'ERR: authority_not_shown');
  v := pg_temp.run_as(ed, format('select public.admin_library_save_publisher(%L, ''Zq Mock Press'', ''third_party'', ''A Contact'', ''c@example.invalid'', ''Letter of authority on file'', true)::text', p1));
  v := pg_temp.run_as(ad, format('select public.admin_library_sign_agreement(%L, current_date)::text', a1));
  r := r || pg_temp.chk('B4', 'signed once authority is recorded', (select status from public.library_agreements where id = a1), 'signed');
  v := 'ok';
  begin update public.library_agreements set mode_listing = true where id = a1; v := 'CHANGED'; exception when others then v := split_part(sqlerrm, ':', 1); end;
  r := r || pg_temp.chk('B5', 'a signed agreement cannot be edited', v, 'agreement_is_frozen');
  p2 := pg_temp.run_as(ed, 'select public.admin_library_save_publisher(null, ''Zq Solo Books'', ''third_party'', null, null, ''Owner signs for themselves'', true)::text')::uuid;
  a2 := pg_temp.run_as(ed, format('select public.admin_library_save_agreement(%L, false, true, false, 0, false, null, ''contract-zq-2'')::text', p2))::uuid;
  v := pg_temp.run_as(ad, format('select public.admin_library_sign_agreement(%L, current_date)::text', a2));
  p3 := pg_temp.run_as(ed, 'select public.admin_library_save_publisher(null, ''Zq Own Press'', ''first_party'', null, null, ''Our own titles, CEO owns them'', true)::text')::uuid;
  a3 := pg_temp.run_as(ed, format('select public.admin_library_save_agreement(%L, true, false, false, 0, false, null, ''contract-zq-3'')::text', p3))::uuid;
  v := pg_temp.run_as(ad, format('select public.admin_library_sign_agreement(%L, current_date)::text', a3));

  w1 := pg_temp.run_as(ed, format('select public.admin_library_save_work(null, %L, ''Zq Algebra Clear'', null, array[''A Writer''], ''Mathematics'', ''Grade 10'', ''en'', ''Equations step by step.'', array[''algebra'',''equations''])::text', p1))::uuid;
  w2 := pg_temp.run_as(ed, format('select public.admin_library_save_work(null, %L, ''Zq Geometry Workbook'', null, array[''B Writer''], ''Mathematics'', ''Grade 10'', ''en'', ''Shapes and proofs.'', array[''geometry''])::text', p2))::uuid;
  w3 := pg_temp.run_as(ed, format('select public.admin_library_save_work(null, %L, ''Zq Study Notes'', null, array[''C Writer''], ''Mathematics'', ''Grade 10'', ''en'', ''Short notes with some algebra.'', array[''revision''])::text', p3))::uuid;
  w4 := pg_temp.run_as(ed, format('select public.admin_library_save_work(null, %L, ''Zq Cooking Basics'', null, array[''D Writer''], ''Life Skills'', null, ''en'', ''algebra algebra algebra algebra algebra algebra algebra'', array[''cooking''])::text', p1))::uuid;
  e1 := pg_temp.run_as(ed, format('select public.admin_library_new_edition(%L, ''First edition'', null, ''Written by the made-up author; no third party material.'', null)::text', w1))::uuid;
  e2 := pg_temp.run_as(ed, format('select public.admin_library_new_edition(%L, ''First edition'', null, ''Written by the made-up author; no third party material.'', null)::text', w2))::uuid;
  e3 := pg_temp.run_as(ed, format('select public.admin_library_new_edition(%L, ''First edition'', null, ''Written by the made-up author; no third party material.'', null)::text', w3))::uuid;
  e4 := pg_temp.run_as(ed, format('select public.admin_library_new_edition(%L, ''First edition'', null, ''Written by the made-up author; no third party material.'', null)::text', w4))::uuid;
  v := '[{"section_id":"s1","heading":"Start","body":"Page one text."},{"section_id":"s1","body":"Page two text."},{"section_id":"s2","heading":"A picture","image_path":"zq/' || e1::text || '/3.png"}]';
  v := pg_temp.run_as(ed, format('select public.admin_library_set_pages(%L, %L::jsonb)::text', e1, v));
  r := r || pg_temp.chk('B6', 'pages are stored with section ids and a checksum', v || ' ' || (select (content_checksum ~ '^[0-9a-f]{64}$')::text from public.library_editions where id = e1), '3 true');
  r := r || pg_temp.chk('B7', 'a page with both text and a picture is refused', pg_temp.run_as(ed, format('select public.admin_library_set_pages(%L, ''[{"body":"x","image_path":"y"}]''::jsonb)::text', e2)), 'ERR: invalid_field');
  v := pg_temp.run_as(ed, format('select public.admin_library_set_pages(%L, ''[{"body":"Geometry page one."},{"body":"Geometry page two."}]''::jsonb)::text', e2));
  v := pg_temp.run_as(ed, format('select public.admin_library_set_pages(%L, ''[{"body":"Notes page one."}]''::jsonb)::text', e3));
  v := pg_temp.run_as(ed, format('select public.admin_library_set_pages(%L, ''[{"body":"Cooking page one."}]''::jsonb)::text', e4));
  r := r || pg_temp.chk('B8', 'one "no" keeps the edition out', pg_temp.run_as(ed, format('select public.admin_library_check_eligibility(%L, true, true, false, true, true, null)::text', e1)) || ' ' || pg_temp.run_as(ed, format('select public.admin_library_approve_edition(%L)::text', e1)), 'false ERR: eligibility_not_met');
  for j in select to_jsonb(x) from unnest(array[e1, e2, e3, e4]) x loop
    v := pg_temp.run_as(ed, format('select public.admin_library_check_eligibility(%L, true, true, true, true, true, null)::text', j #>> '{}'));
    v := pg_temp.run_as(ed, format('select public.admin_library_approve_edition(%L)::text', j #>> '{}'));
  end loop;
  r := r || pg_temp.chk('B9', 'an editor cannot publish; publishing needs a note of the yes', pg_temp.run_as(ed, format('select public.admin_library_publish_edition(%L, ''the CEO said yes today'')::text', e1)) || ' ' || pg_temp.run_as(ad, format('select public.admin_library_publish_edition(%L, ''ok'')::text', e1)), 'ERR: not allowed ERR: invalid_field');
  for j in select to_jsonb(x) from unnest(array[e1, e2, e3, e4]) x loop
    v := pg_temp.run_as(ad, format('select public.admin_library_publish_edition(%L, ''CEO said yes (made up)'')::text', j #>> '{}'));
  end loop;
  r := r || pg_temp.chk('B10', 'four editions published', (select count(*)::text from public.library_editions where status = 'published' and id in (e1, e2, e3, e4)), '4');
  v := 'ok';
  begin update public.library_edition_pages set body = 'changed' where edition_id = e1 and page_number = 1; v := 'CHANGED'; exception when others then v := split_part(sqlerrm, ':', 1); end;
  r := r || pg_temp.chk('B11', 'a published page cannot be overwritten: a change is a new edition', v, 'edition_is_frozen');
  r := r || pg_temp.chk('B12', 'nobody reviews a title they entered', pg_temp.run_as(ed, format('select public.admin_library_review(%L, 4, 4, 4, 4, 4, ''Clear, correct and well set out.'', null)::text', e1)), 'ERR: own_title');
  o1 := pg_temp.run_as(fi, format('select public.admin_library_save_offer(%L, ''sale'', 9900, ''zar'')::text', w1))::uuid;
  o1s := pg_temp.run_as(fi, format('select public.admin_library_save_offer(%L, ''subscription'', null, null)::text', w1))::uuid;
  o2 := pg_temp.run_as(fi, format('select public.admin_library_save_offer(%L, ''sale'', 15000, ''ZAR'')::text', w2))::uuid;
  o3s := pg_temp.run_as(fi, format('select public.admin_library_save_offer(%L, ''subscription'', null, null)::text', w3))::uuid;
  o4s := pg_temp.run_as(fi, format('select public.admin_library_save_offer(%L, ''subscription'', null, null)::text', w2))::uuid;
  r := r || pg_temp.chk('B13', 'a mode the agreement does not allow cannot go live', pg_temp.run_as(fi, format('select public.admin_library_set_offer_status(%L, ''active'', ''trying it out now'')::text', o4s)), 'ERR: agreement_does_not_allow');
  for j in select to_jsonb(x) from unnest(array[o1, o1s, o2, o3s]) x loop
    v := pg_temp.run_as(fi, format('select public.admin_library_set_offer_status(%L, ''active'', ''agreed in the contract'')::text', j #>> '{}'));
  end loop;
  r := r || pg_temp.chk('B14', 'an editor cannot set prices', pg_temp.run_as(ed, format('select public.admin_library_save_offer(%L, ''sale'', 1, ''ZAR'')::text', w1)), 'ERR: not allowed');
  pl := pg_temp.run_as(fi, 'select public.admin_library_save_plan(''Zq plan'', 2000, ''ZAR'', ''month'', ''not VAT registered'')::text')::uuid;
  v := pg_temp.run_as(ad, format('select public.admin_library_set_plan_status(%L, ''active'')::text', pl));

  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'library_enabled';   -- on inside this test only

  -- 3. access and money
  r := r || pg_temp.chk('C1', 'with no purchase or subscription: preview where allowed, nothing where not', public.library_access(r1, e1) || ' ' || public.library_access(r1, e2), 'preview none');
  r := r || pg_temp.chk('C2', 'preview reads page 1 only', (pg_temp.run_as(r1, format('select public.library_open_page(%L, 1)->>''body''', e1))) || ' ' || pg_temp.run_as(r1, format('select public.library_open_page(%L, 2)::text', e1)), 'Page one text. ERR: no_access');
  r := r || pg_temp.chk('C3', 'a child cannot pay', pg_temp.run_as(mi, format('select public.library_start_purchase(%L)::text', e1)), 'ERR: adult_needed_to_pay');
  r := r || pg_temp.chk('C4', 'a person with no date of birth cannot pay', pg_temp.run_as(nd, format('select public.library_start_subscription(%L)::text', pl)), 'ERR: adult_needed_to_pay');
  ord1 := (pg_temp.run_as(r1, format('select public.library_start_purchase(%L)::text', e1))::jsonb ->> 'order_id')::uuid;
  v := public.library_apply_payment_event('mock', 'zq-ev-pending', ord1, 'pending', 9900, 'ZAR', t_at);
  r := r || pg_temp.chk('C5', 'a pending payment opens nothing', public.library_access(r1, e1), 'preview');
  q1 := public.library_apply_payment_event('mock', 'zq-ev-wrong', ord1, 'paid', 100, 'ZAR', t_at);
  r := r || pg_temp.chk('C6', 'a wrong amount grants nothing', q1 || ' ' || public.library_access(r1, e1), 'amount_mismatch preview');
  q1 := public.library_apply_payment_event('mock', 'zq-ev-paid', ord1, 'paid', 9900, 'ZAR', t_at);
  r := r || pg_temp.chk('C7', 'the payment grants the edition bought, without ads', q1 || ' ' || public.library_access(r1, e1), 'applied ad_free');
  q1 := public.library_apply_payment_event('mock', 'zq-ev-paid', ord1, 'paid', 9900, 'ZAR', t_at);
  q2 := public.library_apply_payment_event('mock', 'zq-ev-paid-2', ord1, 'paid', 9900, 'ZAR', t_at);
  r := r || pg_temp.chk('C8', 'the same message again, and a second "paid" message, grant and record nothing more', q1 || ' ' || q2
        || ' ' || (select count(*) from public.library_entitlements where reader_id = r1)::text || ' ' || (select sum(amount_cents) from public.library_ledger where order_id = ord1 and kind = 'gross')::text, 'duplicate applied 1 9900');
  r := r || pg_temp.chk('C9', 'the share follows the signed agreement (60 percent); gross is not the platform''s income', (select string_agg(kind || '=' || amount_cents, ' ' order by kind) from public.library_ledger where order_id = ord1), 'gross=9900 platform_share=3960 publisher_share=5940');
  q1 := public.library_apply_payment_event('mock', 'zq-ev-late', ord1, 'failed', null, null, t_at - interval '1 hour');
  r := r || pg_temp.chk('C10', 'a late "failed" message does not take the purchase back', q1 || ' ' || public.library_access(r1, e1), 'ignored ad_free');
  v := 'ok';
  begin update public.library_ledger set amount_cents = 1 where order_id = ord1; v := 'CHANGED'; exception when others then v := split_part(sqlerrm, ':', 1); end;
  r := r || pg_temp.chk('C11', 'the ledger cannot be edited', v, 'ledger_is_append_only');
  v := 'ok';
  begin delete from public.library_ledger where order_id = ord1; v := 'DELETED'; exception when others then v := split_part(sqlerrm, ':', 1); end;
  r := r || pg_temp.chk('C12', 'nor deleted', v, 'ledger_is_append_only');
  sub1 := (pg_temp.run_as(r2, format('select public.library_start_subscription(%L)::text', pl))::jsonb ->> 'order_id')::uuid;
  r := r || pg_temp.chk('C13', 'an unpaid checkout opens nothing', public.library_access(r2, e3), 'none');
  v := public.library_apply_payment_event('mock', 'zq-s-paid', sub1, 'paid', 2000, 'ZAR', t_at);
  r := r || pg_temp.chk('C14', 'subscriber: opted-in titles with ads; the sale-only title stays closed with a buy option', public.library_access(r2, e1) || ' ' || public.library_access(r2, e3) || ' ' || public.library_access(r2, e2)
        || ' ' || (pg_temp.run_as(r2, format('select public.library_book(%L)->''sale''->>''price_cents''', e2))), 'ad_supported ad_supported none 15000');
  r := r || pg_temp.chk('C15', 'the Library is the same for a tutor as for anyone', public.library_access(tu, e1) || ' ' || public.library_access(tu, e3), 'preview none');
  r := r || pg_temp.chk('C16', 'being an administrator is not owning a book', public.library_access(ad, e2) || ' ' || public.library_access(ad, e1), 'none preview');
  ord2 := (pg_temp.run_as(r2, format('select public.library_start_purchase(%L)::text', e1))::jsonb ->> 'order_id')::uuid;
  v := public.library_apply_payment_event('mock', 'zq-ev-r2', ord2, 'paid', 9900, 'ZAR', t_at);
  r := r || pg_temp.chk('C17', 'a subscriber who bought the title reads it without ads', public.library_access(r2, e1) || ' ' || (pg_temp.run_as(r2, format('select public.library_open_page(%L, 2)->>''ads''', e1))), 'ad_free false');

  -- 4. advertisements
  r := r || pg_temp.chk('D1', 'with the ad switch off a subscriber gets no ad', (pg_temp.run_as(r2, format('select public.library_open_page(%L, 1)->>''ads''', e3))) || ' ' || pg_temp.run_as(r2, format('select public.library_ad_slots(%L)::text', e3)), 'false []');
  update public.system_settings set setting_value = 'true'::jsonb where setting_key = 'library_ads_enabled';
  r := r || pg_temp.chk('D2', 'ads on: a publisher who did not allow ads still has none', pg_temp.run_as(r2, format('select public.library_ad_slots(%L)::text', e3)), '[]');
  v := pg_temp.run_as(ed, format('select public.admin_library_save_work(%L, %L, ''Zq Algebra Clear'', null, array[''A Writer''], ''Mathematics'', ''Grade 10'', ''en'', ''Equations step by step.'', array[''algebra'',''equations''])::text', w1, p1));
  sub2 := (pg_temp.run_as(r3, format('select public.library_start_subscription(%L)::text', pl))::jsonb ->> 'order_id')::uuid;
  v := public.library_apply_payment_event('mock', 'zq-s3-paid', sub2, 'paid', 2000, 'ZAR', t_at);
  j := pg_temp.run_as(r3, format('select public.library_ad_slots(%L)::text', e1))::jsonb;
  r := r || pg_temp.chk('D3', 'a subscriber reading an ad title gets a header and a footer, both made up', jsonb_array_length(j)::text || ' ' || (j -> 0 ->> 'placement') || ' ' || (j -> 1 ->> 'placement') || ' ' || (j -> 0 ->> 'provider'), '2 header footer mock');
  r := r || pg_temp.chk('D4', 'the owner of the book gets none', pg_temp.run_as(r1, format('select public.library_ad_slots(%L)::text', e1)), '[]');
  r := r || pg_temp.chk('D5', 'an impression counts once', pg_temp.run_as(r3, format('select public.library_record_ad_event(%L, ''impression'')::text', j -> 0 ->> 'event_id')) || ' ' || pg_temp.run_as(r3, format('select public.library_record_ad_event(%L, ''impression'')::text', j -> 0 ->> 'event_id')), 'true false');
  r := r || pg_temp.chk('D6', 'an advertisement record holds nothing about the reader', (select string_agg(column_name, ',' order by column_name) from information_schema.columns where table_schema = 'public' and table_name = 'library_ad_events'), 'click_at,edition_id,id,impression_at,placement,provider,publisher_id,served_at');
  update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'library_ads_enabled';
  r := r || pg_temp.chk('D7', 'the kill switch stops them at once', pg_temp.run_as(r3, format('select public.library_ad_slots(%L)::text', e1)), '[]');

  -- 5. page pictures
  v := pg_temp.run_as(r1, format('select public.library_open_page(%L, 3)->''image''->>''seconds''', e1));
  r := r || pg_temp.chk('E1', 'opening a picture page allows that one picture for that reader', v || ' ' || pg_temp.run_as(r1, format('select public.library_may_read_page(''zq/%s/3.png'')::text', e1)) || ' ' || pg_temp.run_as(r3, format('select public.library_may_read_page(''zq/%s/3.png'')::text', e1)), '60 true false');
  update public.library_page_grants set created_at = clock_timestamp() - interval '2 minutes' where reader_id = r1;
  r := r || pg_temp.chk('E2', 'a minute later it is closed again', pg_temp.run_as(r1, format('select public.library_may_read_page(''zq/%s/3.png'')::text', e1)), 'false');
  r := r || pg_temp.chk('E3', 'the page bucket is private and separate from every other', (select public::text from storage.buckets where id = 'library-pages'), 'false');
  r := r || pg_temp.chk('E4', 'reading is remembered and a bookmark is the reader''s own', (pg_temp.run_as(r1, 'select public.library_my_shelf()->''reading''->0->>''page_number''')) || ' ' || (pg_temp.run_as(r1, format('select (public.library_add_bookmark(%L, 2, ''here'') is not null)::text', e1))) || ' ' || pg_temp.run_as(r3, format('select (public.library_book(%L)->''bookmarks'')::text', e1)), '3 true []');

  -- 6. search and ranking (L6, S1)
  r := r || pg_temp.chk('F1', 'the best match first; a word repeated in the text does not lift a cookery book', pg_temp.order_of('algebra'), 'Zq Algebra Clear > Zq Cooking Basics > Zq Study Notes');
  r := r || pg_temp.chk('F2', 'two words: the book that has both in the stronger places leads', split_part(pg_temp.order_of('algebra equations'), ' > ', 1), 'Zq Algebra Clear');
  r := r || pg_temp.chk('F3', 'a sale-only title is found on its merits', pg_temp.order_of('geometry'), 'Zq Geometry Workbook');
  r := r || pg_temp.chk('F4', 'the exact title comes first', split_part(pg_temp.order_of('zq study notes'), ' > ', 1), 'Zq Study Notes');
  r := r || pg_temp.chk('F5', 'nothing found is an empty list, not a guess', pg_temp.run_as(r1, 'select public.library_search(''zzzznothing'')::text'), '[]');
  before_rank := pg_temp.order_of('algebra') || ' | ' || pg_temp.order_of('mathematics grade');
  update public.library_offers set price_cents = 100 where id = o1;
  update public.library_offers set status = 'retired' where id in (o1s, o3s);
  update public.library_publishers set kind = 'first_party' where id = p1;
  update public.library_publishers set kind = 'third_party' where id = p3;
  insert into public.library_entitlements (reader_id, work_id, edition_id, source, reason) select u, w3, e3, 'grant', 'made-up popularity' from unnest(array[r1, r2, r3, mi, nd, tu]) u;
  insert into public.library_ledger (kind, state, publisher_id, work_id, amount_cents, currency, idempotency_key) values ('gross', 'recognised', p3, w3, 99999999, 'ZAR', 'zq-fake-sales');
  r := r || pg_temp.chk('F6', 'price, offer, ownership, publisher kind, readers and sales change nothing in the order', pg_temp.order_of('algebra') || ' | ' || pg_temp.order_of('mathematics grade'), before_rank);
  r := r || pg_temp.chk('F7', 'the ranking function reads nothing about money, ownership, size or promotion', (pg_get_functiondef('public.library_rank(text,text,text,text)'::regprocedure) ~* 'library_(orders|ledger|offers|plans|subscriptions|entitlements|publishers|agreements|ad_)|price|share|promot|sales')::text, 'false');
  update public.library_offers set status = 'active' where id in (o1s, o3s);
  update public.library_publishers set kind = 'third_party' where id = p1;
  update public.library_publishers set kind = 'first_party' where id = p3;
  delete from public.library_entitlements where reason = 'made-up popularity';
  w5 := pg_temp.run_as(ed, format('select public.admin_library_save_work(null, %L, ''Zq Zeta Trig'', null, array[''E Writer''], ''Trigonometry'', null, ''en'', null, array[''angles''])::text', p1))::uuid;
  e5 := pg_temp.run_as(ed, format('select public.admin_library_new_edition(%L, ''First'', null, ''Written by the made-up author; no third party material.'', null)::text', w5))::uuid;
  v := pg_temp.run_as(ed, format('select public.admin_library_set_pages(%L, ''[{"body":"Trig."}]''::jsonb)::text', e5));
  v := pg_temp.run_as(ed, format('select public.admin_library_check_eligibility(%L, true, true, true, true, true, null)::text', e5));
  v := pg_temp.run_as(ed, format('select public.admin_library_approve_edition(%L)::text', e5));
  v := pg_temp.run_as(ad, format('select public.admin_library_publish_edition(%L, ''CEO said yes (made up)'')::text', e5));
  update public.library_works set title = 'Zq Alpha Trig', subject = 'Trigonometry', keywords = array['angles'], description = null where id = w4;
  r := r || pg_temp.chk('F8', 'equal matches, neither reviewed: alphabetical', pg_temp.order_of('angles'), 'Zq Alpha Trig > Zq Zeta Trig');
  v := pg_temp.run_as(ed2, format('select public.admin_library_review(%L, 4, 4, 3, 4, 3, ''Accurate and clear with worked answers.'', null)::text', e5));
  r := r || pg_temp.chk('F9', 'among equal matches a strong review goes first, and earns the label', pg_temp.order_of('angles') || ' ' || public.library_recommended(e5)::text || ' ' || public.library_recommended(e4)::text, 'Zq Zeta Trig > Zq Alpha Trig true false');
  r := r || pg_temp.chk('F10', 'a review never beats a better match', split_part(pg_temp.order_of('alpha angles'), ' > ', 1), 'Zq Alpha Trig');
  v := pg_temp.run_as(ed2, format('select public.admin_library_review(%L, 4, 4, 4, 4, 4, ''Our own title: first reviewer is positive.'', null)::text', e3));
  r := r || pg_temp.chk('F11', 'our own title needs two reviewers for the label', public.library_recommended(e3)::text, 'false');

  -- 7. takedown, agreement changes, cancel, refund, expiry
  td := pg_temp.run_as(ed, format('select public.admin_library_open_takedown(%L, ''A complainant'', ''Says the pages were copied.'')::text', w1))::uuid;
  r := r || pg_temp.chk('G1', 'an open complaint stops everyone, the buyer included, and removes it from search', public.library_access(r1, e1) || ' ' || public.library_access(r3, e1) || ' ' || (pg_temp.order_of('equations')), 'none none -');
  r := r || pg_temp.chk('G2', 'only a super administrator decides it', pg_temp.run_as(ed, format('select public.admin_library_decide_takedown(%L, ''rejected'', ''Checked, not copied.'')::text', td)), 'ERR: not allowed');
  v := pg_temp.run_as(ad, format('select public.admin_library_decide_takedown(%L, ''rejected'', ''Checked, not copied.'')::text', td));
  r := r || pg_temp.chk('G3', 'rejected: access is back', public.library_access(r1, e1), 'ad_free');
  a1b := pg_temp.run_as(ed, format('select public.admin_library_save_agreement(%L, false, true, false, 1, false, 6000, ''contract-zq-1b'')::text', p1))::uuid;
  v := pg_temp.run_as(ad, format('select public.admin_library_sign_agreement(%L, current_date)::text', a1b));
  r := r || pg_temp.chk('G4', 'publisher leaves the subscription: subscribers lose it, buyers keep it, the old version is kept and dated', public.library_access(r3, e1) || ' ' || public.library_access(r1, e1) || ' ' || (select status || ' ' || (ended_at is not null)::text from public.library_agreements where id = a1), 'preview ad_free ended true');
  q1 := pg_temp.run_as(r2, 'select (public.library_cancel_my_subscription()->>''ends_at'' is not null)::text');
  r := r || pg_temp.chk('G5', 'cancelling renewal keeps what was paid for', (q1) || ' ' || public.library_access(r2, e3), 'true ad_supported');
  update public.library_subscriptions set current_period_end = now() - interval '1 minute' where order_id = sub1;
  r := r || pg_temp.chk('G6', 'after the period ends it opens nothing, whatever the state word says', public.library_access(r2, e3) || ' ' || (select state from public.library_subscriptions where order_id = sub1), 'none cancellation_scheduled');
  q1 := public.library_apply_payment_event('mock', 'zq-s3-renew', sub2, 'renewed', 2000, 'ZAR', t_at + interval '1 month');
  q2 := public.library_apply_payment_event('mock', 'zq-s3-old', sub2, 'expired', null, null, t_at);
  r := r || pg_temp.chk('G7', 'a renewal extends; an older message does not shorten or expire it', q1
        || ' ' || q2 || ' ' || (select (current_period_end > t_at + interval '40 days')::text || ' ' || state from public.library_subscriptions where order_id = sub2), 'applied ignored true active');
  r := r || pg_temp.chk('G8', 'two payments for that subscription, two gross lines', (select count(*)::text || ' ' || sum(amount_cents)::text from public.library_ledger where order_id = sub2 and kind = 'gross'), '2 4000');
  q1 := public.library_apply_payment_event('mock', 'zq-r-part', ord1, 'refunded', 900, 'ZAR', t_at);
  r := r || pg_temp.chk('G9', 'a part refund adds linked reversing lines and keeps the book', q1 || ' ' || public.library_access(r1, e1)
        || ' ' || (select string_agg(kind || '=' || s, ' ' order by kind) from (select kind, sum(amount_cents) s from public.library_ledger where order_id = ord1 group by kind) x)
        || ' ' || (select bool_and(reverses is not null)::text from public.library_ledger where order_id = ord1 and amount_cents < 0), 'applied ad_free gross=9000 platform_share=3600 publisher_share=5400 true');
  q1 := public.library_apply_payment_event('mock', 'zq-r-over', ord1, 'refunded', 9900, 'ZAR', t_at);
  r := r || pg_temp.chk('G10', 'more than is left cannot be refunded', q1, 'amount_mismatch');
  q1 := public.library_apply_payment_event('mock', 'zq-r-rest', ord1, 'refunded', 9000, 'ZAR', t_at);
  r := r || pg_temp.chk('G11', 'the rest refunded: the book is closed and the lines net to zero', q1 || ' ' || public.library_access(r1, e1)
        || ' ' || (select sum(amount_cents)::text from public.library_ledger where order_id = ord1), 'applied preview 0');
  q1 := public.library_apply_payment_event('mock', 'zq-r-again', ord1, 'paid', 9900, 'ZAR', t_at);
  r := r || pg_temp.chk('G12', 'a "paid" message after the refund grants nothing', q1 || ' ' || public.library_access(r1, e1), 'ignored preview');
  ord5 := (pg_temp.run_as(r3, format('select public.library_start_purchase(%L)::text', e2))::jsonb ->> 'order_id')::uuid;
  q1 := public.library_apply_payment_event('mock', 'zq-o-ref', ord5, 'refunded', 15000, 'ZAR', t_at);
  q2 := public.library_apply_payment_event('mock', 'zq-o-paid', ord5, 'paid', 15000, 'ZAR', t_at);
  r := r || pg_temp.chk('G13', 'a refund that overtakes its payment leaves nothing open and no money recorded', q1 || ' ' || q2
        || ' ' || public.library_access(r3, e2) || ' ' || (select count(*)::text from public.library_ledger where order_id = ord5), 'closed_without_money ignored none 0');
  q1 := public.library_apply_payment_event('mock', 'zq-n-paid', (pg_temp.run_as(tu, format('select public.library_start_purchase(%L)::text', e2))::jsonb ->> 'order_id')::uuid, 'paid', 15000, 'ZAR', t_at);
  r := r || pg_temp.chk('G14', 'with no agreed share no publisher or platform line is invented (the sale-only publisher)', (select q1)
        || ' ' || (select string_agg(kind, ',') from public.library_ledger where work_id = w2), 'applied gross');
  j := pg_temp.run_as(fi, format('select public.admin_library_statement(%L)::text', p1))::jsonb;
  r := r || pg_temp.chk('G15', 'a statement is totals only, with no reader in it', (j::text !~ r1::text and j::text !~ r2::text and j -> 0 ? 'amount_cents' and not j -> 0 ? 'reader_id')::text, 'true');

  r := r || pg_temp.chk('G16', 'only a super administrator names Library staff, by an administrator''s email', pg_temp.run_as(ed, format('select public.admin_library_set_staff(%L, ''editor'')::text', 'lib.' || rv || '@example.invalid'))
        || ' ' || pg_temp.run_as(ad, format('select public.admin_library_set_staff(%L, ''editor'')::text', 'nobody@example.invalid')), 'ERR: not allowed ERR: unknown administrator');
  v := pg_temp.run_as(ad, format('select public.admin_library_set_staff(%L, ''finance'')::text', 'lib.' || rv || '@example.invalid'));
  q1 := pg_temp.run_as(rv, 'select jsonb_array_length(public.admin_library_overview()->''staff'')::text');
  v := pg_temp.run_as(ad, format('select public.admin_library_set_staff(%L, null)::text', 'lib.' || rv || '@example.invalid'));
  q2 := pg_temp.run_as(rv, 'select public.admin_library_overview()::text');
  r := r || pg_temp.chk('G17', 'named: in; removed: out again', q1 || ' ' || q2, '4 ERR: not allowed');

  -- 8. kept apart from the Academy (D25)
  r := r || pg_temp.chk('H1', 'no library function names an academy object and no academy function names a library one', (select count(*)::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public' and ((p.proname like '%library\_%' and p.prosrc like '%academy\_%') or (p.proname like '%academy\_%' and p.prosrc like '%library\_%'))), '0');
  r := r || pg_temp.chk('H2', 'no table of one refers to a table of the other', (select count(*)::text from pg_constraint c join pg_class a on a.oid = c.conrelid join pg_class b on b.oid = c.confrelid
        where c.contype = 'f' and ((a.relname like 'library\_%' and b.relname like 'academy\_%') or (a.relname like 'academy\_%' and b.relname like 'library\_%'))), '0');
  update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'library_enabled';
  r := r || pg_temp.chk('H3', 'switched off again: a buyer and a subscriber alike get nothing', public.library_access(r2, e1) || ' ' || pg_temp.run_as(r3, format('select public.library_open_page(%L, 1)::text', e1)), 'none ERR: library_not_available');

  perform set_config('test.report', r, true);
end $$;
