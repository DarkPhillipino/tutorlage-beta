-- THE COMPANY APPROVES OR REJECTS A TUTOR'S PHOTO (CEO, 11 Dec 2026: "just build it now"). The upload (20261125110000) left a photo waiting with no screen
-- to decide on it; this adds the admin side. ADDITIVE: three new functions, nothing that exists is changed.
--   admin_tutor_photo_queue()                          every tutor with a photo waiting: who, when, and the photo now public (if any). The waiting file itself is read
--                                                      by the admin app from the private bucket (the policy "Admins read all tutor photos" already allows it).
--   admin_approve_tutor_photo(tutor, pending_at, jpeg) the admin app sends the 512 px JPEG it made from the waiting file; it becomes the public photo at once
--                                                      (public page and share card). `pending_at` must match the upload the admin looked at, so a newer upload
--                                                      that arrived meanwhile is never approved unseen.
--   admin_reject_tutor_photo(tutor, pending_at, why)   the waiting photo is set aside with a reason; an approved photo already public stays as it is.
-- Both decisions: verification officer or super admin only, written to the activity log, and the tutor is told in her bell (never while on a safety hold).
-- The waiting file stays in her private folder (only she and admins can read it) and is replaced by her next upload.
-- UNDO: drop function public.admin_tutor_photo_queue(); drop function public.admin_approve_tutor_photo(uuid, timestamptz, text);
--       drop function public.admin_reject_tutor_photo(uuid, timestamptz, text);

create or replace function public.admin_tutor_photo_queue()
returns jsonb language plpgsql stable security definer set search_path = public as $f$
begin
  if not (public.is_active_admin() and public.admin_role_in(array['verification_officer', 'super_admin'])) then
    raise exception 'Only a verification officer or a super admin can review tutor photos' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'tutor_id', ph.tutor_id,
             'name', nullif(btrim(coalesce(p.full_name, '')), ''),
             'email', p.email,
             'pending_path', ph.pending_path,
             'pending_at', ph.pending_at,
             'approved', case when ph.status = 'approved' then ph.photo_data end,
             'is_verified', coalesce(tp.is_verified, false),
             'page_on', exists (select 1 from public.tutor_public_profile x where x.tutor_id = ph.tutor_id and x.is_public),
             'code', (select pc.code from public.promo_codes pc where pc.owner_tutor_id = ph.tutor_id and pc.active order by pc.code limit 1))
           order by ph.pending_at)
      from public.tutor_photo ph
      join public.tutor_profiles tp on tp.id = ph.tutor_id
      left join public.profiles p on p.id = ph.tutor_id
     where ph.pending_path is not null), '[]'::jsonb);
end
$f$;
revoke all on function public.admin_tutor_photo_queue() from public, anon, authenticated, service_role;
grant execute on function public.admin_tutor_photo_queue() to authenticated;

create or replace function public.admin_approve_tutor_photo(p_tutor uuid, p_pending_at timestamptz, p_photo_data text)
returns void language plpgsql volatile security definer set search_path = public as $f$
declare
  ph public.tutor_photo%rowtype;
  v_had_photo boolean;
begin
  if not (public.is_active_admin() and public.admin_role_in(array['verification_officer', 'super_admin'])) then
    raise exception 'Only a verification officer or a super admin can approve a tutor photo' using errcode = '42501';
  end if;
  if p_photo_data is null or p_photo_data !~ '^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$' or length(p_photo_data) > 250000 then
    raise exception 'The photo must be a JPEG under 250 000 characters' using errcode = '22023';
  end if;
  select * into ph from public.tutor_photo x where x.tutor_id = p_tutor for update;
  if not found or ph.pending_path is null then
    raise exception 'This tutor has no photo waiting (she may have removed it). Refresh the list.' using errcode = '22023';
  end if;
  if ph.pending_at is distinct from p_pending_at then
    raise exception 'She sent a newer photo after you opened this one. Refresh the list and look again.' using errcode = '22023';
  end if;
  v_had_photo := ph.status = 'approved';
  update public.tutor_photo
     set photo_data = p_photo_data, status = 'approved', basis = 'Her own upload, approved by an admin', basis_at = now(),
         reviewed_by = auth.uid()::text, reviewed_at = now(), reject_reason = null, pending_path = null, pending_at = null, updated_at = now()
   where tutor_id = p_tutor;
  perform public.log_admin_event('tutor_approved', 'tutor_photo', p_tutor,
    jsonb_build_object('kind', 'photo_approved', 'tutor_id', p_tutor, 'uploaded_at', p_pending_at, 'replaced_a_photo', v_had_photo));
  if not public.profile_is_on_safety_hold(p_tutor) then
    insert into public.notifications (profile_id, type, title, body) values (p_tutor, 'photo_approved', 'Your photo is approved',
      'Your new photo now shows on your public page and on your share card.');
  end if;
end
$f$;
revoke all on function public.admin_approve_tutor_photo(uuid, timestamptz, text) from public, anon, authenticated, service_role;
grant execute on function public.admin_approve_tutor_photo(uuid, timestamptz, text) to authenticated;

create or replace function public.admin_reject_tutor_photo(p_tutor uuid, p_pending_at timestamptz, p_reason text)
returns void language plpgsql volatile security definer set search_path = public as $f$
declare
  ph public.tutor_photo%rowtype;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if not (public.is_active_admin() and public.admin_role_in(array['verification_officer', 'super_admin'])) then
    raise exception 'Only a verification officer or a super admin can reject a tutor photo' using errcode = '42501';
  end if;
  if v_reason is null or char_length(v_reason) < 5 or char_length(v_reason) > 300 then
    raise exception 'Tell her why (5 to 300 characters); she will read it' using errcode = '22023';
  end if;
  select * into ph from public.tutor_photo x where x.tutor_id = p_tutor for update;
  if not found or ph.pending_path is null then
    raise exception 'This tutor has no photo waiting (she may have removed it). Refresh the list.' using errcode = '22023';
  end if;
  if ph.pending_at is distinct from p_pending_at then
    raise exception 'She sent a newer photo after you opened this one. Refresh the list and look again.' using errcode = '22023';
  end if;
  -- An approved photo already public stays public; otherwise she sees "we could not use your last photo" on her Teaching page.
  update public.tutor_photo
     set status = case when status = 'approved' then 'approved' else 'rejected' end,
         reviewed_by = auth.uid()::text, reviewed_at = now(), reject_reason = v_reason, pending_path = null, pending_at = null, updated_at = now()
   where tutor_id = p_tutor;
  perform public.log_admin_event('tutor_rejected', 'tutor_photo', p_tutor,
    jsonb_build_object('kind', 'photo_rejected', 'tutor_id', p_tutor, 'uploaded_at', p_pending_at, 'reason', v_reason, 'kept_approved_photo', ph.status = 'approved'));
  if not public.profile_is_on_safety_hold(p_tutor) then
    insert into public.notifications (profile_id, type, title, body) values (p_tutor, 'photo_rejected', 'We could not use your new photo',
      v_reason || case when ph.status = 'approved' then ' Your current photo stays on your page.' else '' end
               || ' You can send another one on your Teaching page.');
  end if;
end
$f$;
revoke all on function public.admin_reject_tutor_photo(uuid, timestamptz, text) from public, anon, authenticated, service_role;
grant execute on function public.admin_reject_tutor_photo(uuid, timestamptz, text) to authenticated;
