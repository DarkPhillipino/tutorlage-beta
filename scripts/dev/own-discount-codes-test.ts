// Checks on a TUTOR'S OWN DISCOUNT CODES (PM lines 123 and 124, 30 Nov 2026). Run: npx tsx scripts/dev/own-discount-codes-test.ts
// With a fake database client and by reading the source: the tutor's card shows nothing while the feature is off; the database's refusals reach the tutor in its
// own sentences; every refusal of a family's code has a plain sentence; the price shown to a family knows the tutor (and falls back to the older question); a
// plan prices only the lessons the code covers, up to its last day; the sign-up box says where a tutor's code goes; the migration ships switched off and
// changes no commission rate. The database rules themselves are proven by supabase/tests/tutor_discount_codes.sql (rolled back).
import { readFileSync } from 'node:fs';
import {
  OWN_CODES_COPY, acceptTermsForCodes, changeOwnCode, createOwnCode, fetchCodePreview, fetchOwnCodes, joinMessage, joinTutorCode, ownCodeLink, ownCodeShareText, parseOwnCodes, recallTutorCode, rememberTutorCodeFromUrl, type TutorCodesClient,
} from '../../src/lib/tutorCodes';
import { checkPromoCode, fetchPromoQuote, lateDiscountLine, promoCheckMessage, promoQuoteLine, quoteForStart, type PromoClient } from '../../src/lib/promoCode';
import { coveredCount, planPromoLine, pricedLessons, totalFor } from '../../src/lib/monthlyPlan';
import { ledgerLineText } from '../../src/lib/wallet';
import { notificationTarget } from '../../src/lib/notificationTarget';
import { closingLine, parseTutorCode } from '../../src/lib/tutorCode';
import { parseBookingPage } from '../../src/lib/tutorBooking';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');
type Answer = { data: unknown; error: { code?: string; message?: string } | null };
function fake(answer: (fn: string, args?: Record<string, unknown>) => Answer) {
  const calls: { fn: string; args?: Record<string, unknown> }[] = [];
  const db = { rpc: async (fn: string, args?: Record<string, unknown>) => { calls.push({ fn, args }); return answer(fn, args); } };
  return { calls, db: db as unknown as TutorCodesClient & PromoClient };
}
const ok = (data: unknown): Answer => ({ data, error: null });

const MINE = {
  is_tutor: true, open: true, can_make: true, percents: [5, 10, 15, 20], max_lessons: 3, join_days: 90, use_days: 90, max_open: 3, price_rand: 280, share_rand: 207,
  preview: [{ percent: 15, family_pays: 238, discount_rand: 42, you_receive: 165 }],
  codes: [{ id: 'c1', code: 'NOMSA15', percent: 15, lessons: 2, join_until: '2027-02-28T10:00:00+00:00', state: 'open', families: 2, lessons_used: 3, discount_rand: 126 }],
};

