// WHERE PEOPLE COME FROM (CEO, 29 Nov 2026; database: 20261204100000_visitor_sources.sql). A visitor's FIRST source is worked out once, in the browser,
// and kept there: the link's ?src= tag, else a tutor's code, else the KIND of site that referred them. The full referring address and any search words
// never leave the browser; no cookie is set. Counting is sent without loading the database client, once a day per browser, and never shows an error.

export type SourceKind = 'tag' | 'tutor' | 'google' | 'search' | 'whatsapp' | 'social' | 'site' | 'direct';
export type PageGroup = 'home' | 'teach' | 'tutor' | 'signup' | 'signin' | 'about' | 'legal' | 'other';
export interface FirstSource { source: SourceKind; tag: string | null; page: PageGroup }
export type VisitEvent = 'visit' | 'signup_open';

export const SOURCE_KEY = 'tutorlage.source';
export const SOURCE_SENT_KEY = 'tutorlage.source.sent';
export const SOURCE_ACCOUNT_KEY = 'tutorlage.source.account';

const clean = (v: string | null | undefined): string | null => {
  const t = (v ?? '').trim().toLowerCase();
  return /^[a-z0-9_-]{1,32}$/.test(t) ? t : null;
};

// Which kind of page this address is; null for the pages that are not an entry to the public site (payments, video rooms, account pages).
export function pageGroupOf(pathname: string): PageGroup | null {
  const p = pathname.replace(/\/+$/, '').toLowerCase() || '/';
  if (p === '/') return 'home';
  if (p === '/teach') return 'teach';
  if (/^\/signup(\/|$)/.test(p) || /^\/t\/[^/]+\/signup$/.test(p)) return 'signup';
  if (/^\/(signin|login|forgot-password)(\/|$)/.test(p)) return 'signin';
  if (/^\/t\/[^/]+(\/book)?$/.test(p)) return 'tutor';
  if (p === '/about') return 'about';
  if (/^\/(terms|privacy|refunds|delivery)$/.test(p)) return 'legal';
  if (/^\/(room|payment|wallet|auth|reset-password|account-closed|tutor-documents)(\/|$)/.test(p)) return null;
  return 'other';
}

// The kind of site that sent the visitor, from the referring address (or an Android app's name). Our own pages, the sign-in service and the bank's pages
// are not a source: they count as "direct or unknown".
export function referrerKind(referrer: string, ownHost: string): Exclude<SourceKind, 'tag' | 'tutor'> {
  if (!referrer) return 'direct';
  let host = '';
  let app = false;
  try {
    const u = new URL(referrer);
    app = u.protocol === 'android-app:';
    host = u.hostname.toLowerCase().replace(/^www\./, '');
  } catch {
    return 'direct';
  }
  if (!host) return 'direct';
  if (app) {
    if (host === 'com.google.android.googlequicksearchbox') return 'google';
    if (host.startsWith('com.whatsapp')) return 'whatsapp';
    if (/^com\.(facebook|instagram)\./.test(host)) return 'social';
    return 'site';
  }
  const own = ownHost.toLowerCase().replace(/^www\./, '').replace(/:\d+$/, '');
  if (host === own || host.endsWith('.supabase.co') || host === 'accounts.google.com' || /(^|\.)(paystack\.(com|co)|ozow\.com|payfast\.co\.za)$/.test(host)) return 'direct';
  if (/^google\.[a-z]{2,3}(\.[a-z]{2})?$/.test(host)) return 'google';
  if (/(^|\.)(bing\.com|duckduckgo\.com|search\.yahoo\.com|ecosia\.org|yandex\.(com|ru)|search\.brave\.com)$/.test(host)) return 'search';
  if (/(^|\.)(whatsapp\.com|wa\.me|wl\.co)$/.test(host)) return 'whatsapp';
  if (/(^|\.)(facebook\.com|fb\.com|fb\.me|messenger\.com|instagram\.com)$/.test(host)) return 'social';
  return 'site';
}

export function firstSourceOf(search: string, pathname: string, referrer: string, ownHost: string): FirstSource {
  const page = pageGroupOf(pathname) ?? 'other';
  let params: URLSearchParams;
  try {
    params = new URLSearchParams(search);
  } catch {
    params = new URLSearchParams();
  }
  const tag = clean(params.get('src'));
  if (tag) return { source: 'tag', tag, page };
  const code = clean(params.get('code')) ?? clean(/^\/t\/([^/]+)/i.exec(pathname)?.[1]);
  if (code) return { source: 'tutor', tag: code, page };
  return { source: referrerKind(referrer, ownHost), tag: null, page };
}

export interface SourceStore { getItem(key: string): string | null; setItem(key: string, value: string): void }

export function storedSource(store: SourceStore | null): FirstSource | null {
  try {
    const v = JSON.parse(store?.getItem(SOURCE_KEY) ?? 'null') as FirstSource | null;
    return v && typeof v.source === 'string' && typeof v.page === 'string' ? v : null;
  } catch {
    return null;
  }
}

// Kept the first time only: later visits never replace it.
export function keepFirstSource(store: SourceStore | null, found: FirstSource): FirstSource {
  const kept = storedSource(store);
  if (kept) return kept;
  try {
    store?.setItem(SOURCE_KEY, JSON.stringify(found));
  } catch {
    // Blocked storage: the source of this visit is used and forgotten.
  }
  return found;
}

// True once per event per day per browser (the database keeps one line per day anyway; this saves the call).
export function dueToday(store: SourceStore | null, event: VisitEvent, day: string): boolean {
  try {
    const sent = JSON.parse(store?.getItem(SOURCE_SENT_KEY) ?? '{}') as Record<string, string>;
    if (sent[event] === day) return false;
    store?.setItem(SOURCE_SENT_KEY, JSON.stringify({ ...sent, [event]: day }));
  } catch {
    // Blocked storage: send.
  }
  return true;
}

export const todayInSouthAfrica = (now: Date = new Date()): string => new Date(now.getTime() + 2 * 3_600_000).toISOString().slice(0, 10);

// Only a new account is given a source (the database refuses older ones too), so an older account's browser sends nothing.
export function isNewAccount(createdAt: string | null | undefined, now: number = Date.now()): boolean {
  const made = Date.parse(createdAt ?? '');
  return Number.isFinite(made) && now - made < 14 * 86_400_000;
}

// Someone signed in on this browser is not a new visitor: the database client keeps its sign-in under a key of this shape.
export function hasSavedSignIn(keys: string[]): boolean {
  return keys.some((k) => /^sb-.+-auth-token/.test(k));
}

export const visitBody = (visitor: string, event: VisitEvent, first: FirstSource): Record<string, string | null> =>
  ({ p_visitor: visitor, p_event: event, p_source: first.source, p_tag: first.tag, p_page: first.page });
