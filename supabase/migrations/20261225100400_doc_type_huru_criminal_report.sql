-- SAFEGUARDING PHASE 2 (PM line 187 (c)), document type 4 of 10: 'huru_criminal_report' (change order s45).
-- HURU_CRIMINAL_REPORT: an admin CLASSIFICATION only (PM line 186 (b)). It never satisfies NRSO, NCPR or SAPS 69(i). No tutor can upload it, and nothing talks to Huru.
-- One enum value per migration (PM line 187 (c)): Postgres cannot use a new enum value in the transaction that added it, so nothing else is here.
-- Safeguarding documents of this type exist only on a safeguarding case (a check on tutor_verification_documents, migration 20261225110000).
alter type public.doc_type add value if not exists 'huru_criminal_report';
