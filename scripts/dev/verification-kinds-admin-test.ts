// The admin app's "verified by scan / by person" (CEO, 28 Nov 2026): words, calls (a pretend client) and the screens drawn to markup. The rule itself is
// enforced and proved in the database (supabase/tests/verification_kinds.sql). Run: npx tsx scripts/dev/verification-kinds-admin-test.ts
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { KIND_LABEL, KIND_MEANS, checkKindReason, contactQuestion, fetchVerificationKinds, kindChangeQuestion, setContactApproval, setVerificationKind, type KindClient } from '../../admin/src/lib/verificationKinds';
import { KindBadge, VerificationKindPanel, type KindPanelProps } from '../../admin/src/components/VerificationKind';

const adminRequire = createRequire(new URL('../../admin/package.json', import.meta.url));
const React = adminRequire('react') as typeof import('react');
const { renderToStaticMarkup } = adminRequire('react-dom/server') as typeof import('react-dom/server');
const html = (el: React.ReactElement) => renderToStaticMarkup(el);

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const client = (answer: { data?: unknown; error?: unknown }, calls: [string, unknown][] = []) =>
  ({ rpc: async (fn: string, args?: unknown) => { calls.push([fn, args]); return { data: answer.data ?? null, error: answer.error ?? null }; } }) as unknown as KindClient;

async function main() {
  const calls: [string, unknown][] = [];
  const kinds = await fetchVerificationKinds(client({ data: [{ tutor_id: 'a', kind: 'person', contact_approved: true }, { tutor_id: 'b', kind: 'scan', contact_approved: false }, { tutor_id: 'c', kind: 'odd' }] }, calls));
  check('the kinds are read from admin_verification_kinds; an unknown kind is left out', calls[0][0] === 'admin_verification_kinds' && kinds.size === 2 && kinds.get('a')!.kind === 'person' && kinds.get('a')!.contactApproved && kinds.get('b')!.kind === 'scan');
  check('an older database or a failure shows nothing new', (await fetchVerificationKinds(client({ error: { code: 'PGRST202' } }))).size === 0);
  check('the words: by scan is online only', KIND_LABEL.scan === 'Verified by scan' && KIND_LABEL.person === 'Verified by person' && KIND_MEANS.scan === 'Online lessons only.' && /in person/.test(KIND_MEANS.person));
  check('a change needs a reason of 10 to 500 characters', !!checkKindReason('short') && !checkKindReason('Met at the campus') && !!checkKindReason('x'.repeat(501)));
  check('the questions say what changes', /Do this only if a person on our side has met or checked them/.test(kindChangeQuestion('Tia', 'person')) && /stop being offered at once/.test(kindChangeQuestion('Tia', 'scan')) && /Families are then asked/.test(contactQuestion('Tia', true)));
  const sent: [string, unknown][] = [];
  await setVerificationKind(client({}, sent), 't', 'person', '  Met at the campus  ');
  const c = await setContactApproval(client({ data: { offered: true } }, sent), 't', true);
  check('the calls use the database names and arguments', JSON.stringify(sent) === JSON.stringify([['admin_set_verification_kind', { p_tutor: 't', p_kind: 'person', p_reason: 'Met at the campus' }], ['admin_set_tutor_contact_approval', { p_tutor: 't', p_approved: true }]]) && c.offered);
  let said = '';
  try { await setContactApproval(client({ error: { message: 'Only a tutor verified by person can be approved for direct contact and in-person lessons.' } }), 't', true); } catch (e) { said = (e as Error).message; }
  check('a refusal is shown as the database words it', /Only a tutor verified by person/.test(said));

  check('the badge names the kind and draws nothing without one', /Verified by scan/.test(html(React.createElement(KindBadge, { kind: 'scan' }))) && html(React.createElement(KindBadge, { kind: null })) === '');
  const noop = async () => null;
  const panel = (over: Partial<KindPanelProps>) => html(React.createElement(VerificationKindPanel, { name: 'Tia', info: { kind: 'scan', contactApproved: false }, canChangeKind: true, canApproveContact: true, onSetKind: noop, onSetContact: noop, ...over }));
  check('a tutor verified by scan: online only, can be moved to by person, no approval button', /Online lessons only\./.test(panel({})) && /Change to “verified by person”/.test(panel({})) && !/Approve for both/.test(panel({})));
  check('a tutor verified by person: a super admin can approve both', /Approve for both/.test(panel({ info: { kind: 'person', contactApproved: false } })) && !/Approve for both|Withdraw the approval/.test(panel({ info: { kind: 'person', contactApproved: false }, canApproveContact: false })));
  check('a recorded approval on a scan tutor says it is not offered and can be withdrawn', /not offered \(verified by scan\)/.test(panel({ info: { kind: 'scan', contactApproved: true } })) && /Withdraw the approval/.test(panel({ info: { kind: 'scan', contactApproved: true } })));
  check('an admin who may not change the kind sees no change box', !/id="kindReason"/.test(panel({ canChangeKind: false })));
  const src = (f: string) => readFileSync(`admin/src/${f}`, 'utf8');
  check('the queue, the users list and the tutor page show the kind', /<KindBadge kind=/.test(src('pages/TutorVerificationQueue.tsx')) && /<KindBadge kind=/.test(src('pages/Users.tsx')) && /<VerificationKindPanel/.test(src('pages/TutorVerificationDetail.tsx')));

  if (failed > 0) { console.log(`${failed} FAILED`); process.exit(1); }
  console.log('all ok');
}
void main();
