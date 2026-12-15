-- SAFEGUARDING PHASE 2 (PM line 187 (c)), document type 2 of 10: 'saps_69i_report' (change order s45).
-- SAPS_69I_REPORT: the SAPS 69(i) fingerprint report the NRSO Form 8 application needs. It is a different document from the SAPS 365 Police Clearance Certificate.
-- One enum value per migration (PM line 187 (c)): Postgres cannot use a new enum value in the transaction that added it, so nothing else is here.
-- Safeguarding documents of this type exist only on a safeguarding case (a check on tutor_verification_documents, migration 20261225110000).
alter type public.doc_type add value if not exists 'saps_69i_report';
