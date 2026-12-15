-- SAFEGUARDING PHASE 2 (PM line 187 (c)), document type 3 of 10: 'saps_365_certificate' (change order s45).
-- SAPS_365_CERTIFICATE: the SAPS 365 Police Clearance Certificate, kept apart from 'police_clearance' (old sign-up uploads) until an admin classifies those (s87). No tutor upload card in phase 2.
-- One enum value per migration (PM line 187 (c)): Postgres cannot use a new enum value in the transaction that added it, so nothing else is here.
-- Safeguarding documents of this type exist only on a safeguarding case (a check on tutor_verification_documents, migration 20261225110000).
alter type public.doc_type add value if not exists 'saps_365_certificate';
