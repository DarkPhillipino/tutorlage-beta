// No refund for a family cancelling on the day of the lesson (CEO, 28 Nov 2026): the pure rules, the words and the wiring of the screens.
// The money itself is proved by supabase/tests/same_day_cancel.sql (rolled back on dev). Run: npx tsx scripts/dev/same-day-cancel-test.ts
import { readFileSync } from 'node:fs';
import { CANCEL_RULE_SENTENCE, EARLIER_CANCEL_SENTENCE, SAME_DAY_COPY, SAME_DAY_TERMS_VERSION, cancelSentence, cancelledWords, coveredByRule, fetchNotRefunded, isLateRefusal, offersCancelRule, parseCancelTerms, saDay } from '../../src/lib/cancelRule';
import { CONFIRM_COPY } from '../../src/lib/pageConfirm';
import { comingLine, fetchComing, ledgerLineText, type WalletClient } from '../../src/lib/wallet';
import { CLOSE_COPY } from '../../src/lib/closeAccount';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');

const mig = read('supabase/migrations/20261128200000_same_day_cancel.sql');
const terms = read('src/content/legal/terms.md');
const page = read('src/pages/LegalPage.tsx');

check('the app, the database setting and the published version agree on the first Terms version that carries the rule',
  mig.includes(`'"${SAME_DAY_TERMS_VERSION}"'::jsonb`) && /LEGAL_VERSION = '([^']+)'/.exec(page)![1] >= SAME_DAY_TERMS_VERSION, SAME_DAY_TERMS_VERSION);
check('the rule sentence on every screen is the Terms\' own words, and the page confirm step uses it', terms.includes(CANCEL_RULE_SENTENCE) && CONFIRM_COPY.cancelSelf === CANCEL_RULE_SENTENCE);

check('the waiting Terms carry the rule: this version or a later one', offersCancelRule([{ document: 'terms', version: '2026-11-29' }]) && offersCancelRule([{ document: 'terms', version: '2026-12-01' }]));
check('and not for the earlier version, the Privacy Policy alone, nothing waiting or an odd answer', !offersCancelRule([{ document: 'terms', version: '2026-11-28' }]) && !offersCancelRule([{ document: 'privacy', version: '2026-11-29' }]) && !offersCancelRule([]) && !offersCancelRule(null) && !offersCancelRule({}));

check('the South African day turns at 22:00 UTC', saDay(Date.parse('2026-11-28T21:59:00Z')) === '2026-11-28' && saDay(Date.parse('2026-11-28T22:00:00Z')) === '2026-11-29');

const row = [{ session_id: 's1', rule_applies: true, no_refund_now: true, price_rand: 200 }];
check('what cancelling returns is read for the asked session only', JSON.stringify(parseCancelTerms(row, 's1')) === '{"ruleApplies":true,"noRefundNow":true,"priceRand":200}' && parseCancelTerms(row, 's2') === null && parseCancelTerms([], 's1') === null && parseCancelTerms(null, 's1') === null);
check('anything but a true is not "no refund"', parseCancelTerms([{ session_id: 's1', rule_applies: 'true', no_refund_now: 1, price_rand: '200' }], 's1')!.noRefundNow === false);
check('the no-refund question names the amount, says why, and says how to send proof', /R200 is not returned/.test(SAME_DAY_COPY.lateQuestion(200)) && /day of the lesson/.test(SAME_DAY_COPY.lateQuestion(200)) && /support@tutorlage\.com with the proof/.test(SAME_DAY_COPY.lateQuestion(200)) && /the price is not returned/.test(SAME_DAY_COPY.lateQuestion(0)) && SAME_DAY_COPY.lateYes === 'Cancel without a refund');
check('the database\'s unconfirmed-late refusal is recognised, other errors are not', isLateRefusal({ details: 'late_no_refund', code: '55000' }) && !isLateRefusal({ details: 'wallet_too_low' }) && !isLateRefusal(new Error('x')) && !isLateRefusal(null));
check('the database refuses a late family cancel until it is confirmed', /if not coalesce\(p_no_refund_ok, false\) then[\s\S]{0,400}detail = 'late_no_refund'/.test(mig));

const queries = read('src/lib/queries.ts');
const lateCtl = read('src/components/LateCancel.tsx');
check('the app sends the confirmation only when the family confirmed the no-refund question', /\.\.\.\(noRefundOk \? \{ p_no_refund_ok: true \} : \{\}\)/.test(queries) && /if \(noRefund\) await cancelSession\(sessionId, undefined, true\);\s+else await cancelSession\(sessionId\);/.test(lateCtl) && (queries + read('src/components/UpcomingSessionsPanel.tsx') + read('src/components/RequestWatchCard.tsx')).match(/cancelSession\([^)]*true/g) === null);
check('both places a family cancels a booked lesson ask first; the tutor\'s button does not', /useLateCancel\(sessionId, kind === 'session' && !byTutor\)/.test(read('src/components/UpcomingSessionsPanel.tsx')) && /useLateCancel\(sessionId, true\)/.test(read('src/components/RequestWatchCard.tsx')) && /<CancelSessionControl byTutor /.test(read('src/components/TutorSessionsPanel.tsx')));

