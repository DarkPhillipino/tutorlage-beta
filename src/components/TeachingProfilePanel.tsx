import React, { useEffect, useState } from 'react';
import { Star, ShieldCheck, Loader2, MessageCircle, MessageSquare, Clock, UserX, Pencil, Check, X, AlertCircle, MapPin, Calendar, CalendarDays, BookOpen, Monitor, Landmark, BadgeCheck, TrendingUp, UserRound } from 'lucide-react';
import { TutorDashboardData, TutorReview, TutorAvailabilitySlot, TutorSession, Institution, PayoutAccount } from '../types';
import { fetchTutorDashboard, fetchTutorReviews, fetchTutorAvailability, fetchUpcomingTutorSessions, updateTutorProfile, fetchMyPayoutAccount } from '../lib/queries';
import { supabase } from '../lib/supabaseClient';
import { getErrorMessage } from '../lib/errors';
import { formatSaDate } from '../lib/saTime';
import { TutorCalendar } from './TutorCalendar';
import { PayoutAccountPanel } from './PayoutAccountPanel';
import { VerificationDocumentsPanel } from './VerificationDocumentsPanel';
import { Tier1Panel } from './Tier1Panel';
import { FEATURES, PAYMENTS_NOT_OPEN } from '../lib/features';
import { AvailabilityEditor } from './AvailabilityEditor';
import { SubjectCompetencyEditor } from './SubjectCompetencyEditor';
import { InstitutionModal } from './InstitutionModal';
import { TeachingDialog } from './TeachingDialog';
import { LevelProgressCard } from './LevelProgressCard';
import { AvailabilityCard, CARD, DocumentsSummaryCard, HeadingRow, PRIMARY_BUTTON, SECONDARY_BUTTON, TeachingStatusCard, UpcomingSessionsCard, type StatusRowView } from './TeachingSummaryCards';
import { bankStatus, docRows, docSummary, hoursLabel, openDayCount, ratingFigure, weeklyHours, type DocFact } from '../lib/teachingPageFacts';
import { competencyStatus } from '../lib/subjectApproval';
import type { TeachingTab } from '../lib/teachingPage';

const RECENT_REVIEWS = 3;

// THE TEACHING PAGE's workspace, in four tabs (CEO's "Teaching page redesign: implementation specification", 11 Dec 2026). This file owns the tutor's data and reads it ONCE for all four
// tabs, so the Overview's figures and the tabs that edit them always agree (section 22.1). The page (TeachingPage) hands in the cards that read their own data (price, discount codes,
// public page and photo, receipt details) so each keeps its own switch. Every working editor of the 9 Dec page is still here: what moved, and where, is listed in the PM log
// "2026-12-11 Teaching page tabs - PM decisions and build log".
interface TeachingProfilePanelProps {
  tutorId: string;
  tab: TeachingTab;
  // Opens another tab (with a part of it to scroll to, such as #public-page).
  onTab: (tab: TeachingTab, hash?: string) => void;
  // Opens the Sessions page ("View all").
  onSessions: () => void;
  // The price card (draws nothing while the price is not the tutor's to set).
  price: React.ReactNode;
  // The discount codes panel (draws nothing while the feature is off).
  discountCodes: React.ReactNode;
  // The public page switch, its Terms box and the photo (the old "Public page and photo" panel).
  publicPage: React.ReactNode;
  // "View public page" (draws nothing until the page can be public).
  viewPublicPage: React.ReactNode;
  // Receipt details, when they are not on the Earnings page (null when they are).
  receipts: React.ReactNode;
  // The compact help under Upcoming sessions.
  help: React.ReactNode;
  // Shown in the Level progress card, under the level itself.
  standing?: React.ReactNode;
  // The safeguarding card (draws nothing while its switch is off), under Documents on Profile & verification.
  safeguarding?: (openDocuments: () => void) => React.ReactNode;
  // Tells the page which parts hold unsaved changes.
  onDirty: (key: string, dirty: boolean) => void;
}

