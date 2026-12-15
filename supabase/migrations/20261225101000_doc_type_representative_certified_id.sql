-- SAFEGUARDING PHASE 2 (PM line 187 (c)), document type 10 of 10: 'representative_certified_id' (change order s45).
-- REPRESENTATIVE_CERTIFIED_ID: the certified ID of Tutorlage's representative for organisation applications (phase 3). Not a tutor upload.
-- One enum value per migration (PM line 187 (c)): Postgres cannot use a new enum value in the transaction that added it, so nothing else is here.
-- Safeguarding documents of this type exist only on a safeguarding case (a check on tutor_verification_documents, migration 20261225110000).
alter type public.doc_type add value if not exists 'representative_certified_id';
