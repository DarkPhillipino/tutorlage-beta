// THE TEACHING PAGE's facts (PM, 9 Dec 2026, from the CEO's "Teaching Page Redesign" specification). The pure half: no browser, no Supabase, so a script can run it.
// Every figure and tick is read from the account; nothing here makes a number up or ticks a box that has not happened.
import { DAY_SHORT, WEEK_ORDER, fromMinutes, rangesForDay, type AvailabilityRow } from './availabilityPlan';
import type { PayoutAccount } from '../types';

// ---- Grow on Tutorlage (the sidebar card) ----

export interface GrowthFacts {
  // The tutor has been verified by Tutorlage.
  verified: boolean;
  // At least one subject has been added (waiting for approval counts as added: the step is "add subjects", not "be approved").
  hasSubjects: boolean;
  hasAvailability: boolean;
  // At least one session has ever been booked with this tutor (upcoming, or finished).
  hasBooking: boolean;
}

export interface GrowthStep { id: 'verify' | 'subjects' | 'availability' | 'booking'; label: string; done: boolean }

// "Reflect actual progress; zero sessions does not justify a completed first-booking tick."
export function growthSteps(f: GrowthFacts): GrowthStep[] {
  return [
    { id: 'verify', label: 'Verify your account', done: f.verified },
    { id: 'subjects', label: 'Add subjects & grades', done: f.hasSubjects },
    { id: 'availability', label: 'Set your availability', done: f.hasAvailability },
    { id: 'booking', label: 'Get your first booking', done: f.hasBooking },
  ];
}

// ---- The seven availability tiles ----

export interface AvailabilityTile {
  day: number;
  label: string;
  open: boolean;
  // "09:00–17:00"; the first range of the day, or "—" when closed.
  times: string;
  // More ranges than the one shown (a second time on the same day).
  more: number;
  // Said aloud for a screen reader: "Monday, 09:00 to 17:00" or "Tuesday, closed".
  spoken: string;
}

const LONG_DAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

// Monday first (the order the editor uses). A day is open when it has at least one weekly time.
export function availabilityTiles(rows: AvailabilityRow[]): AvailabilityTile[] {
  return WEEK_ORDER.map((day) => {
    const ranges = rangesForDay(rows, day);
    const first = ranges[0];
    const times = first ? `${fromMinutes(first.start)}–${fromMinutes(first.end)}` : '—';
    const more = Math.max(0, ranges.length - 1);
    const spoken = first
      ? `${LONG_DAYS[day]}, ${fromMinutes(first.start)} to ${fromMinutes(first.end)}${more ? `, and ${more} more time${more === 1 ? '' : 's'}` : ''}`
      : `${LONG_DAYS[day]}, closed`;
    return { day, label: DAY_SHORT[day], open: !!first, times, more, spoken };
  });
}

// ---- The documents summary ----

export interface DocFact { documentType: string; status: string | null }

export interface DocRow { documentType: string; label: string; state: 'approved' | 'waiting' | 'rejected' }

const DOC_LABELS: Record<string, string> = {
  identity_doc: 'ID document or passport',
  nrso_clearance: 'Sex offenders register clearance',
  child_protection_register_clearance: 'Child Protection Register clearance',
  police_clearance: 'Police clearance',
  subject_results: 'Subject results (matric or university)',
  matric_certificate: 'Matric certificate',
  university_transcript: 'University transcript',
  practicum_letter: 'Teaching practicum letter',
  teaching_qualification: 'Teaching qualification',
  proof_of_experience: 'Proof of experience',
  sace_certificate: 'SACE registration',
  marking_appointment_letter: 'Exam marking appointment',
  proof_of_address: 'Proof of address',
};

export const docLabel = (type: string): string => DOC_LABELS[type] ?? type.replace(/_/g, ' ');

// One row for each kind of document the tutor has sent. If a kind has been sent twice, the best answer counts (an approved one beats a rejected older one), because the
// tutor may have replaced a rejected document, and the rejected one is not what the page should lead with. `facts` come newest first.
export function docRows(facts: DocFact[]): DocRow[] {
  const rank = { approved: 2, waiting: 1, rejected: 0 } as const;
  const stateOf = (s: string | null): DocRow['state'] => (s === 'verified' ? 'approved' : s === 'rejected' ? 'rejected' : 'waiting');
  const best = new Map<string, DocRow>();
  for (const f of facts) {
    const row: DocRow = { documentType: f.documentType, label: docLabel(f.documentType), state: stateOf(f.status) };
    const had = best.get(f.documentType);
    if (!had || rank[row.state] > rank[had.state]) best.set(f.documentType, row);
  }
  return [...best.values()];
}

export function docSummary(rows: DocRow[]): { approved: number; total: number } {
  return { approved: rows.filter((r) => r.state === 'approved').length, total: rows.length };
}

// ---- Small figures ----

// A tutor nobody has rated shows "Not yet rated", never 0.00.
export function ratingFigure(rating: number, reviews: number): string {
  return reviews > 0 && Number.isFinite(rating) && rating > 0 ? rating.toFixed(2) : 'Not yet rated';
}

// The part of the slider track that is filled, 0 to 100, from the real price and the real bounds.
export function fillPercent(value: number, min: number, max: number): number {
  if (!(max > min)) return 100;
  return Math.max(0, Math.min(100, ((value - min) / (max - min)) * 100));
}

// ---- The weekly total (implementation specification, 11 Dec 2026, section 7.5) ----

// Hours a week from the SAVED weekly times: each day's times are joined where they overlap, so two overlapping times are not counted twice. Rounded to the quarter hour.
export function weeklyHours(rows: AvailabilityRow[]): number {
  let minutes = 0;
  for (const day of WEEK_ORDER) {
    const ranges = [...rangesForDay(rows, day)].sort((a, b) => a.start - b.start);
    let runStart = -1;
    let runEnd = -1;
    for (const r of ranges) {
      if (r.end <= r.start) continue;
      if (r.start > runEnd) {
        if (runEnd > runStart) minutes += runEnd - runStart;
        runStart = r.start;
        runEnd = r.end;
      } else if (r.end > runEnd) runEnd = r.end;
    }
    if (runEnd > runStart) minutes += runEnd - runStart;
  }
  return Math.round(minutes / 15) / 4;
}

// "40 hours", "1 hour", "7.5 hours".
export function hoursLabel(hours: number): string {
  const n = Number.isInteger(hours) ? String(hours) : String(hours).replace(/0+$/, '');
  return `${n} hour${hours === 1 ? '' : 's'}`;
}

// Days a week with at least one weekly time.
export function openDayCount(rows: AvailabilityRow[]): number {
  return WEEK_ORDER.filter((day) => rangesForDay(rows, day).length > 0).length;
}

// ---- Teaching status rows (section 7.4) ----

export type StatusTone = 'good' | 'neutral' | 'warn' | 'bad';

// The bank row says only what the payout account record says. Saved in test mode is never "verified" (section 7.4).
export function bankStatus(account: PayoutAccount | null): { text: string; tone: StatusTone } {
  if (!account) return { text: 'Not added', tone: 'warn' };
  switch (account.validationStatus) {
    case 'validated': return { text: 'Verified with your bank', tone: 'good' };
    case 'recorded_test_mode': return { text: 'Not bank-verified (test mode)', tone: 'warn' };
    case 'bank_not_supported': return { text: 'Bank not supported', tone: 'warn' };
    case 'refuted': return { text: 'Bank did not confirm it', tone: 'bad' };
    default: return { text: 'Saved, not checked', tone: 'neutral' };
  }
}
