-- PM line 130 (1 Dec 2026): A TUTOR MAKES OR REOPENS A CODE ONLY AFTER ACCEPTING THIS RELEASE'S TERMS (2026-12-04) OR LATER, which say who pays for a
-- discount. The pattern of tutor_books_on_confirm. PREPARED for release 3: apply after 20261210150000 and before 20261210130000. Joining a code, switching
-- one off, and codes already made are not touched; nothing is asked on a booking or payment page.
-- Rollback: Drake/programmer/rollbacks/20261210160000_tutor_codes_need_terms_ROLLBACK.sql

insert into public.system_settings (setting_key, setting_value, description) values
  ('tutor_codes_since_terms_version', '"2026-12-04"'::jsonb,
   'A tutor must have accepted this version of the Terms of Service, or a later one, to make or reopen a discount code. Change it only with the wording.')
on conflict (setting_key) do nothing;

create or replace function public.tutor_codes_terms_ok(p_tutor uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  select exists (select 1 from public.system_settings s
                   join public.policy_acceptances a on a.document = 'terms' and a.version >= (s.setting_value #>> '{}')
                  where s.setting_key = 'tutor_codes_since_terms_version' and coalesce(s.setting_value #>> '{}', '') <> '' and a.profile_id = p_tutor);
$f$;
revoke all on function public.tutor_codes_terms_ok(uuid) from public, anon, authenticated, service_role;

-- PATCHES, each in place: the old words must occur exactly once (spacing aside) or the file stops and changes nothing; a re-run is a no-op.
create or replace function public.codes_terms_patch(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql set search_path = public as $$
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
    raise exception 'codes terms: % : expected once, found % : %', p_fn, v_n, p_old;
  end if;
  execute regexp_replace(v_def, v_find, replace(v_new, '\', '\\'));
end;
$$;
revoke all on function public.codes_terms_patch(regprocedure, text, text) from public, anon, authenticated, service_role;

select public.codes_terms_patch('public.create_discount_code(text,integer,integer)',
$o$    raise exception 'You can make a code once you are approved.' using errcode = '55000';
  end if;$o$,
$n$    raise exception 'You can make a code once you are approved.' using errcode = '55000';
  end if;
  if not public.tutor_codes_terms_ok(v_uid) then  -- CODES TERMS
    raise exception 'Accept the current Terms of Service first, then make your code.' using errcode = '55000';
  end if;$n$);

select public.codes_terms_patch('public.change_discount_code(uuid,text)',
$o$  else
    if not public.tutor_codes_open()$o$,
$n$  else
    if not public.tutor_codes_terms_ok(v_uid) then  -- CODES TERMS
      raise exception 'Accept the current Terms of Service first, then open your code again.' using errcode = '55000';
    end if;
    if not public.tutor_codes_open()$n$);

select public.codes_terms_patch('public.my_discount_codes()',
$o$'share_rand', v_price - v_comm,$o$,
$n$'share_rand', v_price - v_comm,
    'terms_ok', public.tutor_codes_terms_ok(v_uid),$n$);

drop function public.codes_terms_patch(regprocedure, text, text);
