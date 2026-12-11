// Lesson receipts (PM line 128 F5), switched off: the app's side. Who may see what and every figure are proved by supabase/tests/lesson_receipts.sql.
// Run: npx tsx scripts/dev/lesson-receipts-test.ts
import { readFileSync } from 'node:fs';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { RECEIPT_COPY, fetchReceipt, fetchReceiptDetails, fetchReceiptLines, forTutor, parseLines, parseReceipt, receiptRows, saveReceiptDetails } from '../../src/lib/lessonReceipts';
import { ReceiptDetailsView } from '../../src/components/ReceiptDetailsView';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');

const raw = {
  session_id: 's', number: 'TL-0A1B2C3D4E', booked_at: '2026-12-01T08:00:00+00:00', lesson_start: '2026-12-04T08:00:00+00:00', hours: 1, subject: 'Mathematics', status: 'booked', tutor_name: 'Odette Zulu',
  price: 280, our_discount: 0, tutor_discount: 0, paid: 280, paid_with: 'credit', refunded_to_credit: 0, refunded_to_card: 0, card_refund_waiting: false, fee: 53.2, fee_given_up: false, fee_returned_to_tutor: 0,
};
const rows = (over: Record<string, unknown> = {}) => receiptRows(parseReceipt({ ...raw, ...over })!);
const text = (over: Record<string, unknown> = {}) => rows(over).map(([k, v]) => `${k}: ${v}`).join(' | ');

