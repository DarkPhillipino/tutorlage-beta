// COMMUNITY COUNTS (build plan sections 6 and 11.3; PM line 195; database: supabase/migrations/20261226110000_community_events.sql).
// The same rules as the recruitment counts: the same random browser number, the same "do not count" rules (?nocount=1 browsers, scripted browsers,
// previews) and the same first source. Each count carries only fixed words and numbers: never a name, e-mail, account, message or anything typed. A count
// can never hold up or break a page: it is sent without waiting, every failure is swallowed, and nothing is retried. The helpers are loaded at the first
// count, so they add nothing to what the start page downloads before it can draw.

import type { SupportAction } from './support';

export const COMMUNITY_EVENTS = [
  'startup_section_viewed',
  'startup_story_clicked',
  'suggestion_box_viewed',
  'support_journey_viewed',
  'support_action_selected',
  'platform_share_initiated',
  'platform_link_copied',
  'feedback_submitted',
  'feature_suggestion_submitted',
  'changelog_viewed',
  'changelog_entry_opened',
] as const;
export type CommunityEvent = (typeof COMMUNITY_EVENTS)[number];
export type CommunityPage = 'home' | 'about' | 'support' | 'updates' | 'learn' | 'teach' | 'other';
export type CommunityRole = 'visitor' | 'learner' | 'parent' | 'tutor';

// Raise this when a counted component is changed enough that its counts should not be added to the earlier ones.
export const COMPONENT_VERSION = 1;

export const communityRole = (accountRole: string | null | undefined): CommunityRole =>
  accountRole === 'tutor' ? 'tutor' : accountRole === 'parent' ? 'parent' : accountRole === 'student' ? 'learner' : 'visitor';

// The role to count the person in front of the screen under, and whether it is known yet: the account's role arrives a moment after the sign-in does.
// Until it is known, a count made by a press takes the cautious answer, 'learner'; a "viewed" count waits.
export function countingRole(auth: { loading: boolean; user: unknown; profile: { role?: string } | null }): { known: boolean; role: CommunityRole } {
  const known = !auth.loading && (!auth.user || !!auth.profile);
  return { known, role: known ? communityRole(auth.profile?.role) : 'learner' };
}

export interface CommunityPayload {
  event_id: string;
  event_name: CommunityEvent;
  visitor_id: string;
  page: CommunityPage;
  role: CommunityRole;
  component_version: number;
  source_kind: string | null;
  campaign_tag: string | null;
  action: SupportAction | null;
  device: 'mobile' | 'tablet' | 'desktop';
}

export type CommunitySender = (payload: CommunityPayload) => Promise<unknown>;

function plainSender(): CommunitySender | null {
  const url = String(import.meta.env.VITE_SUPABASE_URL ?? '').replace(/\/+$/, '');
  const key = String(import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY ?? '');
  if (!url || !key) return null;
  return (payload) =>
    fetch(`${url}/rest/v1/rpc/log_community_event`, {
      method: 'POST',
      keepalive: true, // still delivered when the click opens the next page
      headers: { apikey: key, Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_event: payload }),
    });
}

let sender: CommunitySender | null | undefined;
/** Tests only: replace the network call. */
export function setCommunitySender(s: CommunitySender | null): void {
  sender = s;
}

// Events counted once per page load at most.
const sentThisLoad = new Set<string>();

// A signed-in learner may be under 18, so they are counted under a number that lasts for this page load only, never the browser's stored number (a sign-up
// carries that one to the account), and without a source (the rule the account's own source follows, PM 30 Nov 2026).
let learnerNumber: string | null = null;

export interface CommunityDetail {
  action?: SupportAction;
  oncePerLoad?: string; // the key under which this is counted once
}

async function send(name: CommunityEvent, page: CommunityPage, role: CommunityRole, action: SupportAction | null, search: string): Promise<void> {
  const [list, source, recruit] = await Promise.all([import('./foundingList'), import('./visitSource'), import('./recruitmentAnalytics')]);
  let store: Storage | null = null;
  try {
    store = window.localStorage;
  } catch {
    store = null;
  }
  if (list.countingSwitchedOff(search, store) || list.looksLikeBot(navigator) || recruit.previewIsOn(store)) return;
  const learner = role === 'learner';
  const first = learner ? null : source.storedSource(store);
  if (sender === undefined) sender = plainSender();
  if (!sender) return;
  await sender({
    event_id: list.randomId(),
    event_name: name,
    visitor_id: learner ? (learnerNumber ??= list.randomId()) : list.getVisitorId(store),
    page,
    role,
    component_version: COMPONENT_VERSION,
    source_kind: first?.source ?? null,
    campaign_tag: first && (first.source === 'tag' || first.source === 'tutor') ? first.tag : null,
    action,
    device: recruit.deviceCategory(window.innerWidth),
  });
}

export function trackCommunity(name: CommunityEvent, page: CommunityPage, role: CommunityRole, detail: CommunityDetail = {}): void {
  try {
    if (detail.oncePerLoad) {
      const key = `${name}:${detail.oncePerLoad}`;
      if (sentThisLoad.has(key)) return;
      sentThisLoad.add(key);
    }
    void send(name, page, role, detail.action ?? null, window.location.search).catch(() => undefined);
  } catch {
    // Counting must never disturb the page.
  }
}

// "Viewed" lives in useSeen.ts, apart from the rest, so the start page can watch its section without downloading the counting code until it is needed.
export { halfSeen, useSeen } from './useSeen';
