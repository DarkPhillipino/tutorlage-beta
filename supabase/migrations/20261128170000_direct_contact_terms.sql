-- DIRECT CONTACT AND IN-PERSON LESSONS FOR APPROVED TUTORS (CEO, 28 Nov 2026): a tutor Tutorlage has approved may contact a learner under 18 directly,
-- and may teach in person, where the parent or guardian has agreed. Apply only after the site that shows the Terms 2026-11-28b is live.
-- Changes: two bullets of the safeguarding module (module 7) gain the exceptions, and the two current-version settings move (every account gets the app's
-- notice that the Terms were updated). Nothing else changes; no tutor is approved by this file (the approval is the company's own record).
-- Undo: remove the two added sentences from module 7 and set the two version settings back to '2026-11-28', after the previous site is back.
do $mig$
declare
  v_contact constant text := E'Contact goes through their parent or guardian, whose number Tutorlage gives you for the session.';
  v_contact_add constant text := E' The only exception: Tutorlage has approved you for direct contact and that learner''s parent or guardian has agreed to it in writing. Then use only the way they agreed, only for lessons and school work, show them the messages whenever they ask, and stop as soon as they withdraw.';
  v_place constant text := E'Nobody else should join unless the parent asks.';
  v_place_add constant text := E' The only exception to online: Tutorlage has approved you to teach in person and the parent or guardian has agreed. Then they choose the place, an adult they choose is there for the whole lesson, and you never give the learner transport.';
  v_content text;
begin
  select content into v_content from public.tier1_modules where module = 7 for update;
  if v_content is null or strpos(v_content, v_contact) = 0 or strpos(v_content, v_place) = 0 then
    raise exception 'safeguarding module text is not what this migration expects';
  end if;
  if strpos(v_content, 'The only exception: Tutorlage has approved you') = 0 then
    v_content := replace(v_content, v_contact, v_contact || v_contact_add);
  end if;
  if strpos(v_content, 'The only exception to online:') = 0 then
    v_content := replace(v_content, v_place, v_place || v_place_add);
  end if;
  update public.tier1_modules set content = v_content where module = 7;
end
$mig$;

update public.system_settings set setting_value = to_jsonb('2026-11-28b'::text)
 where setting_key in ('current_terms_version', 'current_privacy_version');
