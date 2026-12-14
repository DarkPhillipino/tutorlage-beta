import React from 'react';
import { Link } from 'react-router-dom';
import { MessageSquarePlus } from 'lucide-react';
import { SUGGESTION_COPY } from '../lib/platformSuggestions';
import { SuggestionForm, type SuggestionFormProps } from './SuggestionForm';
import { communityRole, trackCommunity, useSeen, type CommunityPage } from '../lib/communityAnalytics';

type PlatformSuggestionBoxProps = Omit<SuggestionFormProps, 'category' | 'route' | 'asked'> & {
  // Tutors get their own line under the heading.
  audience?: 'learner' | 'tutor';
  // The signed-in account's own role, for the counts only (communityAnalytics.ts). It changes nothing on screen.
  accountRole?: string | null;
};

// "Help shape Tutorlage": the box at the foot of the Learn and Teach screens, above the footer (CEO, 5 Nov 2026, as "Suggestions"; renamed and given
// categories by PM line 195). It sits below everything essential, so it never pushes lessons, payments or verification down, and needs no dismissing. For a
// signed-in person only: the page does not draw it without one.
export const PlatformSuggestionBox: React.FC<PlatformSuggestionBoxProps> = ({ audience = 'learner', accountRole, onSent, ...form }) => {
  const page: CommunityPage = audience === 'tutor' ? 'teach' : 'learn';
  // Until the account's role has arrived, a press counts as a learner (the cautious answer) and "viewed" waits.
  const role = accountRole ? communityRole(accountRole) : 'learner';
  const boxRef = useSeen<HTMLElement>(() => trackCommunity('suggestion_box_viewed', page, role, { oncePerLoad: page }), !!accountRole);
  return (
  <section
    ref={boxRef}
    aria-labelledby="platform-suggestions-heading"
    data-platform-suggestion-box
    className="bg-white rounded-2xl p-6 sm:p-8 shadow-sm border border-slate-200/80"
  >
    <div className="flex items-start gap-3">
      <div className="hidden sm:flex w-10 h-10 rounded-xl bg-emerald-50 text-[#15803D] items-center justify-center shrink-0">
        <MessageSquarePlus className="w-5 h-5" aria-hidden="true" />
      </div>
      <div className="min-w-0 flex-1">
        <h2 id="platform-suggestions-heading" className="text-xl font-extrabold text-[#0F172A] tracking-tight">{SUGGESTION_COPY.heading}</h2>
        <p className="text-sm text-slate-600 mt-0.5">{audience === 'tutor' ? SUGGESTION_COPY.introTutor : SUGGESTION_COPY.introLearner}</p>
        <Link to="/updates" className="inline-flex items-center min-h-11 -mb-2 text-sm font-bold text-[#15803D] underline underline-offset-4">{SUGGESTION_COPY.whatsNew}</Link>
        <SuggestionForm
          {...form}
          onSent={(category) => {
            // Called by the form only after the database has taken the message.
            trackCommunity(category === 'feature' ? 'feature_suggestion_submitted' : 'feedback_submitted', page, role);
            onSent?.(category);
          }}
        />
      </div>
    </div>
  </section>
  );
};
