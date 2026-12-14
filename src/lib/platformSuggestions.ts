// THE SUGGESTIONS BOX (CEO's request, 5 Nov 2026; plan Drake/project-manager/tutor-recruitment-plan-2026-11-04.md section 8.5; database:
// supabase/migrations/20261105120000_platform_suggestions.sql and 20261226100000_suggestion_categories.sql). Since 14 Dec 2026 (PM line 195, the startup
// positioning build plan, section 10) it is "Help shape Tutorlage": a signed-in person picks a category and writes up to 1,000 characters, at the foot of the
// Learn and Teach screens or on /support; an admin reads them in the admin app. This file holds the words, the checks and the one write, and takes the database
// client as an argument so a test can hand in a fake (scripts/dev/platform-suggestions-test.ts). Named "platform" so it is never confused with
// SuggestionsGrid (the session-format cards) or with the subject suggestions in queries.ts.
//
// The database decides the rest: who wrote it (the person's own id), their role (read from their profile), the status ('new'), the trimmed text, the reference
// code and the limit of 5 in any 24 hours. The browser calls one function with three things: the text, the category and the page's address (path only: nothing
// after ? or #). Nothing is read back but the reference: a person cannot read the table (the admin's internal note is on the same row). The text is only ever
// shown as plain text, never as HTML.

export const SUGGESTION_MAX_CHARS = 1000;
export const SUGGESTIONS_PER_DAY = 5;
const ROUTE_MAX_CHARS = 120;

// The seven categories of Operating policies section 4. Money, safeguarding, urgent and security matters are not suggestions: the page says where they go.
export const SUGGESTION_CATEGORIES = [
  { value: 'general', label: 'General feedback' },
  { value: 'feature', label: 'Feature suggestion' },
  { value: 'website_problem', label: 'Website problem' },
  { value: 'tutor_experience', label: 'Tutor experience' },
  { value: 'student_experience', label: 'Student experience' },
  { value: 'accessibility', label: 'Accessibility concern' },
  { value: 'other', label: 'Other' },
] as const;

export type SuggestionCategory = (typeof SUGGESTION_CATEGORIES)[number]['value'];

export const SUGGESTION_COPY = {
  heading: 'Help shape Tutorlage',
  introLearner: "We're a growing South African platform. Tell us what would make learning here better.",
  introTutor: 'Help us build better tools for tutors. Report a problem, suggest an improvement, or see what changed recently.',
  categoryLabel: 'What is it about?',
  label: 'Your message',
  placeholder: 'Write your message here',
  privacy: "Please don't include passwords, ID numbers, card details or other people's personal details.",
  button: 'Send suggestion',
  sending: 'Sending…',
  thanks: 'Thank you. We read every message.',
  reference: 'Reference:',
  another: 'Send another suggestion',
  whatsNew: "What's new",
  empty: 'Please write your suggestion first.',
  tooLong: 'Please keep your suggestion to 1,000 characters or fewer.',
  limit: 'You can send up to 5 suggestions a day. Please try again tomorrow.',
  signIn: 'Please sign in to send a suggestion.',
  notOpen: 'Suggestions are not open yet. Please try again later.',
  failed: "Your message didn't send. Please try again, or write to support@tutorlage.com.",
} as const;

// Characters as the database counts them (code points), not UTF-16 units, so an emoji is one character here too.
export function suggestionLength(text: string): number {
  return Array.from(text).length;
}

export function checkSuggestion(text: string): { ok: true; body: string } | { ok: false; message: string } {
  const body = text.trim();
  if (body.length === 0) return { ok: false, message: SUGGESTION_COPY.empty };
  if (suggestionLength(body) > SUGGESTION_MAX_CHARS) return { ok: false, message: SUGGESTION_COPY.tooLong };
  return { ok: true, body };
}

// The page a suggestion is about: its path only. A query string or a #part can carry tokens or names, so it never leaves the browser.
export function suggestionRoute(address: string | null | undefined): string | null {
  const path = (address ?? '').split('?')[0].split('#')[0];
  return path.startsWith('/') ? path.slice(0, ROUTE_MAX_CHARS) : null;
}

// The few things of the Supabase client used here, so a test can hand in a fake.
interface DbError { code?: string; message?: string }
export interface SuggestionClient {
  rpc(fn: string, args: Record<string, unknown>): PromiseLike<{ data: unknown; error: DbError | null }>;
}

// What the person is told for each way the database can answer. The database's own sentences that start "Please" (the text, the category, signing in) are
// already plain words and are used as they are; every other refusal gets the general sentence.
export function describeSuggestionError(err: DbError | null | undefined): string {
  const code = err?.code ?? '';
  const message = err?.message ?? '';
  if (code === '54000' || /up to 5 suggestions/i.test(message)) return SUGGESTION_COPY.limit;
  // The table or the function is not there yet (the database change has not been applied).
  if (['PGRST205', 'PGRST202', '42P01', '42883'].includes(code) || (/platform_suggestion/i.test(message) && /(does not exist|schema cache|could not find)/i.test(message))) {
    return SUGGESTION_COPY.notOpen;
  }
  if ((code === '22023' || code === '42501') && /^Please /.test(message)) return message;
  return SUGGESTION_COPY.failed;
}

export type SendSuggestionResult = { ok: true; reference: string | null } | { ok: false; message: string };

export interface NewSuggestion {
  body: string;
  category?: SuggestionCategory;
  route?: string | null;
}

// Sends one suggestion as the signed-in person (the database takes who it is from the sign-in, never from the browser). Never throws.
export async function sendSuggestion(db: SuggestionClient, suggestion: NewSuggestion): Promise<SendSuggestionResult> {
  const checked = checkSuggestion(suggestion.body);
  if ('message' in checked) return { ok: false, message: checked.message };
  try {
    const { data, error } = await db.rpc('send_platform_suggestion', {
      p_body: checked.body,
      p_category: suggestion.category ?? 'general',
      p_route: suggestionRoute(suggestion.route),
    });
    if (error) return { ok: false, message: describeSuggestionError(error) };
    return { ok: true, reference: typeof data === 'string' && data ? data : null };
  } catch (err) {
    return { ok: false, message: describeSuggestionError(err as DbError) };
  }
}
