// Checks on the interim SAPS 69(i) wording (PM line 188, 11 Dec 2026): the tutor sign-up funnel asks for a SAPS 69(i) fingerprint report, a police
// clearance certificate from the last 10 months still counts for registering today, and no gate, rule, migration or legal text changed. Run:
//   npx --no-install tsx scripts/dev/signup-69i-copy-test.ts
import fs from 'node:fs';
import { POLICE_MAX_AGE_MONTHS, TRACK_COPY, policeCertificateProblem, requirementsFor } from '../../src/lib/tutorOnboarding';
import { EMPTY_FOUNDING_FORM, FOUNDING_COPY, validateFoundingForm } from '../../src/lib/foundingList';
import { CLEARANCE_COPY, clearanceBanner } from '../../src/lib/clearance';
import { statusFrom } from '../../src/lib/tutorStatus';
import { PAGE_META } from '../../src/lib/pageMeta';

let failures = 0;
const check = (name: string, ok: boolean, detail = '') => {
  if (!ok) failures += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${detail ? ` - ${detail}` : ''}`);
};
const root = new URL('../../', import.meta.url);
const read = (p: string) => fs.readFileSync(new URL(p, root), 'utf8');

const signup = read('src/pages/CreateAccount.tsx');
const police = requirementsFor('beginner').find((r) => r.key === 'police')!;
const policeExperienced = requirementsFor('experienced').find((r) => r.key === 'police')!;
const meta = PAGE_META.find((m) => m.path === '/signup/tutor')!;
const now = FOUNDING_COPY.signUpNow;
const NO_LISTS = { subjects: [], grades: [] };
const tutorStatus = statusFrom(['police_missing', 'police_expired'], 'beginner').todo;

// Everything a tutor reads on the funnel because of this line, in one string, for the "never" checks.
const shown = [
  signup.slice(signup.indexOf('data-tutor-documents'), signup.indexOf('</section>', signup.indexOf('data-tutor-documents'))),
  signup.slice(signup.indexOf('What happens next:'), signup.indexOf('</p>', signup.indexOf('What happens next:'))),
  police.title, police.help, TRACK_COPY.beginner.needs, TRACK_COPY.experienced.needs, meta.description,
  ...FOUNDING_COPY.more.docs, now.clearanceCost, FOUNDING_COPY.labels.police, ...FOUNDING_COPY.policeOptions.map((o) => o.label),
  ...Object.values(CLEARANCE_COPY), clearanceBanner({ problem: null, latestIssuedOn: null, expiresOn: '2026-12-20' }, '2026-12-11')?.text ?? '',
  ...tutorStatus, policeCertificateProblem('', '2026-12-11') ?? '', validateFoundingForm(EMPTY_FOUNDING_FORM, NO_LISTS).policeClearance ?? '',
].join('\n');

// ---- (b) the "What you'll need" box ----------------------------------------------------------------------------------------------
check('B1 the second item is the SAPS 69(i) line, word for word', signup.includes('A SAPS 69(i) fingerprint report (issued in the last 10 months)'));
check('B2 the old item is gone from the box', !/Police clearance certificate \(issued in the last 10 months\)/.test(signup));
check('B3 a "See more" opens the PM\'s text, word for word (whitespace aside)', /<summary[\s\S]{0,200}See more/.test(signup) && signup.replace(/\s+/g, ' ').includes(
  'This is the fingerprint-based criminal record report from the South African Police Service. It is not the ordinary police clearance certificate (SAPS 365). ' +
  'Tutorlage uses it for your police check and to apply to the National Register for Sex Offenders for you, so one report covers both. Already have a police clearance ' +
  'certificate from the last 10 months? You can still use it to register now, but you will need the SAPS 69(i) before you can teach. Official guidance:'));
check('B4 the address is linked to the official NRSO page, in a new tab', /href="https:\/\/www\.justice\.gov\.za\/vg\/nrso\.html"[^>]*target="_blank"[^>]*rel="noopener noreferrer"[^>]*>\s*justice\.gov\.za\/vg\/nrso\.html\s*<\/a>/.test(signup));
check('B5 the "See more" is closed until pressed (no open attribute)', !/<details[^>]*\bopen\b/.test(signup));
check('B6 the page after sign-up names the SAPS 69(i) too', /What happens next:[\s\S]{0,400}SAPS 69\(i\) fingerprint report or police clearance certificate \(issued in the last 10\s+months\)/.test(signup));

// ---- (c) the other places -----------------------------------------------------------------------------------------------------
check('C1 the document title is the PM\'s', police.title === 'SAPS 69(i) fingerprint report (or police clearance certificate)' && policeExperienced.title === police.title);
check('C2 the description is two sentences and says what (b) says', police.help.split(/(?<=\.)\s+(?=[A-Z])/).length === 2
  && /fingerprint-based criminal record report from the South African Police Service/.test(police.help) && /not the ordinary SAPS 365 police clearance certificate/.test(police.help)
  && /police check and to apply to the National Register for Sex Offenders/.test(police.help) && /still lets you register now, but you will need the SAPS 69\(i\) before you can teach/.test(police.help)
  && /issued in the last 10 months/.test(police.help));
check('C3 both tracks name the SAPS 69(i)', /SAPS 69\(i\) fingerprint report \(or a police clearance certificate\)/.test(TRACK_COPY.beginner.needs) && /SAPS 69\(i\) fingerprint report \(or a police clearance certificate\)/.test(TRACK_COPY.experienced.needs));
check('C4 the /signup/tutor description names the SAPS 69(i) and stays search-sized (160 or fewer)', /SAPS 69\(i\)/.test(meta.description) && meta.description.length <= 160, `${meta.description.length} characters`);
check('C5 the join list names the SAPS 69(i) (documents, question, answer)', FOUNDING_COPY.more.docs.some((d) => /SAPS 69\(i\) fingerprint report issued in the last 10 months/.test(d))
  && /SAPS 69\(i\)/.test(FOUNDING_COPY.labels.police) && /SAPS 69\(i\)/.test(FOUNDING_COPY.policeOptions[0].label));
check('C6 the join list says plainly it is not the SAPS 365, and asks SAPS early, with no fee and no time', /different document from the ordinary police clearance certificate \(SAPS 365\)/.test(now.clearanceCost) && /Ask SAPS about it early\./.test(now.clearanceCost));
check('C7 the tutor messages at accepting use the new noun', [CLEARANCE_COPY.police_clearance_missing, CLEARANCE_COPY.police_clearance_expired].every((s) => s.includes('police check document (SAPS 69(i) fingerprint report or police clearance certificate)'))
  && /police check document \(SAPS 69\(i\) fingerprint report or police clearance certificate\) counts until/.test(shown));
check('C9 the two small prompts name the SAPS 69(i) (missing issue date; the join-list question left empty)', /SAPS 69\(i\) report or police clearance certificate was issued/.test(policeCertificateProblem('', '2026-12-11') ?? '') && /SAPS 69\(i\)/.test(validateFoundingForm(EMPTY_FOUNDING_FORM, NO_LISTS).policeClearance ?? ''));
check('C8 the Teach screen to-do lines use the new noun', tutorStatus.length === 2 && tutorStatus.every((s) => s.includes('police check document (SAPS 69(i) fingerprint report or police clearance certificate)')));

// ---- what must NOT change -----------------------------------------------------------------------------------------------------
check('N1 the rule is the same: one police document, 10 months, the same document type and the same issue-date rule', POLICE_MAX_AGE_MONTHS === 10 && police.documentType === 'police_clearance'
  && police.required && police.needsIssueDate && policeCertificateProblem('2026-02-11', '2026-12-11') === null && policeCertificateProblem('2025-12-01', '2026-12-11') !== null);
check('N2 the database tokens are the same', Object.keys(CLEARANCE_COPY).join() === 'police_clearance_missing,police_clearance_expired,safeguarding_not_eligible,safeguarding_suspended');
check('N3 the join-list answers keep their stored values', FOUNDING_COPY.policeOptions.map((o) => o.value).join() === 'have,applied,not_yet');
check('N4 never Huru, a fee, a price or a time to wait', !/huru|\bfee\b|\bfees\b|\bR\s?\d|cost|\bweeks?\b|\bdays?\b|turnaround|apply early/i.test(shown.replace(/last 10\s+months/g, '')), (shown.match(/huru|\bfee\b|cost|\bweeks?\b|\bdays?\b|turnaround|apply early/gi) ?? []).join(', '));
check('N5 no claim that every police station offers it', !/any police station|every police station/i.test(shown));
check('N6 the consent text is unchanged (it is an agreement, not funnel wording)', /including my police clearance certificate/.test(read('src/lib/tutorOnboarding.ts')));

if (failures) {
  console.log(`\n${failures} check(s) failed`);
  process.exit(1);
}
console.log('\nall SAPS 69(i) wording checks pass');
