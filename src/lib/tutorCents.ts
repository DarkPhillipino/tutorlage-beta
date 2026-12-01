// A tutor's figures to the cent (PM line 128 F2, switched off until the PM says): the pure half (no browser, no Supabase), so
// scripts/dev/tutor-cents-test.ts runs it. The database decides every figure (migration 20261213100000: my_tutor_cents); this only shows it.
import { randExact } from './wallet';

export interface TutorCentsClient {
  rpc: (fn: string, args?: Record<string, unknown>) => PromiseLike<{ data: unknown; error: { message?: string; code?: string } | null }>;
}

export type CentsKind = 'session_credit' | 'refund' | 'refund_reversal' | 'closing_round_up';
export interface CentsLine { at: string; kind: CentsKind; amount: number; walletRand: number; carryAfter: number; lessonStart: string | null }
export interface TutorCents { carryCents: number; lines: CentsLine[] }

const KINDS: CentsKind[] = ['session_credit', 'refund', 'refund_reversal', 'closing_round_up'];
const num = (v: unknown): number => (Number.isFinite(Number(v)) ? Number(v) : 0);

// null: nothing has ever been worked to the cent for this tutor, a database without it, or an answer that makes no sense. The card then shows nothing.
export function parseTutorCents(data: unknown): TutorCents | null {
  const d = data as Record<string, unknown> | null;
  if (!d || typeof d !== 'object' || !Array.isArray(d.lines)) return null;
  const carry = num(d.carry_cents);
  const lines = (d.lines as Record<string, unknown>[])
    .filter((l) => !!l && KINDS.includes(l.kind as CentsKind))
    .map((l) => ({
      at: typeof l.at === 'string' ? l.at : '', kind: l.kind as CentsKind, amount: num(l.amount), walletRand: num(l.wallet_rand), carryAfter: num(l.carry_after),
      lessonStart: typeof l.lesson_start === 'string' ? l.lesson_start : null,
    }));
  return { carryCents: carry >= 0 && carry <= 99 ? carry : 0, lines };
}

export async function fetchTutorCents(client: TutorCentsClient): Promise<TutorCents | null> {
  try {
    const { data, error } = await client.rpc('my_tutor_cents');
    return error ? null : parseTutorCents(data);
  } catch {
    return null;
  }
}

export const CENTS_COPY = {
  title: 'Your exact amounts',
  carried: (cents: number) => `Cents carried: ${cents}c`,
  what: 'Your balance is in whole rand. The cents left over are kept for you and are added once they make a rand. If you close your account, they are rounded up to R1.',
  lineTitle: (kind: CentsKind) =>
    kind === 'session_credit' ? 'Your share of a lesson' : kind === 'refund' ? 'Given back to you' : kind === 'refund_reversal' ? 'Taken back after a refund' : 'Rounded up when the account closed',
  // What moved in the balance for it, and what is carried afterwards.
  line: (l: CentsLine) =>
    `${l.walletRand === 0 ? 'Nothing moved in your balance' : l.walletRand > 0 ? `${randExact(l.walletRand)} added to your balance` : `${randExact(-l.walletRand)} taken from your balance`}; ${l.carryAfter}c carried.`,
  amount: (l: CentsLine) => `${l.amount > 0 ? '+' : ''}${randExact(l.amount)}`,
} as const;
