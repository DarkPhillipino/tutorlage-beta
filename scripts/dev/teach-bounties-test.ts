// The bounty dashboard, the Teaching page and the tutor's opening screen (CEO, 30 Nov 2026; PM line 122). No network.
import { readFileSync } from 'node:fs';
import { BOUNTY_COPY, BOUNTY_REFRESH_MS, splitBounties } from '../../src/lib/bounties';
import { TEACHING_PATH, opensOnTeach } from '../../src/lib/teachingPage';
import { WAITING_COPY, fetchTeachingWaiting } from '../../src/lib/teachingWaiting';
import { notificationTarget } from '../../src/lib/notificationTarget';
import { PAGE_META } from '../../src/lib/pageMeta';

let failed = 0;
const check = (name: string, ok: boolean) => { console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}`); if (!ok) failed++; };
const read = (f: string) => readFileSync(f, 'utf8');
const row = (id: string, sentToYou: boolean, requestedStart: string) => ({ id, sentToYou, requestedStart });
(async () => {
  const s = splitBounties([row('a', false, '2026-12-02T10:00:00Z'), row('b', true, '2026-12-05T10:00:00Z'), row('c', false, '2026-12-01T10:00:00Z'), row('d', true, '2026-12-01T10:00:00Z')]);
  check('requests sent to the tutor are theirs, the rest are on the board, each by session time', s.yours.map((r) => r.id).join() === 'd,b' && s.board.map((r) => r.id).join() === 'c,a');
  check('the CEO\'s two headings, and the board asks again every half minute while open', BOUNTY_COPY.yours === 'Your bounties' && BOUNTY_COPY.board === 'Active bounty board' && BOUNTY_REFRESH_MS === 30_000);
  const queue = read('src/components/AvailableRequestsQueue.tsx');
  check('both sections say plainly when there is nothing, custom packages are among the tutor\'s own, and the refresh waits for the page to be in front', /yours\.length \+ packages === 0 && /.test(queue) && /board\.length === 0 && /.test(queue) && /<PackageRequests /.test(queue) && /document\.visibilityState !== 'visible'/.test(queue));
  check('requests come from the same database list as before: nothing new about a learner', /fetchAvailableRequests\(tutorId\)/.test(queue) && !/studentName|learnerName|\.email|phone/.test(queue));
  check('the switch for monthly plans no longer lists the requests', !/data-tutor-requests|answerPlanRequest/.test(read('src/components/MonthlyPlanSwitch.tsx')));
  check('a tutor opens on Teach at the start address; a link to a particular place keeps it; families as before', opensOnTeach('tutor', '/', '') && opensOnTeach('tutor', TEACHING_PATH, '') && !opensOnTeach('tutor', '/', '?view=wallet') && !opensOnTeach('tutor', '/', '?view=sessions') && !opensOnTeach('student', '/', '') && !opensOnTeach('parent', '/', '') && opensOnTeach('tutor', '/', '?src=f1'));
  check('the page has its own address, kept out of search results', TEACHING_PATH === '/teaching' && PAGE_META.some((m) => m.path === '/teaching' && m.index === false) && /path="\/teaching" element=\{<HomeRoute \/>\}/.test(read('src/main.tsx')));
  check('the Teaching tab left Manage account', !/Teaching\s*<\/button>|TeachingProfilePanel/.test(read('src/components/ManageAccountModal.tsx')));
  check('notices open the right place', ['tier_promotion', 'tier_demotion', 'tier_freeze', 'public_page_live', 'weekly_post_ready', 'hours_autofilled', 'subject_verified'].every((t) => notificationTarget(t) === 'teaching') && ['request_for_you', 'session_booked', 'plan_request'].every((t) => notificationTarget(t) === 'teach') && notificationTarget('terms_updated') === 'terms');
  const screen = read('src/components/TeachGoScreen.tsx').split('\n').filter((l) => !l.trim().startsWith('//')).join('\n');
  check('GO, the map and the online words are gone; nothing writes the online flag', !/GO'|'END'|MapPin|You're online|isDispatchActive/.test(screen) && !/isDispatchActive: /.test(screen));
  const answers: Record<string, unknown> = { my_page_books_on_confirm: false, my_pending_acceptances: [], my_public_profile: null, my_plan_settings: null };
  check('nothing waiting says nothing, also when the database cannot say', (await fetchTeachingWaiting({ rpc: async (fn) => ({ data: answers[fn] ?? null, error: null }) })).length === 0 && (await fetchTeachingWaiting({ rpc: async () => { throw new Error('offline'); } })).length === 0);
  check('the one line names what waits', WAITING_COPY.line([WAITING_COPY.terms, WAITING_COPY.plans]) === 'Waiting for you on your Teaching page: new Terms to accept and the monthly plan agreement to accept again.');
  if (failed) { console.log(`${failed} FAILED`); process.exit(1); }
  console.log('ALL PASS');
})();
