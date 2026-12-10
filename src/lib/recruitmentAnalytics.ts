// RECRUITMENT FUNNEL COUNTS (spec Part C, 10 Dec 2026; database: supabase/migrations/20261222100000_recruitment_funnel.sql).
// Built on what /teach already does: the same random visitor number (tutorlage.founding.visitor), the same "do not count" rules (?nocount=1 browsers,
// scripted browsers, previews), the same first source the "where people come from" counts keep, and the same plain call to the database without loading
// its library. Each count carries only fixed words and numbers: never a name, e-mail, phone number, date of birth, password, document or anything typed.
// A count can never hold up or break a page: it is sent without waiting, every failure is swallowed, and nothing is retried.
//
// What is NOT counted here, on purpose: a finished registration. That is read from the database itself (an account made, an e-mail confirmed, documents
// sent, verified), so a click, a failed sign-up or a refreshed page can never be counted as one.

import { countingSwitchedOff, getVisitorId, looksLikeBot, randomId, isUuid } from './foundingList';

// The experiment's two browser keys (teachExperiment.ts), read here without importing that file: /teach would otherwise download it as a file of its
// own before it can draw (that file belongs inside the /teach page's own download). scripts/dev/teach-experiment-test.ts checks both readers agree.
interface TeachStore { getItem(key: string): string | null; setItem(key: string, value: string): void }
export function previewIsOn(store: TeachStore | null): boolean {
  try {
    return ['control', 'treatment', 'combined'].includes(store?.getItem('tutorlage.teach.preview') ?? '');
  } catch {
    return false;
  }
}
export function keptSide(store: TeachStore | null): { e: string; v: 'control' | 'treatment' } | null {
  try {
    const a = JSON.parse(store?.getItem('tutorlage.teach.assignment') ?? 'null') as { e?: unknown; v?: unknown } | null;
    return a && typeof a.e === 'string' && /^[a-z0-9_]{1,40}$/.test(a.e) && (a.v === 'control' || a.v === 'treatment') ? { e: a.e, v: a.v } : null;
  } catch {
    return null;
  }
}
import { storedSource } from './visitSource';

export const RECRUITMENT_EVENTS = [
  'teach_landing_view',
  'teach_variant_exposed',
  'teach_signup_click',
  'teach_details_open',
  'teach_details_close',
  'tutor_registration_view',
  'tutor_registration_start',
  'tutor_registration_step_view',
  'tutor_registration_step_complete',
  'tutor_registration_validation_error',
  'tutor_registration_submit',
] as const;
export type RecruitmentEvent = (typeof RECRUITMENT_EVENTS)[number];

// The real stages of tutor registration (not invented ones): the sign-up form, then (after the e-mail is confirmed) the tutor-type page and the documents page.
export type RegistrationStep = 'account_details' | 'tutor_type' | 'documents';
export type FieldCategory = 'date_of_birth' | 'password' | 'consent' | 'email' | 'account';
export type ErrorCode =
  | 'invalid_date' | 'under_18' | 'password_mismatch' | 'password_rule' | 'terms_not_accepted'
  | 'account_refused' | 'email_not_sent' | 'rate_limited' | 'server_error' | 'other';

export interface RecruitmentDetail {
  step_id?: RegistrationStep;
  field_category?: FieldCategory;
  error_code?: ErrorCode;
}

export type DeviceCategory = 'mobile' | 'tablet' | 'desktop';
export const deviceCategory = (width: number): DeviceCategory => (width < 768 ? 'mobile' : width < 1024 ? 'tablet' : 'desktop');

export type RecruitmentPage = 'teach' | 'signup' | 'onboarding';

export interface RecruitmentPayload {
  event_id: string;
  event_name: RecruitmentEvent;
  visitor_id: string;
  session_id: string;
  source_kind: string | null;
  campaign_tag: string | null;
  experiment_id: string | null;
  variant_id: string | null;
  page: RecruitmentPage;
  device: DeviceCategory;
  step_id: RegistrationStep | null;
  field_category: FieldCategory | null;
  error_code: ErrorCode | null;
  schema_version: 1;
}

export const RECRUITMENT_SESSION_KEY = 'tutorlage.recruit.session';

export interface RecruitmentContext {
  visitorId: string;
  sessionId: string;
  sourceKind: string | null;
  campaignTag: string | null;
  experimentId: string | null;
  variantId: string | null;
  device: DeviceCategory;
}

