// The finance screens show a tutor's figures to the cent where the database gives them (PM line 128 F2, switched off), and read as before where every
// amount is whole.
//   npx --no-install tsx scripts/dev/admin-cents-test.ts
import { fetchCodeFeeTotals, fetchWalletSessions, ourIncomeRand, parseTotals, rand0, randExact, refundResultSentence, refundSessionLine, refundToWallet, returnCodeFee, canReturnFee } from '../../admin/src/lib/walletAdmin';
import { excuseResultSentence, fetchLateCancellations, lateMoneyLine } from '../../admin/src/lib/lateCancel';
import * as lateCancel from '../../admin/src/lib/lateCancel';

let failures = 0;
const check = (name: string, ok: boolean, detail = '') => {
  if (!ok) failures += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${detail ? ` - ${detail}` : ''}`);
};
const fake = (rpc: (fn: string) => unknown) => ({
  rpc: async (fn: string) => ({ data: rpc(fn), error: null }),
  from: () => { const q: Record<string, unknown> = {}; for (const k of ['select', 'in', 'eq', 'order', 'limit']) q[k] = () => q; (q as { then: unknown }).then = (res: (v: unknown) => void) => res({ data: [], error: null }); return q; },
}) as never;

let same = true;
for (let n = -2000; n <= 2000; n += 1) if (randExact(n) !== rand0(n)) same = false;
check('M1 a whole amount reads as it always did', same && rand0(187.5) === 'R188');
check('M2 cents are shown with both places, floating sums rounded to the cent', randExact(57.6) === 'R57.60' && randExact(453.59999999999997) === 'R453.60' && randExact(-113.4) === '-R113.40');

const totals = parseTotals({ wallets: 2, available_rand: 700, held_rand: 0, total_rand: 700, booked_sessions: 2, booked_tutor_share_rand: 453.6, held_for_others_rand: '1154.2', tutor_carry_rand: 0.6 });
check('T1 owed for booked sessions and held for others keep their cents', totals.bookedTutorShareRand === 453.6 && totals.heldForOthersRand === 1154.2 && totals.tutorCarryRand === 0.6 && totals.inWalletsRand === 700);
const fees = await fetchCodeFeeTotals(fake(() => ({ held_rand: 26, held_lessons: 1, taken_rand: 78.4, taken_lessons: 2, returned_rand: '12.6' })));
check('T2 the fee totals keep their cents', !!fees && fees.state === 'ok' && fees.totals.takenRand === 78.4 && fees.totals.returnedRand === 12.6 && fees.totals.heldRand === 26);

const sessions = await fetchWalletSessions(fake((fn) => (fn === 'admin_wallet_sessions' ? [
  { session_id: 'a', scheduled_start: '2026-12-10T08:00:00Z', status: 'completed', price_rand: 280, refunded_rand: 140, tutor_id: 't', tutor_share_rand: 226.8, tutor_credited: true, tutor_reduced_rand: 113.4, code_discount_rand: 0, tutor_fee_rand: 0, tutor_fee_returned_rand: 0 },
  { session_id: 'b', scheduled_start: '2026-12-11T08:00:00Z', status: 'completed', price_rand: 0, refunded_rand: 0, tutor_id: 't', tutor_share_rand: 0, tutor_credited: false, tutor_reduced_rand: 0, code_discount_rand: 280, tutor_fee_rand: 53.2, tutor_fee_returned_rand: 0 },
] : [])), 'p');
check('S1 a lesson line shows the exact share and what was taken back', refundSessionLine(sessions[0]).includes('tutor was credited R226.80, R113.40 taken back'), refundSessionLine(sessions[0]));
check('S2 our fee and income to the cent; the fee can be returned', ourIncomeRand(sessions[1]) === 53.2 && refundSessionLine(sessions[1]).includes('our fee from the tutor R53.20') && refundSessionLine(sessions[1]).includes('our income R53.20') && canReturnFee(sessions[1]), refundSessionLine(sessions[1]));
check('S3 our income on a part-refunded lesson is exact (280 - 140 - (226.80 - 113.40) = 26.60)', ourIncomeRand(sessions[0]) === 26.6, String(ourIncomeRand(sessions[0])));

const refund = await refundToWallet(fake(() => ({ already: false, refunded_rand: 140, refunded_total_rand: 280, price_rand: 280, tutor_credited: true, tutor_reduced_rand: 113.4, tutor_shortfall_rand: 0, tutor_fee_returned_rand: 12.6 })), 's', 140, 'zz reason', true, 'k');
check('R1 the answer after a refund says the exact figures', refundResultSentence(refund, 'Thandi').includes('R113.40 was taken from Thandi') && refundResultSentence(refund, 'Thandi').includes('R12.60 of our fee'), refundResultSentence(refund, 'Thandi'));
check('R2 returning a fee gives the exact figure', (await returnCodeFee(fake(() => ({ already: false, returned_rand: 53.2 })), 's', 'zz reason', 'k')).returnedRand === 53.2);

const late = await fetchLateCancellations(fake(() => [{ session_id: 's', lesson_start: '2026-12-12T08:00:00Z', cancelled_at: '2026-12-12T06:00:00Z', how: 'family', paid_by: 'credit', subject: 'Maths', payer_id: 'p', tutor_id: 't', price_rand: 280, tutor_share_rand: 226.8, pay_due_at: '2026-12-14T09:00:00Z', tutor_paid_at: '2026-12-14T10:00:00Z', excused_at: null, tutor_reduced_rand: 0, tutor_shortfall_rand: 0 }]));
const row = late.state === 'ok' ? late.rows[0] : null;
check('L1 a lesson cancelled on the day shows the exact share', !!row && row.tutorShareRand === 226.8 && lateMoneyLine(row).includes('R226.80'), row ? lateMoneyLine(row) : JSON.stringify(late));
check('L2 the module is the one the screens use', typeof lateCancel.fetchLateCancellations === 'function' && typeof excuseResultSentence === 'function');

console.log(failures ? `\n${failures} FAILED` : '\nall checks passed');
process.exit(failures ? 1 : 0);
