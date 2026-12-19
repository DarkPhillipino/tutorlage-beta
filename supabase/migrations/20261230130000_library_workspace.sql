-- Tutorlage Library (L9): the admin-assisted publisher workspace. No self-service portal: a member of staff does each step and each step leaves a record.
-- Editors (and super administrators) keep titles; finance (and super administrators) keeps offers and statements; publishing, free grants and staff are for super administrators.
-- These work while library_enabled is off: that is how a title is prepared before anything is public.

create or replace function public.library_need(p_roles text[])
returns void language plpgsql stable security definer set search_path = public as $$
begin
  if not public.library_is_staff(p_roles) then raise exception 'not allowed' using errcode = '42501'; end if;
end;
$$;
revoke all on function public.library_need(text[]) from public, anon, authenticated, service_role;

create or replace function public.admin_library_save_publisher(p_id uuid, p_legal_name text, p_kind text, p_contact_name text, p_contact_email text, p_authority_note text, p_authority_confirmed boolean)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  perform public.library_need(array['editor']);
  if coalesce(p_authority_confirmed, false) and char_length(btrim(coalesce(p_authority_note, ''))) < 10 then
    raise exception 'invalid_field: write what shows this person may act for the publisher' using errcode = '22023';
  end if;
  if p_id is null then
    insert into public.library_publishers (legal_name, kind, contact_name, contact_email, authority_note, authority_confirmed_at, authority_confirmed_by, created_by)
    values (btrim(p_legal_name), coalesce(p_kind, 'third_party'), p_contact_name, p_contact_email, p_authority_note,
            case when p_authority_confirmed then now() end, case when p_authority_confirmed then auth.uid() end, auth.uid()) returning id into v_id;
  else
    update public.library_publishers set legal_name = btrim(p_legal_name), kind = coalesce(p_kind, kind), contact_name = p_contact_name, contact_email = p_contact_email,
           authority_note = p_authority_note,
           authority_confirmed_at = case when p_authority_confirmed then coalesce(authority_confirmed_at, now()) end,
           authority_confirmed_by = case when p_authority_confirmed then coalesce(authority_confirmed_by, auth.uid()) end
     where id = p_id returning id into v_id;
    if v_id is null then raise exception 'unknown publisher' using errcode = '22023'; end if;
  end if;
  return v_id;
end;
$$;

