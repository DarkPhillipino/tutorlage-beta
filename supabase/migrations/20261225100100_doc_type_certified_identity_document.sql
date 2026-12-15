-- SAFEGUARDING PHASE 2 (PM line 187 (c)), document type 1 of 10: 'certified_identity_document' (change order s45).
-- CERTIFIED_IDENTITY_DOCUMENT: a certified copy of the tutor's ID or passport (the NRSO forms page asks for one). The ordinary 'identity_doc' upload stays as it is.
-- One enum value per migration (PM line 187 (c)): Postgres cannot use a new enum value in the transaction that added it, so nothing else is here.
-- Safeguarding documents of this type exist only on a safeguarding case (a check on tutor_verification_documents, migration 20261225110000).
alter type public.doc_type add value if not exists 'certified_identity_document';
