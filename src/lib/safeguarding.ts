import type { SupabaseClient } from '@supabase/supabase-js';

export const SAFEGUARDING_COPY = {
  title: 'Safeguarding and the code of conduct',
  help: 'Needed before any subject can be approved, because you may teach learners under 18. Read the module, answer the short check and agree to the code. About 10 minutes.',
  done: 'Done. You have passed the safeguarding check and agreed to the code of conduct.',
  open: 'Read it and answer the check',
  close: 'Close for now',
} as const;

// Done means both: the Module 7 check passed and the code of conduct agreed (the database's own rule, tier1_training_complete).
export function safeguardingDone(rows: { module: number; result: string | null; conduct_accepted_at: string | null }[]): boolean {
  return rows.some((r) => r.module === 7 && (r.result === 'pass' || r.result === 'complete') && !!r.conduct_accepted_at);
}

export async function fetchSafeguardingDone(db: Pick<SupabaseClient, 'from'>, tutorId: string): Promise<boolean> {
  const { data, error } = await db.from('tier1_training').select('module, result, conduct_accepted_at').eq('tutor_id', tutorId);
  if (error) throw error;
  return safeguardingDone((data ?? []) as { module: number; result: string | null; conduct_accepted_at: string | null }[]);
}
