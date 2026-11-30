// THE BOUNTY DASHBOARD on the Teach screen (CEO, 30 Nov 2026): "Your bounties" are the requests sent straight to this tutor and not yet accepted (custom
// monthly packages too); the "Active bounty board" holds the open requests nobody has accepted that this tutor could accept. The database decides both
// (available_requests_for_tutor, as claim_session_request applies it); this only splits, orders and words them.
export const BOUNTY_COPY = {
  yours: 'Your bounties',
  board: 'Active bounty board',
  noneForYou: 'Nothing has been sent to you right now.',
  noneOpen: 'No open requests for you right now.',
} as const;

// How often the board asks again while it is open.
export const BOUNTY_REFRESH_MS = 30_000;

export function splitBounties<T extends { sentToYou: boolean; requestedStart: string }>(rows: T[]): { yours: T[]; board: T[] } {
  const byTime = (a: T, b: T) => Date.parse(a.requestedStart) - Date.parse(b.requestedStart);
  return { yours: rows.filter((r) => r.sentToYou).sort(byTime), board: rows.filter((r) => !r.sentToYou).sort(byTime) };
}
