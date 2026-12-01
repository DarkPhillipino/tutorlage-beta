// The admin app's "Cancelled on the day" tab and the serious-event refund (CEO, 28 Nov 2026): words, checks, the database calls (a pretend client) and the
// screens drawn to markup. The money is proved by supabase/tests/same_day_cancel.sql. It does not click through the screens.
// Run: npx tsx scripts/dev/late-cancel-admin-test.ts
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { checkExcuse, excuseConfirmText, excuseLateCancel, excuseResultSentence, fetchLateCancellations, lateLine, lateMoneyLine, type LateCancellation } from '../../admin/src/lib/lateCancel';
import type { WalletAdminClient, WalletListRow, WalletSession } from '../../admin/src/lib/walletAdmin';
import { LateCancelBody } from '../../admin/src/components/LateCancelBody';
import { WalletSessionsSection } from '../../admin/src/components/WalletEdgeForms';
import { walletTabFromSearch } from '../../admin/src/components/WalletTabs';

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
  ({ rpc: async (fn: string, args?: unknown) => { calls.push([fn, args]); return { data: answer.data ?? null, error: answer.error ?? null }; } }) as unknown as WalletAdminClient;
const raw = { session_id: 's1', lesson_start: '2026-12-01T12:00:00Z', cancelled_at: '2026-12-01T06:00:00Z', how: 'family', paid_by: 'credit', subject: 'Mathematics', payer_name: 'Pat Parent', tutor_name: 'Tess Tutor', price_rand: 200, tutor_share_rand: 140, pay_due_at: '2026-12-03T13:00:00Z', tutor_paid_at: null, excused_at: null, excuse_kind: null, excuse_note: null, tutor_reduced_rand: 0, tutor_shortfall_rand: 0 };

