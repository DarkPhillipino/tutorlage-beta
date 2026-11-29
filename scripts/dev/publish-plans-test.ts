// What monthly plans need before publishing (PM line 111, 29 Nov 2026): the app's side. The database is proved by supabase/tests/publish_plans.sql.
// Run: npx tsx scripts/dev/publish-plans-test.ts
import { readFileSync } from 'node:fs';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { lessonCalendarText } from '../../src/lib/calendarFile';
import { fetchInPersonLessons, IN_PERSON_COPY } from '../../src/lib/inPerson';
import { PLAN_COPY, PLAN_SWITCH_COPY, parseMyPlanSettings } from '../../src/lib/monthlyPlan';
import { InPersonLine } from '../../src/components/InPersonLine';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');
const db = (data: unknown, error: unknown = null) => ({ rpc: async () => ({ data, error: error as { message?: string } | null }) });

async function main() {
  const found = await fetchInPersonLessons(db([{ session_id: 'a', place: '12 Test Road' }, { session_id: 'b', place: null }, { place: 'x' }]), ['a', 'b', 'c']);
  check('the places are read by lesson', found.size === 2 && found.get('a') === '12 Test Road' && found.get('b') === '' && !found.has('c'));
  let asked = 0;
  await fetchInPersonLessons({ rpc: async () => { asked += 1; return { data: [], error: null }; } }, []);
  check('no lessons: nothing is asked; an older database, an error or no connection: the screens stay as before', asked === 0
    && (await fetchInPersonLessons(db(null, { message: 'no function' }), ['a'])).size === 0 && (await fetchInPersonLessons({ rpc: async () => { throw new Error('offline'); } }, ['a'])).size === 0);
  const html = renderToStaticMarkup(React.createElement(InPersonLine, { place: '12 Test Road' }));
  check('the lesson says where, and that there is no video call', html.includes('In person: 12 Test Road') && html.includes(IN_PERSON_COPY.noCall) && IN_PERSON_COPY.line('') === 'In person. Open the plan for the place.');
  for (const file of ['src/components/UpcomingSessionsPanel.tsx', 'src/components/TutorSessionsPanel.tsx', 'src/components/TutorNextSessions.tsx']) {
    const source = read(file);
    const buttons = source.split('<SessionRoomControl').length - 1;
    const guarded = (source.match(/!inPerson\.has\(s\.id\) && \(\s*\n\s*<SessionRoomControl/g) ?? []).length;
    check(`${file}: every video call button is left off an in-person lesson (${guarded} of ${buttons})`, buttons > 0 && guarded === buttons && /<InPersonLine place=/.test(source));
  }
  const lesson = { id: 'l', subjectName: 'Maths', otherName: 'Tessa Surname', scheduledStart: '2026-12-01T14:00:00Z', durationHours: 1 };
  const online = lessonCalendarText(lesson)!.replace(/\r\n /g, '');
  const there = lessonCalendarText({ ...lesson, inPerson: true })!.replace(/\r\n /g, '');
  check('the calendar file says the lesson is in person and never writes the place', online.includes('when it is time to start your lesson') && there.includes('This lesson is in person. Open Tutorlage for the place.') && !there.includes('Test Road') && !there.includes('Surname'));
  const mine = parseMyPlanSettings({ is_tutor: true, weeks: [], agreement_version: '2026-11-28b', agreed_version: '2026-11-28-online', price_rand: 280 })!;
  const older = parseMyPlanSettings({ is_tutor: true, weeks: [] })!;
  check("the tutor's agreement: the version that applies, the one recorded, the price; an older database shows none", mine.agreementVersion === '2026-11-28b' && mine.agreedVersion === '2026-11-28-online' && mine.priceRand === 280 && older.agreementVersion === '' && older.priceRand === 0);
  check('a request with travel is called that', PLAN_COPY.requestTitle(4, 'Cy', true) === 'Package with travel: 4 lessons for Cy' && PLAN_COPY.requestTitle(1, 'Cy') === 'Custom package: 1 lesson for Cy' && PLAN_SWITCH_COPY.requests === 'Package requests');
  const switchSource = read('src/components/MonthlyPlanSwitch.tsx');
  check('the tutor is shown the agreement, told that saving accepts it, and asked again when it changes', /planAgreement\(me\.priceRand, me\.contactAllowed\)/.test(switchSource) && /me\.on && me\.agreedVersion !== me\.agreementVersion/.test(switchSource));
  const terms = read('supabase/migrations/20261202110000_plans_terms.sql');
  check('the plans file moves the database to its own version, which the site has since passed or shows', /'2026-11-29b'::text/.test(terms) && (read('src/pages/LegalPage.tsx').match(/LEGAL_VERSION = '([^']+)'/)?.[1] ?? '') >= '2026-11-29b');

  if (failed > 0) { console.log(`${failed} FAILED`); process.exit(1); }
  console.log('ALL PASS');
}
void main();