export function buildRecruitmentPayload(name: RecruitmentEvent, page: RecruitmentPage, ctx: RecruitmentContext, detail: RecruitmentDetail = {}, eventId: string = randomId()): RecruitmentPayload {
  return {
    event_id: eventId,
    event_name: name,
    visitor_id: ctx.visitorId,
    session_id: ctx.sessionId,
    source_kind: ctx.sourceKind,
    campaign_tag: ctx.campaignTag,
    experiment_id: ctx.experimentId,
    variant_id: ctx.variantId,
    page,
    device: ctx.device,
    step_id: detail.step_id ?? null,
    field_category: detail.field_category ?? null,
    error_code: detail.error_code ?? null,
    schema_version: 1,
  };
}

const local = (): (TeachStore & { removeItem?(key: string): void }) | null => {
  try {
    return window.localStorage;
  } catch {
    return null;
  }
};

// One id per browser tab session (sessionStorage): it tells two visits by the same browser apart. Random, nothing else in it.
function sessionId(): string {
  try {
    const kept = window.sessionStorage.getItem(RECRUITMENT_SESSION_KEY);
    if (isUuid(kept)) return kept;
    const fresh = randomId();
    window.sessionStorage.setItem(RECRUITMENT_SESSION_KEY, fresh);
    return fresh;
  } catch {
    return randomId();
  }
}

// Null when this browser is not counted: ?nocount=1, a scripted browser, or a tester's preview.
export function recruitmentContext(): RecruitmentContext | null {
  try {
    const s = local();
    if (countingSwitchedOff(window.location.search, s) || looksLikeBot(navigator) || previewIsOn(s)) return null;
    const first = storedSource(s);
    const assignment = keptSide(s);
    return {
      visitorId: getVisitorId(s),
      sessionId: sessionId(),
      sourceKind: first?.source ?? null,
      campaignTag: first && (first.source === 'tag' || first.source === 'tutor') ? first.tag : null,
      experimentId: assignment?.e ?? null,
      variantId: assignment?.v ?? null,
      device: deviceCategory(window.innerWidth),
    };
  } catch {
    return null;
  }
}

// The events sent once per page load at most (a refresh is a new page load; the report counts people, not loads).
const sentThisLoad = new Set<string>();

export type RecruitmentSender = (payload: RecruitmentPayload) => Promise<unknown>;

function plainSender(): RecruitmentSender | null {
  const url = String(import.meta.env.VITE_SUPABASE_URL ?? '').replace(/\/+$/, '');
  const key = String(import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY ?? '');
  if (!url || !key) return null;
  return (payload) =>
    fetch(`${url}/rest/v1/rpc/log_recruitment_event`, {
      method: 'POST',
      keepalive: true, // still delivered when the click opens the next page
      headers: { apikey: key, Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_event: payload }),
    });
}

let sender: RecruitmentSender | null | undefined;
/** Tests only: replace the network call. */
export function setRecruitmentSender(s: RecruitmentSender | null): void {
  sender = s;
}

export function trackRecruitment(name: RecruitmentEvent, page: RecruitmentPage, detail: RecruitmentDetail = {}, options: { oncePerLoad?: boolean } = {}): void {
  try {
    if (options.oncePerLoad) {
      const k = `${name}:${detail.step_id ?? ''}`;
      if (sentThisLoad.has(k)) return;
      sentThisLoad.add(k);
    }
    const ctx = recruitmentContext();
    if (!ctx) return;
    if (sender === undefined) sender = plainSender();
    if (!sender) return;
    void sender(buildRecruitmentPayload(name, page, ctx, detail)).catch(() => undefined);
  } catch {
    // Counting must never disturb the page.
  }
}

// The sign-up's error message, as a fixed code (never the message itself, which can hold what the person typed).
export function signUpFaultCode(message: string | null | undefined, status?: number): ErrorCode {
  const m = String(message ?? '');
  if (/database error/i.test(m)) return 'account_refused';
  if (status === 429 || /rate limit|too many/i.test(m)) return 'rate_limited';
  if (/sending|confirmation email|smtp/i.test(m)) return 'email_not_sent';
  if ((status ?? 0) >= 500) return 'server_error';
  return 'other';
}
