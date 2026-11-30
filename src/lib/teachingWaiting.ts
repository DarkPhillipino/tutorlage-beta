// What on the Teaching page waits for the tutor, for the one line on the Teach screen (CEO, 30 Nov 2026: Teach shows mostly requests). Only things the
// tutor must press there: new Terms to accept for bookings from the public page, and a changed monthly plan agreement. Anything that cannot be asked
// says nothing.
import { offersNewTerms } from './pageConfirm';
import { fetchMyPublicProfile, type PublicPageClient } from './publicTutorPage';
import { fetchMyPlanSettings, type PlanClient } from './monthlyPlan';

export const WAITING_COPY = {
  terms: 'new Terms to accept',
  plans: 'the monthly plan agreement to accept again',
  line: (items: string[]) => `Waiting for you on your Teaching page: ${items.join(' and ')}.`,
  open: 'Open the Teaching page',
} as const;

export interface WaitingClient { rpc(fn: string, args?: Record<string, unknown>): PromiseLike<{ data: unknown; error: { message?: string; code?: string } | null }> }

export async function fetchTeachingWaiting(client: WaitingClient): Promise<string[]> {
  const items: string[] = [];
  try {
    const on = await client.rpc('my_page_books_on_confirm');
    if (!on.error && on.data !== true) {
      const pending = await client.rpc('my_pending_acceptances');
      if (!pending.error && offersNewTerms(pending.data)) {
        const me = await fetchMyPublicProfile(client as unknown as PublicPageClient);
        if (me?.isTutor && me.isPublic) items.push(WAITING_COPY.terms);
      }
    }
  } catch {
    // says nothing
  }
  try {
    const plans = await fetchMyPlanSettings(client as unknown as PlanClient);
    if (plans && plans.on && plans.agreementVersion && plans.agreedVersion !== plans.agreementVersion) items.push(WAITING_COPY.plans);
  } catch {
    // says nothing
  }
  return items;
}
