// NO REFUND FOR A FAMILY CANCELLING ON THE DAY OF THE LESSON (CEO, 28 Nov 2026): the pure half (no browser, no Supabase), so
// scripts/dev/same-day-cancel-test.ts runs it. The database decides (migration 20261128200000_same_day_cancel.sql): the rule covers a lesson whose
// request was made after its payer accepted the Terms version below or a later one; "the day" starts at 00:00 South African time on the lesson's date;
// and it keeps no money unless the family confirmed after being told.
import { rand0 } from './wallet';

// The first Terms version that carries the rule. The database holds the same value in the setting same_day_cancel_since_terms_version.
export const SAME_DAY_TERMS_VERSION = '2026-11-29';

// The Terms' own words (Part A, section 8). Change them only together with the Terms.
export const CANCEL_RULE_SENTENCE =
  'Cancel before the day of the lesson and the full price goes back to your credit at once; cancel on the day and there is no refund, unless something serious came up that you can prove, such as a death or a stay in hospital.';

// What an account that has not recorded those Terms is still under (the words used before the rule).
export const EARLIER_CANCEL_SENTENCE =
  'Until a session starts, you can cancel it yourself from your sessions list and the full price goes back to your credit at once.';
export const cancelSentence = (earlier: boolean): string => (earlier ? EARLIER_CANCEL_SENTENCE : CANCEL_RULE_SENTENCE);

export const SAME_DAY_COPY = {
  // beside a booking whose lesson is today
  today: 'This lesson is today: once it is booked, cancelling gives no refund.',
  // the cancel button
  beforeDay: 'From the day of the lesson there is no refund.',
  lateQuestion: (price: number) =>
    `Cancel today? There is no refund: ${price > 0 ? rand0(price) : 'the price'} is not returned, because it is the day of the lesson. If something serious happened that you can prove, such as a death or a stay in hospital, email support@tutorlage.com with the proof.`,
  lateYes: 'Cancel without a refund',
  keep: 'Keep it',
} as const;

// my_pending_acceptances(): true when the Terms waiting to be accepted carry the rule.
export function offersCancelRule(pending: unknown): boolean {
  return Array.isArray(pending) && pending.some((row) => {
    const r = (row ?? {}) as { document?: unknown; version?: unknown };
    return r.document === 'terms' && typeof r.version === 'string' && r.version >= SAME_DAY_TERMS_VERSION;
  });
}

// The account's accepted Terms rows: true when one of them is a version that carries the rule.
export function coveredByRule(rows: unknown): boolean {
  return Array.isArray(rows) && rows.some((row) => {
    const version = (row as { version?: unknown } | null)?.version;
    return typeof version === 'string' && version >= SAME_DAY_TERMS_VERSION;
  });
}

// The South African calendar day of a moment, "2026-11-28" (UTC+2 all year).
export const saDay = (ms: number = Date.now()): string => new Date(ms + 2 * 3_600_000).toISOString().slice(0, 10);

export interface CancelTerms { ruleApplies: boolean; noRefundNow: boolean; priceRand: number }

// THE FAMILY'S CANCELLED LIST: which of these lessons were cancelled on the day and not refunded (my_unrefunded_cancellations). Any doubt: none, and the
// list reads as before.
export async function fetchNotRefunded(client: { rpc: (fn: string, args: Record<string, unknown>) => PromiseLike<{ data: unknown; error: unknown }> }, ids: string[]): Promise<Set<string>> {
  if (ids.length === 0) return new Set();
  try {
    const { data, error } = await client.rpc('my_unrefunded_cancellations', { p_sessions: ids.slice(0, 500) });
    if (error || !Array.isArray(data)) return new Set();
    return new Set((data as { session_id?: unknown }[]).map((d) => d.session_id).filter((x): x is string => typeof x === 'string'));
  } catch {
    return new Set();
  }
}
export const cancelledWords = (status: string, notRefunded: boolean): string => (status === 'cancelled_by_tutor' ? 'cancelled by the tutor' : notRefunded ? 'cancelled on the day · not refunded' : 'cancelled');

// One row of my_cancel_terms(). null = nothing known (not this person's lesson to lose money on, an older database, or a failed read): the screen
// then keeps its ordinary words, and the database still refuses to keep money that was not confirmed.
export function parseCancelTerms(data: unknown, sessionId: string): CancelTerms | null {
  if (!Array.isArray(data)) return null;
  const row = data.find((r) => (r as { session_id?: unknown } | null)?.session_id === sessionId) as
    { rule_applies?: unknown; no_refund_now?: unknown; price_rand?: unknown } | undefined;
  if (!row) return null;
  return { ruleApplies: row.rule_applies === true, noRefundNow: row.no_refund_now === true, priceRand: Number(row.price_rand) || 0 };
}

// The database's refusal when a late cancellation was not confirmed (cancel_session, detail late_no_refund).
export function isLateRefusal(e: unknown): boolean {
  return (e as { details?: unknown } | null)?.details === 'late_no_refund';
}
