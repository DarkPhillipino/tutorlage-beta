// The browser side of "where people come from" (see visitSource.ts for the rules). Nothing here may disturb a page: every failure is swallowed.
import {
  type FirstSource, type VisitEvent, SOURCE_ACCOUNT_KEY, dueToday, firstSourceOf, hasSavedSignIn, isNewAccount, keepFirstSource, pageGroupOf, storedSource, todayInSouthAfrica, visitBody,
} from './visitSource';

const store = (): Storage | null => {
  try {
    return window.localStorage;
  } catch {
    return null;
  }
};

// Called once, before anything redirects: the address and the referrer are only true on the first page.
export function rememberFirstSource(): void {
  try {
    if (pageGroupOf(window.location.pathname) === null) return;
    const base = import.meta.env.BASE_URL.replace(/\/$/, '');
    const path = base && window.location.pathname.startsWith(base) ? window.location.pathname.slice(base.length) || '/' : window.location.pathname;
    keepFirstSource(store(), firstSourceOf(window.location.search, path, document.referrer, window.location.host));
  } catch {
    // never disturb the page
  }
}

// The same random number the founding page keeps; null where counting is off (?nocount=1) or the visitor is a robot.
async function visitorNumber(): Promise<string | null> {
  const f = await import('./foundingList');
  const s = store();
  if (f.countingSwitchedOff(window.location.search, s) || f.looksLikeBot(navigator)) return null;
  return f.getVisitorId(s);
}

// One count for a public page, for a visitor who is not signed in. `path` is the app's own path (without the base).
export async function countPage(path: string): Promise<void> {
  try {
    const group = pageGroupOf(path);
    const s = store();
    if (group === null || !s) return;
    if (hasSavedSignIn(Object.keys(s))) return;
    const first: FirstSource | null = storedSource(s);
    const visitor = first ? await visitorNumber() : null;
    if (!first || !visitor) return;
    const url = import.meta.env.VITE_SUPABASE_URL;
    const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY;
    const events: VisitEvent[] = group === 'signup' ? ['visit', 'signup_open'] : ['visit'];
    for (const event of events) {
      if (!dueToday(s, event, todayInSouthAfrica())) continue;
      await fetch(`${url}/rest/v1/rpc/log_visit`, {
        method: 'POST', keepalive: true, headers: { apikey: key, 'Content-Type': 'application/json' }, body: JSON.stringify(visitBody(visitor, event, first)),
      });
    }
  } catch {
    // Counting must never disturb the page.
  }
}

// The first source filed with a NEW account, once per account on this browser. Not for robots or a browser with counting off.
export async function fileAccountSource(userId: string, createdAt: string | null | undefined): Promise<void> {
  try {
    const s = store();
    if (!s || !isNewAccount(createdAt) || s.getItem(SOURCE_ACCOUNT_KEY) === userId) return;
    const visitor = await visitorNumber();
    if (!visitor) return;
    const { supabase } = await import('./supabaseClient');
    const { error } = await supabase.rpc('record_my_source', { p_visitor: visitor });
    // A new TUTOR account made with Google carries no browser number in its sign-up details; this links it, once, so the recruitment report can
    // count it on the side of the /teach experiment it saw. The database ignores every other account. A failure here is not retried on purpose.
    if (!error) await supabase.rpc('record_my_recruitment', { p_visitor: visitor }).then(() => undefined, () => undefined);
    if (!error) s.setItem(SOURCE_ACCOUNT_KEY, userId);
  } catch {
    // Not recorded this time; tried again at the next start.
  }
}

// For the sign-up form: the browser number travels with the new account, so an e-mail confirmed on another phone still carries the first source.
export function sourceSignupMetadata(): { visitor_id?: string } {
  try {
    const s = store();
    const id = s?.getItem('tutorlage.founding.visitor') ?? '';
    return /^[0-9a-f-]{36}$/i.test(id) ? { visitor_id: id } : {};
  } catch {
    return {};
  }
}
