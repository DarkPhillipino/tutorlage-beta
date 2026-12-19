import React, { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { GraduationCap } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import { ACADEMY_PATH, isFoundations, loadCourses, type CourseList } from '../lib/academy';
import { ProgressBar } from './ProgressBar';

// ACADEMY PHASE 1B (PM line 210 (2)): the dashboard card. It shows nothing at all while the database switch academy_enabled is OFF, while no course has
// been approved, or if the database cannot be read (an error never breaks the dashboard). One line of progress and one button.
export const AcademyCard: React.FC = () => {
  const [list, setList] = useState<CourseList | null>(null);
  const navigate = useNavigate();
  useEffect(() => {
    let live = true;
    loadCourses(supabase).then((l) => { if (live) setList(l); }).catch(() => undefined);
    return () => { live = false; };
  }, []);
  if (!list || !list.available) return null;
  const foundations = list.courses.filter((c) => isFoundations(c.code));
  if (foundations.length === 0) return null;
  const done = foundations.filter((c) => c.done).length;
  const waiting = list.courses.reduce((n, c) => n + c.reviews_due, 0);
  const started = foundations.some((c) => c.units_done > 0 || c.knowledge_passed);
  return (
    <section aria-label="Foundations of teaching" data-academy-card className="rounded-2xl border border-[#E0E6ED] bg-white p-4 md:p-5">
      <div className="flex flex-col gap-3 sm:flex-row sm:items-center">
        <GraduationCap className="w-6 h-6 text-[#0D1728] shrink-0" aria-hidden="true" />
        <div className="flex-1 min-w-0 space-y-2">
          <h2 className="text-[17px] font-bold text-[#0D1728] leading-snug">Foundations of teaching</h2>
          <p className="text-[14px] text-[#475569]">
            {done === foundations.length ? 'You have completed every course.' : started ? 'Pick up where you left off.' : 'Six short courses on teaching one learner well. Free, and saved as you go.'}
            {waiting > 0 ? ` ${waiting} quick ${waiting === 1 ? 'review is' : 'reviews are'} waiting.` : ''}
          </p>
          <ProgressBar label="Courses complete" done={done} total={foundations.length} />
        </div>
        <button type="button" onClick={() => { navigate(ACADEMY_PATH); window.scrollTo({ top: 0 }); }}
          className="inline-flex items-center justify-center min-h-12 w-full sm:w-auto px-5 rounded-lg bg-[#00852E] hover:bg-[#006F29] text-white text-[15px] font-semibold cursor-pointer">
          {done === foundations.length ? 'Open' : started ? 'Continue' : 'Start'}
        </button>
      </div>
    </section>
  );
};
