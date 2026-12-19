import React, { Suspense, useCallback, useEffect, useRef, useState } from 'react';
import { useLocation, useNavigate } from 'react-router-dom';
import { useAuth } from './lib/AuthContext';
import { Header } from './components/Header';
import { SubHeaderBanner } from './components/SubHeaderBanner';
import { BookingForm } from './components/BookingForm';
import { SuggestionsGrid } from './components/SuggestionsGrid';
import { PricesPage } from './components/PricesPage';
import { LevelSelectionPage } from './components/LevelSelectionPage';
import { TeachGoScreen } from './components/TeachGoScreen';
import { TeachingPage } from './components/TeachingPage';
import { TutorShell, type TutorSection } from './components/TutorShell';
import { useWalletVisible } from './lib/walletHooks';
import { TEACHING_PATH, confirmLeaveTeaching, opensOnTeach, teachingTabHref } from './lib/teachingPage';
import { SAFEGUARDING_PATH } from './lib/safeguardingForm';
import { COURSE_PATH } from './lib/safeguardingCourse';
import { STAGE_PATH } from './lib/academyStage';
import { ACADEMY_PATH } from './lib/academy';
import NotFound from './pages/NotFound';
import { FoundingTeachGate } from './components/FoundingGate';
import { AboutPage } from './components/AboutPage';
import { InstitutionModal } from './components/InstitutionModal';
import { ScheduleModal } from './components/ScheduleModal';
import { SuggestionDetailModal } from './components/SuggestionDetailModal';
import { ManageAccountModal } from './components/ManageAccountModal';
import { Footer } from './components/Footer';
import { PlatformSuggestionBox } from './components/PlatformSuggestionBox';
import { suggestionDb } from './lib/suggestionDb';
import { LearnersPanel } from './components/LearnersPanel';
import { SchoolResultsPanel } from './components/SchoolResultsPanel';
import { SessionsHistoryPage } from './components/SessionsHistoryPage';
import { WalletPage } from './components/WalletPage';
import { LearnerGradeModal } from './components/LearnerGradeModal';
import { notificationTarget } from './lib/notificationTarget';
import { setErrorScreen } from './lib/errorLog';
import { siteUrl } from './lib/siteUrl';
import { closeAccountSetup, rememberClosure, type ClosureResult } from './lib/closeAccount';
import { useAccountStatus } from './components/AccountGate';
import { FEATURES } from './lib/features';
import { supabase } from './lib/supabaseClient';
import { LinkedLearner, fetchMyLearners } from './lib/guardian';

import { BookingFormState, SuggestionItem, UserAccount, PriceLevel, Institution, AppNotification } from './types';
import { describeDate, toIsoDate } from './lib/format';
import { SA_ZONE_LABEL } from './lib/saTime';
import { DEFAULT_SESSION_HOURS, describeLength } from './lib/requestSchedule';
import { fetchUpcomingStudentSessions, fetchUpcomingTutorSessions, fetchStudentGradeLevel, fetchStudentInstitution, updateStudentInstitution, setLearnerInstitution, fetchPriceLevelById } from './lib/queries';
import { isMissingDatabaseFunction } from './lib/keepOrSwap';
import { defaultBookAgainSchedule, type MyTutor } from './lib/keepOrSwap';
import type { BookAgainLearner } from './components/MyTutorsPanel';
import { bookPath, capitaliseName } from './lib/publicTutorPage';
import { rememberInstitution, recallInstitution } from './lib/institutionMemory';
import { institutionSaveTarget, institutionMessage, savesOnOwnProfile } from './lib/institutionSave';

// Loaded only on the safeguarding address, so the app's first load is as it was.
const SafeguardingForm = React.lazy(() => import('./pages/SafeguardingForm'));
const SafeguardingCourse = React.lazy(() => import('./pages/SafeguardingCourse'));
// Academy D28: the tutor's stage page, loaded only on its own address.
const AcademyStage = React.lazy(() => import('./pages/AcademyStage'));
const AcademyFoundations = React.lazy(() => import('./pages/AcademyFoundations'));

