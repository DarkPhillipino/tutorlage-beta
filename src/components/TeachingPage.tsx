import React, { useCallback, useEffect, useRef, useState } from 'react';
import { useLocation, useNavigate } from 'react-router-dom';
import { ArrowUpRight, ChevronRight, CircleHelp, Receipt, Ticket } from 'lucide-react';
import { TeachingProfilePanel } from './TeachingProfilePanel';
import { PublicPageCard } from './PublicPageCard';
import { SafeguardingChecklist } from './SafeguardingChecklist';
import { StageNotice } from './StageNotice';
import { StandingCards } from './StandingCards';
import { realStandingApi } from '../lib/standingData';
import { PriceSliderCard } from './PriceSliderCard';
import { ReceiptDetailsCard } from './ReceiptDetailsCard';
import { OwnDiscountCodes } from './OwnDiscountCodes';
import { FoundingTeachingGate } from './FoundingGate';
import { TeachingAccordion } from './TeachingAccordion';
import { SECONDARY_BUTTON } from './TeachingSummaryCards';
import { supabase } from '../lib/supabaseClient';
import { fetchMyPublicProfile, profileLink, type MyPublicProfile, type PublicPageClient } from '../lib/publicTutorPage';
import { TEACHING_TABS, UNSAVED_WARNING, setTeachingUnsaved, teachingTabFrom, teachingTabHref, type TeachingTab } from '../lib/teachingPage';
import { useWalletVisible } from '../lib/walletHooks';

const MyPhotoCard = React.lazy(() => import('./MyPhotoCard'));

// How sessions work (backlog 7aw: each must be true of the app as built). Section 18 of the 11 Dec specification: no permanent Tips card; these open from the compact help on the
// Overview, and the subject tip ("only add subjects and grades you could teach confidently") lives in the Add subject window, where it applies.
const SESSION_TIPS = [
  'Start the video call from Sessions ("Start video call") when it is time. It opens 15 minutes before the session starts.',
  'Mark the session complete when it ends. Otherwise it completes by itself: 2 hours later if you and your learner were both in its video call, or 48 hours later if not. A reported problem holds it.',
];

// THE TEACHING PAGE, tutorlage.com/teaching (CEO, 30 Nov 2026: "make the teaching section its own page instead of having it under manage account"). Rebuilt on 11 Dec 2026 to the CEO's
// "Teaching page redesign: implementation specification" in four tabs, each with its own address (/teaching, /teaching?tab=subjects-pricing, ?tab=availability, ?tab=profile-verification).
// The dashboard's older addresses (/teaching#availability, /teaching#public-page) open the matching tab. "Back to Teach" is gone: it went to the tutor dashboard, which the sidebar's
// Dashboard already opens (section 6.3).

// "View public page": opens the tutor's own public page in a new tab, only once that page is switched on and approved. It never switches the page on and never skips the approval:
// until then the button takes the tutor to the switch (the public page settings on this tab).
const ViewPublicPage: React.FC<{ onSetUp: () => void }> = ({ onSetUp }) => {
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
        View public page <ArrowUpRight className="w-4 h-4" aria-hidden="true" /><span className="sr-only"> (opens in a new tab)</span>
      </a>
    );
  }
  return (
    <button type="button" onClick={onSetUp} className={`${SECONDARY_BUTTON} shrink-0`} data-preview-public-page>
      Set up your public page
    </button>
  );
};

