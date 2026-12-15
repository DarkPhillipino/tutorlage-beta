-- SAFEGUARDING PHASE 2 (PM line 187 (c)), document type 9 of 10: 'organisation_letterhead' (change order s45).
-- ORGANISATION_LETTERHEAD: Tutorlage's letterhead for organisation applications (phase 3). Not a tutor upload.
-- One enum value per migration (PM line 187 (c)): Postgres cannot use a new enum value in the transaction that added it, so nothing else is here.
-- Safeguarding documents of this type exist only on a safeguarding case (a check on tutor_verification_documents, migration 20261225110000).
alter type public.doc_type add value if not exists 'organisation_letterhead';
