import type { SupabaseClient } from '@supabase/supabase-js';

// The tutor's price on requests, and a price the family names (PM line 128 F4), switched off until the PM says. The database decides what a request costs
// (migration 20261216100000: request_price_options, guard_session_request_insert); this only shows it before the request is sent.
// tutorPrice: what a request to this tutor costs an hour, when they have a price of their own. named: a price may be named, from min to max rand an hour.
export interface RequestPriceOptions { tutorPrice: number | null; named: boolean; min: number; max: number }

export const REQUEST_PRICE_COPY = {
  tutorPrice: (name: string | undefined, price: number) => `${name ? `${name}’s price` : 'This tutor’s price'}: R${price} an hour.`,
  label: 'Name your own price (optional)',
  // The hint is one line; the rest is behind "More" on a small screen (PM line 151 follow-up: Search must show without scrolling at 1280 x 585). All the words are kept.
  helpShort: (min: number, max: number) => `Rand an hour, from R${min} to R${max - 1}.`,
  helpMore: (max: number) => `A tutor accepts it or leaves it, so fewer may accept a lower price. Leave empty to pay R${max}. Discount codes do not apply to a price you name.`,
  more: 'More',
  less: 'Less',
  help: (min: number, max: number) => `Rand an hour, from R${min} to R${max - 1}. A tutor accepts it or leaves it, so fewer may accept a lower price. Leave empty to pay R${max}. Discount codes do not apply to a price you name.`,
  chosen: (price: number) => `You are offering R${price} an hour.`,
  wrong: (min: number, max: number) => `Name a whole-rand price from R${min} to R${max - 1}, or leave it empty.`,
  anyone: (price: number) => `Sent to any tutor, this lesson costs R${price} an hour.`,
  tutorSees: (price: number) => `The family named this price: R${price} an hour. Accept it or leave it.`,
} as const;

// null: closed (switched off, an older database, or an answer that makes no sense).
export function parseRequestPriceOptions(raw: unknown): RequestPriceOptions | null {
  const d = raw as Record<string, unknown> | null;
  if (!d || d.open !== true) return null;
  const min = Number(d.min);
  const max = Number(d.max);
  if (!Number.isInteger(min) || !Number.isInteger(max) || min < 1 || max < min) return null;
  const own = d.tutor_price === null || d.tutor_price === undefined ? null : Number(d.tutor_price);
  const tutorPrice = own !== null && Number.isInteger(own) && own > 0 ? own : null;
  const named = d.named === true && max > min;
  return tutorPrice === null && !named ? null : { tutorPrice, named, min, max };
}

// What was typed in the price box: nothing (null), a price to offer, or something that cannot be sent ('wrong'). The most the request would cost anyway counts
// as nothing named.
export function readNamedPrice(text: string, options: RequestPriceOptions | null): number | null | 'wrong' {
  if (!options?.named) return null;
  const t = text.trim().replace(/^[Rr]\s*/, '');
  if (t === '') return null;
  if (!/^\d{1,5}$/.test(t)) return 'wrong';
  const n = Number(t);
  if (n === options.max) return null;
  return n >= options.min && n < options.max ? n : 'wrong';
}

export async function fetchRequestPriceOptions(db: Pick<SupabaseClient, 'rpc'>, levelId: string, tutorId: string | null): Promise<RequestPriceOptions | null> {
  try {
    const { data, error } = await db.rpc('request_price_options', { p_level: levelId, p_tutor: tutorId });
    return error ? null : parseRequestPriceOptions(data);
  } catch {
    return null;
  }
}

// For a tutor's list of requests: which of them carry a price the family named. Any doubt: none, and the list is shown as before.
export async function fetchFamilyNamed(db: Pick<SupabaseClient, 'rpc'>): Promise<Map<string, number>> {
  try {
    const { data, error } = await db.rpc('family_named_requests');
    if (error || !Array.isArray(data)) return new Map();
    return new Map((data as { id: string; price_rand: number }[]).filter((d) => typeof d?.id === 'string' && Number(d.price_rand) > 0).map((d) => [d.id, Number(d.price_rand)]));
  } catch {
    return new Map();
  }
}