async function main(): Promise<void> {
  // ---- the tutor ------------------------------------------------------------------------------------------------------------------------------------
  check('off, not a tutor, or nothing back: the card shows nothing', parseOwnCodes({ ...MINE, open: false }) === null && parseOwnCodes({ is_tutor: false, open: true }) === null && parseOwnCodes(null) === null);
  const mine = parseOwnCodes(MINE)!;
  check('the numbers are the database\'s', mine.shareRand === 207 && mine.preview[0].youReceive === 165 && mine.codes[0].lessonsUsed === 3 && mine.percents.join() === '5,10,15,20');
  check('"you receive" is said before saving, beside what a full-price lesson pays', OWN_CODES_COPY.sum(mine.preview[0], 280, 207) === 'For a R280 lesson the family pays R238 and you receive R165 (R207 without a code).');
  check('how often a code was used', OWN_CODES_COPY.use(mine.codes[0]) === '2 families joined · 3 lessons used · cost you R126');
  check('an old database: nothing', (await fetchOwnCodes(fake(() => ({ data: null, error: { code: 'PGRST202' } })).db)) === null);
  const made = fake(() => ok(MINE));
  await createOwnCode(made.db, '  nomsa15 ', 15, 2);
  await changeOwnCode(made.db, 'c1', 'off');
  check('the calls are the database\'s own', made.calls[0].fn === 'create_discount_code' && made.calls[0].args?.p_code === 'nomsa15' && made.calls[0].args?.p_percent === 15 && made.calls[0].args?.p_lessons === 2
    && made.calls[1].fn === 'change_discount_code' && made.calls[1].args?.p_action === 'off');
  const taken = await createOwnCode(fake(() => ({ data: null, error: { code: '23505', message: 'That code is taken. Choose another.' } })).db, 'ODI', 15, 1);
  const broke = await createOwnCode(fake(() => ({ data: null, error: { code: 'XX000', message: 'internal detail' } })).db, 'ODI', 15, 1);
  check('a refusal is said in the database\'s sentence; anything else in a plain one', 'problem' in taken && taken.problem === 'That code is taken. Choose another.' && 'problem' in broke && broke.problem === OWN_CODES_COPY.failed);
  check('the link to share carries the page and the code', ownCodeLink('NOMSA', 'NOMSA15') === 'https://tutorlage.com/t/NOMSA?discount=NOMSA15'
    && /15% off your first 2 lessons with me on Tutorlage with the code NOMSA15: https/.test(ownCodeShareText(mine.codes[0], ownCodeLink('NOMSA', 'NOMSA15'))));

  const kept = new Map<string, string>();
  const store = { getItem: (k: string) => kept.get(k) ?? null, setItem: (k: string, v: string) => { kept.set(k, v); } };
  rememberTutorCodeFromUrl({ pathname: '/t/nomsa', search: '?discount=nomsa15' }, 1000, store);
  check('the word from a shared link is kept for that tutor\'s page only, 30 days', recallTutorCode('NOMSA', 2000, store) === 'NOMSA15' && recallTutorCode('ODI', 2000, store) === null && recallTutorCode('NOMSA', 1000 + 31 * 86_400_000, store) === null);
  rememberTutorCodeFromUrl({ pathname: '/auth/callback', search: '?code=abc123' }, 3000, store);
  rememberTutorCodeFromUrl({ pathname: '/t/nomsa', search: '?discount=<x>' }, 3000, store);
  check('nothing else is kept; a blocked store breaks nothing', recallTutorCode('NOMSA', 4000, store) === 'NOMSA15'
    && recallTutorCode('NOMSA', 1, { getItem: () => { throw new Error('blocked'); }, setItem: () => undefined }) === null);

  // ---- the family -----------------------------------------------------------------------------------------------------------------------------------
  const asked = fake(() => ok({ joined: true, already: false, percent: 15, lessons: 2, left: 2, until: '2027-02-28T10:00:00+00:00', first_name: 'Nomsa' }));
  const joined = await joinTutorCode(asked.db, ' nomsa15 ', 't-1');
  check('a code is joined for the tutor whose page it is typed on', asked.calls[0].fn === 'join_tutor_code' && asked.calls[0].args?.p_code === 'nomsa15' && asked.calls[0].args?.p_tutor === 't-1');
  check('accepted: how many lessons, with whom, until when', joinMessage(joined, 'Nomsa').tone === 'good' && /^Code accepted: 15% off 2 lessons with Nomsa, for lessons up to .+2027\.$/.test(joinMessage(joined, 'Nomsa').text), joinMessage(joined, 'Nomsa').text);
  const used = await joinTutorCode(fake(() => ok({ joined: true, already: true, percent: 15, lessons: 2, left: 0, until: '2027-02-28T10:00:00+00:00' })).db, 'x15', 't-1');
  check('used up: said, not offered again', joinMessage(used, 'Nomsa').text === 'You have already used your discount with Nomsa.');
  const reasons = ['invalid', 'other_tutor', 'closed', 'not_new', 'has_discount', 'not_eligible', 'self', 'limited'];
  const said = await Promise.all(reasons.map(async (reason) => joinMessage(await joinTutorCode(fake(() => ok({ joined: false, reason })).db, 'abc', 't'), 'Nomsa').text));
  check('every refusal has its own sentence', new Set(said).size === reasons.length && said.every((t) => t.length > 10 && !/\bfree\b/i.test(t)), said.join(' / '));
  check('no answer is never a success', (await joinTutorCode({ rpc: async () => { throw new Error('offline'); } }, 'abc', 't')).joined === false);
  check('the booking page knows when to offer the box', parseBookingPage({ code: 'N', first_name: 'N', level_id: '2C', level_name: 'x', price: 280, currency: 'ZAR', subjects: [], tutor_id: 't', own_codes: true })?.ownCodes === true
    && parseBookingPage({ code: 'N', first_name: 'N', level_id: '2C', level_name: 'x', price: 280, currency: 'ZAR', subjects: [], tutor_id: 't' })?.ownCodes === false);

  // ---- the price shown ------------------------------------------------------------------------------------------------------------------------------
  const quoteRow = { applies: true, source: 'tutor', percent: 15, list_rand: 280, discount_rand: 42, pay_rand: 238, lesson_number: 1, lessons: 2, until: '2026-12-20T00:00:00+02:00' };
  const q1 = fake(() => ok(quoteRow));
  const quote = await fetchPromoQuote(q1.db, 280, 't-1');
  check('with a tutor, the tutor is asked about', q1.calls[0].fn === 'my_lesson_discount' && q1.calls[0].args?.p_tutor === 't-1' && quote?.tutorCode === true && quote?.until === quoteRow.until);
  check('the line says it is with this tutor', !!quote && promoQuoteLine(quote) === '15% off with this tutor: R238 (lesson 1 of 2)');
  check('a lesson after the discount\'s last day is full price on screen, as the database holds it', quoteForStart(quote, '2026-12-19T10:00:00+02:00') === quote && quoteForStart(quote, '2026-12-21T10:00:00+02:00') === null
    && quoteForStart(quote, null) === quote && quoteForStart(null, '2026-12-21T10:00:00+02:00') === null && /^Your discount is for lessons up to .+: this one is after that, so it is full price\.$/.test(lateDiscountLine(quote!)));
  const ended = await joinTutorCode(fake(() => ok({ joined: true, already: true, percent: 15, lessons: 2, left: 0, until: '2020-01-01T00:00:00+02:00' })).db, 'x15', 't-1');
  check('a discount that ran out of days is said to have ended', joinMessage(ended, 'Nomsa').text === 'Your discount with Nomsa has ended.');
  const old = fake((fn) => (fn === 'my_lesson_discount' ? { data: null, error: { code: 'PGRST202' } } : ok({ ...quoteRow, source: undefined, until: undefined })));
  const older = await fetchPromoQuote(old.db, 280, 't-1');
  check('an older database is asked the older question', old.calls.map((c) => c.fn).join() === 'my_lesson_discount,my_promo_quote' && older?.payRand === 238 && !older?.tutorCode);
  const noTutor = fake(() => ok({ applies: false }));
  await fetchPromoQuote(noTutor.db, 280);
  check('with no tutor, only the older question', noTutor.calls.length === 1 && noTutor.calls[0].fn === 'my_promo_quote');

  const lessons = pricedLessons([{ date: '2026-12-22', time: '10:00' }, { date: '2026-12-08', time: '10:00' }, { date: '2026-12-15', time: '10:00' }], 280, { ...quote!, lessons: 3 });
  check('a plan prices only the lessons the code covers, up to its last day, earliest first', lessons.map((l) => `${l.date}:${l.price}`).join() === '2026-12-08:238,2026-12-15:238,2026-12-22:280' && coveredCount(lessons, 280) === 2, JSON.stringify(lessons));
  check('and says how many', planPromoLine(quote!, coveredCount(lessons, 280)) === '15% off with this tutor on your first 2 lessons: R238 each' && planPromoLine(quote!, 0) === null);
  check('before the times are chosen the covered lessons are counted from the code', totalFor(4, 280, quote!) === 2 * 238 + 2 * 280);

  // ---- the sign-up box ------------------------------------------------------------------------------------------------------------------------------
  const typed = await checkPromoCode(fake(() => ok({ valid: false, tutor_code: true })).db, 'nomsa15');
  check('a tutor\'s code typed at sign-up is sent to the tutor\'s page, and never blocks', typed.state === 'tutorCode' && /enter it on the tutor's page when you book\. You can still create your account\./.test(promoCheckMessage(typed)?.text ?? ''));

  const pageWord = await checkPromoCode(fake(() => ok({ valid: false, tutor_page: true })).db, 'odi');
  check('a closed tutor word at sign-up is answered plainly and never blocks', pageWord.state === 'tutorPage' && /No discount comes with it now; you can book the tutor from their page\. You can still create your account\./.test(promoCheckMessage(pageWord)?.text ?? ''));
  const closed = parseTutorCode({ has_code: true, code: 'ODI', active: true, open: false, closes_at: '2026-12-04T22:00:00+00:00', percent: 15, lessons: 3 })!;
  check('the tutor\'s code card knows the code has closed, and when one will', closed.open === false && parseTutorCode({ has_code: true, code: 'ODI', percent: 15, lessons: 3 })!.open === true
    && closingLine({ closesAt: '2026-12-04T22:00:00+00:00' }) === 'It closes to new families after Fri 4 Dec.' && closingLine({ closesAt: null }) === null);
  const link = read('supabase/migrations/20261210110000_family_link_by_address.sql');
  const close = read('supabase/migrations/20261210120000_close_our_codes.sql');
  check('our codes close by an end date the moment the file is applied, never by pausing, and automatic ones stop', /set valid_until = now\(\)/.test(close) && !/active\s*=\s*false/.test(close) && /'tutor_personal_codes_auto', 'false'::jsonb/.test(close));
  check('the link by page address is the database\'s alone', /guard_family_link/.test(link) && /link_family_by_address\(p_profile, v_norm\)/.test(link));

  // ---- without a cap (migration 20261210150000) -------------------------------------------------------------------------------------------------------
  const wide = parseOwnCodes({ ...MINE, percents: [10, 25, 50, 100], max_percent: 100, max_lessons: 1000, balance_rand: 12 })!;
  check('the largest size and the tutor\'s balance come from the database; the capped database says neither', wide.maxPercent === 100 && wide.balanceRand === 12 && mine.maxPercent === 0 && mine.preview[0].youPay === 0);
  const asking = fake(() => ok({ percent: 90, family_pays: 28, discount_rand: 252, you_receive: 0, you_pay: 45 }));
  const ninety = (await fetchCodePreview(asking.db, 90))!;
  check('any size is priced by the database before saving', asking.calls[0].fn === 'tutor_code_preview' && asking.calls[0].args?.p_percent === 90 && ninety.youPay === 45
    && (await fetchCodePreview(fake(() => ({ data: null, error: { code: '22023' } })).db, 101)) === null);
  check('what the tutor owes is said in rand, with what happens without it', OWN_CODES_COPY.sum(ninety, 280, 207) === 'For a R280 lesson the family pays R28 and you receive nothing (R207 without a code), and you pay R45.'
    && OWN_CODES_COPY.youPay(45, 12) === 'When each such lesson is booked, R45 is taken from your earnings or money you have added. You have R12 now. Without enough, the booking does not go through. It is not returned if the family cancels on the day and is not refunded.');
  const accepting = fake((fn) => ok(fn === 'my_discount_codes' ? { ...MINE, terms_ok: true } : null));
  const accepted = await acceptTermsForCodes(accepting.db);
  check('the Terms come before a code: said by the database, recorded only on the tutor\'s tap; an older database asks nothing', parseOwnCodes({ ...MINE, terms_ok: false })!.termsOk === false && mine.termsOk === true
    && accepting.calls.map((c) => c.fn).join() === 'accept_current_policies,my_discount_codes' && 'codes' in accepted && accepted.codes?.termsOk === true
    && 'problem' in (await acceptTermsForCodes(fake(() => ({ data: null, error: { code: 'XX000' } })).db))
    && /data\.canMake && !data\.termsOk/.test(read('src/components/OwnDiscountCodes.tsx')) && /data\.canMake && data\.termsOk/.test(read('src/components/OwnDiscountCodes.tsx'))
    && /tutor_codes_terms_ok\(v_uid\)/.test(read('supabase/migrations/20261210160000_tutor_codes_need_terms.sql')));
  const zeroRow = { ...quoteRow, percent: 100, discount_rand: 280, pay_rand: 0, tutor_covered: false };
  const zero = await fetchPromoQuote(fake(() => ok(zeroRow)).db, 280, 't-1');
  check('nothing to pay is a price for a tutor\'s code only, said without the word free or R0', zero?.payRand === 0 && zero.tutorCovered === false && promoQuoteLine(zero) === '100% off with this tutor: nothing to pay (lesson 1 of 2)'
    && planPromoLine(zero, 2) === '100% off with this tutor on your first 2 lessons: nothing to pay' && (await fetchPromoQuote(fake(() => ok({ ...zeroRow, source: 'tutorlage' })).db, 280, 't-1')) === null
    && quote?.tutorCovered === undefined);
  check('the wallet history names our fee', [['hold', 'Held for our fee on a lesson you discounted'], ['release', 'Held for a discounted lesson that did not go ahead'], ['charge', 'Our fee for a lesson you discounted'], ['refund', 'Our fee returned: the discounted lesson was refunded']]
    .map(([kind, note]) => ledgerLineText({ kind: kind as 'hold', note }, null, true)).join(' | ') === 'Held: our fee on a lesson you discounted | Returned: the discounted lesson did not go ahead | Our fee for a lesson you discounted | Our fee returned: a discounted lesson was refunded'
    && ledgerLineText({ kind: 'hold', note: null }, 'Maths', false) === 'On hold for your Maths request');
  check('the short-of-money notice opens the wallet', notificationTarget('tutor_code_fee_short') === 'wallet');
  const wideSql = read('supabase/migrations/20261210150000_tutor_codes_no_cap.sql');
  check('the database file removes the cap by settings and secures the fee before a booking', /'100'::jsonb[^;]*'tutor_code_max_percent'/.test(wideSql) && /'1000'::jsonb[^;]*'tutor_code_max_lessons'/.test(wideSql) && /'fee-hold:' \|\| p_request/.test(wideSql) && /Nothing was booked and nothing was taken from your credit./.test(wideSql));
  check('screens: block a discount the tutor cannot cover; a tutor can add money; held fees are not called a payout', /tutorCovered === false/.test(read('src/components/TutorBookingPage.tsx')) && /tutorCovered === false/.test(read('src/components/PricesPage.tsx')) && /tutorCovered === false/.test(read('src/components/MonthlyPlanBooking.tsx'))
    && /forTutor/.test(read('src/components/TutorWalletPanel.tsx')) && /data-wallet-fee-held/.test(read('src/components/TutorWalletPanel.tsx')));

  // ---- the screens and the database file ------------------------------------------------------------------------------------------------------------
  check('the card is on the Teaching page', /<OwnDiscountCodes \/>/.test(read('src/components/TeachingPage.tsx')));
  check('every price screen that knows the tutor says so', /usePromoQuote\(walletAvailable, price, priceTick, page\?\.tutorId\)/.test(read('src/components/TutorBookingPage.tsx'))
    && /usePromoQuote\(a\.enabled, listRand, a\.refresh, a\.page\?\.tutorId\)/.test(read('src/components/MonthlyPlanBooking.tsx')) && /usePromoQuote\(walletMode && namedPrice === null, price, 0, bookAgain\?\.tutorId\)/.test(read('src/components/PricesPage.tsx')));
  check('the Teach list takes the tutor\'s own discount off what is earned', /my_request_discounts/.test(read('src/lib/queries.ts')) && /r\.ownDiscountRand/.test(read('src/components/AvailableRequestsQueue.tsx')));
  const sql = read('supabase/migrations/20261210100000_tutor_discount_codes.sql');
  check('the database file ships switched off', /\('tutor_codes_open', 'false'::jsonb/.test(sql));
  check('it changes no commission rate and touches no existing code row', !/set[^;\n]*commission_rate_pct\s*=/i.test(sql) && !/update public\.promo_codes/i.test(sql) && !/delete from public\.promo_codes/i.test(sql));
  check('the limits are settings with the ordered values', /'\[5, 10, 15, 20\]'::jsonb/.test(sql) && /\('tutor_code_max_percent', '20'/.test(sql) && /\('tutor_code_max_lessons', '3'/.test(sql) && /\('tutor_code_join_days', '90'/.test(sql) && /\('tutor_code_use_days', '90'/.test(sql));

  console.log(failed === 0 ? '\nAll own-discount-code checks passed.' : `\n${failed} check(s) failed.`);
  process.exit(failed === 0 ? 0 : 1);
}
void main();