async function main() {
  const calls: [string, unknown][] = [];
  const list = await fetchLateCancellations(client({ data: [raw] }, calls));
  check('the list is read from admin_late_cancellations', list.state === 'ok' && list.rows.length === 1 && calls[0][0] === 'admin_late_cancellations');
  const row = (list as { rows: LateCancellation[] }).rows[0];
  check('a database without the function says so; any other failure says why', (await fetchLateCancellations(client({ error: { code: 'PGRST202', message: 'x' } }))).state === 'missing' && (await fetchLateCancellations(client({ error: { code: 'XX', message: 'boom' } }))).state === 'failed');
  check('a row says when, what, who cancelled and the price', /Mathematics/.test(lateLine(row)) && /cancelled by the family/.test(lateLine(row)) && /price R200/.test(lateLine(row)));
  check('money line: due, paid, refunded with the take-back, and a shortfall', /R140 is due/.test(lateMoneyLine(row))
    && /R140 added to their earnings/.test(lateMoneyLine({ ...row, tutorPaidAt: '2026-12-04T00:00:00Z' }))
    && /for a stay in hospital: R140 taken back/.test(lateMoneyLine({ ...row, excusedAt: '2026-12-04T00:00:00Z', excuseKind: 'hospitalisation', tutorReducedRand: 140 }))
    && /for a death: the tutor still owes R140/.test(lateMoneyLine({ ...row, excusedAt: '2026-12-04T00:00:00Z', excuseKind: 'death', tutorShortfallRand: 140 })));
  check('what happened and a note are required, as the database requires them', !checkExcuse('', 'proof seen').ok && !checkExcuse('flu', 'proof seen').ok && !checkExcuse('death', 'ok').ok && !checkExcuse('death', 'x'.repeat(501)).ok && checkExcuse('death', '  proof seen 1 Dec ').ok);
  const target = { sessionId: 's1', payerName: 'Pat Parent', priceRand: 200, tutorName: 'Tess Tutor', tutorShareRand: 140, tutorPaid: false, stillBooked: true };
  check('the question names the money, both people, and the cancelled lesson when it is still booked', /Refund R200 to Pat Parent\? The booked lesson is cancelled\. Tess Tutor is not paid a share\./.test(excuseConfirmText(target)) && /taken back as far as their earnings cover it/.test(excuseConfirmText({ ...target, tutorPaid: true, stillBooked: false })) && !/booked lesson/.test(excuseConfirmText({ ...target, stillBooked: false })));
  const sent: [string, unknown][] = [];
  const r = await excuseLateCancel(client({ data: { already: false, refunded_rand: 200, tutor_reduced_rand: 0, tutor_shortfall_rand: 140 } }, sent), 's1', 'death', 'proof seen', 'k1');
  check('the refund calls admin_excuse_late_cancel with the one-time key', sent[0][0] === 'admin_excuse_late_cancel' && JSON.stringify(sent[0][1]) === '{"p_session":"s1","p_kind":"death","p_note":"proof seen","p_key":"k1"}');
  check('a shortfall is said plainly, with what is left to settle', /R200 went back to Pat Parent\./.test(excuseResultSentence(r, target)) && /still owes R140\. Settle that with them by hand\./.test(excuseResultSentence(r, target)) && /already done/.test(excuseResultSentence({ ...r, already: true }, target)));
  let threw = '';
  try { await excuseLateCancel(client({ error: { code: '55000', message: 'This lesson has already been refunded' } }), 's1', 'death', 'proof seen', 'k2'); } catch (e) { threw = (e as Error).message; }
  check('the database\'s refusal is shown as it is', threw === 'This lesson has already been refunded', threw);

  const noop = async () => ({ ok: true as const, message: '' });
  const page = html(React.createElement(LateCancelBody, { list: { state: 'ok', rows: [row, { ...row, sessionId: 's2', excusedAt: '2026-12-04T00:00:00Z', excuseKind: 'death' }] }, onExcuse: noop, onRetry: () => undefined }));
  check('the tab draws the rule, one refund button for the unrefunded lesson and a Refunded mark for the other', /A family that cancels on the day/.test(page) && (page.match(/Serious event: refund/g) ?? []).length === 1 && /Refunded/.test(page) && (page.match(/data-late-row/g) ?? []).length === 2);
  check('an empty list says so', /No lesson has been cancelled on the day\./.test(html(React.createElement(LateCancelBody, { list: { state: 'ok', rows: [] }, onExcuse: noop, onRetry: () => undefined }))));
  const person = { profileId: 'p', name: 'Pat Parent' } as unknown as WalletListRow;
  const s = (over: Partial<WalletSession>): WalletSession => ({ sessionId: Math.random().toString(), scheduledStart: '2026-12-01T12:00:00Z', status: 'scheduled', priceRand: 200, refundedRand: 0, tutorId: 't', tutorName: 'Tess', tutorShareRand: 140, tutorCredited: false, tutorReducedRand: 0, codeDiscountRand: 0, tutorFeeRand: 0, tutorFeeReturnedRand: 0, ...over });
  const wallet = html(React.createElement(WalletSessionsSection, { row: person, sessions: [s({}), s({ status: 'cancelled_by_student' }), s({ status: 'cancelled_by_student', refundedRand: 200 }), s({ status: 'completed' })], onRefund: noop, onExcuse: noop }));
  check('Wallets tab: the serious-event button is on a booked lesson and a price kept, not on a refunded or finished one', (wallet.match(/Serious event: refund/g) ?? []).length === 2 && /Cancelled, price kept/.test(wallet) && /Cancelled, refunded/.test(wallet));
  check('the tab can be opened by address', walletTabFromSearch('late') === 'late');
  const src = readFileSync('admin/src/components/WalletTabs.tsx', 'utf8');
  check('both places refund through the one call', (src.match(/excuseWith\(client/g) ?? []).length === 2 && /id: 'late', label: 'Cancelled on the day'/.test(src));

  if (failed > 0) { console.log(`${failed} FAILED`); process.exit(1); }
  console.log('all ok');
}
void main();
