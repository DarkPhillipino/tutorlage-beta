import type { SupabaseClient } from '@supabase/supabase-js';
import { formatSaDate } from './saTime';
import { randExact } from './wallet';

// A tutor's own price (PM line 128 F2), switched off until the PM says. The database decides the range and our rand (migration 20261213110000:
// my_price_options, set_my_price); this only shows what a price would mean while the slider moves, with the database's own rule: OUR RAND slides evenly
// between the two nearest level prices and is charged to the cent.
export interface PricePoint { price: number; rand: number }
// changeDays: how often a price may be changed (0: no limit, or an older database). changeFrom: the day the tutor may change again, null when they may now.
export interface PriceOptions { level: string; min: number; max: number; chosen: number | null; points: PricePoint[]; changeDays: number; changeFrom: string | null }

export const PRICE_COPY = {
  // The Teaching page's Subjects & pricing tab (CEO's specification, 11 Dec 2026, section 9): a typed price kept in step with the slider, the breakdown in rows, the policy in its own panel.
  title: 'Your hourly rate',
  help: 'Set what learners pay for a one-hour lesson booked directly from your teaching page.',
  field: 'Hourly lesson price (R)',
  min: (min: number) => `R${min} minimum`,
  max: (max: number) => `R${max} level maximum`,
  pays: 'Learner pays',
  commission: (pct: number) => `Tutorlage commission (${pct}%)`,
  receive: 'You receive',
  perLesson: 'Per one-hour lesson',
  invalid: (min: number, max: number) => `Enter a whole-rand price between R${min} and R${max}.`,
  policyTitle: 'Price change policy',
  limit: (days: number) => `You can change your hourly rate once every ${days} days. Returning to your level price also counts as a change.`,
  locked: (day: string) => `You changed your hourly rate recently. You can change it again from ${formatSaDate(day)}.`,
  keep: 'Existing lesson requests retain their original price. Requests submitted by price level are unaffected.',
  save: 'Save hourly rate',
  level: 'Use my level price',
  saved: 'Saved.',
  confirmTitle: 'Confirm hourly rate change',
  confirmLead: 'Review your new rate before saving.',
  current: 'Current hourly rate',
  next: 'New hourly rate',
  confirmCommission: 'Tutorlage commission',
  confirmReceive: 'You receive per hour',
  confirmLimit: (days: number) => `Once confirmed, your hourly rate cannot be changed again for ${days} days.`,
  cancel: 'Cancel',
  confirm: 'Confirm change',
} as const;

// A typed price: whole rand only, within the range (the database takes whole rand). null for anything else: blank, cents, letters, out of range.
export function priceFromText(text: string, min: number, max: number): number | null {
  const t = text.trim();
  if (!/^\d{1,6}$/.test(t)) return null;
  const n = Number(t);
  return n >= min && n <= max ? n : null;
}

// null: not open (switched off, not approved, a level with no price), an older database, or an answer that makes no sense.
export function parsePriceOptions(raw: unknown): PriceOptions | null {
  const d = raw as Record<string, unknown> | null;
  if (!d || d.open !== true || !Array.isArray(d.points)) return null;
  const min = Number(d.min);
  const max = Number(d.max);
  const points = (d.points as { price?: unknown; rand?: unknown }[])
    .map((p) => ({ price: Number(p.price), rand: Number(p.rand) }))
    .filter((p) => p.price > 0 && p.rand > 0)
    .sort((a, b) => a.price - b.price);
  if (!(min > 0) || !(max > min) || points.length === 0) return null;
  const chosen = d.chosen === null || d.chosen === undefined ? null : Number(d.chosen);
  const changeDays = Number(d.change_days) > 0 ? Math.floor(Number(d.change_days)) : 0;
  const changeFrom = typeof d.change_from === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(d.change_from) ? d.change_from : null;
  return { level: String(d.level ?? ''), min: Math.ceil(min), max: Math.floor(max), chosen: chosen !== null && chosen >= min && chosen <= max ? chosen : null, points, changeDays, changeFrom };
}

// What a one-hour lesson at a whole-rand price means, worked in whole numbers so a half cent rounds up exactly as the database rounds it: our commission,
// the percentage it is of the price, and what the tutor receives. null outside the level prices.
export function splitOf(points: PricePoint[], price: number): { ours: number; pct: number; yours: number } | null {
  const lo = [...points].reverse().find((p) => p.price <= price);
  const hi = points.find((p) => p.price >= price);
  if (!lo || !hi) return null;
  const unit = 10000; // a level's rand has at most four decimals
  const loUnits = Math.round(lo.rand * unit);
  const span = hi.price - lo.price || 1;
  const top = loUnits * span + (price - lo.price) * (Math.round(hi.rand * unit) - loUnits); // our rand x unit x span
  const halfUp = (a: number, b: number) => Math.floor((2 * a + b) / (2 * b));
  const oursCents = halfUp(top, span * (unit / 100));
  return { ours: oursCents / 100, pct: halfUp(top * 100 * 100, span * unit * price) / 100, yours: (price * 100 - oursCents) / 100 };
}

// F3: the slider stays closed to a tutor who has not accepted the Terms that carry own prices; the database then says so (needs_terms), and the Teaching page
// shows one accept line where the slider would be. Nothing is shown while the database has nothing to accept, or an older database does not say.
export interface PriceState { options: PriceOptions | null; needsTerms: boolean }
export function parsePriceState(raw: unknown): PriceState {
  const options = parsePriceOptions(raw);
  const needsTerms = !options && (raw as Record<string, unknown> | null)?.needs_terms === true;
  return { options, needsTerms };
}
export const PRICE_TERMS_COPY = {
  title: 'Set your own price',
  line: 'Choose what families pay, up to your level’s price. First accept our updated Terms of Service and Privacy Policy: they explain how your price and our commission work.',
  terms: 'Read the Terms of Service',
  privacy: 'Read the Privacy Policy',
  accept: 'I accept the new Terms and Privacy Policy',
  saving: 'Saving…',
  failed: 'We could not save that. Check your connection and try again.',
} as const;
export async function fetchPriceState(db: Pick<SupabaseClient, 'rpc'>): Promise<PriceState> {
  const { data, error } = await db.rpc('my_price_options');
  return error ? { options: null, needsTerms: false } : parsePriceState(data);
}

export async function fetchPriceOptions(db: Pick<SupabaseClient, 'rpc'>): Promise<PriceOptions | null> {
  const { data, error } = await db.rpc('my_price_options');
  return error ? null : parsePriceOptions(data);
}

export async function saveMyPrice(db: Pick<SupabaseClient, 'rpc'>, price: number | null): Promise<PriceOptions | null> {
  const { data, error } = await db.rpc('set_my_price', { p_price: price });
  if (error) throw error;
  return parsePriceOptions(data);
}
