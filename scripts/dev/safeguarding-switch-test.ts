// Safeguarding phase 1 (PM line 181): the app's side of the switch `safeguarding_enforcement_on`. OFF (today, and whenever the answer is unknown)
// every sign-up list, sentence and request notice must be exactly as before; ON, police clearance leaves sign-up and the request gates' new tokens
// read as plain sentences. The database side is proved by supabase/tests/safeguarding_phase1.sql and safeguarding_phase1_off_equality.sql.
// Run: npx tsx scripts/dev/safeguarding-switch-test.ts
import { readFileSync } from 'node:fs';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { TRACK_COPY, isOnboardingComplete, requirementStatuses, requirementsFor, trackNeeds, type TutorTrack } from '../../src/lib/tutorOnboarding';
import { CLEARANCE_COPY, clearanceProblemFromMessage, describeAcceptError } from '../../src/lib/clearance';
import { SAFEGUARDING_SIGNUP_NOTE, fetchSafeguardingOn, safeguardingBanner, toSafeguardingCapabilities } from '../../src/lib/safeguardingSwitch';
import { TutorTypePage } from '../../src/components/TutorTypePage';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');

async function main() {
  const today = '2026-12-11';
  const tracks: TutorTrack[] = ['beginner', 'experienced'];
  const studyings = [true, false, null];
  const keys = (list: { key: string }[]) => list.map((r) => r.key).join();

  // OFF: the switch's default and an explicit false give the very same lists as before (the argument did not exist).
  let offSame = true;
  let onDropsPoliceOnly = true;
  for (const t of tracks) for (const s of studyings) for (const one of [true, false]) {
    const before = requirementsFor(t, s, one, today);
    const off = requirementsFor(t, s, one, today, false);
    const on = requirementsFor(t, s, one, today, true);
    if (JSON.stringify(before) !== JSON.stringify(off)) offSame = false;
    if (keys(on) !== keys(before.filter((r) => r.key !== 'police')) || !before.some((r) => r.key === 'police')) onDropsPoliceOnly = false;
  }
  check('OFF: every requirement list is exactly as before', offSame);
  check('ON: the only change is that the police certificate leaves the list', onDropsPoliceOnly);

  const noPolice = [{ documentType: 'identity_doc', issuedOn: null }, { documentType: 'subject_results', issuedOn: null }];
  const withPolice = [...noPolice, { documentType: 'police_clearance', issuedOn: today }];
  check('OFF: documents without a police certificate are not complete', !isOnboardingComplete('beginner', noPolice, true, today, false, false) && !isOnboardingComplete('beginner', noPolice, true, today, false, false, false));
  check('OFF: with one they are, as before', isOnboardingComplete('beginner', withPolice, true, today, false, false) && isOnboardingComplete('beginner', withPolice, true, today, false, false, false));
  check('ON: complete without a police certificate', isOnboardingComplete('beginner', noPolice, true, today, false, false, true));
  check('ON: the status list has no police row', !requirementStatuses('experienced', noPolice, today, null, false, true).some((s) => s.requirement.key === 'police'));

  check('OFF: the "You will need" text is TRACK_COPY as before', tracks.every((t) => trackNeeds(t) === TRACK_COPY[t].needs && trackNeeds(t, false) === TRACK_COPY[t].needs));
  check('ON: the "You will need" text names no police certificate', tracks.every((t) => !/police/i.test(trackNeeds(t, true))));
  check('the s9 sentence is the CEO spec wording', SAFEGUARDING_SIGNUP_NOTE === 'You can create your account and complete your tutor profile now. Additional safeguarding verification may be required before you can teach certain students.');

  // The request gates' tokens.
  check('OFF tokens still read as before', clearanceProblemFromMessage('police_clearance_missing') === 'police_clearance_missing' && clearanceProblemFromMessage('x police_clearance_expired y') === 'police_clearance_expired');
  check('ON tokens are recognised', clearanceProblemFromMessage('safeguarding_not_eligible') === 'safeguarding_not_eligible' && clearanceProblemFromMessage('Error: safeguarding_suspended') === 'safeguarding_suspended');
  check('other messages pass through', describeAcceptError(new Error('Another tutor already accepted this request'), 'f') === 'Another tutor already accepted this request' && clearanceProblemFromMessage('safeguarding_other') === null);
  check('the ON sentences name no police certificate', !/police/i.test(CLEARANCE_COPY.safeguarding_not_eligible + CLEARANCE_COPY.safeguarding_suspended));
  check('describeAcceptError turns an ON token into its sentence', describeAcceptError(new Error('safeguarding_not_eligible'), 'f') === CLEARANCE_COPY.safeguarding_not_eligible);

  // The switch read: only a plain true is ON.
  const db = (answer: () => Promise<{ data: unknown; error: unknown }>) => ({ rpc: answer }) as never;
  check('the switch reads ON only on true', (await fetchSafeguardingOn(db(async () => ({ data: true, error: null })))) === true);
  check('false, a missing function, an error or a throw all read OFF',
    (await fetchSafeguardingOn(db(async () => ({ data: false, error: null })))) === false
    && (await fetchSafeguardingOn(db(async () => ({ data: null, error: { code: 'PGRST202', message: 'Could not find the function' } })))) === false
    && (await fetchSafeguardingOn(db(async () => ({ data: 'true', error: null })))) === false
    && (await fetchSafeguardingOn(db(async () => { throw new Error('offline'); }))) === false);

  // Capabilities and the request notice (ON only).
  check('capabilities are read from the database answer', JSON.stringify(toSafeguardingCapabilities({ state: 'D', capabilities: { can_teach_minor: true } })) === '{"state":"D","canTeachMinor":true}' && toSafeguardingCapabilities({ state: 'Z' }) === null && toSafeguardingCapabilities(null) === null);
  check('no notice for a tutor who may teach minors, or when unknown', safeguardingBanner({ state: 'D', canTeachMinor: true }) === null && safeguardingBanner(null) === null);
  check('a hold and an unfinished check have their own notices', safeguardingBanner({ state: 'F', canTeachMinor: false })!.text === CLEARANCE_COPY.safeguarding_suspended && safeguardingBanner({ state: 'B', canTeachMinor: false })!.text === CLEARANCE_COPY.safeguarding_not_eligible);

  // OFF on screen: the first render (no answer yet) is the page as before.
  const html = renderToStaticMarkup(React.createElement(TutorTypePage, { selected: null, onSelect: () => {}, onContinue: () => {}, isSaving: false, error: null, onSignOut: () => {} }));
  check('OFF: the tutor-type page still lists the police certificate and shows no s9 note', tracks.every((t) => html.includes(TRACK_COPY[t].needs.replace(/'/g, '&#x27;'))) && !html.includes('data-safeguarding-note'));

  const create = read('src/pages/CreateAccount.tsx');
  check('OFF: the sign-up page keeps both police lines', create.includes('your SAPS 69(i) fingerprint report or police clearance certificate (issued in the last 10 months)') && /\{!safeguardingOn && \(\s*<li className="reg-needs-more" data-police-document>/.test(create));
  const queue = read('src/components/AvailableRequestsQueue.tsx');
  check('the request notice is the old one unless the switch is ON', queue.includes('const banner = safeguarding.on ? safeguardingBanner(safeguarding.caps) : clearanceBanner(clearance);'));

  console.log(failed ? `\n${failed} FAILED` : '\nall passed');
  process.exit(failed ? 1 : 0);
}
main();
