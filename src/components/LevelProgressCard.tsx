import React, { useEffect, useState } from 'react';
import { CheckCircle2, Circle } from 'lucide-react';
import { TutorDashboardData, SubTierDefinition } from '../types';
import { fetchTutorDashboard, fetchSubTierDefinitions } from '../lib/queries';
import { pickNextSubTier, isNextTierStep, LAST_TIER_SHOWN_AS_NEXT_STEP } from '../lib/nextLevel';

interface ProgressCriterion {
  label: string;
  met: boolean;
}

// The tutor's progress to the next level, on the Teaching page (it was on the Teach screen until 30 Nov 2026). Nothing shows for someone with no tutor
// profile, or while it loads, or if it cannot be read.
export const LevelProgressCard: React.FC<{ tutorId: string }> = ({ tutorId }) => {
  const [tutor, setTutor] = useState<TutorDashboardData | null>(null);
  const [nextSubTier, setNextSubTier] = useState<SubTierDefinition | null>(null);

  useEffect(() => {
    let live = true;
    fetchTutorDashboard(tutorId)
      .then(async (data) => {
        let next: SubTierDefinition | null = null;
        if (data?.tier) {
          const subTiers = await fetchSubTierDefinitions(data.tier.id);
          next = pickNextSubTier(data.currentSubTierId, data.tier.id, subTiers, null);
          if (!next && data.tier.id < LAST_TIER_SHOWN_AS_NEXT_STEP) {
            // From the last level of a tier the next step is the first level of the next tier (it used to say "Top tier reached" here).
            const above = await fetchSubTierDefinitions(data.tier.id + 1).catch(() => []);
            next = pickNextSubTier(data.currentSubTierId, data.tier.id, subTiers, above[0] ?? null);
          }
        }
        if (!live) return;
        setTutor(data);
        setNextSubTier(next);
      })
      .catch(() => { if (live) setTutor(null); });
    return () => {
      live = false;
    };
  }, [tutorId]);

  if (!tutor) return null;

  // A requirement of zero isn't a step, so it's left out (e.g. 1D has no grade uplift since 2026-10-07).
  const criteria: ProgressCriterion[] = nextSubTier
    ? [
        { threshold: nextSubTier.minHours, label: `${nextSubTier.minHours} hrs completed${tutor.priorHours > 0 ? ' (Tutorlage and outside)' : ''}`, met: tutor.totalCompletedHours + tutor.priorHours >= nextSubTier.minHours },
        { threshold: nextSubTier.minRating, label: `${nextSubTier.minRating.toFixed(2)} avg rating`, met: tutor.rating >= nextSubTier.minRating },
        { threshold: nextSubTier.minWrittenReviews, label: `${nextSubTier.minWrittenReviews} written reviews`, met: tutor.reviewsCount >= nextSubTier.minWrittenReviews },
        { threshold: nextSubTier.minRepeatRatePct, label: `${nextSubTier.minRepeatRatePct}% repeat rate`, met: tutor.repeatStudentRatePct >= nextSubTier.minRepeatRatePct },
        { threshold: nextSubTier.minDistinctStudentsUplift, label: `${nextSubTier.minDistinctStudentsUplift} students uplifted`, met: tutor.qualifiedUpliftStudentsCount >= nextSubTier.minDistinctStudentsUplift },
        { threshold: nextSubTier.requiredGradeUpliftPct, label: `${nextSubTier.requiredGradeUpliftPct}% grade uplift`, met: tutor.avgGradeUpliftPct >= nextSubTier.requiredGradeUpliftPct },
      ]
        .filter((c) => c.threshold !== 0)
        .map(({ label, met }) => ({ label, met }))
    : [];
  const metCount = criteria.filter((c) => c.met).length;
  const progressPct = criteria.length ? Math.round((metCount / criteria.length) * 100) : 100;

  if (nextSubTier) {
    return (
      <div className="bg-[#FAF7F2] rounded-2xl p-4 border border-slate-200" data-level-progress>
        <div className="flex items-center justify-between mb-2">
          <span className="text-xs font-bold text-[#0F172A]">
            {tutor.tier && isNextTierStep({ tierId: tutor.tier.id }, nextSubTier)
              ? `Unlock level ${nextSubTier.id}`
              : <>Unlock {tutor.tier?.publicName} {nextSubTier.subTierCode}</>}
          </span>
          <span className="text-xs font-black text-[#15803D]">{progressPct}%</span>
        </div>
        <div className="w-full h-2 rounded-full bg-slate-200 overflow-hidden mb-3">
          <div className="h-full bg-[#15803D] rounded-full transition-all" style={{ width: `${progressPct}%` }} />
        </div>
        <div className="space-y-1.5">
          {criteria.map((c, idx) => (
            <div key={idx} className="flex items-center space-x-2 text-[11px]">
              {c.met ? <CheckCircle2 className="w-3.5 h-3.5 text-[#15803D] shrink-0" /> : <Circle className="w-3.5 h-3.5 text-slate-300 shrink-0" />}
              <span className={c.met ? 'text-slate-600' : 'text-slate-500'}>{c.label}</span>
            </div>
          ))}
        </div>
      </div>
    );
  }
  // Only a tutor who has a level can have reached the last one: an applicant with no level yet sees nothing here.
  return tutor.tier ? (
    <div className="bg-[#FAF7F2] rounded-2xl p-4 border border-slate-200 text-center" data-level-progress>
      <span className="text-xs font-bold text-[#15803D]">Top tier reached — great work!</span>
    </div>
  ) : null;
};