// The compact help under Upcoming sessions (section 18.1).
const SessionsHelp: React.FC = () => (
  <details className="teaching-help group bg-white border border-[#E0E6ED] rounded-2xl shadow-[0_2px_8px_rgba(15,23,42,0.04)]" data-teaching-help>
    <summary className="teaching-button min-h-[68px] flex items-center gap-3 p-4 rounded-2xl cursor-pointer list-none [&::-webkit-details-marker]:hidden">
      <CircleHelp className="w-[22px] h-[22px] text-[#008C32] shrink-0" strokeWidth={2} aria-hidden="true" />
      <span className="min-w-0 flex-1">
        <span className="block text-[15px] font-bold text-[#0D1728]">Need help managing your lessons?</span>
        <span className="block text-[13px] text-slate-600">Learn how to start, manage and complete teaching sessions.</span>
      </span>
      <ChevronRight className="w-5 h-5 text-slate-500 shrink-0 transition-transform duration-200 group-open:rotate-90" aria-hidden="true" />
    </summary>
    <ul className="px-4 pb-4 -mt-1 space-y-2">
      {SESSION_TIPS.map((tip) => (
        <li key={tip} className="text-[13px] text-slate-700 leading-relaxed pl-[34px]">{tip}</li>
      ))}
    </ul>
  </details>
);

// A part of a tab the address can ask for, and the element it scrolls to once the cards have loaded.
const SECTION_IDS: Record<string, string> = { '#public-page': 'tutor-public-profile' };