const cap = (s: string) => (s ? s.charAt(0).toUpperCase() + s.slice(1) : s);
const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`;

export const TeachingProfilePanel: React.FC<TeachingProfilePanelProps> = ({ tutorId, tab, onTab, onSessions, price, discountCodes, publicPage, viewPublicPage, receipts, help, onDirty, standing, safeguarding }) => {
  const [tutor, setTutor] = useState<TutorDashboardData | null>(null);
  const [reviews, setReviews] = useState<TutorReview[]>([]);
  // "Recent reviews": the three newest; the rest one tap away, so none is hidden for good.
  const [allReviews, setAllReviews] = useState(false);
  const [availability, setAvailability] = useState<TutorAvailabilitySlot[]>([]);
  const [sessions, setSessions] = useState<TutorSession[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  // The documents the tutor has sent (null while reading; one read for the Overview's status row and the Verification card).
  const [docFacts, setDocFacts] = useState<DocFact[] | null>(null);
  const [docsFailed, setDocsFailed] = useState(false);
  // The account the tutor's share is paid into (undefined while reading; null when there is none).
  const [payout, setPayout] = useState<PayoutAccount | null | undefined>(undefined);

  const [isEditingProfile, setIsEditingProfile] = useState(false);
  const [headlineDraft, setHeadlineDraft] = useState('');
  const [institutionDraft, setInstitutionDraft] = useState<Institution | null>(null);
  const [isInstitutionModalOpen, setIsInstitutionModalOpen] = useState(false);
  const [isSavingProfile, setIsSavingProfile] = useState(false);
  const [profileError, setProfileError] = useState<string | null>(null);

  // The panels that open on a button, and the counters that make the cards read again after one closes.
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

  useEffect(() => {
    if (!FEATURES.verificationDocuments) return;
    let live = true;
    supabase
      .from('tutor_verification_documents')
      .select('document_type, status')
      .eq('tutor_id', tutorId)
      .order('uploaded_at', { ascending: false })
      .then(({ data, error }) => {
        if (!live) return;
        if (error) { setDocsFailed(true); return; }
        setDocsFailed(false);
        setDocFacts((data ?? []).map((d) => ({ documentType: String(d.document_type), status: (d.status as string | null) ?? null })));
      });
    return () => { live = false; };
  }, [tutorId, docsKey]);

  useEffect(() => {
    if (PAYMENTS_NOT_OPEN) return;
    let live = true;
    fetchMyPayoutAccount(tutorId)
      .then((a) => { if (live) setPayout(a); })
      .catch(() => { if (live) setPayout(null); });
    return () => { live = false; };
  }, [tutorId, bankKey]);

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

  // "Photo and public page" in the Edit profile panel: close it and open the Profile & verification tab at the public page.
  const goToPublicPage = () => {
    setIsEditingProfile(false);
    onTab('profile-verification', '#public-page');
  };

  if (isLoading) {
    return (
      <div className="flex items-center justify-center py-16 text-slate-500" role="status">
        <Loader2 className="w-5 h-5 animate-spin mr-2" aria-hidden="true" />
        <span className="text-sm font-semibold">Loading your teaching page…</span>
      </div>
    );
  }

  if (!tutor) {
    return (
      <div className="bg-white rounded-2xl p-6 border border-slate-200 text-center space-y-2">
        <UserX className="w-8 h-8 text-slate-400 mx-auto" aria-hidden="true" />
        <h2 className="text-sm font-bold text-[#0F172A]">No tutor profile found</h2>
        <p className="text-xs text-slate-500 max-w-xs mx-auto">
          There isn't a tutor profile to show yet.
        </p>
      </div>
    );
  }

  const levelLine = `${tutor.tier ? `${tutor.tier.publicName} · ` : ''}Level ${tutor.currentSubTierId}`;
  const avatar = (size: 'lg' | 'md') => tutor.avatarUrl ? (
    <img src={tutor.avatarUrl} alt="" className={`${size === 'lg' ? 'w-14 h-14 md:w-[60px] md:h-[60px]' : 'w-16 h-16 md:w-20 md:h-20'} rounded-2xl object-cover border border-[#E0E6ED] shrink-0`} />
  ) : (
    <div className={`${size === 'lg' ? 'w-14 h-14 md:w-[60px] md:h-[60px] text-[26px]' : 'w-16 h-16 md:w-20 md:h-20 text-[30px]'} rounded-2xl bg-[#00852E] text-white font-extrabold flex items-center justify-center shrink-0`} aria-hidden="true">
      {tutor.name.charAt(0)}
    </div>
  );
  const editProfileButton = (
    <button type="button" onClick={handleStartEditProfile} className={`${SECONDARY_BUTTON} !border-[#D5DBE3] !text-[#0D1728] hover:!bg-slate-50 shrink-0`} data-edit-profile>
      <Pencil className="w-[18px] h-[18px]" aria-hidden="true" /> Edit profile
    </button>
  );

  // ---- The Teaching status rows (section 7.4): each read from its own record; nothing is called verified that has not been. ----
  const subjectStates = tutor.subjects.map((s) => competencyStatus(s.verificationStatus));
  const approvedSubjects = subjectStates.filter((st) => st === 'verified').length;
  const waitingSubjects = subjectStates.filter((st) => st === 'pending' || st === 'under_review').length;
  const docRowsNow = docFacts ? docRows(docFacts) : [];
  const docSum = docSummary(docRowsNow);
  const statusRows: StatusRowView[] = [];
  if (FEATURES.verificationDocuments) {
    const toProfile = { label: 'Review', onClick: () => onTab('profile-verification') };
    if (docsFailed) statusRows.push({ key: 'documents', label: 'Identity and documents', icon: ShieldCheck, text: 'Could not be read', tone: 'neutral', action: toProfile });
    else if (!docFacts) statusRows.push({ key: 'documents', label: 'Identity and documents', icon: ShieldCheck, text: 'Checking…', tone: 'neutral' });
    else if (docSum.total === 0) statusRows.push({ key: 'documents', label: 'Identity and documents', icon: ShieldCheck, text: 'Not submitted', tone: 'warn', action: { label: 'Add documents', onClick: () => onTab('profile-verification') } });
    else if (docRowsNow.some((r) => r.state === 'rejected')) statusRows.push({ key: 'documents', label: 'Identity and documents', icon: ShieldCheck, text: 'Action needed', tone: 'bad', action: toProfile });
    else if (docSum.approved < docSum.total) statusRows.push({ key: 'documents', label: 'Identity and documents', icon: ShieldCheck, text: `${docSum.approved} of ${docSum.total} approved`, tone: 'warn', action: toProfile });
    else statusRows.push({ key: 'documents', label: 'Identity and documents', icon: ShieldCheck, text: `${docSum.approved}/${docSum.total} approved`, tone: 'good' });
  }
  const onboardingText = cap(tutor.onboardingStatus?.replace(/_/g, ' ') || 'Unknown');
  const onboardingGood = tutor.onboardingStatus === 'verified' || tutor.onboardingStatus === 'approved';
  statusRows.push({ key: 'onboarding', label: 'Onboarding status', icon: BadgeCheck, text: onboardingText, tone: onboardingGood ? 'good' : 'neutral' });
  statusRows.push({
    key: 'subjects',
    label: 'Approved subjects',
    icon: BookOpen,
    text: approvedSubjects === 0 && waitingSubjects === 0 ? 'None yet' : `${plural(approvedSubjects, 'subject', 'subjects')}${waitingSubjects ? ` · ${waitingSubjects} waiting` : ''}`,
    tone: approvedSubjects > 0 ? 'good' : 'warn',
    action: approvedSubjects === 0 ? { label: waitingSubjects ? 'View' : 'Add a subject', onClick: () => onTab('subjects-pricing') } : undefined,
  });
  statusRows.push({ key: 'mode', label: 'Teaching mode', icon: Monitor, text: cap(tutor.teachingMode) || 'Not set', tone: 'neutral' });
  if (!PAYMENTS_NOT_OPEN) {
    const bank = payout === undefined ? { text: 'Checking…', tone: 'neutral' as const } : bankStatus(payout);
    statusRows.push({ key: 'bank', label: 'Bank account', icon: Landmark, text: bank.text, tone: bank.tone, action: payout === undefined ? undefined : { label: payout ? 'Manage' : 'Add', onClick: () => setBankOpen(true) } });
  }

  const metric = 'min-w-0 min-h-[96px] md:min-h-[108px] flex flex-col items-center justify-center gap-1 bg-white rounded-xl md:rounded-2xl border border-[#E0E6ED] px-2 py-3 text-center shadow-[0_2px_8px_rgba(15,23,42,0.04)]';
  const rating = ratingFigure(tutor.rating, tutor.reviewsCount);

  // ================= OVERVIEW (section 7) =================
  const overview = (
    <div className="teaching-grid" data-tab-panel="overview">
      <div className="teaching-column">
        <section className={`${CARD} order-1 teaching-grid-reset`} aria-label="Your profile" data-profile-card>
          <div className="flex flex-wrap items-center gap-x-4 gap-y-3 min-h-[76px]">
            {avatar('lg')}
            <div className="min-w-0 flex-1 basis-[12rem]">
              <div className="flex flex-wrap items-center gap-x-2 gap-y-1">
                <span className="text-lg md:text-xl font-bold text-[#0D1728] break-words [overflow-wrap:anywhere]">{tutor.name}</span>
                {tutor.verified && (
                  <span className="inline-flex items-center gap-1 h-7 px-2.5 rounded-full bg-[#D1FAE5] text-[#08752F] text-[13px] font-semibold border border-[#A7F3D0] shrink-0">
                    <ShieldCheck className="w-4 h-4" strokeWidth={2} aria-hidden="true" /> Verified
                  </span>
                )}
              </div>
              {tutor.headline && <div className="text-sm text-slate-600 break-words">{tutor.headline}</div>}
              <div className="text-[15px] text-[#006F29] font-semibold">{levelLine}</div>
            </div>
            {editProfileButton}
          </div>
        </section>

        <div className="grid grid-cols-2 min-[700px]:grid-cols-4 gap-2.5 md:gap-3 order-5 teaching-grid-reset" data-teaching-metrics>
          <div className={metric}>
            <Calendar className="w-6 h-6 md:w-[26px] md:h-[26px] text-[#008C32]" strokeWidth={2} aria-hidden="true" />
            <div className="text-2xl md:text-[26px] font-bold text-[#0D1728] leading-none">{tutor.totalSessionsCompleted}</div>
            <div className="text-[13px] md:text-sm text-slate-600">Sessions</div>
          </div>
          <div className={metric}>
            <Clock className="w-6 h-6 md:w-[26px] md:h-[26px] text-[#008C32]" strokeWidth={2} aria-hidden="true" />
            <div className="text-2xl md:text-[26px] font-bold text-[#0D1728] leading-none">{tutor.totalCompletedHours}</div>
            <div className="text-[13px] md:text-sm text-slate-600">{tutor.priorHours > 0 ? 'Tutorlage hours' : 'Hours taught'}</div>
            {tutor.priorHours > 0 && <div className="text-[11px] text-slate-600 font-semibold leading-tight">+ {tutor.priorHours} outside Tutorlage</div>}
          </div>
          <div className={metric}>
            <Star className="w-6 h-6 md:w-[26px] md:h-[26px] text-[#008C32]" strokeWidth={2} aria-hidden="true" />
            <div className="text-2xl md:text-[26px] font-bold text-[#0D1728] leading-none">
              {rating === 'Not yet rated' ? <><span aria-hidden="true">—</span><span className="sr-only">Not yet rated</span></> : rating}
            </div>
            <div className="text-[13px] md:text-sm text-slate-600">Rating</div>
          </div>
          <div className={metric}>
            <MessageCircle className="w-6 h-6 md:w-[26px] md:h-[26px] text-[#008C32]" strokeWidth={2} aria-hidden="true" />
            <div className="text-2xl md:text-[26px] font-bold text-[#0D1728] leading-none">{tutor.reviewsCount}</div>
            <div className="text-[13px] md:text-sm text-slate-600">Reviews</div>
          </div>
        </div>

        <div className="order-2 teaching-grid-reset"><TeachingStatusCard rows={statusRows} /></div>
      </div>

      <div className="teaching-column">
        <div className="order-4 teaching-grid-reset">
          <AvailabilityCard availability={availability} onEditHours={() => onTab('availability')} />
        </div>
        <div className="order-3 teaching-grid-reset">
          <UpcomingSessionsCard sessions={sessions} onViewAll={onSessions} />
        </div>
        <div className="order-6 teaching-grid-reset empty:hidden">{help}</div>
      </div>
    </div>
  );

  // ================= SUBJECTS & PRICING (sections 8 to 10) =================
  const subjectsPricing = (
    <div className="teaching-grid" data-tab-panel="subjects-pricing">
      <div className="teaching-column">
        <SubjectCompetencyEditor
          tutorId={tutor.id}
          subjects={tutor.subjects}
          onChange={(subjects) => setTutor({ ...tutor, subjects })}
          onDirty={(d) => onDirty('subject', d)}
        />
      </div>
      <div className="teaching-column">
        <div className="empty:hidden">{price}</div>
        <div className="empty:hidden">{discountCodes}</div>
      </div>
    </div>
  );

  // ================= AVAILABILITY (section 11) =================
  const total = weeklyHours(availability);
  const days = openDayCount(availability);
  const availabilityTab = (
    <div className="teaching-availability" data-tab-panel="availability">
      <section className={CARD} aria-label="Weekly availability" id="tutor-availability-editor">
        <HeadingRow icon={CalendarDays} title="Weekly availability" />
        <p className="text-sm text-slate-600 -mt-1.5">Choose the days and hours during which you are available to teach.</p>
        <p className="text-[13px] font-semibold text-slate-700 mt-1 mb-4">South African Standard Time (UTC+2)</p>
        <AvailabilityEditor tutorId={tutor.id} availability={availability} onChange={setAvailability} onDirtyChange={(d) => onDirty('availability', d)} />
        <div className="border-t border-[#E0E6ED] mt-5 pt-4">
          <h3 className="text-base font-bold text-[#0D1728] mb-2 flex items-center gap-2"><CalendarDays className="w-5 h-5 text-[#008C32]" aria-hidden="true" /> Next seven days</h3>
          {/* Calendar: availability (open vs booked) + upcoming sessions */}
          <TutorCalendar availability={availability} sessions={sessions} />
        </div>
      </section>
      <aside className={CARD} aria-label="Schedule summary" data-schedule-summary>
        <HeadingRow icon={Calendar} title="Schedule summary" />
        <div className="text-[30px] md:text-[32px] font-bold text-[#006F29] leading-tight" data-summary-hours>{hoursLabel(total)}</div>
        <p className="text-sm text-slate-600">a week</p>
        <div className="border-t border-[#E0E6ED] mt-4 pt-4">
          <div className="text-sm font-semibold text-[#0D1728]">Weekly availability</div>
          <div className="text-[20px] font-bold text-[#0D1728] leading-tight mt-0.5">{plural(days, 'day', 'days')}</div>
          <p className="text-[13px] text-slate-600">available each week</p>
        </div>
        <p className="text-[13px] text-slate-600 border-t border-[#E0E6ED] mt-4 pt-4">Your hours repeat each week until you change them. Changing them never cancels or moves a lesson that is already booked.</p>
      </aside>
    </div>
  );

  // ================= PROFILE & VERIFICATION (sections 12 to 15) =================
  const subjectLine = tutor.subjects.filter((s) => competencyStatus(s.verificationStatus) === 'verified').map((s) => s.subjectName).join(' · ');
  const profileTab = (
    <div className="teaching-grid" data-tab-panel="profile-verification">
      <div className="teaching-column">
        <DocumentsSummaryCard facts={docFacts} failed={docsFailed} onManage={() => setDocsOpen(true)} />
        {safeguarding?.(() => setDocsOpen(true))}
        {receipts && <div className="empty:hidden">{receipts}</div>}
      </div>
      <div className="teaching-column">
        <section id="tutor-public-profile" className={`${CARD} scroll-mt-24`} aria-label="Public teaching profile" data-public-profile-card>
          <HeadingRow icon={UserRound} title="Public teaching profile" />
          <p className="text-[13px] text-slate-600 -mt-1.5 mb-3">Manage how your teaching profile appears to learners.</p>
          <div className="flex flex-wrap items-center gap-4 rounded-xl bg-[#F5F7F9] border border-[#E0E6ED] p-4">
            {avatar('md')}
            <div className="min-w-0 flex-1 basis-[10rem]">
              <div className="text-lg md:text-xl font-bold text-[#0D1728] break-words [overflow-wrap:anywhere]">{tutor.name}</div>
              <div className="text-sm text-[#006F29] font-semibold">{levelLine}</div>
              {subjectLine && <div className="text-sm text-slate-600 break-words">{subjectLine}</div>}
            </div>
          </div>
          <div className="flex flex-wrap gap-3 mt-3">
            {editProfileButton}
            {viewPublicPage}
          </div>
          <div className="border-t border-[#E0E6ED] mt-4 pt-4 space-y-3 teaching-public-tools empty:hidden">{publicPage}</div>
        </section>

        <section className={CARD} aria-label="Level progress" data-level-card>
          <HeadingRow icon={TrendingUp} title="Level progress" />
          <div className="text-sm text-slate-600">Current teaching level</div>
          <div className="text-[22px] md:text-2xl font-bold text-[#006F29] leading-tight">{levelLine}</div>
          <div className="mt-3 space-y-3 teaching-level-body empty:hidden"><LevelProgressCard tutorId={tutor.id} />{standing}</div>
        </section>

        <section className={CARD} aria-label="Recent reviews" data-reviews-card>
          <HeadingRow icon={MessageSquare} title="Recent reviews" right={tutor.reviewsCount > 0 && rating !== 'Not yet rated' ? <span className="text-sm font-semibold text-slate-700 shrink-0">{rating} · {plural(tutor.reviewsCount, 'review', 'reviews')}</span> : null} />
          {reviews.length === 0 ? (
            <div className="text-center py-5">
              <MessageSquare className="w-10 h-10 text-[#718096] mx-auto" strokeWidth={1.5} aria-hidden="true" />
              <p className="text-[15px] font-bold text-[#0D1728] mt-2">No reviews yet</p>
              <p className="text-[13px] text-slate-600 mt-0.5">Reviews submitted by learners will appear here.</p>
            </div>
          ) : (
            <>
            <ul className="space-y-2" data-review-list>
              {(allReviews ? reviews : reviews.slice(0, RECENT_REVIEWS)).map((r) => (
                <li key={r.id} className="bg-[#F5F7F9] rounded-[10px] p-3">
                  <div className="flex items-center justify-between gap-2">
                    <div className="flex items-center text-[#006F29] font-bold text-sm">
                      <Star className="w-4 h-4 fill-current mr-1" aria-hidden="true" />
                      {r.rating == null ? 'No rating' : `${r.rating}/5`}
                    </div>
                    <span className="text-xs text-slate-600">{formatSaDate(r.createdAt)}</span>
                  </div>
                  {r.comment && <p className="text-[13px] text-slate-700 mt-1.5 break-words">"{r.comment}"</p>}
                </li>
              ))}
            </ul>
            {reviews.length > RECENT_REVIEWS && (
              <button type="button" onClick={() => setAllReviews((v) => !v)} aria-expanded={allReviews} className="mt-3 min-h-11 px-1 text-sm font-semibold text-[#006F29] hover:underline cursor-pointer" data-all-reviews>
                {allReviews ? 'Show fewer reviews' : `Show all ${reviews.length} reviews`}
              </button>
            )}
            </>
          )}
        </section>
      </div>
    </div>
  );

  return (
    <div className="min-w-0">
      {tab === 'overview' ? overview : tab === 'subjects-pricing' ? subjectsPricing : tab === 'availability' ? availabilityTab : profileTab}

      <TeachingDialog open={docsOpen} onClose={() => { setDocsOpen(false); setDocsKey((k) => k + 1); }} title="Manage documents" lead="Upload and check the documents Tutorlage verifies you with. They stay private.">
        {FEATURES.verificationDocuments && <VerificationDocumentsPanel tutorId={tutor.id} verified={tutor.verified} />}
        {/* Phase 2: the Tier 1 route (item 7), switched on with FEATURES.tier1Pipeline */}
        {FEATURES.tier1Pipeline && <Tier1Panel tutorId={tutor.id} />}
      </TeachingDialog>

      <TeachingDialog open={bankOpen} onClose={() => { setBankOpen(false); setBankKey((k) => k + 1); }} title="Where you get paid" lead="Your share of each lesson is paid into this account. Tutorlage never holds it.">
        {!PAYMENTS_NOT_OPEN && <PayoutAccountPanel tutorId={tutor.id} />}
      </TeachingDialog>

      <TeachingDialog open={isEditingProfile} onClose={() => { setIsEditingProfile(false); setProfileError(null); }} title="Edit profile" lead="What families see under your name.">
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
          <p className="text-[13px] text-slate-600 mb-2">Your photo and your public page (its visibility and link) are under Profile &amp; verification.</p>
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