async function main() {
  check('a plain receipt: who taught, who collected, the price, what was paid and our fee to the cent',
    /^Receipt number: TL-0A1B2C3D4E | Booked: [^|]*1 Dec[^|]* | Lesson: Mathematics, [^|]*4 Dec[^|]*10:00, 1h | Taught by: Odette Zulu | Collected by: Tutorlage | Lesson price: R280 | Paid (from credit): R280 | Our fee, part of the lesson price: R53.20$/.test(text()), text());
  const cut = text({ our_discount: 42, tutor_discount: 14, paid: 224, paid_with: 'card' });
  check('each discount is its own line, and how it was paid', /Discount from Tutorlage: -R42 \| Discount from your tutor: -R14 \| Paid \(by card\): R224/.test(cut), cut);
  check('the tutor reads "Your discount" on their own receipt', forTutor(rows({ tutor_discount: 14 })).some(([k]) => k === 'Your discount') && !forTutor(rows({ tutor_discount: 14 })).some(([k]) => k === 'Discount from your tutor'));
  const nothing = text({ tutor_discount: 280, paid: 0 });
  check('nothing paid reads R0, never another word', / Paid: R0 \| Our fee/.test(nothing) && !/free/i.test(nothing), nothing);
  const back = text({ status: 'cancelled', refunded_to_credit: 280, fee: 0, fee_given_up: true });
  check('cancelled and refunded: no fee kept, the money back shown', /1h \(cancelled\)/.test(back) && /Our fee, part of the lesson price: None: cancelled and refunded/.test(back) && /Refunded to lesson credit: R280/.test(back), back);
  check('a card refund says whether it is complete', /Refund to the card, not yet complete: R280/.test(text({ refunded_to_card: 280, card_refund_waiting: true })) && /Refunded to the card: R280/.test(text({ refunded_to_card: 280 })));
  check('what went back to the tutor of our fee is shown', /Of our fee, given back to the tutor: R2\.66/.test(text({ fee_returned_to_tutor: 2.66 })));
  const everything = [text(), cut, nothing, back, RECEIPT_COPY.detailsHelp, RECEIPT_COPY.title, RECEIPT_COPY.line({ sessionId: 's', tutorName: 'O', fee: 53, feeGivenUp: false }), RECEIPT_COPY.line({ sessionId: 's', tutorName: 'O', fee: 0, feeGivenUp: true })].join(' ');
  check('nowhere: "free", a VAT number or wording, "tax invoice"', !/\bfree\b|\bVAT\b|invoice/i.test(everything), everything);
  check('the line on a lesson, in the Economist\'s words', RECEIPT_COPY.line({ sessionId: 's', tutorName: 'Odette Zulu', fee: 53.2, feeGivenUp: false }) === 'Taught by Odette Zulu, collected by Tutorlage, our fee R53.20.'
    && RECEIPT_COPY.line({ sessionId: 's', tutorName: 'Odette Zulu', fee: 0, feeGivenUp: true }) === 'Taught by Odette Zulu, collected by Tutorlage. Cancelled and refunded: we kept no fee.');
  check('odd answers show nothing', parseReceipt(null) === null && parseReceipt({}) === null && parseLines(null).length === 0 && parseLines([{ session_id: 's' }]).length === 0);

  const calls: unknown[] = [];
  const db = (data: unknown, error: unknown = null) => ({ rpc: async (fn: string, args?: unknown) => { calls.push([fn, args]); return { data, error }; } }) as unknown as Parameters<typeof fetchReceiptDetails>[0];
  check('closed or an older database: nothing asked, no lines', (await fetchReceiptDetails(db({ open: false }))) === null && (await fetchReceiptDetails(db(null, { code: 'PGRST202' }))) === null
    && (await fetchReceiptLines(db(null, { code: 'PGRST202' }), ['a'])).size === 0 && (await fetchReceiptLines(db([]), [])).size === 0);
  const lines = await fetchReceiptLines(db([{ session_id: 'a', tutor_name: 'O', fee_rand: '53.2', fee_given_up: false }]), ['a', 'b']);
  check('lines come back by lesson', lines.get('a')?.fee === 53.2 && lines.size === 1);
  const broken = { rpc: async () => { throw new Error('offline'); } } as unknown as Parameters<typeof fetchReceiptDetails>[0];
  check('a failing read of the lines never breaks the lesson list', (await fetchReceiptLines(broken, ['a'])).size === 0);
  calls.length = 0;
  await saveReceiptDetails(db({ open: true, name: 'O Z', address: '1 Road, Town 0001' }), 'O Z', '1 Road, Town 0001');
  await fetchReceipt(db(null), 'a');
  check('saving and opening call the database', JSON.stringify(calls) === '[["set_my_receipt_details",{"p_name":"O Z","p_address":"1 Road, Town 0001"}],["lesson_receipt",{"p_session":"a"}]]', JSON.stringify(calls));
  let refused = '';
  try { await saveReceiptDetails(db(null, { message: 'Give your name and surname (up to 120 characters)' }), '', ''); } catch (e) { refused = (e as { message: string }).message; }
  check('a refusal is passed on in the database\'s words', refused === 'Give your name and surname (up to 120 characters)');

  const form = (saved: { name: string; address: string; accountName: string }, name: string, address: string) => renderToStaticMarkup(React.createElement(ReceiptDetailsView, { saved, name, address, busy: false, note: null, onName: () => undefined, onAddress: () => undefined, onSave: () => undefined }));
  const empty = form({ name: '', address: '', accountName: 'Odette Zulu' }, 'Odette Zulu', '');
  check('the form says families never see the address, and cannot save without one', /Families never see your address\./.test(empty) && /Not saved yet\./.test(empty) && /<button type="submit" disabled=""/.test(empty) && /autoComplete="street-address"|autocomplete="street-address"/i.test(empty), empty);
  const full = form({ name: 'O Zulu', address: '1 Sample Road, Town 0001', accountName: 'x' }, 'O Zulu', '2 Other Road, Town 0001');
  check('a change can be saved', !/<button type="submit" disabled=""/.test(full) && !/Not saved yet/.test(full));

  const migration = read('supabase/migrations/20261215100000_lesson_receipts.sql');
  check('the switch starts off; the screens hold it; the reads may be retried', /'lesson_receipts_enabled', 'false'/.test(migration) && /price=\{<PriceSliderCard /.test(read('src/components/TeachingPage.tsx'))
    && /<ReceiptDetailsCard \/>/.test(read('src/components/TeachingPage.tsx'))
    && ['my_receipt_details', 'my_lesson_receipt_lines', 'lesson_receipt'].every((f) => read('src/lib/readTimeout.ts').includes(`'${f}'`)));
  // The wallet page is a payment screen for families; since 11 Dec 2026 (Teaching page specification, section 16.2) a tutor's receipt details sit on its tutor side, the Earnings page,
  // and only there: the family side of the page shows nothing about receipts or an address.
  const wallet = read('src/components/WalletPage.tsx');
  const walletWithoutTutorSide = wallet.replace(/\{isTutor && !isViewOnlyLearner && \([\s\S]*?<ReceiptDetailsCard \/>[\s\S]*?\)\}/, '');
  check('nothing about receipts or the address is on a confirm or payment screen', ['BookingModal', 'BookingCheckoutSummary', 'PublicTutorPage', 'ConfirmBooking', 'PlanBooking'].every((name) => {
    try { return !/LessonReceipt|ReceiptDetails|lessonReceipts/.test(read(`src/components/${name}.tsx`)); } catch { return true; }
  }) && walletWithoutTutorSide !== wallet && !/<LessonReceipt|<ReceiptDetails/.test(walletWithoutTutorSide) && !/\baddress\b/i.test(migration.slice(migration.indexOf('function public.lesson_receipt_data'), migration.indexOf('function public.close_account_receipts')).replace(/--[^\n]*/g, '')));
  const users = ['TeachingPage.tsx', 'UpcomingSessionsPanel.tsx', 'TutorSessionsPanel.tsx', 'WalletPage.tsx'];
  const { readdirSync } = await import('node:fs');
  const importers = readdirSync('src/components').filter((f) => f.endsWith('.tsx') && /from '\.\/(LessonReceipts|ReceiptDetailsCard)'/.test(read(`src/components/${f}`)));
  check('only the Teaching page, the tutor\'s Earnings page and the two lesson lists use it', importers.sort().join(',') === users.sort().join(','), importers.join(','));
  console.log(failed ? `${failed} FAIL` : 'lesson receipts: all ok');
  process.exit(failed ? 1 : 0);
}
void main();
