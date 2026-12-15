// The tutor's "report a recipient concern" (CEO spec s44 to s47; migration 20261227130000). The database takes it from the lesson's own tutor only,
// closes the room, keeps the lesson from completing until an officer has reviewed it, and leaves the rating out meanwhile.
import { supabase } from './supabaseClient';

export const CONCERN_WORDS = {
  menuButton: 'Report an issue',
  menuItem: 'Incorrect or ineligible lesson recipient',
  menuOther: 'Something else: write to support@tutorlage.com',
  heading: 'Report recipient eligibility concern',
  lead: 'If the person attending this lesson appears to be different from the approved recipient, or you reasonably believe they do not satisfy the applicable safeguarding requirements, stop the lesson and report the concern.',
  choose: 'What is the concern?',
  explain: 'What you saw or heard (optional)',
  explainHint: 'Facts only. You are not asked to judge anyone’s age or health.',
  cancel: 'Cancel',
  send: 'End lesson and submit report',
  sending: 'Sending…',
  sentTitle: 'Report sent. The lesson has ended.',
  sent: 'Tutorlage will review it. Until the review is finished the lesson is not marked complete or paid, and a rating for it does not count. Nothing is held against you for stopping.',
  failed: 'The report could not be sent. Try again, or write to support@tutorlage.com.',
} as const;

export const CONCERN_TYPES = [
  { value: 'different_person', label: 'Recipient appears to be different from the approved person.' },
  { value: 'age_requirements', label: 'Recipient may not meet applicable age requirements.' },
  { value: 'unauthorised_person', label: 'Another person has joined without authorisation.' },
  { value: 'identity_unconfirmed', label: 'Recipient identity cannot be established.' },
  { value: 'other', label: 'Other safeguarding concern.' },
] as const;

export type ConcernType = (typeof CONCERN_TYPES)[number]['value'];

export interface ConcernClient {
  rpc: (fn: string, args?: Record<string, unknown>) => PromiseLike<{ data: unknown; error: { message?: string } | null }>;
}

export async function reportRecipientConcern(sessionId: string, type: ConcernType, description: string, client: ConcernClient = supabase as unknown as ConcernClient): Promise<void> {
  const { error } = await client.rpc('report_lesson_recipient_concern', { p_session: sessionId, p_type: type, p_description: description.trim() || null });
  if (error) throw new Error(error.message?.startsWith('A concern is reported') ? error.message : CONCERN_WORDS.failed);
}
