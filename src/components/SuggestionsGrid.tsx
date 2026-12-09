import React from 'react';
import { UserRoundCheck, Calendar, FileText, GraduationCap, UserRoundPlus, ChevronRight, ShieldCheck, Zap, LockKeyhole } from 'lucide-react';
import { SuggestionItem } from '../types';

// Static learning-format copy — there's no database table for this, it's
// presentational content the UI owns, not tutor/institution data. Wording
// from Drake/marketing-gtm/site-copy-v1.md. The "Group Classes" card was
// removed: group sessions don't exist yet (game-plan P1 item 33). The
// "Popular"/"High Impact" badges were dropped too — no data backs either.
const SUGGESTIONS_LIST: SuggestionItem[] = [
  {
    id: '1-on-1',
    title: '1-on-1 Tutoring',
    description: "Live, one-to-one help with the work you're stuck on.",
    iconName: '1-on-1'
  },
  {
    id: 'scheduled',
    title: 'Scheduled Sessions',
    description: 'Book a session for a day and time that suits you.',
    iconName: 'scheduled'
  },
  {
    id: 'homework',
    title: 'Homework Help',
    description: 'Work through a specific assignment or problem set with a tutor.',
    iconName: 'homework'
  },
  {
    id: 'examprep',
    title: 'Exam Prep',
    description: 'Focused sessions before a test or exam.',
    iconName: 'examprep'
  },
  {
    id: 'teens',
    title: 'High School Learners',
    description: "Help for Grades 8-12 with the CAPS subjects they're taking.",
    iconName: 'teens'
  }
];

// The short line under each title on the dashboard card (the longer sentences above are what the detail window shows). "Grades 8-12" is the real supported range.
const CARD_SUBTITLE: Record<string, string> = {
  '1-on-1': 'Personal, focused help',
  scheduled: 'Book a time that works',
  homework: 'Get unstuck, quickly',
  examprep: 'Targeted revision and practice',
  teens: 'Support for Grades 8\u201312',
};

// Pastel tile and icon colour for each card (redesign 9 Dec 2026).
const CARD_TILE: Record<string, { bg: string; fg: string; Icon: React.ComponentType<{ className?: string; strokeWidth?: number; 'aria-hidden'?: boolean | 'true' }> }> = {
  '1-on-1': { bg: 'linear-gradient(135deg,#E6FCF0 0%,#D1FAE5 100%)', fg: '#07883F', Icon: UserRoundCheck },
  scheduled: { bg: 'linear-gradient(135deg,#EAEEFF 0%,#DFE5FF 100%)', fg: '#4338CA', Icon: Calendar },
  homework: { bg: 'linear-gradient(135deg,#FFF6E0 0%,#FFF0CF 100%)', fg: '#B45309', Icon: FileText },
  examprep: { bg: 'linear-gradient(135deg,#F6EAFF 0%,#F1E0FF 100%)', fg: '#7E22CE', Icon: GraduationCap },
  teens: { bg: 'linear-gradient(135deg,#FFEAF0 0%,#FCE0E9 100%)', fg: '#BE123C', Icon: UserRoundPlus },
};

// The reassurance strip under the cards. Each line is a true statement about how Tutorlage works today: tutors are checked before they can accept, a request can be
// sent now or for a set time, and personal details are kept private. Not buttons.
const TRUST_ITEMS = [
  { Icon: ShieldCheck, title: 'Verified Tutors', body: 'Checked before they can accept' },
  { Icon: Zap, title: 'Flexible & On-Demand', body: 'Book when you need help' },
  { Icon: LockKeyhole, title: 'Secure & Private', body: 'Your details are kept private' },
];

interface SuggestionsGridProps {
  onSelectSuggestion: (item: SuggestionItem) => void;
}