create or replace function public.admin_library_save_agreement(p_publisher uuid, p_subscription boolean, p_sale boolean, p_listing boolean, p_preview_pages integer,
  p_ads_allowed boolean, p_share_bps integer, p_document_reference text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  perform public.library_need(array['editor']);
  insert into public.library_agreements (publisher_id, version, mode_subscription, mode_sale, mode_listing, preview_pages, ads_allowed, publisher_share_bps, document_reference, created_by)
  values (p_publisher, coalesce((select max(a.version) from public.library_agreements a where a.publisher_id = p_publisher), 0) + 1,
          coalesce(p_subscription, false), coalesce(p_sale, false), coalesce(p_listing, false), coalesce(p_preview_pages, 0), coalesce(p_ads_allowed, false), p_share_bps,
          nullif(btrim(coalesce(p_document_reference, '')), ''), auth.uid()) returning id into v_id;
  return v_id;
end;
$$;

-- signing a new version ends the one before it (the change is dated); what a reader already bought is not touched
create or replace function public.admin_library_sign_agreement(p_id uuid, p_signed_on date)
returns void language plpgsql security definer set search_path = public as $$
declare v_a public.library_agreements;
begin
  perform public.library_need(array[]::text[]);
  select * into v_a from public.library_agreements a where a.id = p_id and a.status = 'draft' for update;
  if v_a.id is null then raise exception 'unknown draft agreement' using errcode = '22023'; end if;
  if not (v_a.mode_subscription or v_a.mode_sale or v_a.mode_listing) then raise exception 'invalid_field: tick at least one mode' using errcode = '22023'; end if;
  if char_length(coalesce(v_a.document_reference, '')) < 3 or p_signed_on is null or p_signed_on > current_date then
    raise exception 'invalid_field: give the signed document''s reference and the date it was signed' using errcode = '22023';
  end if;
  if not exists (select 1 from public.library_publishers p where p.id = v_a.publisher_id and p.authority_confirmed_at is not null) then
    raise exception 'authority_not_shown: confirm first that the contact may act for the publisher' using errcode = '55000';
  end if;
  update public.library_agreements set status = 'ended', ended_at = now(), end_reason = 'replaced by version ' || v_a.version where publisher_id = v_a.publisher_id and status = 'signed';
  update public.library_agreements set status = 'signed', signed_on = p_signed_on where id = p_id;
end;
$$;

create or replace function public.admin_library_end_agreement(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.library_need(array[]::text[]);
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then raise exception 'invalid_field: say why in a sentence' using errcode = '22023'; end if;
  update public.library_agreements set status = 'ended', ended_at = now(), end_reason = btrim(p_reason) where id = p_id and status = 'signed';
  if not found then raise exception 'unknown signed agreement' using errcode = '22023'; end if;
end;
$$;

create or replace function public.admin_library_save_work(p_id uuid, p_publisher uuid, p_title text, p_subtitle text, p_authors text[], p_subject text, p_grade text,
  p_language text, p_description text, p_keywords text[])
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
  v_words text[];
begin
  perform public.library_need(array['editor']);
  v_words := coalesce((select array_agg(distinct lower(btrim(k))) from unnest(coalesce(p_keywords, '{}')) k where char_length(btrim(k)) between 2 and 40), '{}');
  if p_id is null then
    insert into public.library_works (publisher_id, title, subtitle, authors, subject, grade_level, language, description, keywords, created_by)
    values (p_publisher, btrim(p_title), nullif(btrim(coalesce(p_subtitle, '')), ''), coalesce(p_authors, '{}'), btrim(p_subject), nullif(btrim(coalesce(p_grade, '')), ''),
            coalesce(p_language, 'en'), p_description, v_words, auth.uid()) returning id into v_id;
  else
    update public.library_works set title = btrim(p_title), subtitle = nullif(btrim(coalesce(p_subtitle, '')), ''), authors = coalesce(p_authors, '{}'), subject = btrim(p_subject),
           grade_level = nullif(btrim(coalesce(p_grade, '')), ''), language = coalesce(p_language, 'en'), description = p_description, keywords = v_words
     where id = p_id returning id into v_id;
    if v_id is null then raise exception 'unknown title' using errcode = '22023'; end if;
  end if;
  return v_id;
end;
$$;

create or replace function public.admin_library_new_edition(p_work uuid, p_label text, p_isbn text, p_provenance text, p_change_summary text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  perform public.library_need(array['editor']);
  insert into public.library_editions (work_id, version, label, isbn, provenance, change_summary, created_by)
  values (p_work, coalesce((select max(e.version) from public.library_editions e where e.work_id = p_work), 0) + 1, btrim(p_label),
          nullif(btrim(coalesce(p_isbn, '')), ''), btrim(p_provenance), p_change_summary, auth.uid()) returning id into v_id;
  return v_id;
end;
$$;

-- replaces the pages of a DRAFT and records the checksum of exactly what is stored
create or replace function public.admin_library_set_pages(p_edition uuid, p_pages jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_n integer;
begin
  perform public.library_need(array['editor']);
  perform 1 from public.library_editions e where e.id = p_edition and e.status = 'draft' for update;
  if not found then raise exception 'edition_is_frozen: only a draft takes pages' using errcode = '55000'; end if;
  if jsonb_typeof(p_pages) is distinct from 'array' or jsonb_array_length(p_pages) not between 1 and 2000 then
    raise exception 'invalid_field: give between 1 and 2000 pages' using errcode = '22023';
  end if;
  delete from public.library_edition_pages where edition_id = p_edition;
  insert into public.library_edition_pages (edition_id, page_number, section_id, heading, body, image_path)
  select p_edition, x.ordinality::integer, coalesce(nullif(btrim(x.value ->> 'section_id'), ''), 'p' || x.ordinality), nullif(btrim(coalesce(x.value ->> 'heading', '')), ''),
         nullif(x.value ->> 'body', ''), nullif(x.value ->> 'image_path', '')
    from jsonb_array_elements(p_pages) with ordinality x(value, ordinality);
  select count(*) into v_n from public.library_edition_pages where edition_id = p_edition;
  update public.library_editions set page_count = v_n, content_checksum =
         (select encode(sha256(convert_to(string_agg(jsonb_build_array(g.page_number, g.section_id, g.heading, g.body, g.image_path)::text, E'\n' order by g.page_number), 'UTF8')), 'hex')
            from public.library_edition_pages g where g.edition_id = p_edition)
   where id = p_edition;
  return v_n;
exception when check_violation or unique_violation then
  raise exception 'invalid_field: each page has either text or one picture; a section id uses small letters, numbers, dots and dashes' using errcode = '22023';
end;
$$;

create or replace function public.admin_library_check_eligibility(p_edition uuid, p_rights boolean, p_lawful boolean, p_phone boolean, p_metadata boolean, p_no_learner_data boolean, p_note text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  perform public.library_need(array['editor']);
  insert into public.library_eligibility_checks (edition_id, rights_recorded, lawful_suitable, reads_on_phone, metadata_matches, no_learner_data, note, checked_by)
  values (p_edition, coalesce(p_rights, false), coalesce(p_lawful, false), coalesce(p_phone, false), coalesce(p_metadata, false), coalesce(p_no_learner_data, false), p_note, auth.uid());
  return public.library_floor_ok(p_edition);
end;
$$;

create or replace function public.admin_library_review(p_edition uuid, p_accuracy integer, p_fit integer, p_clarity integer, p_practice integer, p_accessibility integer, p_reason text, p_interest text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  perform public.library_need(array['editor']);
  if exists (select 1 from public.library_editions e join public.library_works w on w.id = e.work_id
              where e.id = p_edition and auth.uid() in (e.created_by, w.created_by)) then
    raise exception 'own_title: somebody else reviews a title you entered' using errcode = '42501';
  end if;
  insert into public.library_reviews (edition_id, reviewer_id, accuracy, curriculum_fit, clarity, practice, accessibility, reason, declared_interest)
  values (p_edition, auth.uid(), p_accuracy, p_fit, p_clarity, p_practice, p_accessibility, btrim(p_reason), nullif(btrim(coalesce(p_interest, '')), '')) returning id into v_id;
  return v_id;
exception when check_violation then
  raise exception 'invalid_field: score each of the five from 0 to 4 and give a reason of a sentence or two' using errcode = '22023';
end;
$$;

create or replace function public.admin_library_approve_edition(p_edition uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_e public.library_editions;
begin
  perform public.library_need(array['editor']);
  select * into v_e from public.library_editions e where e.id = p_edition and e.status = 'draft' for update;
  if v_e.id is null then raise exception 'unknown draft edition' using errcode = '22023'; end if;
  if v_e.page_count = 0 then raise exception 'no_pages' using errcode = '55000'; end if;
  if not public.library_floor_ok(p_edition) then raise exception 'eligibility_not_met: all five checks must say yes' using errcode = '55000'; end if;
  if not exists (select 1 from public.library_works w join public.library_agreements a on a.publisher_id = w.publisher_id and a.status = 'signed' where w.id = v_e.work_id) then
    raise exception 'no_signed_agreement' using errcode = '55000';
  end if;
  update public.library_editions set status = 'approved' where id = p_edition;
end;
$$;

-- publishing is the CEO's yes while the catalogue is new: a super administrator, with a note of that yes
create or replace function public.admin_library_publish_edition(p_edition uuid, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare v_e public.library_editions;
begin
  perform public.library_need(array[]::text[]);
  if char_length(btrim(coalesce(p_note, ''))) < 10 then raise exception 'invalid_field: record who said yes, and when' using errcode = '22023'; end if;
  select * into v_e from public.library_editions e where e.id = p_edition and e.status = 'approved' for update;
  if v_e.id is null then raise exception 'approve the edition first' using errcode = '55000'; end if;
  if not public.library_floor_ok(p_edition) or public.library_taken_down(v_e.work_id)
     or not exists (select 1 from public.library_works w join public.library_agreements a on a.publisher_id = w.publisher_id and a.status = 'signed' where w.id = v_e.work_id) then
    raise exception 'not_publishable: check eligibility, takedowns and the signed agreement' using errcode = '55000';
  end if;
  update public.library_editions set status = 'superseded', ended_at = now(), end_reason = 'replaced by version ' || v_e.version where work_id = v_e.work_id and status = 'published';
  update public.library_editions set status = 'published', published_at = now(), published_by = auth.uid(), publish_note = btrim(p_note) where id = p_edition;
end;
$$;

create or replace function public.admin_library_withdraw_edition(p_edition uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.library_need(array[]::text[]);
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then raise exception 'invalid_field: say why in a sentence' using errcode = '22023'; end if;
  update public.library_editions set status = 'withdrawn', ended_at = now(), end_reason = btrim(p_reason) where id = p_edition and status in ('published', 'superseded');
  if not found then raise exception 'only a published edition can be withdrawn' using errcode = '22023'; end if;
end;
$$;

create or replace function public.admin_library_save_offer(p_work uuid, p_kind text, p_price_cents integer, p_currency text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  perform public.library_need(array['finance']);
  insert into public.library_offers (work_id, kind, price_cents, currency, created_by) values (p_work, p_kind, p_price_cents, upper(p_currency), auth.uid()) returning id into v_id;
  return v_id;
exception when check_violation then
  raise exception 'invalid_field: a sale needs a price and a currency like ZAR; a subscription offer has neither' using errcode = '22023';
end;
$$;

-- an offer goes live only when the signed agreement allows that mode
create or replace function public.admin_library_set_offer_status(p_id uuid, p_status text, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_o public.library_offers;
  v_agreement uuid;
begin
  perform public.library_need(array['finance']);
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then raise exception 'invalid_field: say why in a sentence' using errcode = '22023'; end if;
  select * into v_o from public.library_offers o where o.id = p_id for update;
  if v_o.id is null then raise exception 'unknown offer' using errcode = '22023'; end if;
  if p_status = 'active' and v_o.status = 'draft' then
    select a.id into v_agreement from public.library_works w join public.library_agreements a on a.publisher_id = w.publisher_id and a.status = 'signed'
     where w.id = v_o.work_id and ((v_o.kind = 'sale' and a.mode_sale) or (v_o.kind = 'subscription' and a.mode_subscription));
    if v_agreement is null then raise exception 'agreement_does_not_allow' using errcode = '55000'; end if;
    update public.library_offers set status = 'retired', decided_by = auth.uid(), decided_at = now(), reason = 'replaced' where work_id = v_o.work_id and kind = v_o.kind and status = 'active';
    update public.library_offers set status = 'active', agreement_id = v_agreement, decided_by = auth.uid(), decided_at = now(), reason = btrim(p_reason) where id = p_id;
  elsif p_status = 'retired' and v_o.status in ('draft', 'active') then
    update public.library_offers set status = 'retired', decided_by = auth.uid(), decided_at = now(), reason = btrim(p_reason) where id = p_id;
  else
    raise exception 'invalid_field: a draft can be made active; a draft or active offer can be retired' using errcode = '22023';
  end if;
end;
$$;

-- takedown: access stops the moment it is opened, then it is looked into
create or replace function public.admin_library_open_takedown(p_work uuid, p_complainant text, p_complaint text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  perform public.library_need(array['editor', 'finance']);
  insert into public.library_takedowns (work_id, complainant, complaint, opened_by) values (p_work, p_complainant, btrim(p_complaint), auth.uid()) returning id into v_id;
  return v_id;
exception when check_violation then
  raise exception 'invalid_field: write what the complaint is' using errcode = '22023';
end;
$$;

create or replace function public.admin_library_decide_takedown(p_id uuid, p_decision text, p_note text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.library_need(array[]::text[]);
  if char_length(btrim(coalesce(p_note, ''))) < 10 then raise exception 'invalid_field: say why in a sentence' using errcode = '22023'; end if;
  update public.library_takedowns set status = p_decision, decision_note = btrim(p_note), decided_by = auth.uid(), decided_at = now()
   where id = p_id and ((status = 'open' and p_decision in ('upheld', 'rejected')) or (status = 'upheld' and p_decision = 'lifted'));
  if not found then raise exception 'invalid_field: an open complaint is upheld or rejected; an upheld one can be lifted' using errcode = '22023'; end if;
end;
$$;

create or replace function public.admin_library_grant(p_email text, p_edition uuid, p_reason text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_reader uuid; v_work uuid; v_id uuid;
begin
  perform public.library_need(array[]::text[]);
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then raise exception 'invalid_field: say why in a sentence' using errcode = '22023'; end if;
  select p.id into v_reader from public.profiles p where lower(p.email) = lower(btrim(p_email));
  select e.work_id into v_work from public.library_editions e where e.id = p_edition and e.status in ('published', 'superseded');
  if v_reader is null or v_work is null then raise exception 'unknown reader or edition' using errcode = '22023'; end if;
  insert into public.library_entitlements (reader_id, work_id, edition_id, source, reason, granted_by)
  values (v_reader, v_work, p_edition, 'grant', btrim(p_reason), auth.uid())
  on conflict (reader_id, edition_id) where status = 'active' do nothing returning id into v_id;
  return v_id;
end;
$$;

-- a publisher's statement: totals from the ledger only, estimated, recognised and paid kept apart, and never a reader's identity
create or replace function public.admin_library_statement(p_publisher uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.library_need(array['finance']);
  return coalesce((select jsonb_agg(jsonb_build_object('currency', x.currency, 'state', x.state, 'kind', x.kind, 'amount_cents', x.total, 'lines', x.lines) order by x.currency, x.state, x.kind)
     from (select l.currency, l.state, l.kind, sum(l.amount_cents) as total, count(*) as lines from public.library_ledger l where l.publisher_id = p_publisher group by 1, 2, 3) x), '[]'::jsonb);
end;
$$;

-- a plan is created only here; none exists until the CEO sets a price
create or replace function public.admin_library_save_plan(p_name text, p_price_cents integer, p_currency text, p_interval text, p_tax_note text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  perform public.library_need(array['finance']);
  insert into public.library_plans (name, price_cents, currency, billing_interval, tax_note, created_by)
  values (btrim(p_name), p_price_cents, upper(p_currency), p_interval, p_tax_note, auth.uid()) returning id into v_id;
  return v_id;
exception when check_violation or not_null_violation then
  raise exception 'invalid_field: a plan needs a name, a price above zero, a currency like ZAR and month or year' using errcode = '22023';
end;
$$;

create or replace function public.admin_library_set_plan_status(p_id uuid, p_status text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.library_need(array[]::text[]);
  update public.library_plans set status = p_status where id = p_id and ((status = 'draft' and p_status in ('active', 'retired')) or (status = 'active' and p_status = 'retired'));
  if not found then raise exception 'invalid_field: a draft can be made active; a draft or active plan can be retired' using errcode = '22023'; end if;
end;
$$;

-- who else may keep titles or offers: a super administrator names an existing administrator by email; an empty role removes them
create or replace function public.admin_library_set_staff(p_email text, p_role text)
returns void language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  perform public.library_need(array[]::text[]);
  select a.id into v_id from public.admin_profiles a where lower(a.email) = lower(btrim(p_email)) and a.is_active;
  if v_id is null then raise exception 'unknown administrator' using errcode = '22023'; end if;
  if coalesce(p_role, '') = '' then
    delete from public.library_staff where profile_id = v_id;
  elsif p_role in ('editor', 'finance') then
    insert into public.library_staff (profile_id, role, added_by) values (v_id, p_role, auth.uid())
    on conflict (profile_id) do update set role = excluded.role, added_by = excluded.added_by, added_at = now();
  else
    raise exception 'invalid_field: a role is editor or finance' using errcode = '22023';
  end if;
end;
$$;

create or replace function public.admin_library_overview()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.library_need(array['editor', 'finance']);
  return jsonb_build_object(
    'switches', jsonb_build_object('library_enabled', public.library_switch('library_enabled'), 'library_ads_enabled', public.library_switch('library_ads_enabled')),
    'plans', coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'name', n.name, 'price_cents', n.price_cents, 'currency', n.currency, 'interval', n.billing_interval, 'status', n.status)
        order by n.created_at desc) from public.library_plans n), '[]'::jsonb),
    'staff', coalesce((select jsonb_agg(jsonb_build_object('email', a.email, 'name', btrim(a.first_name || ' ' || a.surname), 'role', s.role) order by a.email)
        from public.library_staff s join public.admin_profiles a on a.id = s.profile_id), '[]'::jsonb),
    'publishers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'legal_name', p.legal_name, 'kind', p.kind, 'status', p.status, 'contact_name', p.contact_name,
        'contact_email', p.contact_email, 'authority_note', p.authority_note, 'authority_confirmed', p.authority_confirmed_at is not null,
        'agreements', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'version', a.version, 'status', a.status, 'mode_subscription', a.mode_subscription, 'mode_sale', a.mode_sale,
                                  'mode_listing', a.mode_listing, 'preview_pages', a.preview_pages, 'ads_allowed', a.ads_allowed, 'publisher_share_bps', a.publisher_share_bps,
                                  'document_reference', a.document_reference, 'signed_on', a.signed_on) order by a.version desc)
                                 from public.library_agreements a where a.publisher_id = p.id), '[]'::jsonb)) order by p.legal_name) from public.library_publishers p), '[]'::jsonb),
    'works', coalesce((select jsonb_agg(jsonb_build_object('id', w.id, 'publisher_id', w.publisher_id, 'title', w.title, 'subtitle', w.subtitle, 'authors', to_jsonb(w.authors),
        'subject', w.subject, 'grade_level', w.grade_level, 'language', w.language, 'description', w.description, 'keywords', to_jsonb(w.keywords),
        'editions', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'version', e.version, 'label', e.label, 'status', e.status, 'page_count', e.page_count, 'provenance', e.provenance,
                                'eligible', public.library_floor_ok(e.id), 'recommended', public.library_recommended(e.id),
                                'reviews', (select count(*) from public.library_reviews r where r.edition_id = e.id)) order by e.version desc)
                               from public.library_editions e where e.work_id = w.id), '[]'::jsonb),
        'offers', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kind', o.kind, 'price_cents', o.price_cents, 'currency', o.currency, 'status', o.status) order by o.created_at desc)
                             from public.library_offers o where o.work_id = w.id), '[]'::jsonb),
        'takedowns', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'status', t.status, 'complainant', t.complainant, 'complaint', t.complaint, 'opened_at', t.opened_at,
                                'decision_note', t.decision_note) order by t.opened_at desc) from public.library_takedowns t where t.work_id = w.id), '[]'::jsonb)) order by w.title)
      from public.library_works w), '[]'::jsonb));
end;
$$;

do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname like 'admin\_library\_%' loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
