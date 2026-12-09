// The words on the price ladder (CEO, 17 Oct 2026: "apply all 16 tier prices on the right side ... show the message on each tier
// that shows the experience of each tier, their ratings etc. all the things we require as the minimum"). Every requirement shown is
// read from the database's own table (sub_tier_definitions), the same numbers fn_recalculate_tutor_tier uses to move a tutor up,
// so the page can never promise a level the rules do not enforce. Pure functions: tested by scripts/dev/price-ladder-test.ts.

import { formatRateRange } from './format';

// One of the 16 levels with its price and the minimums a tutor must have reached to be at it.
export interface LadderRow {
  id: string; // '1A' to '4D'
  tierId: number;
  tierName: string;
  tierQuote: string;
  price: number; // per hour
  currencyCode: string;
  minHours: number;
  minRating: number;
  minRepeatRatePct: number;
  minReviews: number;
  minUpliftStudents: number;
  requiredUpliftPct: number;
  // What can start a tutor at this level without the record above (the credential route): the names of the credentials that the
  // admin app sets to this level (credential_definitions.label). Empty for a level no credential reaches.
  credentials: string[];
}

// Tiers whose levels are kept off the learner's price page until a real tutor is in the tier (CEO, 20 Oct 2026: "hide the distinction
// strategists price list for the learners, we'll show it when tutors reach that stage"; 9 Dec 2026: the same for Advanced, tier 3, as
// well as Expert, tier 4, "when someone reaches any of those levels the level reached will show up on the website"). The numbers are
// tier_definitions.id. Empty this list to show every tier at once.
export const TIERS_HIDDEN_UNTIL_REACHED: readonly number[] = [3, 4];

// The ladder a learner sees: every level, except the levels of a hidden tier that no real tutor is in yet. tutorsInTier is how many
// real tutors are in each tier (a tier missing from it counts as none, so an unreadable count keeps the tier hidden). The moment one
// real tutor reaches a hidden tier its levels appear, with no change to the code or the database.
export function visibleLadder(rows: LadderRow[], tutorsInTier: ReadonlyMap<number, number>): LadderRow[] {
  return rows.filter((row) => !TIERS_HIDDEN_UNTIL_REACHED.includes(row.tierId) || (tutorsInTier.get(row.tierId) ?? 0) > 0);
}

// A tier as one card on the first price screen (CEO, 9 Dec 2026): its name, its one line, and the range of its own levels' prices. The
// range is worked out from the level prices read from the database, never typed here, so a price change moves it.
export interface TierGroup {
  tierId: number;
  name: string;
  quote: string;
  minPrice: number;
  maxPrice: number;
  currencyCode: string;
  levels: LadderRow[];
}

// The tiers of the rows it is given, in order, one group each (the rows are already limited to the visible tiers).
export function tierGroups(rows: LadderRow[]): TierGroup[] {
  const groups: TierGroup[] = [];
  for (const row of rows) {
    let group = groups.find((g) => g.tierId === row.tierId);
    if (!group) {
      group = { tierId: row.tierId, name: row.tierName, quote: row.tierQuote, minPrice: row.price, maxPrice: row.price, currencyCode: row.currencyCode, levels: [] };
      groups.push(group);
    }
    group.levels.push(row);
    group.minPrice = Math.min(group.minPrice, row.price);
    group.maxPrice = Math.max(group.maxPrice, row.price);
  }
  return groups.sort((a, b) => a.tierId - b.tierId);
}

// "R50 - R150 per hour" (formatRateRange's wording; the same rand symbol as the levels below it).
export function tierRangeLine(group: TierGroup, symbol: string): string {
  return `${formatRateRange(group.minPrice, group.maxPrice, symbol)} per hour`;
}

// The line above them. The list itself is read from the database, so the page always agrees with what the admin app sets
// (CEO, 17 Oct 2026: the tiers and what starts a tutor at one are defined in the admin app).
export const CREDENTIAL_LEAD = 'A tutor can also start at this level with:';

// 4.80 reads "4.8", 4.85 reads "4.85" (trailing zeros dropped).
const trim = (n: number) => String(Number(n.toFixed(2)));

// The minimums, in plain words, in the order a person would weigh them. Only the ones that matter at that level are listed; the first
// level has none, because every tutor starts there.
export function requirementLines(row: LadderRow): string[] {
  const lines: string[] = [];
  if (row.minHours > 0) lines.push(`${row.minHours} or more hours taught on Tutorlage`);
  if (row.minRating > 0) lines.push(`Rated ${trim(row.minRating)} or higher`);
  if (row.minRepeatRatePct > 0) lines.push(`At least ${trim(row.minRepeatRatePct)}% of their learners have booked them again`);
  if (row.minReviews > 0) lines.push(`${row.minReviews} or more reviews`);
  if (row.requiredUpliftPct > 0) {
    lines.push(
      row.minUpliftStudents > 0
        ? `Their learners' marks are up by an average of ${trim(row.requiredUpliftPct)}% or more (measured for at least ${row.minUpliftStudents} learners)`
        : `Their learners' marks are up by an average of ${trim(row.requiredUpliftPct)}% or more`,
    );
  }
  return lines;
}

// The line above the minimums.
export const FIRST_LEVEL_LINE = 'Every tutor starts here, new to Tutorlage and building their record. No minimum yet.';
export const MINIMUMS_LEAD = 'To be at this level a tutor has:';

// A tutor can take any request priced at or below their own level, so tutors at higher levels count towards the tally of every
// lower level (CEO, 17 Oct 2026). The database does this (available_price_levels counts every eligible tutor whose level's rate is
// at or above the level's), and the tutor's request list and the accept step use the same rule. The page does NOT explain it in
// words (CEO, 17 Oct 2026, a few hours later: the line above the ladder was removed as obvious to a buyer).

// How many tutors can take a request at this level (this level or above), in words.
export function availabilityLine(tutors: number | null): string | null {
  if (tutors === null) return null;
  if (tutors <= 0) return 'No tutor at this level yet';
  return tutors === 1 ? '1 tutor can take this' : `${tutors} tutors can take this`;
}

// What the request card says once a level is chosen (the count is of tutors at this level or above).
export function chosenLevelLine(tutors: number): string {
  if (tutors <= 0) {
    return 'No tutor is at this level or above yet. You can still send the request: it waits up to 48 hours and you are charged only if a tutor accepts.';
  }
  return tutors === 1 ? '1 tutor at this level or above can take this request' : `${tutors} tutors at this level or above can take this request`;
}
