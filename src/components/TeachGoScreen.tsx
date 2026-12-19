import React, { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { CalendarDays, Check, CircleCheck, Coins, Loader2, SquarePlus, Star, Target, TrendingUp, UserRound, UserX, Users, Video, Monitor } from 'lucide-react';
import { TutorDashboardData } from '../types';
import { fetchTutorDashboard } from '../lib/queries';
import { supabase } from '../lib/supabaseClient';
import { AvailableRequestsQueue } from './AvailableRequestsQueue';
import { TutorNextSessions } from './TutorNextSessions';
import { FEATURES } from '../lib/features';
import { TutorDocumentsReminder } from './TutorOnboardingGate';
import { TutorStatusCard } from './TutorStatusCard';
import { AcademyCard } from './AcademyCard';
import { TurnOnAlertsCard } from './TurnOnAlertsCard';
import { WAITING_COPY, fetchTeachingWaiting, type WaitingClient } from '../lib/teachingWaiting';
import { DASH_COPY, ratingText, setupComplete, setupProgress, setupSteps } from '../lib/tutorDashboard';
import { useDashboardFacts } from '../lib/tutorDashboardData';
import { rand0 } from '../lib/wallet';

export type TeachingSection = 'availability' | 'public-page';

interface TeachGoScreenProps {
  tutorId: string;
  // Opens the Teaching page (tutorlage.com/teaching), at a part of it when one is named.
  onViewTeachingProfile: (section?: TeachingSection) => void;
  // Opens the "Sessions & history" page (a tutor sees the sessions they have to run there).
  onOpenSessions: () => void;
  // Opens the Wallet page (the tutor's earnings are paid into it). Only given while the wallet is open.
  onOpenEarnings?: () => void;
  // The first name in the greeting.
  firstName?: string;
}

const CARD = 'bg-white border border-[#E5E7EB] rounded-2xl shadow-[0_2px_6px_rgba(15,23,42,0.08)]';

// THE TUTOR DASHBOARD (PM, 9 Dec 2026, from the CEO's "Tutor dashboard redesign" specification and reference picture). Top to bottom: the academic welcome banner, four figures, the
// Get Started list beside the video room, four quick actions, and then everything the Teach screen had before (the bounty dashboard, the sessions and the alerts card), unchanged.
// Every figure is read from the account; a figure that cannot be read shows a dash. (The file keeps its name.)
export const TeachGoScreen: React.FC<TeachGoScreenProps> = ({ tutorId, onViewTeachingProfile, onOpenSessions, onOpenEarnings, firstName }) => {
  // Bumped when the tutor accepts a request, so the session shows under "Your upcoming sessions" at once.
  const [sessionsVersion, setSessionsVersion] = useState(0);
  const [tutor, setTutor] = useState<TutorDashboardData | null>(null);
  const [isLoading, setIsLoading] = useState(true);
  const [waiting, setWaiting] = useState<string[]>([]);
  const facts = useDashboardFacts(tutorId, sessionsVersion);

  useEffect(() => {
    fetchTutorDashboard(tutorId)
      .then((data) => setTutor(data))
      .catch(() => setTutor(null))
      .finally(() => setIsLoading(false));
  }, [tutorId]);

  useEffect(() => {
    let live = true;
    void fetchTeachingWaiting(supabase as unknown as WaitingClient).then((items) => { if (live) setWaiting(items); });
    return () => {
      live = false;
    };
  }, [tutorId]);

  if (isLoading) {
    return (
      <div className="max-w-md mx-auto w-full bg-white rounded-2xl p-16 shadow-sm border border-slate-200/80 flex items-center justify-center text-slate-400">
        <Loader2 className="w-5 h-5 animate-spin mr-2" />
        <span className="text-sm font-semibold">Loading…</span>
      </div>
    );
  }

  if (!tutor) {
    return (
      // PM line 151, fault 5: not a dead end. Someone signed in as a learner who opens Teach is told so and offered the one way forward.
      <div data-not-a-tutor className="max-w-md lg:max-w-3xl mx-auto w-full bg-white rounded-2xl p-8 lg:p-12 shadow-sm border border-slate-200/80 text-center">
        <UserX className="w-8 h-8 text-slate-300 mx-auto mb-2" aria-hidden="true" />
        <h1 className="text-lg font-extrabold text-[#0F172A]">You are signed in as a learner</h1>
        <p className="text-xs text-slate-600 mt-1 leading-relaxed">Teaching is for tutors. If you would like to teach on Tutorlage, you can become a tutor.</p>
        <Link to="/teach" className="mt-4 inline-flex items-center justify-center min-h-11 px-5 rounded-lg bg-[#15803D] hover:bg-[#166534] text-white text-xs font-bold">Become a tutor</Link>
      </div>
    );
  }

  const steps = setupSteps({ hasSubjects: tutor.subjects.length > 0, hasAvailability: facts.hasAvailability === true });
  // Until the availability answer arrives the list is not shown as unfinished, so a tutor who is set up never sees the checklist flash.
  const stepsKnown = facts.hasAvailability !== null;
  const progress = setupProgress(steps);
  const showChecklist = stepsKnown && !setupComplete(steps);
  const goBounties = () => document.getElementById('tutor-bounties')?.scrollIntoView({ behavior: 'smooth', block: 'start' });
  const n = facts.upcomingSessions;
  const dash = '—';

  const stats = [
    { id: 'sessions', label: 'Upcoming Sessions', value: n === null ? dash : String(n), Icon: CalendarDays, tile: 'bg-[#EAF8EF] border-[#CDEBD8]', circle: 'bg-[#D3F0DE]', icon: 'text-[#08752D]' },
    { id: 'bounties', label: 'Active Bounties', value: facts.activeBounties === null ? dash : String(facts.activeBounties), Icon: Users, tile: 'bg-white border-[#E5E7EB]', circle: 'bg-[#EAF8EF]', icon: 'text-[#08752D]' },
    { id: 'earnings', label: 'Earnings (This Month)', value: facts.earningsRand === null ? dash : rand0(facts.earningsRand), Icon: Coins, tile: 'bg-white border-[#E5E7EB]', circle: 'bg-[#EAF8EF]', icon: 'text-[#08752D]' },
    { id: 'rating', label: 'Tutor Rating', value: ratingText(tutor.rating, tutor.reviewsCount), Icon: Star, tile: 'bg-white border-[#E5E7EB]', circle: 'bg-[#FEF3C7]', icon: 'text-[#F59E0B]' },
  ];

  const actions = [
    { id: 'booked', title: 'Get Booked', sub: 'Share your booking page', Icon: SquarePlus, onClick: () => onViewTeachingProfile('public-page'), dark: true },
    { id: 'bounties', title: 'Browse Bounties', sub: 'Find student requests', Icon: Target, onClick: goBounties, dark: false },
    { id: 'teaching', title: 'Edit Teaching Page', sub: 'Update your profile and rates', Icon: Monitor, onClick: () => onViewTeachingProfile(), dark: false },
    onOpenEarnings
      ? { id: 'earnings', title: 'View Earnings', sub: 'See your income and payouts', Icon: TrendingUp, onClick: onOpenEarnings, dark: false }
      : { id: 'sessions', title: 'My Sessions', sub: 'See your sessions and history', Icon: CalendarDays, onClick: onOpenSessions, dark: false },
  ];

  return (
    <div className="w-full space-y-6" data-tutor-dashboard>
      {/* Master 7cx: only when FEATURES.tutorOnboarding is on and the tutor chose "finish later". */}
      <TutorDocumentsReminder tutorId={tutorId} />
      <TutorStatusCard />
      <AcademyCard />

      {/* The welcome banner: the picture is the background only; every word on it is live text. */}
      <section className="tutor-welcome-banner" data-tutor-banner>
        <div className="relative z-10 max-w-[560px]">
          <p className="text-[13px] font-semibold uppercase tracking-[0.08em] text-slate-200">{DASH_COPY.eyebrow}</p>
          <h1 className="mt-1 text-[28px] sm:text-4xl font-extrabold leading-tight text-white">
            Welcome back{firstName ? `, ${firstName}` : ''} <span aria-hidden="true">{'\u{1F44B}'}</span>
          </h1>
          <p className="mt-2 text-base text-slate-200">{DASH_COPY.welcome}</p>
          <button
            type="button"
            onClick={onOpenSessions}
            className="mt-3 inline-flex items-center gap-2.5 min-h-11 px-4 rounded-full bg-[#17273F] border border-slate-600/40 text-[15px] font-semibold text-white hover:bg-[#1E3350] cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#22C55E]"
          >
            <CalendarDays className="w-5 h-5 text-[#22C55E] shrink-0" strokeWidth={1.9} aria-hidden="true" />
            <span>{n === null || n === 0 ? DASH_COPY.noSessions : DASH_COPY.sessions(n)}</span>
          </button>
        </div>
      </section>

      {/* The four figures. */}
      <section aria-label="Your figures" className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-4 xl:gap-6" data-tutor-stats>
        {stats.map(({ id, label, value, Icon, tile, circle, icon }) => (
          <div key={id} data-stat={id} className={`${tile} border rounded-2xl shadow-[0_2px_6px_rgba(15,23,42,0.08)] min-h-[96px] px-5 py-4 flex items-center gap-4`}>
            <span className={`${circle} w-[60px] h-[60px] rounded-full flex items-center justify-center shrink-0`}>
              <Icon className={`w-7 h-7 ${icon}`} strokeWidth={1.8} aria-hidden="true" />
            </span>
            <div className="min-w-0">
              <div className="text-sm font-medium text-[#475569]">{label}</div>
              <div className="text-[28px] font-bold leading-tight text-[#101827]">{value}</div>
            </div>
          </div>
        ))}
      </section>

      {/* Get Started (or, once set up, what is coming) beside the video room: about 63 : 37. */}
      <section className={`grid grid-cols-1 ${FEATURES.videoRooms ? 'xl:grid-cols-[63fr_37fr]' : ''} gap-6 items-stretch`}>
        {showChecklist ? (
          <div className={`${CARD} p-6`} data-get-started>
            <div className="flex items-end justify-between gap-6">
              <div>
                <h2 className="text-2xl font-extrabold text-[#101827]">{DASH_COPY.getStarted}</h2>
                <p className="text-[15px] text-[#475569] mt-1">{DASH_COPY.getStartedLead}</p>
              </div>
              <div className="hidden sm:block w-[220px] shrink-0">
                <div className="flex justify-between text-sm text-[#475569]"><span>Setup progress</span><span className="font-semibold">{progress.done}/{progress.total}</span></div>
                <div className="mt-1.5 h-2.5 rounded-full bg-[#E5E7EB] overflow-hidden" role="progressbar" aria-valuemin={0} aria-valuemax={progress.total} aria-valuenow={progress.done} aria-label="Setup progress">
                  <div className="h-full rounded-full bg-[#08752D]" style={{ width: `${progress.pct}%` }} />
                </div>
              </div>
            </div>
            <div className="sm:hidden mt-4">
              <div className="flex justify-between text-sm text-[#475569]"><span>Setup progress</span><span className="font-semibold">{progress.done}/{progress.total}</span></div>
              <div className="mt-1.5 h-2.5 rounded-full bg-[#E5E7EB] overflow-hidden"><div className="h-full rounded-full bg-[#08752D]" style={{ width: `${progress.pct}%` }} /></div>
            </div>
            <ul className="mt-5 rounded-xl border border-[#E5E7EB] overflow-hidden divide-y divide-[#E5E7EB]">
              {steps.map((s) => (
                <li key={s.id} data-step={s.id} data-done={s.done ? 'yes' : 'no'} className={`flex flex-wrap items-center gap-x-4 gap-y-3 px-4 py-3.5 ${s.done ? 'bg-[#F3F1EA]' : 'bg-white'}`}>
                  {s.done ? (
                    <span className="w-6 h-6 rounded-full bg-[#08752D] flex items-center justify-center shrink-0"><Check className="w-4 h-4 text-white" strokeWidth={3} aria-label="Done" /></span>
                  ) : (
                    <span className="w-6 h-6 rounded-full border-2 border-[#CBD5E1] shrink-0" aria-hidden="true" />
                  )}
                  <span className="w-11 h-11 rounded-full bg-[#EAF8EF] flex items-center justify-center shrink-0">
                    {s.id === 'teaching' ? <UserRound className="w-5 h-5 text-[#08752D]" strokeWidth={1.8} aria-hidden="true" /> : s.id === 'availability' ? <CalendarDays className="w-5 h-5 text-[#08752D]" strokeWidth={1.8} aria-hidden="true" /> : <CircleCheck className="w-5 h-5 text-[#08752D]" strokeWidth={1.8} aria-hidden="true" />}
                  </span>
                  <div className="min-w-0 flex-1 basis-48">
                    <div className={`text-base font-bold ${s.done ? 'line-through text-[#475569]' : 'text-[#101827]'}`}>{s.title}</div>
                    {!s.done && s.detail && <div className="text-sm text-[#475569]">{s.detail}</div>}
                  </div>
                  {s.action && (
                    <button
                      type="button"
                      onClick={() => onViewTeachingProfile(s.id === 'availability' ? 'availability' : undefined)}
                      className="min-h-11 px-5 rounded-[10px] border-2 border-[#08752D] text-[#08752D] text-[15px] font-bold hover:bg-[#EAF8EF] cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#22C55E]"
                    >
                      {s.action}
                    </button>
                  )}
                </li>
              ))}
            </ul>
          </div>
        ) : stepsKnown ? (
          <div className={`${CARD} p-6`} data-up-next>
            <h2 className="text-2xl font-extrabold text-[#101827]">{DASH_COPY.upNext}</h2>
            <p className="text-[15px] text-[#475569] mt-1 mb-4">{DASH_COPY.upNextLead}</p>
            <TutorNextSessions tutorId={tutorId} refreshKey={sessionsVersion} onOpenSessions={onOpenSessions} emptyMessage={DASH_COPY.upNextEmpty} />
          </div>
        ) : (
          <div className={`${CARD} p-6 flex items-center justify-center text-slate-400`}><Loader2 className="w-5 h-5 animate-spin" aria-label="Loading" /></div>
        )}

        {/* Video rooms (master 7bm): open a room and share its link, or go back into one still open. The text matters: the database refuses a learner under 18 in a tutor's room, so
            tutors should not send them the link. Hidden until FEATURES.videoRooms is switched on. */}
        {FEATURES.videoRooms && (
          <div className="relative overflow-hidden rounded-2xl border border-[#CFEBD9] bg-[#F1FAF4] shadow-[0_2px_6px_rgba(15,23,42,0.08)] p-6 flex flex-col" data-video-room>
            <span aria-hidden="true" className="absolute -top-10 -right-10 w-[130px] h-[130px] rounded-full bg-[#DCF5E5]" />
            <svg aria-hidden="true" className="absolute top-3 right-3 w-[92px] h-[78px]" viewBox="0 0 92 78" fill="none" stroke="#8DCEAB" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round">
              <rect x="14" y="8" width="64" height="42" rx="5" />
              <path d="M6 62h80l-6 8H12z" />
              <path d="M40 21l16 8-16 8z" />
            </svg>
            <span className="relative w-14 h-14 rounded-xl bg-[#DCF5E5] flex items-center justify-center"><Video className="w-9 h-9 text-[#08752D]" strokeWidth={1.8} aria-hidden="true" /></span>
            <h2 className="relative mt-4 text-2xl font-extrabold text-[#101827]">{DASH_COPY.video}</h2>
            <p className="relative mt-2 text-[15px] leading-relaxed text-[#475569] flex-1">{DASH_COPY.videoLead}</p>
            <Link to="/room" className="relative mt-5 w-full min-h-[50px] rounded-[10px] bg-[#08752D] hover:bg-[#065F24] text-white text-base font-bold inline-flex items-center justify-center gap-2.5 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#22C55E] focus-visible:ring-offset-2">
              <Video className="w-5 h-5" strokeWidth={1.9} aria-hidden="true" /> {DASH_COPY.videoButton}
            </Link>
          </div>
        )}
      </section>

      {/* Quick actions: each card is one button across its whole face. */}
      <section aria-label="Quick actions">
        <h2 className="text-2xl font-extrabold text-[#101827] mb-3">Quick Actions</h2>
        <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-4 xl:gap-6" data-tutor-actions>
          {actions.map(({ id, title, sub, Icon, onClick, dark }) => (
            <button
              key={id}
              type="button"
              onClick={onClick}
              data-action={id}
              className={`text-left rounded-2xl min-h-[80px] px-4 py-4 flex items-center gap-3.5 cursor-pointer transition-colors shadow-[0_2px_6px_rgba(15,23,42,0.08)] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#22C55E] focus-visible:ring-offset-2 ${
                dark ? 'bg-[#103F38] border border-[#103F38] text-white hover:bg-[#0C332D]' : 'bg-white border border-[#E5E7EB] text-[#101827] hover:bg-[#F8FAF9]'
              }`}
            >
              <span className={`w-12 h-12 rounded-full flex items-center justify-center shrink-0 ${dark ? 'bg-[#08752D]' : 'bg-[#EAF8EF]'}`}>
                <Icon className={`w-6 h-6 ${dark ? 'text-white' : 'text-[#08752D]'}`} strokeWidth={1.8} aria-hidden="true" />
              </span>
              <span className="min-w-0">
                <span className="block text-[17px] font-bold leading-tight">{title}</span>
                <span className={`block text-sm mt-0.5 ${dark ? 'text-slate-200' : 'text-[#475569]'}`}>{sub}</span>
              </span>
            </button>
          ))}
        </div>
      </section>

      {/* Everything the Teach screen had before, kept in the same design: the bounty dashboard (requests sent to this tutor, then the open board; accepting one turns it into a session),
          the sessions to run while the Get Started list is on show, and the alerts card. */}
      <section id="tutor-bounties" className="scroll-mt-24 grid grid-cols-1 lg:grid-cols-2 gap-4 lg:gap-6 items-start" data-bounty-section>
        <div className="space-y-4">
          {waiting.length > 0 && (
            <div data-teaching-waiting className="rounded-xl border-2 border-[#0F172A] bg-white px-3 py-3">
              <p className="text-xs font-semibold text-[#0F172A]">{WAITING_COPY.line(waiting)}</p>
              <button type="button" onClick={() => onViewTeachingProfile('public-page')} className="mt-2 min-h-11 px-4 rounded-lg bg-[#15803D] hover:bg-[#166534] text-white text-xs font-bold cursor-pointer">{WAITING_COPY.open}</button>
            </div>
          )}
          <AvailableRequestsQueue tutorId={tutor.id} onAccepted={() => setSessionsVersion((v) => v + 1)} />
        </div>
        <div className="space-y-4">
          {/* The sessions this tutor has accepted, each with "Start video call" (CEO, 17 Oct 2026). Shown here while the Get Started list takes the top; otherwise they are the "Up next" panel above. */}
          {showChecklist && <TutorNextSessions tutorId={tutorId} refreshKey={sessionsVersion} onOpenSessions={onOpenSessions} />}
          {/* RUN 6: renders nothing while the database setting web_push_enabled is off */}
          <TurnOnAlertsCard />
        </div>
      </section>
    </div>
  );
};
