# Safeguarding phase 2 (PM line 187): where the work stopped, 11 Dec 2026

The work stopped at about 83% of the weekly limit (the user asked: save at about 90% and go on Monday). Nothing is pushed, applied, published or sent.
The spec is PM line 187 (and line 186 for Huru) in `Drake/programmer/pm-instructions.md` in the tutorlage-overview worktree.

## Done (committed on branch safeguarding-launch)
- Migrations 20261225100000 to 20261225140000:
  - the form switch `safeguarding_form_open`, default OFF;
  - 10 enum files, one value each;
  - the s45 columns, the restrictive document and storage rules, and the bucket raised to 10 MB;
  - the form tables, with the authorisation text v1 set to the exact s29 wording and the status NEEDS_REVIEW;
  - the form functions;
  - the list patches (marker `case_id`) on 8 functions.
- `supabase/tests/safeguarding_phase2.sql`: a rolled-back proof with 142 checks. The last run had 6 failures, all from one bug in `safeguarding_missing_for` (`text[] || 'literal'` was read as an array literal). Fixed with array_append. **Re-run 11 Dec: 140 lines, 0 FAIL/ABORT.**
  - The test uses stand-in types for the new enum values: proof_of_address stands for the certified ID and marking_appointment_letter for SAPS 69(i). Its header explains why.

- `supabase/tests/safeguarding_phase2_enum.sql` (the ten enum statements in one rolled-back DO block): **11 Dec, 4/4 ok; dev still has 13 doc_type values afterwards.**

- `supabase/tests/safeguarding_phase2_off_equality.sql`: **11 Dec, BEFORE (18 + 5) and AFTER (+ the 5 phase 2 files) are identical above the md5 line (md5 2d619e778837e06a12da5c176961bb37).** Only the expected differences printed below it change: the form switch row, the bucket going from 5 to 10 MB, the stamp trigger's WHEN clause, the new 'Safeguarding' rules and the new constraints.
  - The before list is every file of `scratchpad/p2/miglist.txt` except the 20261225 ones. Note: miglist.txt has the last five on one line, so split it on spaces, not by line.
- The outputs of all three proofs are saved in the overview worktree, `Drake/programmer/reports/2026-12-11-safeguarding-phase-2/`.

- `server/safeguardingUploads.ts`, mounted in `server/index.ts` (CORS headers added), with `scripts/dev/safeguarding-uploads-test.ts`: **11 Dec, all checks pass**, using made-up PDF, JPEG and PNG files and active-content PDFs. Risk for the report: zlib.inflateSync with maxOutputLength must be tried on the Worker preview (nodejs_compat) before publishing.

- `src/lib/safeguardingForm.ts`: the wording (s25, s26 word for word, s31 confirmation, line 186 (c) sentence, the justice.gov.za links), the checks, step-only localStorage, and the calls (RPC parameter names checked against migration 13; upload by XHR with progress to the server route). **Committed 11 Dec.**

- Client: `src/pages/SafeguardingForm.tsx` (the five steps, autosave with save status, upload cards with progress, drag and drop, camera, retry and remove, reuse from sign-up, authorisation, review and submit, officer requests), `src/components/SafeguardingFormCard.tsx` (on TeachGoScreen; nothing while the switch is OFF), route `/safeguarding` in `src/main.tsx` plus `GuardedSafeguarding` in `src/pages/guarded.tsx`, and the `safeguarding_correction` notice opening Teach (`notificationTarget.ts`). **Written and type-checked 11 Dec (112 known errors, none new). NOT yet viewed in a browser.**

- `npm run regress` on 11 Dec: the same 6 tests fail as on phase 1's commit 1c5c76e (founding-list, platform-suggestions, promo-code, public-site, sessions-page, upcoming-sessions); this was checked by restoring the 1c5c76e files and running them. camera-rule then failed because of a "Take a photo" `capture` input; that input was removed and camera-rule passes again. The upload test passes. So the result is 75 of 81, with the 6 failures all pre-existing.

## Finished Mon 14 Dec 2026 (PM line 191 (a))
- Browser check with stubbed RPCs: `tests/browser/safeguarding-form.spec.ts` (20/20 on chromium, phone-iphone, webkit, firefox). Own port through a temporary config, not committed.
- Fixed from it: review step read `pathways[].code` (the database sends `type`); the form now sits inside App.tsx's tutor frame (header, bell), so `GuardedSafeguarding` and its route in guarded.tsx are gone; two layout faults; Suggestions box hidden on /safeguarding.
- Report: `Drake/programmer/reports/2026-12-11-safeguarding-phase-2.md` (overview worktree). Pictures beside it.
- STOPPED. Nothing pushed, applied, published or sent. Phase 3 is not started.
- Open before the form switch goes ON: see section 5 of the report.
