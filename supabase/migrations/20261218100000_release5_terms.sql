-- RELEASE 5's TERMS AND PRIVACY POLICY (CEO "update the tos", 2 Dec 2026): a tutor may choose a lower price, a family may name a price, commission and
-- earnings to the cent, receipts (tutor details, retention). Tutors accept on their Teaching page only; nothing is asked on a booking or payment screen.
-- NOT APPLIED until the site that shows version 2026-12-04b is live (the page first, then these rows, never the rows first): every account then gets the app's
-- notice that the Terms were updated. The third row is F3's: a tutor's own price counts only after they accept this version or a later one (it must also be
-- current_terms_version, which it is here). It changes nothing by itself: every price switch stays off until the PM turns them on.
-- Undo: set the first two back to '2026-12-04' and the third back to an empty text, after the previous site is back.
update public.system_settings set setting_value = to_jsonb('2026-12-04b'::text)
 where setting_key in ('current_terms_version', 'current_privacy_version', 'tutor_price_since_terms_version');
