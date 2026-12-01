-- 1 Dec 2026 (PM line 127; the CEO: "only apply the code changes on friday night"): OUR OWN 15 PERCENT TUTOR CODES CLOSE TO NEW FAMILIES that night, and no new
-- automatic code is made. PREPARED for release 3: APPLY ON FRIDAY NIGHT, 4 Dec 2026.
-- Closed by an END DATE, never by pausing: families who already joined keep their discount, and the tutors' pages stay up. A new tutor still gets a page
-- address. Company codes without an owning tutor are not touched. Run after 20261210100000 and 20261210110000.
-- Rollback: Drake/programmer/rollbacks/20261210120000_close_our_codes_ROLLBACK.sql
update public.promo_codes set valid_until = timestamptz '2026-12-05 00:00:00+02'
 where owner_tutor_id is not null and (valid_until is null or valid_until > timestamptz '2026-12-05 00:00:00+02');

insert into public.system_settings (setting_key, setting_value, description) values
  ('tutor_personal_codes_auto', 'false'::jsonb, 'true = every newly approved tutor is given a Tutorlage-funded code. Off since 4 December 2026: tutors make their own codes.')
on conflict (setting_key) do update set setting_value = 'false'::jsonb, description = excluded.description;

-- The tutor's earnings page says that the code has closed, instead of offering it to be shared.
create or replace function public.close_codes_patch() returns void language plpgsql set search_path = public as $$
declare
  v_def text := replace(pg_get_functiondef('public.my_tutor_code()'::regprocedure), E'\r\n', E'\n');
  v_old constant text := $o$'has_code', true, 'code', c.code, 'active', c.active,$o$;
  v_new constant text := $n$'has_code', true, 'code', c.code, 'active', c.active, 'open', c.active and now() >= c.valid_from and (c.valid_until is null or now() < c.valid_until), 'closes_at', c.valid_until,$n$;
begin
  if position(v_new in v_def) > 0 then
    return;
  end if;
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'close codes: my_tutor_code: expected the old words once';
  end if;
  execute replace(v_def, v_old, v_new);
end;
$$;
select public.close_codes_patch();
drop function public.close_codes_patch();

-- A closed tutor code typed (or pre-filled) at sign-up is answered plainly.
create or replace function public.close_codes_patch() returns void language plpgsql set search_path = public as $$
declare
  v_def text := replace(pg_get_functiondef('public.check_promo_code(text)'::regprocedure), E'\r\n', E'\n');
  v_old constant text := $o$  if c.id is null then
    insert into public.promo_code_attempts (bucket) values (v_key);$o$;
  v_new constant text := $n$  if c.id is null and public.tutor_by_page_address(v_norm) is not null then
    return jsonb_build_object('valid', false, 'tutor_page', true);  -- a tutor's page word with no discount open
  end if;
  if c.id is null then
    insert into public.promo_code_attempts (bucket) values (v_key);$n$;
  v_find text;
begin
  if position('tutor_page' in v_def) > 0 then
    return;
  end if;
  v_find := regexp_replace(regexp_replace(replace(v_old, E'\r\n', E'\n'), '([].^$*+?(){}|\\[])', '\\\1', 'g'), '\s+', '\\s+', 'g');
  if (select count(*) from regexp_matches(v_def, v_find, 'g')) <> 1 then
    raise exception 'close codes: check_promo_code: expected the old words once';
  end if;
  execute regexp_replace(v_def, v_find, replace(replace(v_new, E'\r\n', E'\n'), '\', '\\'));
end;
$$;
select public.close_codes_patch();
drop function public.close_codes_patch();
