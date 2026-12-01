import React, { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { BookOpen, Loader2, UserX, Video } from 'lucide-react';
import { TutorDashboardData } from '../types';
import { fetchTutorDashboard } from '../lib/queries';
import { supabase } from '../lib/supabaseClient';
import { AvailableRequestsQueue } from './AvailableRequestsQueue';
import { TutorNextSessions } from './TutorNextSessions';
import { FEATURES } from '../lib/features';
import { TutorDocumentsReminder } from './TutorOnboardingGate';
import { TutorStatusCard } from './TutorStatusCard';
import { TurnOnAlertsCard } from './TurnOnAlertsCard';
import { WAITING_COPY, fetchTeachingWaiting, type WaitingClient } from '../lib/teachingWaiting';

interface TeachGoScreenProps {
  tutorId: string;
  // Opens the Teaching page (tutorlage.com/teaching).
  onViewTeachingProfile: () => void;
  // Opens the "Sessions & history" page (a tutor sees the sessions they have to run there).
  onOpenSessions: () => void;
}

// THE TEACH SCREEN (CEO, 30 Nov 2026): requests first. The bounty dashboard, then the sessions the tutor has to run and the alerts card. The GO button,
// its map panel and "You're online / offline" are gone (it changed nothing a family could see), and requests always show. Level progress, the public
// page, the photo and the tips are on the Teaching page. (The file keeps its name.)
export const TeachGoScreen: React.FC<TeachGoScreenProps> = ({ tutorId, onViewTeachingProfile, onOpenSessions }) => {
  // Bumped when the tutor accepts a request, so the session shows under "Your upcoming sessions" at once.
  const [sessionsVersion, setSessionsVersion] = useState(0);
  const [tutor, setTutor] = useState<TutorDashboardData | null>(null);
  const [isLoading, setIsLoading] = useState(true);
  const [waiting, setWaiting] = useState<string[]>([]);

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
      <div className="max-w-md mx-auto w-full bg-white rounded-2xl p-16 shadow-sm border border-slate-200/80 text-center">
        <UserX className="w-8 h-8 text-slate-300 mx-auto mb-2" />
        <p className="text-sm font-bold text-[#0F172A]">No tutor profile found</p>
      </div>
    );
  }

  return (
    <div className="max-w-md mx-auto w-full">
      {/* Master 7cx: only when FEATURES.tutorOnboarding is on and the tutor chose "finish later". */}
      <TutorDocumentsReminder tutorId={tutorId} />
      <TutorStatusCard />
      <div className="bg-white rounded-2xl overflow-hidden shadow-sm border border-slate-200/80 p-4 sm:p-6 space-y-4">
        <div className="flex items-center justify-between gap-3">
          <h1 className="text-lg font-extrabold text-[#0F172A]">Teach</h1>
          <button type="button" onClick={onViewTeachingProfile} className="inline-flex items-center gap-1.5 min-h-11 px-3 rounded-lg border border-slate-300 text-xs font-bold text-[#0F172A] hover:bg-slate-50 cursor-pointer">
            <BookOpen className="w-4 h-4 text-[#15803D]" aria-hidden="true" /> Teaching page
          </button>
        </div>

        {waiting.length > 0 && (
          <div data-teaching-waiting className="rounded-xl border-2 border-[#0F172A] bg-white px-3 py-3">
            <p className="text-xs font-semibold text-[#0F172A]">{WAITING_COPY.line(waiting)}</p>
            <button type="button" onClick={onViewTeachingProfile} className="mt-2 min-h-11 px-4 rounded-lg bg-[#15803D] hover:bg-[#166534] text-white text-xs font-bold cursor-pointer">{WAITING_COPY.open}</button>
          </div>
        )}

        {/* The bounty dashboard: requests sent to this tutor, then the open board. Accepting one turns it into a session. */}
        <AvailableRequestsQueue tutorId={tutor.id} onAccepted={() => setSessionsVersion((v) => v + 1)} />

        {/* The sessions this tutor has accepted, each with "Start video call" (CEO, 17 Oct 2026). Nothing shows when there are none. */}
        <TutorNextSessions tutorId={tutorId} refreshKey={sessionsVersion} onOpenSessions={onOpenSessions} />

        {/* RUN 6: renders nothing while the database setting web_push_enabled is off */}
        <TurnOnAlertsCard />

        {/* Video rooms (master 7bm): open a room and share its link, or go back into one still open. Hidden until
            FEATURES.videoRooms is switched on. The text matters: the database refuses a learner under 18 in a
            tutor's room, so tutors should not send them the link. */}
        {FEATURES.videoRooms && (
          <div className="bg-[#FAF7F2] rounded-2xl p-4 border border-slate-200 space-y-2">
            <div className="flex items-center space-x-1.5">
              <Video className="w-3.5 h-3.5 text-[#15803D]" />
              <span className="text-[11px] font-bold text-slate-500 uppercase tracking-wider">Video room</span>
            </div>
            <p className="text-[11px] text-slate-600 leading-relaxed">
              Open a room and share its link with adult learners or parents. They wait in a lobby until you let them in.
              A learner under 18 joins through their booked session instead.
            </p>
            <Link
              to="/room"
              className="inline-flex items-center gap-1.5 bg-[#15803D] hover:bg-[#166534] text-white text-xs font-bold px-3 py-2 rounded-lg"
            >
              <Video className="w-3.5 h-3.5" />
              Open or find a video room
            </Link>
          </div>
        )}
      </div>
    </div>
  );
};
