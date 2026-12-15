// SAFEGUARDING CONSENT WITHDRAWAL (PM line 199): what "Privacy and screening permissions" in the account window reads and does.
// Wording: the CEO's two PDFs (authorisation s4, withdrawal s4). No box has to be ticked to withdraw.
import type { SupabaseClient } from '@supabase/supabase-js';
import { plainError } from './safeguardingForm';

type Db = Pick<SupabaseClient, 'rpc'>;

export type AuthorisationText = { version: number; title: string; body: string };
export type ConsentState =
  | { show: false }
  | {
      show: true;
      status: 'GRANTED' | 'WITHDRAWN';
      version: number;
      accepted_at: string;
      typed_full_name: string;
      withdrawn_at: string | null;
      title: string;
      body: string;
      screening: string;
      review: 'WAITING' | 'NO_BASIS' | 'CAN_RELY' | null;
      restricted: boolean;
      current: AuthorisationText | null;
    };

export const CONSENT_COPY = {
  heading: 'Privacy and screening permissions',
  canWithdraw: 'You may withdraw your consent to applicable safeguarding screening activities at any time.',
  dialogTitle: 'Withdraw your consent?',
  dialogText: 'Tutorlage will stop screening activities that rely solely on your consent. We will review whether your existing teaching permissions can remain available.',
  // not "teaching protected recipients": that would suggest adult tutoring stays available, and it is not (CEO amendment, 14 Dec)
  mayAffect: ['Future safeguarding enquiries', 'Screening renewals', 'Taking new bookings and teaching lessons'],
  notChanged: ['Your Tutorlage account', 'Your qualifications and pricing level', 'Your existing earnings and reviews'],
  review: {
    WAITING: 'We are reviewing whether your existing teaching permissions can remain available.',
    NO_BASIS: 'We cannot rely on your screening without your consent.',
    CAN_RELY: 'We may still lawfully rely on your screening, so your teaching permissions stay as they were.',
  },
  // shown when bookings are restricted: the CEO's words, amendment section 8, not to be reworded
  restrictedMessage: [
    'Your screening consent has been withdrawn. Tutorlage cannot currently complete or rely upon all verification requirements necessary for your tutoring services. Your ability to accept new bookings has therefore been restricted.',
    'Your account, qualifications, pricing level and legitimately earned payments are unaffected.',
    'You may provide renewed authorisation if you wish to resume the applicable verification process.',
  ],
} as const;

export async function loadConsent(db: Db): Promise<ConsentState> {
  const { data, error } = await db.rpc('my_safeguarding_consent' as never);
  if (error) throw new Error(plainError(error.message));
  return (data as unknown as ConsentState) ?? { show: false };
}
export async function withdrawConsent(db: Db): Promise<ConsentState> {
  const { data, error } = await db.rpc('withdraw_my_safeguarding_consent' as never);
  if (error) throw new Error(plainError(error.message));
  return data as unknown as ConsentState;
}
