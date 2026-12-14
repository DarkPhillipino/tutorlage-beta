// "Help shape Tutorlage" (/support; CEO directive on startup positioning, 11 Dec 2026; PM line 195; build plan section 5.7). The words and the sharing rule of
// the page, kept out of the page so a test can read them under Node.

// "Recommend a tutor" sends people to /teach, where the recruitment experiment E01 is being measured. It stays hidden until the PM turns it on with a numbered
// line after E01 has closed (plan 11.5). While it is off the page shows five actions.
export const RECOMMEND_A_TUTOR_ON = false;
export const RECOMMEND_PATH = '/teach?src=support';

export const SUPPORT_COPY = {
  heading: 'Help shape Tutorlage',
  intro: "Tutorlage is an independent South African startup. You never need to do anything extra to use it, but if you'd like to help it grow, here's how.",
  signInFirst: 'Sign in to send us a suggestion',
  orWrite: 'or write to',
  linkCopied: 'Link copied',
  copyByHand: 'Copy this address:',
  urgentStart: "Payment problem, safety concern or something urgent? Don't use the form: write to",
} as const;

export type SupportAction = 'spread_word' | 'share_feedback' | 'learn_with_us' | 'recommend_tutor' | 'suggest_feature' | 'follow_progress';

export interface SupportCard {
  action: SupportAction;
  title: string;
  line: string;
  button: string;
}

const ALL_CARDS: SupportCard[] = [
  { action: 'spread_word', title: 'Spread the word', line: 'Share Tutorlage with a family or tutor who could use it.', button: 'Share Tutorlage' },
  { action: 'share_feedback', title: 'Share feedback', line: "Tell us what works and what doesn't.", button: 'Share feedback' },
  { action: 'learn_with_us', title: 'Learn with us', line: 'Find a tutor for your subject and grade.', button: 'Find a tutor' },
  { action: 'recommend_tutor', title: 'Recommend a tutor', line: 'Know someone who teaches well? Send them our page for tutors.', button: 'Recommend a tutor' },
  { action: 'suggest_feature', title: 'Suggest a feature', line: 'Tell us what you would like Tutorlage to do.', button: 'Suggest a feature' },
  { action: 'follow_progress', title: 'Follow our progress', line: 'See what has changed, newest first.', button: "See what's new" },
];

export function supportCards(recommendOn: boolean = RECOMMEND_A_TUTOR_ON): SupportCard[] {
  return ALL_CARDS.filter((c) => c.action !== 'recommend_tutor' || recommendOn);
}

export type ShareOutcome = 'shared' | 'copied' | 'cancelled' | 'failed';

export interface ShareNavigator {
  share?: (data: { title?: string; url: string }) => Promise<void>;
  clipboard?: { writeText(text: string): Promise<void> };
}

// The device's own share sheet where there is one; otherwise the address is copied. 'copied' only after the copy has succeeded. Nothing is sent on the
// person's behalf, and no contact list is read.
export async function shareAddress(url: string, title: string, nav: ShareNavigator): Promise<ShareOutcome> {
  if (typeof nav.share === 'function') {
    try {
      await nav.share({ title, url });
      return 'shared';
    } catch (err) {
      if ((err as { name?: string } | null)?.name === 'AbortError') return 'cancelled';
    }
  }
  try {
    if (!nav.clipboard) return 'failed';
    await nav.clipboard.writeText(url);
    return 'copied';
  } catch {
    return 'failed';
  }
}
