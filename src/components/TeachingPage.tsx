import React, { useEffect } from 'react';
import { ArrowLeft, Sparkles } from 'lucide-react';
import { TeachingProfilePanel } from './TeachingProfilePanel';
import { LevelProgressCard } from './LevelProgressCard';
import { PublicPageCard } from './PublicPageCard';
import { PriceSliderCard } from './PriceSliderCard';
import { ReceiptDetailsCard } from './ReceiptDetailsCard';
import { OwnDiscountCodes } from './OwnDiscountCodes';
import { FoundingTeachingGate } from './FoundingGate';

const MyPhotoCard = React.lazy(() => import('./MyPhotoCard'));

// Each tip must be true of the app as built (backlog 7aw replaced three that
// weren't: no 15-minute rule exists, and subjects have no descriptions).
const TIPS = [
  'Start the video call from "Your upcoming sessions" when it is time. It opens 15 minutes before the session starts.',
  'Mark the session complete when it ends. Otherwise it completes by itself: 2 hours later if you and your learner were both in its video call, or 48 hours later if not. A reported problem holds it.',
  'Only add subjects and grades you could teach confidently.',
];

// THE TEACHING PAGE, tutorlage.com/teaching (CEO, 30 Nov 2026: "make the teaching section its own page instead of having it under manage account"):
// everything that was the Teaching tab, and what left the Teach screen (level progress, the public page with its Terms box and the monthly plans, the
// photo, the tips).
// The dashboard's buttons open this page at a part of it (/teaching#availability, /teaching#public-page). The cards load a moment after the page does, so the part is looked for
// for a few seconds and scrolled to when it appears.
const SECTION_IDS: Record<string, string> = { '#availability': 'tutor-availability', '#public-page': 'tutor-public-page' };
function useScrollToSection() {
  useEffect(() => {
    const id = SECTION_IDS[window.location.hash];
    if (!id) return;
    let tries = 0;
    const timer = window.setInterval(() => {
      const el = document.getElementById(id);
      tries += 1;
      if (el) { el.scrollIntoView({ behavior: 'smooth', block: 'start' }); window.clearInterval(timer); }
      else if (tries > 30) window.clearInterval(timer);
    }, 200);
    return () => window.clearInterval(timer);
  }, []);
}

export const TeachingPage: React.FC<{ tutorId: string; onBack: () => void }> = ({ tutorId, onBack }) => {
  useScrollToSection();
  return (
  <div className="max-w-md lg:max-w-6xl mx-auto w-full space-y-4" data-teaching-page>
    <button type="button" onClick={onBack} className="inline-flex items-center gap-1.5 min-h-11 text-xs font-bold text-[#15803D] hover:underline cursor-pointer">
      <ArrowLeft className="w-4 h-4" aria-hidden="true" /> Back to Teach
    </button>
    <h1 className="text-2xl font-extrabold text-[#0F172A]">Teaching</h1>
    <FoundingTeachingGate>
      {/* PM line 151, fault 1: a phone column on a phone, two columns from the large breakpoint up. The cards flow down the left column and then down the right
          one in the same order (CSS columns, so the long profile panel does not leave one side empty); a card is never cut across the two. The wrappers marked
          "flat" are not boxes of their own: their cards join the columns. */}
      <div className="teaching-columns lg:columns-2 lg:gap-6">
        <LevelProgressCard tutorId={tutorId} />
        <PublicPageCard />
        <PriceSliderCard />
        <ReceiptDetailsCard />
        {/* the tutor's own discount codes (shows nothing while the feature is switched off) */}
        <OwnDiscountCodes />
        {/* RUN 7: the tutor's own photo, pending until the company approves it (shows nothing for anyone who is not a tutor) */}
        <React.Suspense fallback={null}>
          <MyPhotoCard />
        </React.Suspense>
        <TeachingProfilePanel tutorId={tutorId} />
        {/* Tips (illustrative, not data-driven) */}
        <div className="bg-[#FAF7F2] rounded-2xl p-4 border border-slate-200">
          <div className="flex items-center space-x-1.5 mb-2">
            <Sparkles className="w-3.5 h-3.5 text-[#15803D]" />
            <span className="text-[11px] font-bold text-slate-500 uppercase tracking-wider">Tips (general advice)</span>
          </div>
          <ul className="space-y-1.5">
            {TIPS.map((tip, idx) => (
              <li key={idx} className="text-[11px] text-slate-600 leading-relaxed">• {tip}</li>
            ))}
          </ul>
        </div>
      </div>
    </FoundingTeachingGate>
  </div>
  );
};
