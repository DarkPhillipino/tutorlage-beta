import React, { useEffect, useState } from 'react';
import { ArrowLeft, ArrowUpRight, Camera, Lightbulb, Receipt, Sparkles, CircleCheck, Ticket, TrendingUp } from 'lucide-react';
import { TeachingProfilePanel } from './TeachingProfilePanel';
import { LevelProgressCard } from './LevelProgressCard';
import { PublicPageCard } from './PublicPageCard';
import { PriceSliderCard } from './PriceSliderCard';
import { ReceiptDetailsCard } from './ReceiptDetailsCard';
import { OwnDiscountCodes } from './OwnDiscountCodes';
import { FoundingTeachingGate } from './FoundingGate';
import { TeachingAccordion } from './TeachingAccordion';
import { SECONDARY_BUTTON } from './TeachingSummaryCards';
import { supabase } from '../lib/supabaseClient';
import { fetchMyPublicProfile, profileLink, type MyPublicProfile, type PublicPageClient } from '../lib/publicTutorPage';

const MyPhotoCard = React.lazy(() => import('./MyPhotoCard'));

// Each tip must be true of the app as built (backlog 7aw replaced three that
// weren't: no 15-minute rule exists, and subjects have no descriptions).
const TIPS = [
  'Start the video call from "Your upcoming sessions" when it is time. It opens 15 minutes before the session starts.',
  'Mark the session complete when it ends. Otherwise it completes by itself: 2 hours later if you and your learner were both in its video call, or 48 hours later if not. A reported problem holds it.',
  'Only add subjects and grades you could teach confidently.',
];
// What the three tips say on the card itself; the full wording above opens beneath them.
const TIPS_SHORT = [
  'Start the video call from "Your upcoming sessions" at the booking time.',
  'Mark the session complete when it ends.',
  'Only add subjects and grades you can teach confidently.',
];

// THE TEACHING PAGE, tutorlage.com/teaching (CEO, 30 Nov 2026: "make the teaching section its own page instead of having it under manage account"):
// everything that was the Teaching tab, and what left the Teach screen (level progress, the public page with its Terms box and the monthly plans, the
// photo, the tips). Redesigned on 9 Dec 2026 to the CEO's "Teaching Page Redesign": two independent columns, the cards that read their own data handed to the workspace.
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

// "Preview Public Page": opens the tutor's own public page in a new tab, only once that page is switched on and approved. It never switches the page on and never skips the approval:
// until then the button takes the tutor to the switch (in "Public page and photo" below).
const PreviewPublicPage: React.FC = () => {
  const [me, setMe] = useState<MyPublicProfile | null>(null);
  useEffect(() => {
    let live = true;
    fetchMyPublicProfile(supabase as unknown as PublicPageClient).then((m) => { if (live) setMe(m); });
    return () => { live = false; };
  }, []);
  if (!me || !me.isTutor || !me.canBePublic) return null;
  if (me.isPublic && me.code) {
    return (
      <a href={profileLink(me.code)} target="_blank" rel="noopener noreferrer" className={`${SECONDARY_BUTTON} shrink-0`} data-preview-public-page>
        Preview Public Page <ArrowUpRight className="w-4 h-4" aria-hidden="true" /><span className="sr-only"> (opens in a new tab)</span>
      </a>
    );
  }
  return (
    <button type="button" onClick={() => { window.location.hash = '#public-page'; window.setTimeout(() => document.getElementById('tutor-public-page')?.scrollIntoView({ behavior: 'smooth', block: 'start' }), 250); }} className={`${SECONDARY_BUTTON} shrink-0`} data-preview-public-page>
      Set up your public page
    </button>
  );
};

