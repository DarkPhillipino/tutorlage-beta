import React, { useEffect, useState } from 'react';
import { CircleCheck, Circle } from 'lucide-react';
import { fetchTutorAvailability, fetchTutorDashboard, fetchUpcomingTutorSessions } from '../lib/queries';
import { supabase } from '../lib/supabaseClient';
import { growthSteps, type GrowthFacts } from '../lib/teachingPageFacts';

// "GROW ON TUTORLAGE", the card at the foot of the tutor's sidebar (the CEO's Teaching page specification, section 6). The four ticks are read from the account: verified, a subject added,
// weekly times set, and a session ever booked with this tutor. A tick is never shown for what has not happened (no sessions: no tick on "Get your first booking"). While the facts load, or if
// they cannot be read, the card is not drawn at all rather than showing a wrong tick.
export const TutorGrowthCard: React.FC<{ tutorId: string }> = ({ tutorId }) => {
  const [facts, setFacts] = useState<GrowthFacts | null>(null);

  useEffect(() => {
    let live = true;
    (async () => {
      try {
        const [tutor, slots, upcoming, booked] = await Promise.all([
          fetchTutorDashboard(tutorId),
          fetchTutorAvailability(tutorId),
          fetchUpcomingTutorSessions(tutorId),
          // Any session ever booked with this tutor (the tutor can read their own rows only). One row is enough to know.
          supabase.from('sessions').select('id', { head: false, count: 'exact' }).eq('tutor_id', tutorId).limit(1),
        ]);
        if (!live || !tutor) return;
        setFacts({
          verified: tutor.verified,
          hasSubjects: tutor.subjects.length > 0,
          hasAvailability: slots.length > 0,
          hasBooking: upcoming.length > 0 || tutor.totalSessionsCompleted > 0 || (booked.data?.length ?? 0) > 0,
        });
      } catch {
        /* nothing is shown rather than a wrong tick */
      }
    })();
    return () => { live = false; };
  }, [tutorId]);

  if (!facts) return null;
  const steps = growthSteps(facts);
  return (
    <section aria-label="Grow on Tutorlage" data-growth-card className="tutor-growth-card mx-2.5 mb-6 mt-2">
      <img src="/images/teaching/tutor-growth-books.webp" alt="" aria-hidden="true" width={130} height={119} className="tutor-growth-card__image" loading="lazy" decoding="async" />
      <div className="tutor-growth-card__content">
        <h2 className="text-lg font-bold text-white leading-tight">Grow on Tutorlage</h2>
        <ul className="mt-3 space-y-2.5">
          {steps.map((s) => (
            <li key={s.id} data-growth-step={s.id} data-done={s.done ? 'true' : 'false'} className="flex items-center gap-2.5 text-[13.5px] text-white">
              {s.done
                ? <CircleCheck className="w-[18px] h-[18px] text-[#22C55E] shrink-0" strokeWidth={2} aria-hidden="true" />
                : <Circle className="w-[18px] h-[18px] text-slate-400 shrink-0" strokeWidth={2} aria-hidden="true" />}
              <span>{s.label}<span className="sr-only">{s.done ? ' (done)' : ' (not done yet)'}</span></span>
            </li>
          ))}
        </ul>
      </div>
    </section>
  );
};
