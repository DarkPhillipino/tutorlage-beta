-- TUTOR PRICES NEED TERMS THE TUTOR ACCEPTED (PM line 128 F3, confirmed in lines 140 and 144; Economist report of 30 Nov, part F). NOT APPLIED to production.
-- Everything stays SWITCHED OFF: this file adds one more condition to what F2 (price slider), F9 (once in 30 days) and F4 (price on requests, a price the
-- family names) already switch on. Nothing here switches anything on.
--
-- A tutor's own price counts only while BOTH F2 switches are on (tutor_price_slider_enabled, commission_in_cents_enabled) AND that tutor has accepted the
-- Terms version named in the new setting tutor_price_since_terms_version (or a later one), the pattern of tutor_codes_since_terms_version. The setting is
-- EMPTY as made: while it is empty nobody has accepted anything, so no price can be set, no chosen price counts and no family can name a price. The
-- setting is filled in, with the new Terms' version, in the same step as the new Terms are published (the version must also be the current one, as
-- current_terms_version, or no one could accept it). A tutor whose version falls short goes back to the level price until they accept; their choice is kept.
--
--   NEW setting  tutor_price_since_terms_version ("" )
--   NEW          tutor_price_terms_set(), tutor_price_terms_ok(tutor): closed to the app (the database's own functions ask them)
--   CHANGED      tutor_chosen_price (the acceptance), my_price_options (asks for the acceptance: needs_terms), set_my_price (says so),
--                family_price_on (the setting must be filled in), family_price_range (a tutor who has not accepted takes no named price),
--                available_requests_for_tutor, claim_session_request, accept_session_request (a request with a price the family named is shown to,
--                and taken by, a tutor who accepted only)
-- The accept line is on the Teaching page only, where the slider is. Nothing is asked on a booking or payment screen.
-- Undo: Drake/programmer/rollbacks/20261217100000_tutor_price_terms_ROLLBACK.sql. Test: supabase/tests/tutor_price_terms.sql.

insert into public.system_settings (setting_key, setting_value, description) values
  ('tutor_price_since_terms_version', '""'::jsonb,
   'A tutor must have accepted this version of the Terms of Service, or a later one, to set their own price, and to take a request whose price the family named. EMPTY: nobody can, and a family cannot name a price. Fill it in only with the new Terms, and only with a version that is also current_terms_version.')
on conflict (setting_key) do nothing;

create or replace function public.tutor_price_terms_set()
returns boolean language sql stable security definer set search_path = public as $f$
  select coalesce((select coalesce(s.setting_value #>> '{}', '') <> '' from public.system_settings s where s.setting_key = 'tutor_price_since_terms_version'), false);
$f$;
revoke all on function public.tutor_price_terms_set() from public, anon, authenticated, service_role;

create or replace function public.tutor_price_terms_ok(p_tutor uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  select exists (select 1 from public.system_settings s
                   join public.policy_acceptances a on a.document = 'terms' and a.version >= (s.setting_value #>> '{}')
                  where s.setting_key = 'tutor_price_since_terms_version' and coalesce(s.setting_value #>> '{}', '') <> '' and a.profile_id = p_tutor);
$f$;
revoke all on function public.tutor_price_terms_ok(uuid) from public, anon, authenticated, service_role;

do $f3$
declare
  f record;
  c record;
  v_def text;
  v_start text;
  v_role text;
begin
  create temporary table if not exists tl_patches_f3 (fn text, n integer, old text, new text, grants text[]) on commit drop;
  delete from tl_patches_f3;
  insert into tl_patches_f3 values
      ($p$public.tutor_chosen_price(uuid, text)$p$, 1, $p$     and public.price_slider_on()
     and c.price_rand <= s.max_allowed_rate$p$, $p$     and public.price_slider_on()
     and public.tutor_price_terms_ok(c.tutor_id)  /* F3: only a tutor who accepted the Terms that carry it */
     and c.price_rand <= s.max_allowed_rate$p$, null::text[]),
      ($p$public.my_price_options()$p$, 1, $p$  return jsonb_build_object('open', true, 'level', t.level, 'min', trim_scale(v_min), 'max', trim_scale(t.max),
$p$, $p$  if not public.tutor_price_terms_ok(auth.uid()) then  /* F3: closed until the tutor accepts; needs_terms says there is something to accept */
    return jsonb_build_object('open', false, 'needs_terms', public.tutor_price_terms_set());
  end if;
  return jsonb_build_object('open', true, 'level', t.level, 'min', trim_scale(v_min), 'max', trim_scale(t.max),
$p$, null::text[]),
      ($p$public.set_my_price(integer)$p$, 1, $p$  o := public.my_price_options();
  if not (o ->> 'open')::boolean then
$p$, $p$  o := public.my_price_options();
  if (o ->> 'needs_terms')::boolean is true then  /* F3 */
    raise exception 'Accept the current Terms of Service first, then set your price.' using errcode = '55000', detail = 'price_terms_needed';
  end if;
  if not (o ->> 'open')::boolean then
$p$, null::text[]),
      ($p$public.family_price_on()$p$, 1, $p$     and public.price_slider_on();$p$, $p$     and public.price_slider_on()
     and public.tutor_price_terms_set();  /* F3: not before the Terms that carry it are named */$p$, null::text[]),
      ($p$public.family_price_range(text, uuid)$p$, 1, $p$  select (select ceil(min(p.price))::integer from public.price_slider_points() p), floor(coalesce(o.own, s.max_allowed_rate))::integer, o.own::integer
$p$, $p$  select case when p_tutor is not null and not public.tutor_price_terms_ok(p_tutor) then floor(s.max_allowed_rate)::integer  /* F3: this tutor takes no named price: the range is the level price alone */
              else (select ceil(min(p.price))::integer from public.price_slider_points() p) end,
         floor(coalesce(o.own, s.max_allowed_rate))::integer, o.own::integer
$p$, null::text[]),
      ($p$public.available_requests_for_tutor()$p$, 1, $p$     and public.request_fit_code(tp.id, r.id) is null
$p$, $p$     and public.request_fit_code(tp.id, r.id) is null
     and (r.family_price_rand is null or public.tutor_price_terms_ok(tp.id))  /* F3: a price the family named only to a tutor who accepted the Terms */
$p$, null::text[]),
      ($p$public.claim_session_request(uuid, uuid)$p$, 1, $p$  v_fit := public.request_fit_code(p_tutor_id, p_request_id);
$p$, $p$  if v_req.family_price_rand is not null and not public.tutor_price_terms_ok(p_tutor_id) then  /* F3 */
    raise exception 'This request has a price the family named. Accept the current Terms of Service first, then accept it.' using errcode = '55000', detail = 'price_terms_needed';
  end if;
  v_fit := public.request_fit_code(p_tutor_id, p_request_id);
$p$, null::text[]),
      ($p$public.accept_session_request(uuid)$p$, 1, $p$  -- The school, subject, grade, curriculum and time rules, best fit for the first 5 minutes and wider after (request_fit_code).
$p$, $p$  if v_req.family_price_rand is not null and not public.tutor_price_terms_ok(v_uid) then  /* F3 */
    raise exception 'This request has a price the family named. Accept the current Terms of Service first, then accept it.' using errcode = '55000', detail = 'price_terms_needed';
  end if;
  -- The school, subject, grade, curriculum and time rules, best fit for the first 5 minutes and wider after (request_fit_code).
$p$, null::text[]);
  for f in select p.fn, min(p.grants) as grants from tl_patches_f3 p group by p.fn order by p.fn loop
    v_def := pg_get_functiondef(f.fn::regprocedure);
    v_start := v_def;
    for c in select * from tl_patches_f3 p where p.fn = f.fn order by p.n  loop
      if position(c.new in v_def) > 0 then
        continue;  -- already as wanted
      end if;
      if (length(v_def) - length(replace(v_def, c.old, ''))) / length(c.old) <> 1 then
        raise exception '% is not the expected version (change %): nothing changed', f.fn, c.n;
      end if;
      v_def := replace(v_def, c.old, c.new);
    end loop;
    if v_def = v_start then
      continue;
    end if;
    if f.grants is null then
      execute v_def;
    else
      -- the answer's shape changes, so the function is made again, and given exactly the rights it had
      execute 'drop function ' || f.fn;
      execute v_def;
      execute 'revoke all on function ' || f.fn || ' from public, anon, authenticated, service_role';
      foreach v_role in array f.grants loop
        execute 'grant execute on function ' || f.fn || ' to ' || quote_ident(v_role);
      end loop;
    end if;
  end loop;
  drop table tl_patches_f3;
end
$f3$;
