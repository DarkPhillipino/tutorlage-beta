import React from 'react';
import { Calendar, ChevronDown, FileText, Tag, User } from 'lucide-react';

interface SubHeaderBannerProps {
  upcomingSessionsCount: number;
  onOpenActivity?: () => void;
  onOpenPromotions?: () => void;
  onOpenAccount?: () => void;
  // The "You have N upcoming sessions" line opens the "Sessions & history" page (16 Oct 2026).
  onOpenSessions?: () => void;
  // The signed-in person's first name for the greeting, and their account type ("Student", "Parent", "Tutor") for the right-hand label. Both come from the profile; when
  // the name is not known the greeting is just "Welcome back".
  firstName?: string;
  accountType?: string;
  // The wide dashboard layout (same width as the taller top bar).
  dashboard?: boolean;
}

export const SubHeaderBanner: React.FC<SubHeaderBannerProps> = ({
  upcomingSessionsCount,
  onOpenActivity,
  onOpenPromotions,
  onOpenAccount,
  onOpenSessions,
  firstName,
  accountType,
  dashboard = false,
}) => {
  return (
    <section className={`banner-tight dash-banner bg-[#0B172B] text-white border-b border-slate-800 py-3.5 px-4 sm:px-6 ${dashboard ? 'lg:px-10 xl:px-12 lg:min-h-[66px] flex items-center' : 'lg:px-8'}`}>
      <div className={`${dashboard ? 'max-w-[1680px]' : 'max-w-7xl'} w-full mx-auto flex flex-col md:flex-row md:items-center md:justify-between gap-3`}>
        
        {/* Left Side: Welcome back & Upcoming status */}
        <div className="flex flex-wrap items-center gap-3 sm:gap-6">
          <h2 className="text-2xl sm:text-3xl font-bold tracking-tight text-white">
            Welcome back{firstName ? `, ${firstName}` : ''} <span aria-hidden="true">{'\u{1F44B}'}</span>
          </h2>
          
          <button
            type="button"
            onClick={onOpenSessions}
            disabled={!onOpenSessions}
            className="flex items-center text-sm sm:text-base font-medium text-slate-100 bg-[#17273F] px-3.5 py-2.5 rounded-full border border-slate-600/40 hover:bg-[#1E3350] hover:text-white enabled:cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#22C55E]"
          >
            <Calendar className="w-5 h-5 mr-2.5 text-[#22C55E] shrink-0" aria-hidden="true" />
            <span>
              {upcomingSessionsCount === 0
                ? 'You have no upcoming sessions'
                : `You have ${upcomingSessionsCount} upcoming session${upcomingSessionsCount === 1 ? '' : 's'}`}
            </span>
          </button>
        </div>

        {/* Right Side: Activity, Promotions, Account (Strictly NO pill button like Uber One) */}
        <div className="flex items-center space-x-6 text-sm font-semibold text-slate-200">
          
          {/* Activity — only rendered when there's a real activity view to open. Until
              2026-10-05 it showed a toast with a completed-session count that was never
              loaded, so it always said 0 (same kind of made-up content as 7aw). */}
          {onOpenActivity && (
            <button
              onClick={onOpenActivity}
              className="flex items-center space-x-2 hover:text-white hover:underline transition-all cursor-pointer py-1"
            >
              <FileText className="w-4 h-4 text-emerald-400" />
              <span>Activity</span>
            </button>
          )}

          {/* Promotions — only rendered when there's a real promotion to show.
              The old CAMPUS2026 "15% off" toast advertised a discount that never
              existed (backlog item 3); the per-school tracking code it was meant to
              become is parked (game-plan item 22). */}
          {onOpenPromotions && (
            <button
              onClick={onOpenPromotions}
              className="flex items-center space-x-2 hover:text-white hover:underline transition-all cursor-pointer py-1"
            >
              <Tag className="w-4 h-4 text-emerald-400" />
              <span>Promotions</span>
            </button>
          )}

          {/* Account */}
          <button
            onClick={onOpenAccount}
            className="flex items-center space-x-2 hover:text-white transition-all cursor-pointer py-2 min-h-[44px] text-base font-bold text-white focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#22C55E] rounded-md"
          >
            <User className="w-5 h-5 text-[#22C55E]" aria-hidden="true" />
            <span className="whitespace-nowrap">{accountType ? `${accountType} Account` : 'Account'}</span>
            <ChevronDown className="w-4 h-4 text-slate-300" aria-hidden="true" />
          </button>

        </div>

      </div>
    </section>
  );
};