export const TeachingPage: React.FC<{ tutorId: string; onBack: () => void; onSessions?: () => void }> = ({ tutorId, onBack, onSessions }) => {
  useScrollToSection();
  const heading = (
    <div>
      <button type="button" onClick={onBack} className="teaching-button inline-flex items-center gap-1.5 min-h-11 md:min-h-9 text-[13px] font-semibold text-[#006F29] hover:underline cursor-pointer">
        <ArrowLeft className="w-4 h-4" aria-hidden="true" /> Back to Teach
      </button>
      <div className="flex flex-wrap items-start justify-between gap-x-4 gap-y-3 mt-0.5">
        <div className="min-w-0">
          <h1 className="text-[26px] md:text-[30px] font-extrabold text-[#0D1728] leading-tight">Teaching</h1>
          <p className="text-sm text-slate-600 mt-1">Manage your subjects, availability, pricing and session requests.</p>
        </div>
        <PreviewPublicPage />
      </div>
    </div>
  );
  return (
  <div className="teaching-workspace w-full max-w-[1500px] mx-auto" data-teaching-page>
    <FoundingTeachingGate>
      <TeachingProfilePanel
        tutorId={tutorId}
        heading={heading}
        onSessions={onSessions ?? onBack}
        price={<PriceSliderCard />}
        toolsLeft={
          <>
            {/* the tutor's own discount codes (shows nothing while the feature is switched off) */}
            <TeachingAccordion title="Discount codes" icon={Ticket} testId="discount-codes">
              <OwnDiscountCodes />
            </TeachingAccordion>
            <TeachingAccordion title="Public page and photo" icon={Camera} openOnHash="#public-page" testId="public-page">
              <PublicPageCard />
              {/* RUN 7: the tutor's own photo, pending until the company approves it (shows nothing for anyone who is not a tutor) */}
              <React.Suspense fallback={null}>
                <MyPhotoCard />
              </React.Suspense>
            </TeachingAccordion>
            <TeachingAccordion title="Level progress" icon={TrendingUp} testId="level-progress">
              <LevelProgressCard tutorId={tutorId} />
            </TeachingAccordion>
          </>
        }
        toolsRight={
          <TeachingAccordion title="Receipt details" icon={Receipt} testId="receipt-details">
            <ReceiptDetailsCard />
          </TeachingAccordion>
        }
        tips={
          <section className="rounded-xl p-3.5 md:p-4 border border-[#CFE9DD]" style={{ background: 'linear-gradient(115deg,#F0FAF5 0%,#E3F4EF 100%)' }} aria-label="Tips for success" data-tips-card>
            <div className="flex items-start gap-3">
              <div className="min-w-0 flex-1">
                <div className="flex items-center gap-2.5 mb-2.5">
                  <Sparkles className="w-5 h-5 md:w-[22px] md:h-[22px] text-[#008C32] shrink-0" strokeWidth={2} aria-hidden="true" />
                  <h2 className="text-lg md:text-[19px] font-bold text-[#0D1728]">Tips for Success</h2>
                </div>
                <ul className="space-y-2.5">
                  {TIPS_SHORT.map((tip) => (
                    <li key={tip} className="flex items-start gap-2.5 text-[13px] text-[#1E293B]">
                      <CircleCheck className="w-4 h-4 md:w-[18px] md:h-[18px] text-[#008C32] shrink-0 mt-px" strokeWidth={2} aria-hidden="true" />
                      <span>{tip}</span>
                    </li>
                  ))}
                </ul>
              </div>
              <Lightbulb className="hidden min-[400px]:block w-8 h-8 md:w-[42px] md:h-[42px] text-[#008C32] shrink-0" strokeWidth={1.5} aria-hidden="true" />
            </div>
            <details className="mt-3 group">
              <summary className="min-h-11 md:min-h-9 inline-flex items-center text-[13px] font-semibold text-[#006F29] cursor-pointer">More about how sessions work</summary>
              <ul className="space-y-1.5 mt-1">
                {TIPS.map((tip, idx) => (
                  <li key={idx} className="text-[13px] text-slate-700 leading-relaxed">• {tip}</li>
                ))}
              </ul>
            </details>
          </section>
        }
      />
    </FoundingTeachingGate>
  </div>
  );
};
