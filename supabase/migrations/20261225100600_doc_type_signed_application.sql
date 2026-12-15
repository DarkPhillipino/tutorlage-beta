-- SAFEGUARDING PHASE 2 (PM line 187 (c)), document type 6 of 10: 'signed_application' (change order s45).
-- SIGNED_APPLICATION: a signed government application (phase 3; any wet-ink signature is a manual step). Not a tutor upload.
-- One enum value per migration (PM line 187 (c)): Postgres cannot use a new enum value in the transaction that added it, so nothing else is here.
-- Safeguarding documents of this type exist only on a safeguarding case (a check on tutor_verification_documents, migration 20261225110000).
alter type public.doc_type add value if not exists 'signed_application';
