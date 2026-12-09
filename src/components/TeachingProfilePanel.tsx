import React, { useEffect, useState } from 'react';
import { Star, ShieldCheck, Loader2, MessageCircle, MessageSquare, Clock, UserX, Pencil, Check, X, AlertCircle, MapPin, Calendar, CalendarCheck, CalendarDays } from 'lucide-react';
import { TutorDashboardData, TutorReview, TutorAvailabilitySlot, TutorSession, Institution } from '../types';
import { fetchTutorDashboard, fetchTutorReviews, fetchTutorAvailability, fetchUpcomingTutorSessions, updateTutorProfile } from '../lib/queries';
import { getErrorMessage } from '../lib/errors';
import { formatSaDate } from '../lib/saTime';
import { TutorCalendar } from './TutorCalendar';
import { TutorSessionsPanel } from './TutorSessionsPanel';
import { PayoutAccountPanel } from './PayoutAccountPanel';
import { VerificationDocumentsPanel } from './VerificationDocumentsPanel';
import { Tier1Panel } from './Tier1Panel';
import { FEATURES, PAYMENTS_NOT_OPEN } from '../lib/features';
import { AvailabilityEditor } from './AvailabilityEditor';
import { SubjectCompetencyEditor } from './SubjectCompetencyEditor';
import { InstitutionModal } from './InstitutionModal';
import { TeachingDialog } from './TeachingDialog';
import { TeachingAccordion } from './TeachingAccordion';
import { AvailabilityCard, CARD, DocumentsSummaryCard, PRIMARY_BUTTON, PayoutSummaryCard, SECONDARY_BUTTON, UpcomingSessionsCard } from './TeachingSummaryCards';
import { ratingFigure } from '../lib/teachingPageFacts';

// THE TEACHING PAGE's workspace (the CEO's "Teaching Page Redesign", PM 9 Dec 2026). Two independent columns from 1024px (about 54:46); one column below that, in the order the
// specification gives for a phone. Left: heading, profile, figures, status, subjects, price and the tools. Right: availability, upcoming sessions, tips, documents and where
// the tutor is paid. This file owns the tutor's data; the page (TeachingPage) hands in the cards that read their own (price, codes, public page, photo, receipts) so each
// keeps its own switch. Every working editor is still here, opened from a button or an expandable panel; nothing was removed.
interface TeachingProfilePanelProps {
  tutorId: string;
  // The heading, "Back to Teach", and the Preview button.
  heading: React.ReactNode;
  // The price card (draws nothing while the price is not the tutor's to set).
  price: React.ReactNode;
  // Expandable panels that hold the page's other working cards.
  toolsLeft: React.ReactNode;
  toolsRight: React.ReactNode;
  // The tips card.
  tips: React.ReactNode;
  // Opens the Sessions page ("View All").
  onSessions: () => void;
}

const cap = (s: string) => (s ? s.charAt(0).toUpperCase() + s.slice(1) : s);

