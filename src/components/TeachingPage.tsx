import React from 'react';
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
export const TeachingPage: React.FC<{ tutorId: string; onBack: () => void }> = ({ tutorId, onBack }) => (
  <div className="max-w-md mx-auto w-full space-y-4" data-teaching-page>
    <button type="button" onClick={onBack} className="inline-flex items-center gap-1.5 min-h-11 text-xs font-bold text-[#15803D] hover:underline cursor-pointer">
      <ArrowLeft className="w-4 h-4" aria-hidden="true" /> Back to Teach
    </button>
    <h1 className="text-2xl font-extrabold text-[#0F172A]">Teaching</h1>
    <FoundingTeachingGate>
      <div className="space-y-4">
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
