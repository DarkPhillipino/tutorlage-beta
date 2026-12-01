// A tutor's figures to the cent, the app's half (PM line 128 F2, switched off). The database's half is supabase/tests/commission_in_cents.sql.
//   npx --no-install tsx scripts/dev/tutor-cents-test.ts
import fs from 'node:fs';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { CENTS_COPY, fetchTutorCents, parseTutorCents } from '../../src/lib/tutorCents';
import { TutorCentsView } from '../../src/components/TutorCentsView';
import { comingLine, randExact, rand0 } from '../../src/lib/wallet';
import { OWN_CODES_COPY } from '../../src/lib/tutorCodes';
import { isTimedRead } from '../../src/lib/readTimeout';

let failures = 0;
const check = (name: string, ok: boolean, detail = '') => {
  if (!ok) failures += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${detail ? ` - ${detail}` : ''}`);
};
const read = (p: string) => fs.readFileSync(new URL(`../../${p}`, import.meta.url), 'utf8');

let same = true;
for (let n = -1500; n <= 1500; n += 1) if (randExact(n) !== rand0(n)) same = false;
check('M1 a whole amount reads as it always did (every rand from -1500 to 1500)', same);
check('M2 an amount with cents shows both cents; floating sums are rounded to the cent', randExact(57.6) === 'R57.60' && randExact(226.8 + 226.8) === 'R453.60' && randExact(-113.4) === '-R113.40' && randExact(0.05) === 'R0.05' && randExact(0.1 + 0.2) === 'R0.30');
check('M3 the coming line is unchanged for whole amounts and exact otherwise', comingLine({ rand: 454, sessions: 2 }) === 'Coming: R454 from 2 sessions waiting to be completed'
  && comingLine({ rand: 226.8 + 226.8, sessions: 2, lateRand: 57.6, lateLessons: 1 }) === 'Coming: R453.60 from 2 sessions waiting to be completed, and R57.60 from 1 lesson cancelled on the day');

const answer = {
  carry_cents: 60,
  lines: [
    { at: '2026-12-10T10:00:00Z', kind: 'session_credit', amount: 226.8, wallet_rand: 227, carry_after: 60, lesson_start: '2026-12-10T08:00:00Z', note: 'Session completed' },
    { at: '2026-12-09T10:00:00Z', kind: 'refund_reversal', amount: -113.4, wallet_rand: -114, carry_after: 80, lesson_start: null },
    { at: '2026-12-08T10:00:00Z', kind: 'session_credit', amount: '0.60', wallet_rand: 0, carry_after: 60, lesson_start: null },
    { at: '2026-12-07T10:00:00Z', kind: 'something_new', amount: 1, wallet_rand: 1, carry_after: 0 },
  ],
};
const data = parseTutorCents(answer);
check('P1 the answer is read; a kind this app does not know is left out', !!data && data.carryCents === 60 && data.lines.length === 3 && data.lines[2].amount === 0.6);
check('P2 nothing worked to the cent, an older database or nonsense: no card', parseTutorCents(null) === null && parseTutorCents('x') === null && parseTutorCents({ carry_cents: 4 }) === null);
check('P3 a carry outside 0 to 99 is not shown as one', parseTutorCents({ carry_cents: 150, lines: [] })?.carryCents === 0);

const asking: string[] = [];
const ok = await fetchTutorCents({ rpc: async (fn) => { asking.push(fn); return { data: answer, error: null }; } });
const refused = await fetchTutorCents({ rpc: async () => ({ data: null, error: { code: '42883', message: 'no such function' } }) });
const broken = await fetchTutorCents({ rpc: async () => { throw new Error('offline'); } });
check('P4 one question to the database; an error or a broken connection shows nothing', asking.join() === 'my_tutor_cents' && !!ok && refused === null && broken === null);

const html = renderToStaticMarkup(React.createElement(TutorCentsView, { data: data!, copy: CENTS_COPY, formatDay: () => '10 Dec' }));
check('V1 the card shows the carry, and each line\'s exact share, what moved and what is carried', html.includes('Cents carried: 60c') && html.includes('+R226.80') && html.includes('Lesson on 10 Dec. R227 added to your balance; 60c carried.')
  && html.includes('-R113.40') && html.includes('R114 taken from your balance; 80c carried.') && html.includes('+R0.60') && html.includes('Nothing moved in your balance; 60c carried.'));
check('V2 it says what happens to the cents, and at closing', html.includes('rounded up to R1'));

check('C1 the code sum shows cents only where there are cents', OWN_CODES_COPY.sum({ percent: 90, familyPays: 28, discountRand: 252, youReceive: 0, youPay: 25.2 }, 280, 226.8)
  === 'For a R280 lesson the family pays R28 and you receive nothing (R226.80 without a code), and you pay R25.20.');
check('C2 what is held is said where it is more than the fee', OWN_CODES_COPY.youPay(25.2, 40, 26).startsWith('When each such lesson is booked, R26 is taken') && OWN_CODES_COPY.youPay(25.2, 40, 26).includes('Our fee is R25.20; the rest comes back to you with your carried cents.')
  && OWN_CODES_COPY.youPay(45, 12) === 'When each such lesson is booked, R45 is taken from your earnings or money you have added. You have R12 now. Without enough, the booking does not go through. It is not returned if the family cancels on the day and is not refunded.');

check('R1 the new question gives up on a stalled connection like the other reads', isTimedRead('POST', 'https://x.supabase.co/rest/v1/rpc/my_tutor_cents'));
check('S1 the earnings screen holds the card, and nothing on a booking or payment screen mentions the cents', read('src/components/TutorWalletPanel.tsx').includes('<TutorCentsCard version={version} />')
  && ['BookingForm', 'TutorBookingPage', 'MonthlyPlanBooking', 'AddMoneyModal'].every((f) => !/tutorCents|TutorCents|carried cents/i.test(read(`src/components/${f}.tsx`))));
check('S2 the request list takes the database\'s exact share where it gives one', read('src/lib/queries.ts').includes('const exactShare = row.exact_share != null ? Number(row.exact_share) : undefined;'));
const sql = read('supabase/migrations/20261213100000_commission_in_cents.sql');
check('S3 the setting is made switched off and the file never switches it on', sql.includes("('commission_in_cents_enabled', 'false'::jsonb") && !/commission_in_cents_enabled[^\n]*'true'::jsonb\)\s*;/.test(sql.replace(/s\.setting_value = 'true'::jsonb/g, '')));

console.log(failures ? `\n${failures} FAILED` : '\nall checks passed');
process.exit(failures ? 1 : 0);