export const TeachingProfilePanel: React.FC<TeachingProfilePanelProps> = ({ tutorId, heading, price, toolsLeft, toolsRight, tips, onSessions }) => {
  const [tutor, setTutor] = useState<TutorDashboardData | null>(null);
  const [reviews, setReviews] = useState<TutorReview[]>([]);
  const [availability, setAvailability] = useState<TutorAvailabilitySlot[]>([]);
  const [sessions, setSessions] = useState<TutorSession[]>([]);
  const [isLoading, setIsLoading] = useState(true);

  const [isEditingProfile, setIsEditingProfile] = useState(false);
  const [headlineDraft, setHeadlineDraft] = useState('');
  const [institutionDraft, setInstitutionDraft] = useState<Institution | null>(null);
  const [isInstitutionModalOpen, setIsInstitutionModalOpen] = useState(false);
  const [isSavingProfile, setIsSavingProfile] = useState(false);
  const [profileError, setProfileError] = useState<string | null>(null);

  // The four panels that open on a button, and the counters that make the summary cards read again after one closes.
  const [hoursOpen, setHoursOpen] = useState(false);
  const [docsOpen, setDocsOpen] = useState(false);
  const [bankOpen, setBankOpen] = useState(false);
  const [docsKey, setDocsKey] = useState(0);
  const [bankKey, setBankKey] = useState(0);

  useEffect(() => {
    fetchTutorDashboard(tutorId)
      .then(async (data) => {
        setTutor(data);
        if (data) {
          const [r, a, s] = await Promise.all([
            fetchTutorReviews(data.id),
            fetchTutorAvailability(data.id),
            fetchUpcomingTutorSessions(data.id),
          ]);
          setReviews(r);
          setAvailability(a);
          setSessions(s);
        }
      })
      .catch(() => setTutor(null))
      .finally(() => setIsLoading(false));
  }, [tutorId]);

  // /teaching#availability (the dashboard's "Add Availability") goes straight to the hours editor.
  useEffect(() => {
    if (!isLoading && tutor && window.location.hash === '#availability') setHoursOpen(true);
  }, [isLoading, tutor]);

  const handleStartEditProfile = () => {
    if (!tutor) return;
    setHeadlineDraft(tutor.headline ?? '');
    setInstitutionDraft(tutor.institutionId ? { id: tutor.institutionId, name: tutor.institutionName ?? '', curriculum: '', institutionType: '' } : null);
    setProfileError(null);
    setIsEditingProfile(true);
  };

  const handleSaveProfile = async () => {
    if (!tutor) return;
    setProfileError(null);

    setIsSavingProfile(true);
    try {
      await updateTutorProfile(tutor.id, {
        headline: headlineDraft.trim(),
        institutionId: institutionDraft?.id ?? null,
      });
      setTutor({
        ...tutor,
        headline: headlineDraft.trim(),
        institutionId: institutionDraft?.id ?? null,
        institutionName: institutionDraft?.name ?? null,
      });
      setIsEditingProfile(false);
    } catch (e) {
      setProfileError(getErrorMessage(e, 'Could not save your profile.'));
    } finally {
      setIsSavingProfile(false);
    }
  };

  // "Photo and public page" in the Edit Profile panel: close it and open that expandable panel.
  const goToPublicPage = () => {
    setIsEditingProfile(false);
    window.location.hash = '#public-page';
    window.setTimeout(() => document.getElementById('tutor-public-page')?.scrollIntoView({ behavior: 'smooth', block: 'start' }), 250);
  };

  if (isLoading) {
    return (
      <div className="flex items-center justify-center py-16 text-slate-400">
        <Loader2 className="w-5 h-5 animate-spin mr-2" />
        <span className="text-sm font-semibold">Loading teaching profile…</span>
      </div>
    );
  }

  if (!tutor) {
    return (
      <div className="bg-white rounded-2xl p-6 border border-slate-200 text-center space-y-2">
        <UserX className="w-8 h-8 text-slate-400 mx-auto" />
        <h4 className="text-sm font-bold text-[#0F172A]">No tutor profile found</h4>
        <p className="text-xs text-slate-500 max-w-xs mx-auto">
          There isn't a tutor profile to show yet.
        </p>
      </div>
    );
  }

  const onboarding = tutor.onboardingStatus?.replace(/_/g, ' ') || 'Unknown';
  const onboardingGood = tutor.onboardingStatus === 'verified' || tutor.onboardingStatus === 'approved';
  const metric = 'min-w-0 min-h-[86px] md:min-h-[92px] flex flex-col items-center justify-center gap-1 bg-white rounded-xl md:rounded-[14px] border border-[#E0E6ED] px-1 py-2 text-center';

  return (
    <div className="teaching-grid" data-teaching-grid>
      <div className="teaching-column" data-teaching-left>
        <div className="order-1 lg:order-none min-w-0">{heading}</div>

        {/* Profile summary */}
        <section className={`${CARD} order-2 lg:order-none`} aria-label="Your profile" data-profile-card>
          <div className="flex items-center gap-3 md:gap-3.5 min-h-[72px]">
            {tutor.avatarUrl ? (
              <img src={tutor.avatarUrl} alt={tutor.name} className="w-[52px] h-[52px] md:w-16 md:h-16 rounded-[14px] md:rounded-2xl object-cover border border-[#E0E6ED] shrink-0" />
            ) : (
              <div className="w-[52px] h-[52px] md:w-16 md:h-16 rounded-[14px] md:rounded-2xl bg-[#00852E] text-white font-extrabold flex items-center justify-center text-[22px] md:text-[28px] shrink-0" aria-hidden="true">
                {tutor.name.charAt(0)}
              </div>
            )}
            <div className="min-w-0 flex-1">
              <div className="flex flex-wrap items-center gap-x-2 gap-y-1">
                <span className="text-base md:text-lg font-bold text-[#0D1728] break-words">{tutor.name}</span>
                {tutor.verified && (
                  <span className="inline-flex items-center gap-1 h-6 px-2.5 rounded-full bg-[#D1FAE5] text-[#08752F] text-xs font-semibold border border-[#A7F3D0] shrink-0">
                    <ShieldCheck className="w-3.5 h-3.5" strokeWidth={2} aria-hidden="true" /> Verified
                  </span>
                )}
              </div>
              <div className="text-sm text-slate-600 truncate">{tutor.headline || 'Tutorlage Tutor'}</div>
              {/* The price comes from the level (Model 3, 12a); the old self-set hourly rate is no longer used anywhere, so it isn't shown or editable (backlog 7aw). */}
              <div className="text-sm text-[#006F29] font-semibold">
                {tutor.tier ? `${tutor.tier.publicName} · ` : ''}Level {tutor.currentSubTierId}
              </div>
            </div>
            <button type="button" onClick={handleStartEditProfile} className="teaching-button shrink-0 inline-flex items-center gap-1.5 min-h-11 md:min-h-9 px-3 rounded-lg border border-[#D5DBE3] bg-white hover:bg-slate-50 text-sm font-semibold text-[#0D1728] cursor-pointer" aria-label="Edit teaching profile">
              <Pencil className="w-[18px] h-[18px]" aria-hidden="true" />
              <span className="hidden sm:inline">Edit Profile</span>
            </button>
          </div>
        </section>

        {/* Stats */}
        <div className="grid grid-cols-2 md:grid-cols-4 gap-2 order-3 lg:order-none" data-teaching-metrics>
          <div className={metric}>
            <Calendar className="w-[22px] h-[22px] md:w-6 md:h-6 text-[#008C32]" strokeWidth={2} aria-hidden="true" />
            <div className="text-xl md:text-[22px] font-extrabold text-[#0D1728] leading-none">{tutor.totalSessionsCompleted}</div>
            <div className="text-xs md:text-[13px] text-slate-600">Sessions</div>
          </div>
          <div className={metric}>
            <Clock className="w-[22px] h-[22px] md:w-6 md:h-6 text-[#008C32]" strokeWidth={2} aria-hidden="true" />
            <div className="text-xl md:text-[22px] font-extrabold text-[#0D1728] leading-none">{tutor.totalCompletedHours}</div>
            <div className="text-xs md:text-[13px] text-slate-600">{tutor.priorHours > 0 ? 'Tutorlage hours' : 'Hours'}</div>
            {tutor.priorHours > 0 && <div className="text-[11px] text-slate-600 font-semibold leading-tight">+ {tutor.priorHours} outside Tutorlage</div>}
          </div>
          <div className={metric}>
            <Star className="w-[22px] h-[22px] md:w-6 md:h-6 text-[#008C32]" strokeWidth={2} aria-hidden="true" />
            <div className="text-xl md:text-[22px] font-extrabold text-[#0D1728] leading-none">
              {ratingFigure(tutor.rating, tutor.reviewsCount) === 'Not yet rated' ? <><span aria-hidden="true">—</span><span className="sr-only">Not yet rated</span></> : ratingFigure(tutor.rating, tutor.reviewsCount)}
            </div>
            <div className="text-xs md:text-[13px] text-slate-600">Rating</div>
          </div>
          <div className={metric}>
            <MessageCircle className="w-[22px] h-[22px] md:w-6 md:h-6 text-[#008C32]" strokeWidth={2} aria-hidden="true" />
            <div className="text-xl md:text-[22px] font-extrabold text-[#0D1728] leading-none">{tutor.reviewsCount}</div>
            <div className="text-xs md:text-[13px] text-slate-600">Reviews</div>
          </div>
        </div>

        {/* Teaching mode and onboarding status, in one card. The mode is shown, not edited: the app has no switch for it here. */}
        <section className={`${CARD} order-6 lg:order-none`} aria-label="Teaching status" data-status-card>
          <div className="flex flex-col md:flex-row lg:flex-col min-[1400px]:flex-row md:items-center lg:items-stretch min-[1400px]:items-center gap-3 md:gap-4 md:min-h-[34px]">
            <div className="flex items-center gap-2.5 flex-1 min-w-0">
              <span className="w-3 h-3 rounded-full bg-[#00852E] shrink-0" aria-hidden="true" />
              <span className="text-sm font-bold text-[#0D1728]">Teaching mode</span>
              <span className="ml-auto md:ml-3 text-sm font-semibold text-slate-700">{cap(tutor.teachingMode)}</span>
            </div>
            <div className="h-px md:h-7 md:w-px lg:h-px lg:w-auto min-[1400px]:h-7 min-[1400px]:w-px bg-[#E0E6ED]" aria-hidden="true" />
            <div className="flex items-center gap-2.5 flex-1 min-w-0">
              <ShieldCheck className="w-5 h-5 md:w-[22px] md:h-[22px] text-[#008C32] shrink-0" strokeWidth={2} aria-hidden="true" />
              <span className="text-sm font-bold text-[#0D1728]">Onboarding status</span>
              <span className={`ml-auto inline-flex items-center h-6 px-3 rounded-full text-xs font-semibold ${onboardingGood ? 'bg-[#D1FAE5] text-[#08752F]' : 'bg-slate-100 text-slate-700'}`}>{cap(onboarding)}</span>
            </div>
          </div>
        </section>

        {/* Subjects */}
        <div className="order-7 lg:order-none">
          <SubjectCompetencyEditor
            tutorId={tutor.id}
            subjects={tutor.subjects}
            onChange={(subjects) => setTutor({ ...tutor, subjects })}
          />
        </div>

        <div className="order-8 lg:order-none empty:hidden">{price}</div>
        <div className="order-9 lg:order-none space-y-3 empty:hidden">{toolsLeft}</div>
      </div>

      <div className="teaching-column" data-teaching-right>
        {/* Set working hours */}
        <div className="order-5 lg:order-none">
          <AvailabilityCard availability={availability} onSetHours={() => setHoursOpen(true)} />
        </div>

        <div className="order-4 lg:order-none">
          <UpcomingSessionsCard sessions={sessions} onViewAll={onSessions} />
        </div>

        <div className="order-12 lg:order-none">{tips}</div>

        {/* Documents Tutorlage checks before verifying the tutor (7h); off in test phase 1 (7bq) */}
        <div className="order-10 lg:order-none empty:hidden">
          <DocumentsSummaryCard tutorId={tutor.id} reloadKey={docsKey} onManage={() => setDocsOpen(true)} />
        </div>

        {/* Where the tutor's share is paid (7a). Hidden while payments are not open (CEO, 1 Nov 2026): nobody can be paid, and the
            box asks for an ID or passport number that only feeds Paystack's bank check. It returns with payments. */}
        <div className="order-11 lg:order-none empty:hidden">
          {!PAYMENTS_NOT_OPEN && <PayoutSummaryCard tutorId={tutor.id} reloadKey={bankKey} onChange={() => setBankOpen(true)} />}
        </div>

        <div className="order-11 lg:order-none space-y-3 empty:hidden">
          {toolsRight}
          {/* Accepted sessions: add the meeting link, mark complete */}
          <TeachingAccordion title="Accepted sessions" icon={CalendarCheck} testId="accepted-sessions">
            <TutorSessionsPanel tutorId={tutor.id} />
          </TeachingAccordion>
          <TeachingAccordion title="Recent reviews" icon={MessageSquare} testId="recent-reviews">
            <div>
              {reviews.length === 0 ? (
                <p className="text-[13px] text-slate-600">No reviews yet.</p>
              ) : (
                <div className="space-y-1.5">
                  {reviews.map((r) => (
                    <div key={r.id} className="bg-[#F5F7F9] rounded-lg p-3">
                      <div className="flex items-center justify-between">
                        <div className="flex items-center text-[#006F29] font-bold text-sm">
                          <Star className="w-3.5 h-3.5 fill-current mr-1" aria-hidden="true" />
                          {r.rating ?? '—'}
                        </div>
                        <span className="text-xs text-slate-500">{formatSaDate(r.createdAt)}</span>
                      </div>
                      {r.comment && <p className="text-[13px] text-slate-600 mt-1.5">"{r.comment}"</p>}
                    </div>
                  ))}
                </div>
              )}
            </div>
          </TeachingAccordion>
        </div>
      </div>

      {/* The hours editor: the page's existing one, in a panel. South African time; weekly; the next seven days beneath. */}
      <TeachingDialog open={hoursOpen} onClose={() => setHoursOpen(false)} title="Set Hours" lead="Choose the days and times families can book you.">
        <div id="tutor-availability-editor">
          <AvailabilityEditor tutorId={tutor.id} availability={availability} onChange={setAvailability} />
        </div>
        <div>
          <h3 className="text-base font-bold text-[#0D1728] mb-2 flex items-center gap-2"><CalendarDays className="w-5 h-5 text-[#008C32]" aria-hidden="true" /> Next seven days</h3>
          {/* Calendar: availability (open vs booked) + upcoming sessions */}
          <TutorCalendar availability={availability} sessions={sessions} />
        </div>
      </TeachingDialog>

      <TeachingDialog open={docsOpen} onClose={() => { setDocsOpen(false); setDocsKey((k) => k + 1); }} title="Manage Documents" lead="Upload and check the documents Tutorlage verifies you with. They stay private.">
        {FEATURES.verificationDocuments && <VerificationDocumentsPanel tutorId={tutor.id} verified={tutor.verified} />}
        {/* Phase 2: the Tier 1 route (item 7), switched on with FEATURES.tier1Pipeline */}
        {FEATURES.tier1Pipeline && <Tier1Panel tutorId={tutor.id} />}
      </TeachingDialog>

      <TeachingDialog open={bankOpen} onClose={() => { setBankOpen(false); setBankKey((k) => k + 1); }} title="Where you get paid" lead="Your share of each lesson is paid into this account. Tutorlage never holds it.">
        {!PAYMENTS_NOT_OPEN && <PayoutAccountPanel tutorId={tutor.id} />}
      </TeachingDialog>

      <TeachingDialog open={isEditingProfile} onClose={() => { setIsEditingProfile(false); setProfileError(null); }} title="Edit Profile" lead="What families see under your name.">
        <div>
          <label htmlFor="profile-headline" className="text-sm font-semibold text-[#0D1728] block mb-1">Headline</label>
          <input
            id="profile-headline"
            type="text"
            value={headlineDraft}
            onChange={(e) => setHeadlineDraft(e.target.value)}
            placeholder="e.g. Maths & Physics Tutor — UCT Engineering"
            className="teaching-input w-full min-h-11 md:min-h-[42px] bg-[#F5F7F9] border border-[#E0E6ED] text-base md:text-sm font-semibold text-[#0D1728] rounded-lg px-3 focus:outline-none"
          />
        </div>
        <div>
          <span className="text-sm font-semibold text-[#0D1728] block mb-1">Institution (optional: narrows matching to students there)</span>
          <button
            type="button"
            onClick={() => setIsInstitutionModalOpen(true)}
            className="teaching-button w-full min-h-11 md:min-h-[42px] flex items-center justify-between bg-[#F5F7F9] hover:bg-slate-100 border border-[#E0E6ED] text-sm font-semibold text-[#0D1728] rounded-lg px-3 cursor-pointer"
          >
            <span className="flex items-center gap-1.5 truncate">
              <MapPin className="w-4 h-4 text-[#008C32] shrink-0" aria-hidden="true" />
              <span className="truncate">{institutionDraft?.name || 'Not set — matches students anywhere'}</span>
            </span>
            <span className="text-xs font-bold text-[#006F29] shrink-0 ml-2">Change</span>
          </button>
          {institutionDraft && (
            <button type="button" onClick={() => setInstitutionDraft(null)} className="text-xs font-semibold text-slate-600 hover:text-rose-600 mt-1 min-h-9 cursor-pointer">
              Clear institution
            </button>
          )}
        </div>
        {profileError && (
          <div className="flex items-center gap-1.5 text-[13px] text-rose-600 font-semibold">
            <AlertCircle className="w-4 h-4 shrink-0" aria-hidden="true" />
            <span>{profileError}</span>
          </div>
        )}
        <div className="flex flex-wrap items-center gap-2">
          <button type="button" onClick={handleSaveProfile} disabled={isSavingProfile} className={PRIMARY_BUTTON}>
            <Check className="w-[18px] h-[18px]" aria-hidden="true" /> Save
          </button>
          <button type="button" onClick={() => { setIsEditingProfile(false); setProfileError(null); }} disabled={isSavingProfile} className={SECONDARY_BUTTON}>
            <X className="w-[18px] h-[18px]" aria-hidden="true" /> Cancel
          </button>
        </div>
        <div className="border-t border-[#E0E6ED] pt-3">
          <p className="text-[13px] text-slate-600 mb-2">Your photo and your public page (its visibility and link) are on the Teaching page.</p>
          <button type="button" onClick={goToPublicPage} className={SECONDARY_BUTTON}>Photo and public page</button>
        </div>
      </TeachingDialog>

      <InstitutionModal
        isOpen={isInstitutionModalOpen}
        onClose={() => setIsInstitutionModalOpen(false)}
        currentInstitution={institutionDraft?.name ?? ''}
        onSelectInstitution={setInstitutionDraft}
      />
    </div>
  );
};
