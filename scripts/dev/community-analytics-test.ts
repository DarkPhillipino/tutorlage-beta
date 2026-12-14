// The community counts (release 2, stage D): what a count may carry, who is not counted, and that the browser's lists are the database's lists.
//   npx tsx scripts/dev/community-analytics-test.ts
import { readFileSync } from 'node:fs';
import {
  COMMUNITY_EVENTS, communityRole, countingRole, halfSeen, setCommunitySender, trackCommunity, type CommunityPayload,
} from '../../src/lib/communityAnalytics';
import { supportCards } from '../../src/lib/support';

let failures = 0;
const check = (name: string, ok: boolean, detail: unknown = '') => {
  if (!ok) failures += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${ok ? '' : `  -> ${JSON.stringify(detail)}`}`);
};

const sql = readFileSync(new URL('../../supabase/migrations/20261226110000_community_events.sql', import.meta.url), 'utf8');
const listOf = (column: string) => {
  const m = sql.match(new RegExp(`\\n  ${column} [^\\n]*check \\(${column} in \\(([\\s\\S]*?)\\)\\)`));
  return m ? [...m[1].matchAll(/'([a-z_]+)'/g)].map((x) => x[1]).sort() : [];
};
check('the events are the ones the database takes', JSON.stringify(listOf('event_name')) === JSON.stringify([...COMMUNITY_EVENTS].sort()), listOf('event_name'));
const actions = listOf('action');
check('every card of /support is one the database takes', supportCards().every((c) => actions.includes(c.action)), actions);
check('the plan 11.3 events are there and the replaced ones are not',
  COMMUNITY_EVENTS.includes('suggestion_box_viewed') && !COMMUNITY_EVENTS.some((e) => /community_card|feedback_started/.test(e)));

check('account roles become the broad roles', communityRole('student') === 'learner' && communityRole('parent') === 'parent' && communityRole('tutor') === 'tutor'
  && communityRole('admin') === 'visitor' && communityRole(undefined) === 'visitor');

check('a signed-in person whose role has not arrived is not yet known, and a press counts as a learner',
  JSON.stringify(countingRole({ loading: false, user: {}, profile: null })) === JSON.stringify({ known: false, role: 'learner' })
  && JSON.stringify(countingRole({ loading: true, user: null, profile: null })) === JSON.stringify({ known: false, role: 'learner' })
  && JSON.stringify(countingRole({ loading: false, user: null, profile: null })) === JSON.stringify({ known: true, role: 'visitor' })
  && JSON.stringify(countingRole({ loading: false, user: {}, profile: { role: 'tutor' } })) === JSON.stringify({ known: true, role: 'tutor' }));

check('half of a small element must be on screen', halfSeen(200, 400, 800) && !halfSeen(199, 400, 800));
check('a tall element counts when it fills half the screen', halfSeen(400, 2000, 800) && !halfSeen(399, 2000, 800));
check('an element with no height is never viewed', !halfSeen(0, 0, 800));

// ---- a pretend browser -------------------------------------------------------------------------------------------------------------------------
const kept = new Map<string, string>();
const storage = { getItem: (k: string) => kept.get(k) ?? null, setItem: (k: string, v: string) => void kept.set(k, v), removeItem: (k: string) => void kept.delete(k) };
const location = { search: '' };
const nav = { webdriver: false, userAgent: 'Mozilla/5.0 (Linux; Android 13)' };
Object.defineProperty(globalThis, 'window', { value: { localStorage: storage, location, innerWidth: 375, innerHeight: 800 }, configurable: true });
Object.defineProperty(globalThis, 'navigator', { value: nav, configurable: true });

const sent: CommunityPayload[] = [];
setCommunitySender(async (p) => void sent.push(p));
const settle = () => new Promise((r) => setTimeout(r, 120));
const { SOURCE_KEY } = await import('../../src/lib/visitSource');
kept.set(SOURCE_KEY, JSON.stringify({ source: 'tag', tag: 'flyer', page: 'home' }));

trackCommunity('support_action_selected', 'support', 'visitor', { action: 'spread_word' });
await settle();
const first = sent[0];
check('a count carries exactly the allowed things', !!first && JSON.stringify(Object.keys(first).sort())
  === JSON.stringify(['action', 'campaign_tag', 'component_version', 'device', 'event_id', 'event_name', 'page', 'role', 'source_kind', 'visitor_id']), first);
check('with the source, the tag, the card and the device', first?.source_kind === 'tag' && first.campaign_tag === 'flyer' && first.action === 'spread_word' && first.device === 'mobile', first);

trackCommunity('suggestion_box_viewed', 'learn', 'learner');
await settle();
check('a signed-in learner (who may be under 18) is counted without a source', sent.length === 2 && sent[1].source_kind === null && sent[1].campaign_tag === null, sent[1]);
check('and under a number of its own, not the browser\'s stored one', sent[1]?.visitor_id !== first?.visitor_id && ![...kept.values()].includes(sent[1]?.visitor_id ?? ''));

trackCommunity('changelog_viewed', 'updates', 'visitor', { oncePerLoad: 'updates' });
trackCommunity('changelog_viewed', 'updates', 'visitor', { oncePerLoad: 'updates' });
await settle();
check('a once-per-load count is sent once', sent.length === 3, sent.length);
check('a visitor keeps the same browser number', sent[2]?.visitor_id === first?.visitor_id);

const before = sent.length;
location.search = '?nocount=1';
trackCommunity('changelog_viewed', 'updates', 'visitor');
await settle();
location.search = '';
trackCommunity('changelog_viewed', 'updates', 'visitor');
await settle();
check('a browser switched off with ?nocount=1 stays uncounted', sent.length === before, sent.slice(before));
location.search = '?nocount=0';
trackCommunity('changelog_viewed', 'updates', 'visitor');
await settle();
location.search = '';
check('and ?nocount=0 puts it back', sent.length === before + 1, sent.length - before);

nav.webdriver = true;
trackCommunity('changelog_viewed', 'updates', 'visitor');
await settle();
nav.webdriver = false;
check('a scripted browser is not counted', sent.length === before + 1, sent.length - before);

setCommunitySender(async () => { throw new Error('offline'); });
let threw = false;
try {
  trackCommunity('changelog_viewed', 'updates', 'visitor');
  await settle();
} catch {
  threw = true;
}
check('a failed send disturbs nothing', !threw);

console.log(failures ? `\n${failures} FAILED` : '\nall checks passed');
process.exit(failures ? 1 : 0);