const box = read('src/components/CancelRuleBox.tsx');
const prices = read('src/components/PricesPage.tsx');
const tutorPage = read('src/components/TutorBookingPage.tsx');
const monthly = read('src/components/MonthlyPlanBooking.tsx');
check('no booking screen asks for the Terms or tells of a change: the bell does that', [box, prices, tutorPage, monthly, read('src/components/ConfirmBooking.tsx')].every((s) => !/acceptCurrentPolicies|accept the new Terms|rule has changed|type="checkbox"[^>]*cancelRule/.test(s)) && !/cancelRule\.accept\(/.test(prices + tutorPage + monthly));
check('an account without those Terms is shown the earlier words, a covered one the rule', cancelSentence(true) === EARLIER_CANCEL_SENTENCE && cancelSentence(false) === CANCEL_RULE_SENTENCE && coveredByRule([{ version: '2026-11-29b' }]) && !coveredByRule([{ version: '2026-11-16' }]) && !coveredByRule([]) && !coveredByRule(null));
check('all four booking screens use the words that apply to the account', /<CancelRuleBox rule=\{cancelRule\}/.test(prices) && /<CancelRuleBox rule=\{cancelRule\}/.test(tutorPage) && /cancelSelf=\{cancelRule\.sentence\}/.test(tutorPage) && /\{cancelRule\.sentence\} \{CONFIRM_COPY\.cancelTutor\}/.test(monthly));

// the tutor's screens
const fake = (late: { data: unknown; error: unknown }) => ({
  rpc: async () => late,
  from: () => { const q = { select: () => q, eq: () => q, then: (ok: (v: unknown) => void) => ok({ data: [{ tutor_payout_amount: 140 }], error: null }) }; return q; },
}) as unknown as WalletClient;

async function main() {
  const withLate = await fetchComing(fake({ data: { rand: 126, lessons: 1 }, error: null }), 't');
  check('coming money names the lessons cancelled on the day separately', comingLine(withLate) === 'Coming: R140 from 1 session waiting to be completed, and R126 from 1 lesson cancelled on the day', comingLine(withLate));
  const without = await fetchComing(fake({ data: null, error: { message: 'function does not exist' } }), 't');
  check('on a database without the rule the line is as before', comingLine(without) === 'Coming: R140 from 1 session waiting to be completed');
  check('the credit history names the three new movements', ledgerLineText({ kind: 'session_credit', note: 'Lesson cancelled on the day' }, 'Maths', true) === 'Earned from a Maths lesson cancelled on the day'
    && ledgerLineText({ kind: 'refund', note: 'Serious event: lesson refunded' }, null, false) === 'Refund: a serious event'
    && ledgerLineText({ kind: 'refund_reversal', note: 'A lesson cancelled on the day was refunded' }, null, true) === 'Taken back: a cancelled lesson was refunded to the family');
  check('closing an account warns when a lesson is today, and not for a tutor', /may not be refunded/.test(CLOSE_COPY.sessions(1, 'parent', true)) && /refunded in full\.$/.test(CLOSE_COPY.sessions(1, 'parent', false)) && /Each learner is refunded in full/.test(CLOSE_COPY.sessions(1, 'tutor', true)));

  // the family's Cancelled list (PM line 125)
  check('the list says which lesson was not refunded', cancelledWords('cancelled_by_student', true) === 'cancelled on the day · not refunded' && cancelledWords('cancelled_by_student', false) === 'cancelled' && cancelledWords('cancelled_by_tutor', true) === 'cancelled by the tutor');
  const known = await fetchNotRefunded({ rpc: async () => ({ data: [{ session_id: 'a' }, { x: 1 }], error: null }) }, ['a', 'b']);
  const none = await fetchNotRefunded({ rpc: async () => ({ data: null, error: { code: 'PGRST202' } }) }, ['a']);
  const offline = await fetchNotRefunded({ rpc: async () => { throw new Error('offline'); } }, ['a']);
  check('an older database or no connection: the list reads as before', known.size === 1 && known.has('a') && none.size === 0 && offline.size === 0 && (await fetchNotRefunded({ rpc: async () => { throw new Error('not asked'); } }, [])).size === 0);

  if (failed > 0) {
    console.log(`${failed} FAILED`);
    process.exit(1);
  }
  console.log('all ok');
}
void main();
