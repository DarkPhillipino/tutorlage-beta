-- 1 Dec 2026 (PM line 127): A FAMILY IS LINKED TO A TUTOR BY THE TUTOR'S PAGE ADDRESS, independently of any discount code. PREPARED for release 3.
-- Until now the link rode on the Tutorlage code attached at sign-up: once a code is closed to new families, a family arriving by the tutor's page was not
-- linked (no "your tutor" card, not in the tutor's family numbers). Run after 20261210100000.
-- Rollback: Drake/programmer/rollbacks/20261210110000_family_link_by_address_ROLLBACK.sql
alter table public.profiles add column if not exists linked_tutor_id uuid;
alter table public.profiles add column if not exists linked_at timestamptz;
create index if not exists profiles_linked_tutor_idx on public.profiles (linked_tutor_id) where linked_tutor_id is not null;

-- Only the database sets the link.
create or replace function public.guard_family_link() returns trigger language plpgsql set search_path = public as $$
begin
  if current_user in ('authenticated', 'anon') then
    new.linked_tutor_id := case when tg_op = 'INSERT' then null else old.linked_tutor_id end;
    new.linked_at := case when tg_op = 'INSERT' then null else old.linked_at end;
  end if;
  return new;
end;
$$;
drop trigger if exists guard_family_link on public.profiles;
create trigger guard_family_link before insert or update on public.profiles for each row execute function public.guard_family_link();

create or replace function public.link_family_by_address(p_profile uuid, p_norm text) returns void language plpgsql security definer set search_path = public as $$
declare
  v_tutor uuid := public.tutor_by_page_address(p_norm);
begin
  if v_tutor is null or v_tutor = p_profile then
    return;
  end if;
  update public.profiles set linked_tutor_id = v_tutor, linked_at = now()
   where id = p_profile and linked_tutor_id is null and role::text in ('parent', 'student');
end;
$$;
revoke all on function public.guard_family_link(), public.link_family_by_address(uuid, text) from public, anon, authenticated, service_role;

-- PATCHES, each in place: the old words must occur exactly once (spacing aside) or the file stops and changes nothing; a re-run is a no-op.
create or replace function public.family_link_patch(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql set search_path = public as $$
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
    raise exception 'family link: % : expected once, found % : %', p_fn, v_n, p_old;
  end if;
  execute regexp_replace(v_def, v_find, replace(v_new, '\', '\\'));
end;
$$;
revoke all on function public.family_link_patch(regprocedure, text, text) from public, anon, authenticated, service_role;

-- at sign-up (the code box carries the page address), whether or not any discount is open
select public.family_link_patch('public.promo_attach_at_signup(uuid,text,text)',
$o$  if v_norm is not null then
    perform 1 from public.promo_codes where upper(code) = v_norm for update;$o$,
$n$  perform public.link_family_by_address(p_profile, v_norm);  -- FAMILY LINK: the tutor's page address
  if v_norm is not null then
    perform 1 from public.promo_codes where upper(code) = v_norm for update;$n$);

-- after a Google sign-up
select public.family_link_patch('public.attach_my_promo_code(text)',
$o$  if public.promo_attempts_blocked(v_key) then
    return jsonb_build_object('attached', false, 'reason', 'limited');
  end if;$o$,
$n$  perform public.link_family_by_address(v_uid, v_norm);  -- FAMILY LINK
  if public.promo_attempts_blocked(v_key) then
    return jsonb_build_object('attached', false, 'reason', 'limited');
  end if;$n$);

-- the family's "your tutor": the owner of an attached code, else the tutor whose page they arrived by
select public.family_link_patch('public.my_linked_tutor()',
$o$select pc.owner_tutor_id into v_tutor
    from public.profiles pr
    join public.promo_codes pc on pc.id = pr.promo_code_id and pc.active and pc.owner_tutor_id is not null
   where pr.id = auth.uid();$o$,
$n$select coalesce(pc.owner_tutor_id, pr.linked_tutor_id) into v_tutor
    from public.profiles pr
    left join public.promo_codes pc on pc.id = pr.promo_code_id and pc.active and pc.owner_tutor_id is not null
   where pr.id = auth.uid();$n$);
select public.family_link_patch('public.my_linked_tutor()',
$o$(select pc.code from public.profiles pr join public.promo_codes pc on pc.id = pr.promo_code_id where pr.id = auth.uid())$o$,
$n$(select a.address from public.tutor_page_addresses a where a.tutor_id = v_tutor)$n$);

-- the tutor's family numbers
select public.family_link_patch('public.tutor_family_counts(uuid,date,date)',
$o$select p.id, p.promo_attached_at
      from public.profiles p join public.promo_codes pc on pc.id = p.promo_code_id
     where pc.owner_tutor_id = p_tutor$o$,
$n$select p.id, coalesce(case when pc.owner_tutor_id = p_tutor then p.promo_attached_at end, p.linked_at) as promo_attached_at
      from public.profiles p left join public.promo_codes pc on pc.id = p.promo_code_id
     where pc.owner_tutor_id = p_tutor or p.linked_tutor_id = p_tutor$n$);

-- the admin activation list: a tutor approved without a code still shows their page opens and the families linked to them
select public.family_link_patch('public.admin_tutor_activation(integer)',
$o$(select count(*) from public.profiles p where p.promo_code_id = c.id)::integer as signups,$o$,
$n$(select count(*) from public.profiles p where p.promo_code_id = c.id or p.linked_tutor_id = tp.id)::integer as signups,$n$);
select public.family_link_patch('public.admin_tutor_activation(integer)',
$o$left join opened o on o.src = lower(c.code)
      left join firsts fi on fi.src = lower(c.code)$o$,
$n$left join public.tutor_page_addresses pa on pa.tutor_id = tp.id
      left join opened o on o.src = lower(coalesce(c.code, pa.address))
      left join firsts fi on fi.src = lower(coalesce(c.code, pa.address))$n$);

drop function public.family_link_patch(regprocedure, text, text);

-- Families who already arrived by an address (what they typed is kept on the account).
update public.profiles p set linked_tutor_id = a.tutor_id, linked_at = coalesce(p.promo_attached_at, p.created_at)
  from public.tutor_page_addresses a
 where upper(p.promo_code_entered) = a.address and p.linked_tutor_id is null and p.role::text in ('parent', 'student') and p.id <> a.tutor_id;