export const SuggestionsGrid: React.FC<SuggestionsGridProps> = ({ onSelectSuggestion }) => {
  return (
    <div className="flex flex-col gap-[18px] h-full">
      <div className="bg-white rounded-[24px] p-5 sm:p-7 lg:p-5 2xl:p-[28px] border border-[#E1E7EF] shadow-[0_4px_16px_rgba(15,23,42,0.06),0_1px_3px_rgba(15,23,42,0.04)] flex-1">

        {/* Section Header */}
        <div className="flex items-start justify-between gap-3 mb-6 flex-wrap">
          <div className="min-w-0">
            {/* "Ways to learn" (5 Nov 2026): the word "Suggestions" now belongs to the Suggestions box (PlatformSuggestionBox) lower on this page. */}
            <h2 className="text-3xl sm:text-4xl lg:text-[clamp(2rem,2.6vw,2.75rem)] font-extrabold text-[#0B172B] tracking-[-0.03em] leading-tight">
              Ways to learn
            </h2>
            <p className="mt-1.5 text-base sm:text-[17px] text-[#475569]">Find the type of support that fits your goal.</p>
          </div>
          <span className="inline-flex items-center gap-2 text-sm font-semibold text-[#0F172A] bg-[#F1F5F9] px-4 py-2.5 rounded-full shrink-0">
            <GraduationCap className="w-[18px] h-[18px]" aria-hidden="true" />
            {SUGGESTIONS_LIST.length} Formats Available
          </span>
        </div>

        {/* Compact horizontal cards: two a row, the last one across both */}
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
          {SUGGESTIONS_LIST.map((item, index) => {
            const tile = CARD_TILE[item.iconName] ?? CARD_TILE['1-on-1'];
            const Icon = tile.Icon;
            const last = index === SUGGESTIONS_LIST.length - 1 && SUGGESTIONS_LIST.length % 2 === 1;
            return (
              <button
                key={item.id}
                type="button"
                onClick={() => onSelectSuggestion(item)}
                className={`${last ? 'sm:col-span-2' : ''} group relative flex items-center gap-2.5 2xl:gap-4 min-h-[100px] rounded-[20px] p-3 2xl:p-4 text-left border border-[#E1E7EF] bg-gradient-to-b from-white to-[#F8FAFC] shadow-[0_2px_5px_rgba(15,23,42,0.04)] transition-all duration-200 hover:-translate-y-0.5 hover:border-[#147B32]/40 hover:shadow-[0_6px_14px_rgba(15,23,42,0.08)] active:translate-y-0 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#147B32] focus-visible:ring-offset-2 cursor-pointer`}
              >
                <span
                  className="w-12 h-12 sm:w-14 sm:h-14 lg:w-12 lg:h-12 2xl:w-16 2xl:h-16 rounded-[18px] flex items-center justify-center shrink-0"
                  style={{ background: tile.bg, color: tile.fg }}
                >
                  <Icon className="w-6 h-6 sm:w-7 sm:h-7 lg:w-6 lg:h-6 2xl:w-8 2xl:h-8" strokeWidth={2} aria-hidden="true" />
                </span>
                <span className="flex-1 min-w-0">
                  <span className="block text-[15px] 2xl:text-lg font-bold text-[#0B172B] leading-snug">{item.title}</span>
                  <span className="block text-[13px] 2xl:text-[15px] text-[#475569] leading-snug mt-0.5">{CARD_SUBTITLE[item.id] ?? item.description}</span>
                </span>
                <ChevronRight className="w-5 h-5 2xl:w-6 2xl:h-6 text-[#0B172B] shrink-0 transition-transform group-hover:translate-x-0.5" aria-hidden="true" />
              </button>
            );
          })}
        </div>
      </div>

      {/* Reassurance strip: a separate card, three even sections with thin dividers */}
      <div className="bg-white rounded-[20px] border border-[#E1E7EF] shadow-[0_4px_16px_rgba(15,23,42,0.06),0_1px_3px_rgba(15,23,42,0.04)] px-4 py-4 sm:px-4 2xl:px-6 sm:py-[18px] min-h-[90px] grid grid-cols-1 sm:grid-cols-3 gap-4 sm:gap-0 items-center">
        {TRUST_ITEMS.map(({ Icon, title, body }, i) => (
          <div key={title} className={`flex items-center gap-2 2xl:gap-3 ${i > 0 ? 'sm:border-l sm:border-[#E1E7EF] sm:pl-2.5 2xl:pl-5' : ''} ${i < TRUST_ITEMS.length - 1 ? 'sm:pr-1.5 2xl:pr-4' : ''} min-w-0`}>
            <svg width="0" height="0" className="absolute" aria-hidden="true" focusable="false">
              <defs>
                <linearGradient id={`trust-grad-${i}`} x1="0" y1="0" x2="1" y2="1">
                  <stop offset="0%" stopColor="#4ADE80" />
                  <stop offset="100%" stopColor="#16A34A" />
                </linearGradient>
              </defs>
            </svg>
            <Icon className="w-7 h-7 2xl:w-9 2xl:h-9 shrink-0" stroke={`url(#trust-grad-${i})`} fill={`url(#trust-grad-${i})`} fillOpacity={0.18} strokeWidth={2} aria-hidden="true" />
            <div className="min-w-0">
              <div className="text-[13px] 2xl:text-[15px] font-bold text-[#0B172B] leading-tight">{title}</div>
              <div className="text-xs 2xl:text-[13px] text-[#475569] leading-snug mt-0.5">{body}</div>
            </div>
          </div>
        ))}
      </div>
    </div>
  );
};
