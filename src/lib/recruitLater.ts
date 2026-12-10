// The recruitment counts (recruitmentAnalytics.ts), loaded only when the first count is sent, after the page has drawn. /teach is the page an
// advert lands on: its first paint must not wait for the counting code (measured 10 Dec 2026: about 100 ms on a slow phone when loaded up front).
// The counts keep their order: every call waits for the same single download. A failed download is swallowed, like every other counting failure.
import type { RecruitmentDetail, RecruitmentEvent, RecruitmentPage } from './recruitmentAnalytics';

let loading: Promise<typeof import('./recruitmentAnalytics')> | null = null;

export function trackRecruitmentLater(name: RecruitmentEvent, page: RecruitmentPage, detail: RecruitmentDetail = {}, options: { oncePerLoad?: boolean } = {}): void {
  try {
    loading ??= import('./recruitmentAnalytics');
    loading.then((m) => m.trackRecruitment(name, page, detail, options), () => { loading = null; });
  } catch {
    // Counting must never disturb the page.
  }
}