export default function App() {
  const navigate = useNavigate();
  const location = useLocation();
  const { user, profile, signOut } = useAuth();
  const { isViewOnlyLearner } = useAccountStatus();
  const [activeNav, setActiveNav] = useState<string>('learn');

  // Booking Form State. Institution starts empty — there's no seeded
  // institution to default to (schools_institutions is a live, currently
  // empty table); the user picks one via InstitutionModal.
  const [formState, setFormState] = useState<BookingFormState>({
    institution: '',
    institutionId: null,
    subject: '',
    scheduleType: 'now',
    scheduledDate: toIsoDate(new Date()),
    scheduledTime: '14:00',
    durationHours: DEFAULT_SESSION_HOURS,
    curriculumId: null,
  });

  // User Account State. Name/email come from the real signed-in profile;
  // upcomingSessions/gradeLevel are now real too (see below) — completedSessions/
  // savedTutorsCount aren't backed by real queries yet, so they stay
  // placeholder zeros rather than fabricated numbers.
  const [userAccount, setUserAccount] = useState<UserAccount>({
    name: '',
    email: '',
    institution: '',
    gradeLevel: '',
    upcomingSessions: 0,
    completedSessions: 0,
    savedTutorsCount: 0,
  });

  useEffect(() => {
    if (!profile) return;
    setUserAccount(prev => ({ ...prev, name: profile.fullName, email: profile.email }));
  }, [profile]);

  // The "You have N upcoming sessions" line in the dark banner (CEO, 17 Oct 2026). A guardian's count is their learners' sessions
  // (backlog 7k); a TUTOR's is the sessions they will run (it used to read the learner side with the tutor's id, so a tutor always
  // saw "no upcoming sessions"). Upcoming means booked and not over yet, so a session that has just started counts. It is read
  // again every 30 seconds while the page is open and the moment the person comes back to the tab, so a session a tutor has just
  // accepted shows up without a reload.
  const role = profile?.role;
  const refreshUpcoming = useCallback(() => {
    if (!user || !role) return;
    const sessions =
      role === 'tutor'
        ? fetchUpcomingTutorSessions(user.id)
        : (role === 'parent'
            ? fetchMyLearners(user.id).then((learners) => learners.map((l) => l.id))
            : Promise.resolve([user.id])
          ).then(fetchUpcomingStudentSessions);
    sessions
      .then((found) => setUserAccount((prev) => (prev.upcomingSessions === found.length ? prev : { ...prev, upcomingSessions: found.length })))
      .catch((err) => console.error('upcoming sessions count failed:', err));
  }, [user, role]);
  useEffect(() => {
    refreshUpcoming();
    const timer = window.setInterval(() => {
      if (document.visibilityState === 'visible') refreshUpcoming();
    }, 30_000);
    const onBack = () => {
      if (document.visibilityState === 'visible') refreshUpcoming();
    };
    window.addEventListener('focus', onBack);
    document.addEventListener('visibilitychange', onBack);
    return () => {
      window.clearInterval(timer);
      window.removeEventListener('focus', onBack);
      document.removeEventListener('visibilitychange', onBack);
    };
  }, [refreshUpcoming]);
  useEffect(() => {
    if (!user || !role) return;
    fetchStudentGradeLevel(user.id)
      .then((gradeLevel) => setUserAccount(prev => ({ ...prev, gradeLevel: gradeLevel ?? '' })))
      .catch((err) => console.error('fetchStudentGradeLevel failed:', err));
  }, [user, role]);

  // Parents/guardians book for one of their learners (backlog 7k): the search
  // uses that learner's grade, and the request is made for them.
  const isGuardian = profile?.role === 'parent';
  const [bookingFor, setBookingFor] = useState<LinkedLearner | null>(null);
  const searchGradeLevel = isGuardian ? (bookingFor?.gradeLevel ?? '') : userAccount.gradeLevel;

  // 7cq: a learner's institution comes back with them instead of being asked again after every reload or
  // sign-in. A learner's own is saved on their profile. For a guardian it is the learner they are booking
  // for: the learner's saved one if it has one, otherwise the last one chosen for that learner on this device
  // (a guardian can't change a learner's profile). Tutors set theirs under Teaching.
  // 7cv: the roles that load from their own profile are the same ones that save to it (savesOnOwnProfile).
  // Depends on the ids, not the user object, so a token refresh doesn't clear a choice just made.
  useEffect(() => {
    if (!user || !role || (role !== 'parent' && !savesOnOwnProfile(role))) return;
    const learnerId = role === 'parent' ? bookingFor?.id ?? null : user.id;
    // Start empty so switching learner never carries the previous learner's institution over.
    setFormState(prev => ({ ...prev, institution: '', institutionId: null, curriculumId: null }));
    setUserAccount(prev => ({ ...prev, institution: '' }));
    if (!learnerId) return;
    let cancelled = false;
    fetchStudentInstitution(learnerId)
      .then((saved) => saved ?? (role === 'parent' ? recallInstitution(user.id, learnerId) : null))
      .then((institution) => {
        if (cancelled || !institution) return;
        // Only fill an empty choice: anything picked while this was loading wins.
        setFormState(prev => (prev.institutionId ? prev : { ...prev, institution: institution.name, institutionId: institution.id }));
        setUserAccount(prev => (prev.institution ? prev : { ...prev, institution: institution.name }));
      })
      .catch((err) => console.error('fetchStudentInstitution failed:', err));
    return () => {
      cancelled = true;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [user?.id, role, bookingFor?.id]);

  // Page / view state
  const [view, setView] = useState<'home' | 'prices' | 'tiers' | 'teach' | 'about' | 'sessions' | 'wallet'>('home');
  // Most of the app is one address, so the error log (src/lib/errorLog.ts) is told which view is showing. No clean-up on purpose:
  // a clean-up could run before the error boundary logs the very crash that unmounted this screen, and the label would be lost.
  useEffect(() => {
    setErrorScreen(view);
  }, [view]);
  // PM line 151 (found on the walk): a new screen opens at its top. Pressing "See prices" from the bottom of the home page used to leave the window at the same
  // depth, which on the shorter prices page was an empty cream strip above the footer.
  useEffect(() => {
    window.scrollTo({ top: 0 });
  }, [view]);
  const [selectedLevel, setSelectedLevel] = useState<PriceLevel | null>(null);
  const [selectedFormat, setSelectedFormat] = useState<SuggestionItem | null>(null);

  // Keep or swap (master 7aa; FEATURES.keepOrSwap): "Book again" from My tutors addresses the next request to that tutor.
  // The request page shows who it is addressed to and lets the learner send it to anyone instead.
  const [bookAgain, setBookAgain] = useState<{ tutorId: string; firstName: string } | null>(null);
  // A family that signed up from a tutor's own link (/t/CODE): the database says whose code is on the account (my_linked_tutor: only while the tutor's page is on,
  // and only until the family's first lesson). The home page then offers one button to that tutor's own booking page (/t/CODE/book, PM line 79). The general
  // request page is never addressed to the tutor.
  const [linkTutor, setLinkTutor] = useState<{ firstName: string; code: string } | null>(null);
  useEffect(() => {
    if (!user || role === 'tutor' || !FEATURES.keepOrSwap) {
      setLinkTutor(null);
      return;
    }
    let cancelled = false;
    void (async () => {
      try {
        const { data, error } = await supabase.rpc('my_linked_tutor');
        const d = data as { first_name?: unknown; code?: unknown } | null;
        if (cancelled) return;
        if (error || !d || typeof d.first_name !== 'string' || typeof d.code !== 'string') setLinkTutor(null);
        else setLinkTutor({ firstName: capitaliseName(d.first_name), code: d.code });
      } catch {
        if (!cancelled) setLinkTutor(null);
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [user?.id, role, view]);

  const handleBookAgain = async (tutor: MyTutor, forLearner: BookAgainLearner) => {
    setIsManageAccountOpen(false);
    let learnerToBookFor: LinkedLearner | null = null;
    if (isGuardian && user) {
      // The parent books for the learner whose tutor this is: the search and the request both use that learner.
      try {
        const found = await fetchMyLearners(user.id);
        learnerToBookFor = found.find((l) => l.id === forLearner.id) ?? null;
      } catch (err) {
        console.error('fetchMyLearners failed:', err);
      }
      if (!learnerToBookFor) {
        showToast('Could not open that learner. Please try again.');
        return;
      }
    }
    const schedule = defaultBookAgainSchedule(new Date());
    if (learnerToBookFor) setBookingFor(learnerToBookFor);
    setFormState(prev => ({
      ...prev,
      subject: tutor.lastSubject ?? prev.subject,
      scheduleType: 'scheduled',
      scheduledDate: schedule.date,
      scheduledTime: schedule.time,
    }));
    setSelectedFormat(null);
    setSelectedLevel(null);
    setBookAgain({ tutorId: tutor.tutorId, firstName: tutor.firstName });
    setActiveNav('learn');
    setView('prices');
    // The price level last time ("the same price rules": repeat pricing is on hold). If it cannot be found, the learner chooses one.
    if (tutor.lastLevelId) {
      const level = await fetchPriceLevelById(tutor.lastLevelId);
      if (level) setSelectedLevel(level);
    }
  };

  // THE TEACHING PAGE has its own address (/teaching); everything else of the app is the one address "/".
  const onTeachingPage = location.pathname === TEACHING_PATH;
  // SAFEGUARDING PHASE 2: the five-step form has its own address inside the tutor's frame. The form says when the switch is OFF, and the address is then "not found".
  const onSafeguardingPage = location.pathname === SAFEGUARDING_PATH;
  const [safeguardingClosed, setSafeguardingClosed] = useState(false);
  // The Academy page (phase 1B) sits in the same tutor frame as the course page, so it shares onCoursePage; only the page shown differs.
  const onAcademyPage = location.pathname === ACADEMY_PATH;
  const onCoursePage = location.pathname === COURSE_PATH || onAcademyPage;
  const onStagePage = location.pathname === STAGE_PATH;
  const [stageClosed, setStageClosed] = useState(false);
  const leaveTeachingPage = () => {
    if (window.location.pathname.endsWith(TEACHING_PATH) || window.location.pathname.endsWith(SAFEGUARDING_PATH) || window.location.pathname.endsWith(COURSE_PATH) || window.location.pathname.endsWith(STAGE_PATH) || window.location.pathname.endsWith(ACADEMY_PATH)) navigate('/');
  };
  // `section` (from the tutor dashboard's buttons) opens the page at a tab of it (11 Dec 2026): /teaching?tab=availability, or /teaching?tab=profile-verification#public-page. The type check
  // matters because this function is also given to click handlers.
  const openTeachingPage = (section?: unknown) => {
    setIsManageAccountOpen(false);
    setBookAgain(null);
    setActiveNav('teach');
    setView('teach');
    navigate(section === 'availability' ? teachingTabHref('availability') : section === 'public-page' ? teachingTabHref('profile-verification', '#public-page') : TEACHING_PATH);
    window.scrollTo({ top: 0 });
  };
  const openSafeguardingPage = () => {
    if (!confirmLeaveTeaching()) return;
    setIsManageAccountOpen(false);
    setBookAgain(null);
    navigate(SAFEGUARDING_PATH);
    window.scrollTo({ top: 0 });
  };
  // The sidebar's "Bounty Board": the bounty dashboard sits on the tutor dashboard, so go there and scroll to it.
  const openBountyBoard = () => {
    handleSetActiveNav('teach');
    window.setTimeout(() => document.getElementById('tutor-bounties')?.scrollIntoView({ behavior: 'smooth', block: 'start' }), 250);
  };
  // A tutor opens on Teach after signing in and when the app is opened at its start address (CEO, 30 Nov 2026); a link to a particular place still goes
  // there. Families are as before. Once, as soon as the account's role is known.
  const openedWith = useRef(typeof window === 'undefined' ? '' : window.location.search);
  const openingChosen = useRef(false);
  useEffect(() => {
    if (openingChosen.current || !role) return;
    openingChosen.current = true;
    if (opensOnTeach(role, location.pathname, openedWith.current)) {
      setActiveNav('teach');
      setView('teach');
    }
  }, [role, location.pathname]);
  useEffect(() => {
    if (!onTeachingPage || !role) return;
    if (role !== 'tutor') navigate('/', { replace: true });
    else { setActiveNav('teach'); setView('teach'); }
  }, [onTeachingPage, role]);

  useEffect(() => {
    if (!onSafeguardingPage || !role) return;
    if (role !== 'tutor') navigate('/', { replace: true });
    else { setActiveNav('teach'); setView('teach'); }
  }, [onSafeguardingPage, role]);

  useEffect(() => {
    if (!onCoursePage || !role) return;
    if (role !== 'tutor') navigate('/', { replace: true });
    else { setActiveNav('teach'); setView('teach'); }
  }, [onCoursePage, role]);

  useEffect(() => {
    if (!onStagePage || !role) return;
    if (role !== 'tutor') navigate('/', { replace: true });
    else { setActiveNav('teach'); setView('teach'); }
  }, [onStagePage, role]);

  // Left-nav clicks (Learn/Teach/About, and Schools/Resources while they're
  // hidden in Header.tsx) double as view switches: Teach and About jump to
  // their own screens, anything else returns to the home view (where the
  // "Viewing: X Portal" banner still handles any future/unbuilt nav item).
  const handleSetActiveNav = (nav: string) => {
    // Unsaved changes on the Teaching page: the tutor is asked before leaving it (and stays if they choose to).
    if (!confirmLeaveTeaching()) return;
    leaveTeachingPage();
    setBookAgain(null);
    setActiveNav(nav);
    setView(nav === 'teach' ? 'teach' : nav === 'about' ? 'about' : 'home');
  };

  // The "Sessions & history" page (the CEO, 16 Oct 2026): reached from a notification in the header and from the
  // "upcoming sessions" line in the dark banner, instead of through Manage Account.
  const openSessionsPage = () => {
    if (!confirmLeaveTeaching()) return;
    leaveTeachingPage();
    setBookAgain(null);
    setActiveNav(role === 'tutor' ? 'teach' : 'learn');
    setView('sessions');
    window.scrollTo({ top: 0 });
  };

  // The Wallet page (wallets, 2 Nov 2026): reached from the chip beside the bell and from a wallet notice.
  const openWalletPage = () => {
    if (!confirmLeaveTeaching()) return;
    leaveTeachingPage();
    setBookAgain(null);
    setActiveNav(role === 'tutor' ? 'teach' : 'learn');
    setView('wallet');
    window.scrollTo({ top: 0 });
  };

  // Back from the bank's page (src/pages/TopupReturn.tsx, "Go to your wallet") arrives as /?view=wallet: open the wallet once and drop the word from the
  // address, so a reload does not do it again.
  useEffect(() => {
    const params = new URLSearchParams(window.location.search);
    if (params.get('view') !== 'wallet') return;
    params.delete('view');
    const rest = params.toString();
    window.history.replaceState(window.history.state, '', `${window.location.pathname}${rest ? `?${rest}` : ''}${window.location.hash}`);
    openWalletPage();
    // Once, when the app first opens; `openWalletPage` only sets state.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // "View my sessions" on the request waiting screen (src/pages/PaymentCallback.tsx) arrives as /?view=sessions: open the Sessions & history page once and
  // drop the word from the address (a separate effect from the wallet one above, which is left exactly as it was).
  useEffect(() => {
    const params = new URLSearchParams(window.location.search);
    if (params.get('view') !== 'sessions') return;
    params.delete('view');
    const rest = params.toString();
    window.history.replaceState(window.history.state, '', `${window.location.pathname}${rest ? `?${rest}` : ''}${window.location.hash}`);
    openSessionsPage();
    // Once, when the app first opens; `openSessionsPage` only sets state.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const handleOpenNotification = (notification: AppNotification) => {
    const target = notificationTarget(notification.type);
    if (target === 'wallet') openWalletPage();
    else if (target === 'teach') handleSetActiveNav('teach');
    else if (target === 'teaching') openTeachingPage();
    else if (target === 'safeguarding') openSafeguardingPage();
    else if (target === 'stage') { setIsManageAccountOpen(false); setBookAgain(null); navigate(STAGE_PATH); window.scrollTo({ top: 0 }); }
    else if (target === 'academy') { setIsManageAccountOpen(false); setBookAgain(null); navigate(ACADEMY_PATH); window.scrollTo({ top: 0 }); }
    else if (target === 'account') openManageAccount('profile');
    else if (target === 'terms') window.open(siteUrl('/terms'), '_blank', 'noopener');
    else openSessionsPage();
  };

  // Modals state
  const [isInstitutionModalOpen, setIsInstitutionModalOpen] = useState(false);
  const [isScheduleModalOpen, setIsScheduleModalOpen] = useState(false);
  const [selectedSuggestion, setSelectedSuggestion] = useState<SuggestionItem | null>(null);
  const [isManageAccountOpen, setIsManageAccountOpen] = useState(false);
  const [manageAccountTab, setManageAccountTab] = useState<'profile' | 'sessions' | 'billing'>('profile');

  const openManageAccount = (tab: 'profile' | 'sessions' | 'billing' = 'profile') => {
    setManageAccountTab(tab);
    setIsManageAccountOpen(true);
  };

  // A parent's "Change" (or "Set") next to the grade (16 Oct 2026). It used to send a parent to the home page, which on the home
  // page itself did nothing, and a parent could not change a learner's grade at all. Now: with a learner chosen, a small window
  // lets the parent change THAT learner's grade; with none chosen, the page scrolls to "Your learners" and says why.
  const [isLearnerGradeOpen, setIsLearnerGradeOpen] = useState(false);
  // Bumped after a grade is saved so "Your learners" reloads and shows it.
  const [learnersVersion, setLearnersVersion] = useState(0);

  const handleChangeGradeLevel = () => {
    if (isGuardian) {
      if (bookingFor) {
        setIsLearnerGradeOpen(true);
      } else {
        showToast("Choose who you're booking for first: the grade belongs to the learner.");
        setView('home');
        // After the home view has drawn, bring "Your learners" into view.
        window.setTimeout(() => document.getElementById('your-learners')?.scrollIntoView({ behavior: 'smooth', block: 'start' }), 50);
      }
    } else {
      openManageAccount('profile');
    }
  };

  // The words on the grade row's button when no grade is showing: a parent has to choose a learner first; others set it in their account.
  const gradeSetLabel = isGuardian ? (bookingFor ? 'Set' : 'Choose a learner') : undefined;

  const handleLearnerGradeChanged = (gradeLevel: string) => {
    const name = bookingFor?.firstName ?? 'The learner';
    setBookingFor((prev) => (prev ? { ...prev, gradeLevel } : prev));
    setLearnersVersion((v) => v + 1);
    showToast(`${name}'s grade is now ${gradeLevel}`);
  };

  // Notification / Toast
  const [toastMessage, setToastMessage] = useState<string | null>(null);

  const showToast = (msg: string) => {
    setToastMessage(msg);
    setTimeout(() => {
      setToastMessage(null);
    }, 3500);
  };

  const handleSelectInstitution = (institution: Institution) => {
    // A different school may follow different curricula, so the answer to "which curriculum are you following?" is asked again.
    setFormState(prev => ({
      ...prev,
      institution: institution.name,
      institutionId: institution.id,
      curriculumId: prev.institutionId === institution.id ? prev.curriculumId : null,
    }));
    setUserAccount(prev => ({ ...prev, institution: institution.name }));
    // 7cq/7cv: keep it where it can be kept, and say only what really happened. A learner's (or an admin's own)
    // goes on their own profile and is announced only after the database confirms a row changed; a guardian's is
    // remembered for the learner they are booking for, on this device; a tutor sets theirs under Teaching.
    const target = institutionSaveTarget(role, !!bookingFor);
    if (user && target === 'own-profile') {
      updateStudentInstitution(user.id, institution.id)
        .then(() => showToast(institutionMessage(role, target, institution.name)))
        .catch((err) => {
          console.error('updateStudentInstitution failed:', err);
          showToast(`"${institution.name}" is set for this search but could not be saved. Please try again.`);
        });
      return;
    }
    // 4 Nov 2026: a guardian's choice for the learner they are booking for is saved on the learner (set_learner_institution), so it follows the
    // learner to any device. If the database function is not there yet, or the save fails, it is kept on this device and the toast says so.
    if (user && target === 'learner-by-guardian' && bookingFor) {
      const learnerId = bookingFor.id;
      setLearnerInstitution(learnerId, institution.id)
        .then(() => showToast(institutionMessage(role, target, institution.name)))
        .catch((err) => {
          console.error('setLearnerInstitution failed:', err);
          rememberInstitution(user.id, learnerId, institution);
          showToast(
            isMissingDatabaseFunction(err)
              ? institutionMessage(role, 'device-for-learner', institution.name)
              : `"${institution.name}" is set for this search and remembered on this device, but could not be saved for this learner. Please try again.`,
          );
        });
      return;
    }
    showToast(institutionMessage(role, target, institution.name));
  };

  // ManageAccountModal.tsx persists the actual write (updateStudentGradeLevel)
  // and only calls this once that succeeds — mirrors how institution changes
  // flow back up to keep a single source of truth in this component's state.
  const handleGradeLevelChange = (gradeLevel: string) => {
    setUserAccount(prev => ({ ...prev, gradeLevel }));
    showToast(`Grade level updated to "${gradeLevel}"`);
  };

  const handleUpdateSchedule = (scheduleType: 'now' | 'scheduled', date?: string, time?: string, hours?: number) => {
    setFormState(prev => ({
      ...prev,
      scheduleType,
      scheduledDate: date || prev.scheduledDate,
      scheduledTime: time || prev.scheduledTime,
      durationHours: hours || prev.durationHours,
    }));
    const length = describeLength(hours || formState.durationHours);
    showToast(
      scheduleType === 'now'
        ? `Set to instant tutor matching for ${length}`
        : `Scheduled for ${describeDate(date || toIsoDate(new Date()))} at ${time || '14:00'} ${SA_ZONE_LABEL} for ${length}`,
    );
  };

  // The picked format (1-on-1, Homework Help, etc.) is a teaching-style
  // choice, not a subject — kept as its own piece of state so it never
  // overwrites whatever the student already typed into the subject field.
  const handleSelectSuggestionFormat = (format: SuggestionItem) => {
    setSelectedFormat(format);
    setView('prices');
  };

  const handleSignOut = async () => {
    await signOut();
    navigate('/login', { replace: true });
  };

  // Close my account (legal B1): what the account modal and the learners panel offer, and what happens once the database has closed the
  // person's own account. A full page load (not a router move) lands on the public closing page, because signing out sends the router
  // to /login first.
  const closeSetup = closeAccountSetup({
    role: profile?.role,
    isViewOnlyLearner,
    email: user?.email,
    providers: user?.app_metadata?.providers as string[] | undefined,
  });
  const handleAccountClosed = async (result: ClosureResult) => {
    rememberClosure(result);
    await signOut();
    window.location.assign(siteUrl('/account-closed'));
  };

  // The Learn dashboard (booking hero + Ways to learn): cool-grey page, wide layout. Every other screen keeps the usual look.
  const onDashboard = view === 'home' && activeNav === 'learn' && !((onTeachingPage || onSafeguardingPage || onCoursePage || onStagePage) && role === 'tutor');
  // THE TUTOR'S FRAME (9 Dec 2026): a tutor's own screens (dashboard, Teaching page, Sessions & history, Wallet) sit beside the navy sidebar.
  const inTutorShell = role === 'tutor' && !!user && (onTeachingPage || onSafeguardingPage || onCoursePage || onStagePage || view === 'teach' || view === 'sessions' || view === 'wallet');
  const tutorSection: TutorSection = onTeachingPage ? 'teaching' : onSafeguardingPage || onCoursePage || onStagePage ? 'teaching' : view === 'sessions' ? 'sessions' : view === 'wallet' ? 'wallet' : 'dashboard';
  const { visible: walletVisible } = useWalletVisible(user?.id, role !== 'tutor');
  const tutorFirstName = (profile?.fullName ?? '').trim().split(/\s+/)[0] || undefined;
  const frame = (children: React.ReactNode) => inTutorShell ? (
    <TutorShell
      active={tutorSection}
      name={tutorFirstName}
      tutorId={user?.id}
      showVideo={FEATURES.videoRooms}
      showEarnings={walletVisible}
      onDashboard={() => handleSetActiveNav('teach')}
      onTeaching={() => openTeachingPage()}
      onSessions={openSessionsPage}
      onBounties={openBountyBoard}
      onEarnings={openWalletPage}
      onSettings={() => openManageAccount('profile')}
    >
      {children}
    </TutorShell>
  ) : <>{children}</>;

  // The safeguarding address while the form switch is OFF (the form asked the database): as if the address did not exist.
  if (onSafeguardingPage && safeguardingClosed) return <NotFound />;
  // Academy D28: the stage page while the Academy is OFF (the page asked the database): as if the address did not exist.
  if (onStagePage && stageClosed) return <NotFound />;

  return (
    <div className={`app-shell min-h-screen flex flex-col ${onDashboard ? 'bg-[#F4F7FA]' : 'bg-[#FAF7F2]'} font-sans text-[#0F172A] selection:bg-[#15803D]/20 selection:text-[#15803D]`}>
      
      {/* 1. Header Navigation Bar */}
      <Header
        activeNav={activeNav}
        setActiveNav={handleSetActiveNav}
        onOpenManageAccount={() => openManageAccount('profile')}
        onOpenNotification={handleOpenNotification}
        onOpenWallet={openWalletPage}
        dashboard={onDashboard}
        tutorFrame={inTutorShell}
      />

      {/* 2. Secondary Sub-Header Banner (a tutor's frame has the welcome banner and the sidebar instead) */}
      {!inTutorShell && <SubHeaderBanner
        upcomingSessionsCount={userAccount.upcomingSessions}
        onOpenAccount={() => openManageAccount('profile')}
        onOpenSessions={openSessionsPage}
        firstName={(profile?.fullName ?? '').trim().split(/\s+/)[0] || undefined}
        accountType={role === 'parent' ? 'Parent' : role === 'tutor' ? 'Tutor' : role === 'student' ? 'Student' : undefined}
        dashboard={onDashboard}
      />}

      {frame(<>
      {/* Main Container */}
      {/* The About page (redesign 10 Dec 2026) runs its sections the full width of the window, so it gets no side padding or width limit here. */}
      <main className={`main-tight flex-1 ${view === 'about' && !(onTeachingPage && role === 'tutor') ? 'max-w-none px-0! py-0!' : inTutorShell ? 'max-w-none px-4 sm:px-6 lg:px-6 py-5 lg:py-6' : onDashboard ? 'max-w-[1680px] lg:px-10 xl:px-12 py-6 sm:py-8 lg:py-10' : 'max-w-7xl lg:px-8 py-8 sm:py-12'} w-full mx-auto px-4 sm:px-6`}>

        {onStagePage && role === 'tutor' ? (
          <Suspense fallback={null}>
            <AcademyStage onBack={() => { navigate(TEACHING_PATH); window.scrollTo({ top: 0 }); }} onClosed={() => setStageClosed(true)} />
          </Suspense>
        ) : onAcademyPage && role === 'tutor' ? (
          <Suspense fallback={null}>
            <AcademyFoundations onBack={() => { navigate('/'); window.scrollTo({ top: 0 }); }} />
          </Suspense>
        ) : onCoursePage && role === 'tutor' ? (
          <Suspense fallback={null}>
            <SafeguardingCourse onBack={() => { navigate(teachingTabHref('profile-verification')); window.scrollTo({ top: 0 }); }} />
          </Suspense>
        ) : onSafeguardingPage && role === 'tutor' ? (
          <Suspense fallback={null}>
            <SafeguardingForm onBack={() => { navigate(teachingTabHref('profile-verification')); window.scrollTo({ top: 0 }); }} onClosed={() => setSafeguardingClosed(true)} />
          </Suspense>
        ) : onTeachingPage && role === 'tutor' ? (
          // Behind the same founding gate as the Teach screen (inside the page).
          <TeachingPage tutorId={user!.id} onSessions={openSessionsPage} />
        ) : view === 'sessions' ? (
          <SessionsHistoryPage
            userId={user!.id}
            role={role}
            isGuardian={isGuardian}
            onBack={() => handleSetActiveNav(role === 'tutor' ? 'teach' : 'learn')}
            onBookAgain={FEATURES.keepOrSwap ? handleBookAgain : undefined}
          />
        ) : view === 'wallet' ? (
          <WalletPage
            userId={user!.id}
            role={role}
            isViewOnlyLearner={isViewOnlyLearner}
            onBack={() => handleSetActiveNav(role === 'tutor' ? 'teach' : 'learn')}
          />
        ) : view === 'about' ? (
          <AboutPage onOpenApp={() => handleSetActiveNav(role === 'tutor' ? 'teach' : 'learn')} onOpenTeaching={() => openTeachingPage()} />
        ) : view === 'teach' ? (
          // Founding tutors list gate (CEO, 10 Nov 2026; off until he says on): the Teach screen only for a place that has opened or a verified tutor.
          <FoundingTeachGate>
            <TeachGoScreen
              tutorId={user!.id}
              onViewTeachingProfile={openTeachingPage}
              onOpenSessions={openSessionsPage}
              onOpenEarnings={walletVisible ? openWalletPage : undefined}
              firstName={tutorFirstName}
            />
          </FoundingTeachGate>
        ) : view === 'tiers' ? (
          <LevelSelectionPage
            formState={formState}
            gradeLevel={searchGradeLevel}
            onBack={() => setView('prices')}
            onSelectLevel={(level) => {
              setSelectedLevel(level);
              setView('prices');
            }}
            waitlistLearnerId={isViewOnlyLearner ? null : isGuardian ? (bookingFor?.id ?? null) : (user?.id ?? null)}
          />
        ) : view === 'prices' ? (
          <PricesPage
            learner={isGuardian && bookingFor ? { id: bookingFor.id, firstName: bookingFor.firstName } : null}
            formState={formState}
            setFormState={setFormState}
            gradeLevel={searchGradeLevel}
            onChangeGradeLevel={handleChangeGradeLevel}
            gradeSetLabel={gradeSetLabel}
            onBack={() => {
              setBookAgain(null);
              setView('home');
            }}
            onChangeInstitution={() => setIsInstitutionModalOpen(true)}
            onOpenScheduleModal={() => setIsScheduleModalOpen(true)}
            onSelectLevel={(level) => setSelectedLevel(level)}
            selectedLevel={selectedLevel}
            onClearLevel={() => setSelectedLevel(null)}
            selectedFormat={selectedFormat}
            onClearFormat={() => setSelectedFormat(null)}
            bookAgain={FEATURES.keepOrSwap ? bookAgain : null}
            onClearBookAgain={() => setBookAgain(null)}
          />
        ) : (
          <>
            {/* Dynamic Nav View Banner when switching left nav items */}
            {activeNav !== 'learn' && (
              <div className="mb-6 bg-white rounded-2xl p-4 border border-slate-200 shadow-xs flex items-center justify-between">
                <div className="text-sm font-bold text-[#0F172A]">
                  Viewing: <span className="text-[#15803D] uppercase tracking-wider">{activeNav}</span> Portal
                </div>
                <button
                  onClick={() => handleSetActiveNav('learn')}
                  className="text-xs font-bold text-[#15803D] hover:underline cursor-pointer"
                >
                  Return to Learn Home →
                </button>
              </div>
            )}

            {FEATURES.keepOrSwap && linkTutor && view === 'home' && activeNav === 'learn' && (
              <div data-link-tutor className="mb-6 bg-emerald-50 rounded-2xl p-4 border border-emerald-200 flex items-center justify-between gap-3 flex-wrap">
                <div className="text-sm font-bold text-[#0F172A]">You came from {linkTutor.firstName}&apos;s page. Your first request can go to {linkTutor.firstName}.</div>
                <button
                  type="button"
                  onClick={() => navigate(bookPath(linkTutor.code))}
                  className="text-xs font-bold text-white bg-[#15803D] rounded-lg px-3 py-2 hover:bg-[#166534] cursor-pointer"
                >
                  Book with {linkTutor.firstName}
                </button>
              </div>
            )}

            {isGuardian && user && (
              <LearnersPanel
                key={learnersVersion}
                guardianId={user.id}
                selectedLearnerId={bookingFor?.id ?? null}
                onSelectLearner={setBookingFor}
                closeSetup={closeSetup}
              />
            )}

            {/* Phase 2: an adult learner's own school results (FEATURES.schoolResults). */}
            {FEATURES.schoolResults && user && profile?.role === 'student' && !isViewOnlyLearner && (
              <SchoolResultsPanel standalone learnerId={user.id} learnerName={profile.fullName?.split(' ')[0] || 'You'} isSelf />
            )}

            {/* 3 & 4. Main Section Grid: Left Column (Booking Form) + Right Column (Suggestions Grid) */}
            <div className="grid grid-cols-1 lg:grid-cols-[45fr_55fr] gap-6 lg:gap-7 items-stretch">

              {/* Left Column (5 cols on lg screen). P5-a (21 Nov 2026): from lg up the left side stays in view while the right side scrolls, but only on a window tall enough to show all of it (src/index.css, sticky-when-tall). PM line 151, fault 2: it never has a scroll box of its own; on a short window it simply scrolls with the page. Below lg the sides stack as before. */}
              <div data-dash-left className="w-full min-w-0">
                <BookingForm
                  formState={formState}
                  setFormState={setFormState}
                  gradeLevel={searchGradeLevel}
                  onChangeGradeLevel={handleChangeGradeLevel}
                  gradeSetLabel={gradeSetLabel}
                  onChangeInstitution={() => setIsInstitutionModalOpen(true)}
                  onOpenScheduleModal={() => setIsScheduleModalOpen(true)}
                  onSeePrices={() => setView('prices')}
                />
              </div>

              {/* Right Column (7 cols on lg screen) */}
              <div className="w-full min-w-0">
                <SuggestionsGrid
                  onSelectSuggestion={(item) => setSelectedSuggestion(item)}
                />
              </div>

            </div>
          </>
        )}

      </main>

      {/* Suggestions box (CEO, 5 Nov 2026): on both sides since 9 Nov 2026 (the learn page and the Teach page), for a signed-in person only, just above the footer.
          Not on the wallet, sessions, prices, tiers or about screens. One component and one 5-a-day limit for both. Not on the Teaching page (11 Dec 2026, specification section 19): it is
          a box for ideas about the whole platform, not part of managing teaching, so it stays on the dashboards. */}
      {(view === 'home' || view === 'teach') && user && !onTeachingPage && !onSafeguardingPage && !onCoursePage && !onStagePage && (
        <div className={`w-full ${inTutorShell ? 'px-4 sm:px-6 lg:px-6' : onDashboard ? 'max-w-[1680px] lg:px-10 xl:px-12 mx-auto px-4 sm:px-6' : 'max-w-7xl lg:px-8 mx-auto px-4 sm:px-6'} pb-10`}>
          <PlatformSuggestionBox client={suggestionDb} audience={role === 'tutor' ? 'tutor' : 'learner'} accountRole={role} />
        </div>
      )}
      </>)}

      {/* Footer */}
      <Footer flush={inTutorShell || view === 'about'} />

      {/* Modals & Overlays */}
      <InstitutionModal
        isOpen={isInstitutionModalOpen}
        onClose={() => setIsInstitutionModalOpen(false)}
        currentInstitution={formState.institution}
        onSelectInstitution={handleSelectInstitution}
      />

      <ScheduleModal
        isOpen={isScheduleModalOpen}
        onClose={() => setIsScheduleModalOpen(false)}
        formState={formState}
        onUpdateSchedule={handleUpdateSchedule}
      />

      <SuggestionDetailModal
        item={selectedSuggestion}
        onClose={() => setSelectedSuggestion(null)}
        onSelectFormat={handleSelectSuggestionFormat}
      />

      <LearnerGradeModal
        isOpen={isLearnerGradeOpen}
        onClose={() => setIsLearnerGradeOpen(false)}
        learner={bookingFor ? { id: bookingFor.id, firstName: bookingFor.firstName, gradeLevel: bookingFor.gradeLevel } : null}
        onChanged={handleLearnerGradeChanged}
      />

      <ManageAccountModal
        isOpen={isManageAccountOpen}
        onClose={() => setIsManageAccountOpen(false)}
        userAccount={userAccount}
        onUpdateInstitution={() => setIsInstitutionModalOpen(true)}
        onUpdateGradeLevel={handleGradeLevelChange}
        initialTab={manageAccountTab}
        tutorId={user!.id}
        isGuardian={isGuardian}
        isTutor={role === 'tutor'}
        onSignOut={handleSignOut}
        onBookAgain={FEATURES.keepOrSwap ? handleBookAgain : undefined}
        closeSetup={closeSetup}
        onAccountClosed={handleAccountClosed}
      />

      {/* Toast Notification */}
      {toastMessage && (
        <div className="fixed bottom-6 right-6 z-50 bg-[#0F172A] text-white text-xs font-bold px-4 py-3 rounded-2xl shadow-2xl border border-slate-700 flex items-center space-x-2 animate-in slide-in-from-bottom-5 duration-200">
          <div className="w-2 h-2 rounded-full bg-[#15803D]"></div>
          <span>{toastMessage}</span>
        </div>
      )}

    </div>
  );
}