export const TeachingPage: React.FC<{ tutorId: string; onSessions: () => void }> = ({ tutorId, onSessions }) => {
  const location = useLocation();
  const navigate = useNavigate();
  const asked = teachingTabFrom(location.search, location.hash);
  const [tab, setTab] = useState<TeachingTab>(asked);

  // Which forms hold unsaved changes (subject, availability, price), and whether any does.
  const dirty = useRef<Record<string, boolean>>({});
  const [hasUnsaved, setHasUnsaved] = useState(false);
  const onDirty = useCallback((key: string, value: boolean) => {
    if (!!dirty.current[key] === value) return;
    dirty.current = { ...dirty.current, [key]: value };
    const any = Object.values(dirty.current).some(Boolean);
    setTeachingUnsaved(any);
    setHasUnsaved(any);
  }, []);
  const clearDirty = () => {
    dirty.current = {};
    setTeachingUnsaved(false);
    setHasUnsaved(false);
  };
  useEffect(() => () => setTeachingUnsaved(false), []);
  // A tab the tutor already chose to open despite unsaved changes: not asked about twice while the old tab's forms are still on screen.
  const confirmed = useRef<TeachingTab | null>(null);
  // Once a tab is shown, the forms of the tab that closed are gone, and so are their changes.
  useEffect(() => { clearDirty(); }, [tab]);

  // The browser's own warning before a reload or a closed window while something is unsaved.
  useEffect(() => {
    if (!hasUnsaved) return;
    const warn = (e: BeforeUnloadEvent) => { e.preventDefault(); e.returnValue = ''; };
    window.addEventListener('beforeunload', warn);
    return () => window.removeEventListener('beforeunload', warn);
  }, [hasUnsaved]);

  // The address decides the tab (a tab link, Back, Forward or a bookmark). With unsaved changes the tutor is asked first; staying puts the address back.
  useEffect(() => {
    if (asked === tab) return;
    const chosen = confirmed.current === asked;
    confirmed.current = null;
    if (!chosen && Object.values(dirty.current).some(Boolean) && !window.confirm(UNSAVED_WARNING)) {
      navigate(teachingTabHref(tab));
      return;
    }
    clearDirty();
    setTab(asked);
    // Only when the address changes.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [asked]);

  const goTab = useCallback((next: TeachingTab, hash = '') => {
    if (next === tab && !hash) return;
    if (next !== tab && Object.values(dirty.current).some(Boolean)) {
      if (!window.confirm(UNSAVED_WARNING)) return;
      confirmed.current = next;
    }
    navigate(teachingTabHref(next, hash));
    if (!hash) window.scrollTo({ top: 0 });
  }, [tab, navigate]);

  // A part of the tab named in the address (#public-page): the cards load a moment after the page does, so it is looked for for a few seconds.
  useEffect(() => {
    const id = SECTION_IDS[location.hash];
    if (!id) return;
    let tries = 0;
    const timer = window.setInterval(() => {
      const el = document.getElementById(id);
      tries += 1;
      if (el) { el.scrollIntoView({ behavior: 'smooth', block: 'start' }); window.clearInterval(timer); }
      else if (tries > 30) window.clearInterval(timer);
    }, 200);
    return () => window.clearInterval(timer);
  }, [location.hash, location.key, tab]);

  // On a narrow screen the tabs scroll sideways; the selected one is brought into view.
  const listRef = useRef<HTMLUListElement>(null);
  useEffect(() => {
    const list = listRef.current;
    const el = list?.querySelector<HTMLElement>('[aria-current="page"]');
    if (!list || !el) return;
    const left = el.offsetLeft - list.offsetLeft;
    if (left < list.scrollLeft || left + el.offsetWidth > list.scrollLeft + list.clientWidth) {
      list.scrollTo({ left: Math.max(0, left - (list.clientWidth - el.offsetWidth) / 2) });
    }
  }, [tab]);

  // Receipt details belong with earnings (section 14): on the Earnings page when the tutor has one, here otherwise, so they can always be reached.
  const { visible: walletVisible } = useWalletVisible(tutorId, false);

  return (
    <div className="teaching-workspace w-full max-w-[1500px] mx-auto" data-teaching-page>
      <header className="mb-0">
        <h1 className="text-[26px] md:text-[30px] font-extrabold text-[#0D1728] leading-tight">Teaching</h1>
        <p className="text-sm md:text-[15px] text-slate-600 mt-1">Manage your teaching services on Tutorlage.</p>
        <StageNotice />
      </header>
      <nav aria-label="Teaching sections" className="teaching-tabs" data-teaching-tabs>
        <ul ref={listRef} className="teaching-tabs__list">
          {TEACHING_TABS.map((t) => (
            <li key={t.id} className="shrink-0">
              <a
                href={teachingTabHref(t.id)}
                aria-current={t.id === tab ? 'page' : undefined}
                className="teaching-tab"
                data-teaching-tab={t.id}
                onClick={(e) => {
                  // A new tab or window (Ctrl, Cmd, Shift, middle click) is the browser's to open.
                  if (e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
                  e.preventDefault();
                  goTab(t.id);
                }}
              >
                {t.label}
              </a>
            </li>
          ))}
        </ul>
      </nav>
      <FoundingTeachingGate>
        <TeachingProfilePanel
          tutorId={tutorId}
          tab={tab}
          onTab={goTab}
          onSessions={onSessions}
          onDirty={onDirty}
          price={<PriceSliderCard onDirty={(d) => onDirty('price', d)} />}
          discountCodes={
            // the tutor's own discount codes (shows nothing while the feature is switched off)
            <TeachingAccordion title="Discount codes" icon={Ticket} testId="discount-codes">
              <OwnDiscountCodes />
            </TeachingAccordion>
          }
          publicPage={
            <>
              <PublicPageCard />
              {/* RUN 7: the tutor's own photo, pending until the company approves it (shows nothing for anyone who is not a tutor) */}
              <React.Suspense fallback={null}>
                <MyPhotoCard />
              </React.Suspense>
            </>
          }
          viewPublicPage={<ViewPublicPage onSetUp={() => goTab('profile-verification', '#public-page')} />}
          receipts={walletVisible ? null : (
            <TeachingAccordion title="Receipt details" icon={Receipt} testId="receipt-details">
              <ReceiptDetailsCard />
            </TeachingAccordion>
          )}
          help={<SessionsHelp />}
          // recruitment standards, stage 5: the progress of the first ratings, each subject's status, low ratings and requests, under Level progress (draws nothing while the switch recruitment_screens_on is off)
          standing={<StandingCards api={realStandingApi} />}
          safeguarding={(openDocuments) => <SafeguardingChecklist onDocuments={openDocuments} onSubjects={() => goTab('subjects-pricing')} />}
        />
      </FoundingTeachingGate>
    </div>
  );
};
