import { parseCancelTerms, type CancelTerms } from './cancelRule';
import { supabase } from './supabaseClient';
import { fetchFamilyNamed } from './requestPrice';
import { updateOwnLearnerRow } from './institutionSave';
import type { WaitlistEntry } from './waitlist';
import { mapMyTutorRow, isMissingDatabaseFunction, type MyTutor } from './keepOrSwap';
import { documentsNeverAccepted } from './accountRules';
import { visibleLadder } from './ladderCopy';
import type { LadderRow } from './ladderCopy';
import { isUpcomingSession, upcomingLookbackIso } from './sessionTiming';
import { requestStartIso } from './requestSchedule';
import { askAvailablePriceLevels, type PriceLevelSearch } from './priceLevelCall';
import { competencyStatus } from './subjectApproval';
import { Institution, Tutor, TutorSubjectCompetency, TierDefinition, TutorDashboardData, TutorReview, TutorAvailabilitySlot, SubTierDefinition, UserProfile, TutorSession, AvailableSessionRequest, StudentSession, TutorManagedSession, StudentSessionDetail, WaitingRequest, PriceLevel, PayoutAccount, ProblemReason, AppNotification, SchoolCurriculum } from '../types';

// Model 3 (backlog 12a): the price levels a student can book right now for
// this search — only levels with at least one matching verified tutor at or
// above them. Computed in the database (available_price_levels) so counts
// don't depend on which tutor rows the browser is allowed to read.
// 19 Oct 2026: the counts can also take the start (ISO), the length in hours and the curriculum the learner follows, and then
// count only tutors who teach that curriculum and are free for the whole session. Until the migration that adds those arguments
// is applied the database only knows the three old values: when it says the six-value function is missing, ask again with the
// three, so the page works before and after.
export async function fetchAvailablePriceLevels(params: PriceLevelSearch): Promise<PriceLevel[]> {
  const data = await askAvailablePriceLevels((fn, args) => supabase.rpc(fn, args), params);
  return (data as {
    level_id: string;
    tier_id: number;
    tier_name: string;
    price: number;
    currency_code: string;
    tutors: number;
  }[]).map((row) => ({
    id: row.level_id,
    tierId: row.tier_id,
    tierName: row.tier_name,
    price: Number(row.price),
    currencyCode: row.currency_code,
    tutors: row.tutors,
  }));
}

// The curricula a school follows: its own plus any an admin added (database function school_curricula). A learner whose school
// follows more than one is asked which one they are following. Before the migration that adds the function there is nothing to
// ask, so a missing function is "no question", not an error.
export async function fetchSchoolCurricula(institutionId: string | null): Promise<SchoolCurriculum[]> {
  if (!institutionId) return [];
  const { data, error } = await supabase.rpc('school_curricula', { p_institution: institutionId });
  if (error) {
    if (isMissingDatabaseFunction(error)) return [];
    throw error;
  }
  return ((data ?? []) as { curriculum_id: string; code: string; name: string }[]).map((row) => ({
    id: row.curriculum_id,
    code: row.code,
    name: row.name,
  }));
}

// The signed-in user's own profiles row (see UserProfile in types.ts). Email
// comes from the auth session: profiles.email isn't readable by clients
// (backlog 7o — it used to be readable by anyone).
export async function fetchProfile(userId: string, email: string): Promise<UserProfile | null> {
  const { data, error } = await supabase
    .from('profiles')
    .select('id, full_name, role, avatar_url')
    .eq('id', userId)
    .maybeSingle();

  if (error) throw error;
  if (!data) return null;

  return {
    id: data.id,
    fullName: data.full_name,
    email,
    role: data.role,
    avatarUrl: data.avatar_url,
  };
}

// The signed-in student's own grade level (student_profiles.grade_level) —
// account-level info set once in account settings, not re-entered per
// search (see the "Not set" nudge on PricesPage.tsx, the same pattern
// already used for institution). null means the student hasn't set one yet.
export async function fetchStudentGradeLevel(studentId: string): Promise<string | null> {
  const { data, error } = await supabase
    .from('student_profiles')
    .select('grade_level')
    .eq('id', studentId)
    .maybeSingle();

  if (error) throw error;
  return data?.grade_level ?? null;
}

export async function updateStudentGradeLevel(studentId: string, gradeLevel: string): Promise<void> {
  // 7cv: a write the row-level rules filter out is "success, zero rows", not an error; updateOwnLearnerRow fails on it.
  await updateOwnLearnerRow(supabase, studentId, { grade_level: gradeLevel });
}

// A parent or guardian changes a linked learner's grade (16 Oct 2026). The learner's row is read-only to a parent, so this
// goes through the database function set_learner_grade (migration 20261016150000), which checks the guardian's active consent
// and that the grade is one of grade_levels. Returns the grade as stored. Throws the database's own plain sentence, or a
// "function not found" error before that migration is applied (the caller says so in words).
export async function setLearnerGrade(learnerId: string, gradeLevel: string): Promise<string> {
  const { data, error } = await supabase.rpc('set_learner_grade', { p_learner: learnerId, p_grade: gradeLevel });
  if (error) throw error;
  return String(data);
}

// A parent or guardian saves a linked learner's institution (4 Nov 2026). Like the grade, the learner's row is read-only to a parent, so this
// goes through the database function set_learner_institution (migration 20261104100000), which checks the guardian's active consent and
// that the institution exists. Throws the database's own plain sentence, or a "function not found" error before that migration is applied
// (the caller then keeps the choice on this device, as before).
export async function setLearnerInstitution(learnerId: string, institutionId: string): Promise<void> {
  const { error } = await supabase.rpc('set_learner_institution', { p_learner: learnerId, p_institution: institutionId });
  if (error) throw error;
}

// A learner's institution (student_profiles.school_id) — account-level info like the grade, so it has to
// survive a reload or a new sign-in (master 7cq: it used to live only in the page's memory and was lost every
// time). A learner reads and writes their own row; a parent can read a linked learner's row (RLS: "Parents can
// view linked student profiles") but not change it. school_id points at schools_institutions, which anyone can read.
export async function fetchStudentInstitution(studentId: string): Promise<Institution | null> {
  const { data: profile, error } = await supabase
    .from('student_profiles')
    .select('school_id')
    .eq('id', studentId)
    .maybeSingle();
  if (error) throw error;
  if (!profile?.school_id) return null;

  const { data, error: schoolError } = await supabase
    .from('schools_institutions')
    .select('id, name, institution_type, curricula!schools_institutions_curriculum_id_fkey ( name )')
    .eq('id', profile.school_id)
    .maybeSingle();
  if (schoolError) throw schoolError;
  if (!data) return null;

  return {
    id: data.id,
    name: data.name,
    curriculum: (data.curricula as unknown as { name: string } | null)?.name ?? 'Other',
    institutionType: data.institution_type,
  };
}

export async function updateStudentInstitution(studentId: string, institutionId: string): Promise<void> {
  // 7cv: never report "saved" for a write that changed no row.
  await updateOwnLearnerRow(supabase, studentId, { school_id: institutionId });
}

// Switches a brand-new Google sign-up to the role the person picked before
// the Google flow. The on_auth_user_created trigger always makes an OAuth user
// a learner (Google's identity data has no room for our role field the way
// email/password signUp()'s options.data does — see src/lib/oauth.ts).
// The switch happens in the database (convert_new_account_role): clients have
// no UPDATE privilege on profiles, so the old client-side version of this
// silently failed. Idempotent, so a reload of the callback page is harmless.
export async function convertNewAccountRole(role: 'tutor' | 'parent'): Promise<void> {
  const { error } = await supabase.rpc('convert_new_account_role', { p_role: role });
  if (error) throw error;
}

// ---- Account gate (7k/7l): date of birth + Terms/Privacy acceptance ----

export interface PolicyVersions {
  termsVersion: string;
  privacyVersion: string;
  guardianConsentVersion: string;
}

// Readable before sign-in, so the signup form can record which versions were ticked.
export async function fetchCurrentPolicyVersions(): Promise<PolicyVersions | null> {
  const { data, error } = await supabase.rpc('current_policy_versions');
  if (error) throw error;
  const row = Array.isArray(data) ? data[0] : data;
  if (!row?.terms_version || !row?.privacy_version) return null;
  return {
    termsVersion: row.terms_version,
    privacyVersion: row.privacy_version,
    guardianConsentVersion: row.guardian_consent_version,
  };
}

export interface AccountGateState {
  dateOfBirth: string | null; // yyyy-mm-dd
  // The documents this person has NEVER accepted (any version): the only thing that stops them at the gate. A document they
  // accepted in an older version is not here: a changed version is announced in the notification bell and never blocks anyone
  // (CEO, 17 Oct 2026: "stop signing me out when new tos is created ... simply send a notification").
  pendingDocuments: ('terms' | 'privacy')[];
  hasGuardian: boolean; // a learner account a parent/guardian created
  // 17 Nov 2026: a tutor account made for someone from the founding list (Drake/programmer/tools/create-warm-tutor-account.mjs) holds only a first name until the person adds their
  // surname here. The database says so (my_needs_surname: a tutor whose saved name is one word). Any doubt, including a database without the function, is "no".
  needsSurname: boolean;
}

export const SURNAME_QUESTION_MS = 3000;

// The answer of `promise`, or `fallback` if it fails or has not answered within `ms`.
function withinMs<T>(promise: PromiseLike<T>, ms: number, fallback: unknown): Promise<T | { data: unknown; error: unknown }> {
  return new Promise((resolve) => {
    const timer = setTimeout(() => resolve(fallback as { data: unknown; error: unknown }), ms);
    Promise.resolve(promise).then(
      (value) => {
        clearTimeout(timer);
        resolve(value);
      },
      () => {
        clearTimeout(timer);
        resolve(fallback as { data: unknown; error: unknown });
      },
    );
  });
}

export async function fetchAccountGateState(userId: string): Promise<AccountGateState> {
  const [dob, pending, accepted, links, surname] = await Promise.all([
    supabase.rpc('my_date_of_birth'),
    supabase.rpc('my_pending_acceptances'),
    // RLS "Users view own acceptances": the person's own records only.
    supabase.from('policy_acceptances').select('document').eq('profile_id', userId),
    supabase.from('parent_student_links').select('id', { count: 'exact', head: true }).eq('student_id', userId),
    // This one question must never hold the gate: no answer within 3 seconds (a phone with one bar of signal, a database without the function) is "no".
    withinMs(supabase.rpc('my_needs_surname'), SURNAME_QUESTION_MS, { data: false as unknown, error: new Error('no answer') }),
  ]);
  if (dob.error) throw dob.error;
  if (pending.error) throw pending.error;
  if (accepted.error) throw accepted.error;
  if (links.error) throw links.error;
  return {
    dateOfBirth: (dob.data as string | null) ?? null,
    pendingDocuments: documentsNeverAccepted(
      ((pending.data ?? []) as { document: 'terms' | 'privacy' }[]).map((row) => row.document),
      ((accepted.data ?? []) as { document: 'terms' | 'privacy' }[]).map((row) => row.document),
    ),
    hasGuardian: (links.count ?? 0) > 0,
    needsSurname: !surname.error && surname.data === true,
  };
}

// ---- Saved cards (7a): shown on the account's Billing tab ----

export interface SavedCard {
  id: string;
  cardType: string | null;
  last4: string | null;
  expMonth: string | null;
  expYear: string | null;
  bank: string | null;
}

// RLS: "Payers view own cards" (profile_id = auth.uid()); browsers can read
// these columns but never the Paystack authorization code.
export async function fetchMySavedCards(profileId: string): Promise<SavedCard[]> {
  const { data, error } = await supabase
    .from('payment_cards')
    .select('id, card_type, last4, exp_month, exp_year, bank')
    .eq('profile_id', profileId)
    .is('revoked_at', null)
    .order('created_at', { ascending: false });
  if (error) throw error;
  return (data ?? []).map((row) => ({
    id: row.id,
    cardType: row.card_type,
    last4: row.last4,
    expMonth: row.exp_month,
    expYear: row.exp_year,
    bank: row.bank,
  }));
}

// Once only — correcting a recorded date of birth takes an admin.
export async function setMyDateOfBirth(isoDate: string): Promise<void> {
  const { error } = await supabase.rpc('set_my_date_of_birth', { p_dob: isoDate });
  if (error) throw error;
}

// Saves the surname of a tutor who has only a first name (database: set_my_surname; refuses anyone who already has one).
export async function setMySurname(surname: string): Promise<void> {
  const { error } = await supabase.rpc('set_my_surname', { p_surname: surname });
  if (error) throw error;
}

export async function acceptCurrentPolicies(): Promise<void> {
  const { error } = await supabase.rpc('accept_current_policies');
  if (error) throw error;
}

// curriculum comes from the real curricula table via curriculum_id (fully
// backfilled — every schools_institutions row has one), not the old fixed
// curriculum enum column, which only ever meant something in South Africa
// (see the "Internationalization plan" section in the game plan doc).
//
// Real institutions table is 25k+ rows — Supabase/PostgREST caps an
// unfiltered fetch at 1000, which silently drops the vast majority of real
// schools (found 2026-09-08: 2,550 institutions alone sort before "Curro").
// Search must happen server-side via `.ilike()`, not by fetching everything
// and filtering client-side. Pass a blank/undefined search to get a capped
// alphabetical browse list rather than the (impossible) full table.
const INSTITUTION_FETCH_LIMIT = 50;

export async function fetchInstitutions(search?: string): Promise<Institution[]> {
  let query = supabase
    .from('schools_institutions')
    .select('id, name, institution_type, curricula!schools_institutions_curriculum_id_fkey ( name )')
    .order('name')
    .limit(INSTITUTION_FETCH_LIMIT);

  const trimmed = search?.trim();
  if (trimmed) {
    query = query.ilike('name', `%${trimmed}%`);
  }

  const { data, error } = await query;

  if (error) throw error;

  return (data ?? []).map((row) => ({
    id: row.id,
    name: row.name,
    curriculum: (row.curricula as unknown as { name: string } | null)?.name ?? 'Other',
    institutionType: row.institution_type,
  }));
}

interface TutorRow {
  id: string;
  headline: string | null;
  hourly_rate: number;
  currency_code: string;
  is_verified: boolean | null;
  avg_rating: number | null;
  total_reviews_count: number | null;
  teaching_mode: string;
  is_dispatch_active: boolean;
  total_sessions_completed: number | null;
  current_tier_id: number;
  institution_id: string | null;
  profiles: { full_name: string; avatar_url: string | null } | null;
  tutor_subject_competencies: {
    id: string;
    subject_name: string;
    curriculum: string;
    min_grade_level: string;
    max_grade_level: string;
  }[];
}

export interface TutorSearchFilters {
  subject?: string;
  gradeLevel?: string;
  tierId?: number;
  institutionId?: string;
}

export interface TutorSearchResult {
  tutors: Tutor[];
  // False only when a gradeLevel filter was actually requested but didn't
  // match any known grade_levels.name (even case-insensitively) — lets the
  // caller tell "we searched and found none" apart from "we didn't
  // recognize your grade level, so we didn't filter by it at all."
  gradeLevelRecognized: boolean;
}

// subject/gradeLevel narrow results to tutors who actually teach that subject
// and grade level (via tutor_subject_competencies); tierId narrows to tutors
// currently in that pricing tier (see fetchTierDefinitions) — used after the
// student picks a tier on TierSelectionPage. All three are optional: an
// unset filter means "don't restrict on this dimension."
export async function fetchTutors(filters: TutorSearchFilters = {}): Promise<TutorSearchResult> {
  const { subject, gradeLevel, tierId, institutionId } = filters;
  const hasSubjectFilter = !!subject?.trim();

  let query = supabase
    .from('tutor_profiles')
    .select(`
      id,
      headline,
      hourly_rate,
      currency_code,
      is_verified,
      avg_rating,
      total_reviews_count,
      teaching_mode,
      is_dispatch_active,
      total_sessions_completed,
      current_tier_id,
      institution_id,
      profiles!tutor_profiles_id_fkey ( full_name, avatar_url ),
      tutor_subject_competencies${hasSubjectFilter ? '!inner' : ''} ( id, subject_name, curriculum, min_grade_level, max_grade_level )
    `);

  if (tierId !== undefined) {
    query = query.eq('current_tier_id', tierId);
  }

  // Hyper-local matching: a tutor who hasn't set an institution teaches
  // anywhere (null is a wildcard, not "matches nobody"); one who has only
  // matches students at that same institution.
  if (institutionId) {
    query = query.or(`institution_id.is.null,institution_id.eq.${institutionId}`);
  }

  // Filtering through an embedded resource requires the join hint above
  // (!inner) — without it, PostgREST treats this as a left join and the
  // filter is ignored.
  if (hasSubjectFilter) {
    query = query.ilike('tutor_subject_competencies.subject_name', `%${subject!.trim()}%`);
  }

  const { data, error } = await query;

  if (error) throw error;

  let rows = (data ?? []) as unknown as TutorRow[];

  // Grade level is a text name (e.g. "Grade 10"), not a number, so "does this
  // tutor teach Grade 9" is a range check against grade_levels.sort_order —
  // done client-side rather than a query PostgREST can't express directly.
  // Matched case-insensitively (subject matching is already fuzzy; grade
  // level requiring exact case would be an inconsistent, silent trap).
  const trimmedGradeLevel = gradeLevel?.trim();
  let gradeLevelRecognized = true;

  if (trimmedGradeLevel) {
    const { data: levels, error: levelsError } = await supabase
      .from('grade_levels')
      .select('name, sort_order');
    if (levelsError) throw levelsError;

    const sortOrderByName = new Map((levels ?? []).map((l) => [l.name.toLowerCase(), l.sort_order]));
    const targetOrder = sortOrderByName.get(trimmedGradeLevel.toLowerCase());

    if (targetOrder === undefined) {
      // Not a recognized grade level at all (not even case-insensitively) —
      // don't silently drop the filter and pretend nothing was wrong; tell
      // the caller so it can surface that to the user.
      gradeLevelRecognized = false;
    } else {
      rows = rows.filter((row) =>
        row.tutor_subject_competencies.some((c) => {
          const min = sortOrderByName.get(c.min_grade_level.toLowerCase());
          const max = sortOrderByName.get(c.max_grade_level.toLowerCase());
          return min !== undefined && max !== undefined && targetOrder >= min && targetOrder <= max;
        })
      );
    }
  }

  const tutors = rows.map((row) => {
    const subjects: TutorSubjectCompetency[] = row.tutor_subject_competencies.map((c) => ({
      id: c.id,
      subjectName: c.subject_name,
      curriculum: c.curriculum,
      minGradeLevel: c.min_grade_level,
      maxGradeLevel: c.max_grade_level,
    }));

    return {
      id: row.id,
      name: row.profiles?.full_name ?? 'Tutorlage Tutor',
      avatarUrl: row.profiles?.avatar_url ?? null,
      headline: row.headline,
      hourlyRate: row.hourly_rate,
      currencyCode: row.currency_code.trim(),
      verified: row.is_verified ?? false,
      rating: row.avg_rating ?? 0,
      reviewsCount: row.total_reviews_count ?? 0,
      teachingMode: row.teaching_mode,
      isDispatchActive: row.is_dispatch_active,
      totalSessionsCompleted: row.total_sessions_completed ?? 0,
      subjects,
      currentTierId: row.current_tier_id,
      institutionId: row.institution_id,
    };
  });

  return { tutors, gradeLevelRecognized };
}

// The pricing tiers students choose between, e.g. "Peer-to-Peer Tutors: R50-R150/hr".
export async function fetchTierDefinitions(): Promise<TierDefinition[]> {
  const { data, error } = await supabase
    .from('tier_definitions')
    .select('id, public_name, positioning_quote, min_rate, max_rate, commission_rate_pct, currency_code')
    .order('min_rate');

  if (error) throw error;

  return (data ?? []).map((row) => ({
    id: row.id,
    publicName: row.public_name,
    positioningQuote: row.positioning_quote,
    minRate: Number(row.min_rate),
    maxRate: Number(row.max_rate),
    commissionRatePct: Number(row.commission_rate_pct),
    currencyCode: row.currency_code.trim(),
  }));
}

// Autocomplete source for the subject search field. Sourced from the
// `subjects` reference table (the official CAPS/NSC subject list), not from
// tutor_subject_competencies — that table is empty until tutors actually
// register subjects, which would make the search box useless in the
// meantime.
export async function fetchSubjectSuggestions(): Promise<string[]> {
  const { data, error } = await supabase
    .from('subjects')
    .select('name')
    .order('name');

  if (error) throw error;

  return (data ?? []).map((row) => row.name);
}

// Autocomplete source for the grade-level search field. Sourced from the
// `grade_levels` reference table (same role as `subjects` above).
export async function fetchGradeLevelSuggestions(): Promise<string[]> {
  const { data, error } = await supabase
    .from('grade_levels')
    .select('name')
    .order('sort_order');

  if (error) throw error;

  return (data ?? []).map((row) => row.name);
}

interface TutorDashboardRow {
  id: string;
  headline: string | null;
  hourly_rate: number;
  currency_code: string;
  is_verified: boolean | null;
  onboarding_status: string | null;
  avg_rating: number | null;
  total_reviews_count: number | null;
  total_completed_hours: number | null;
  total_sessions_completed: number | null;
  teaching_mode: string;
  is_dispatch_active: boolean;
  current_sub_tier_id: string;
  repeat_student_rate_pct: number | null;
  avg_grade_uplift_pct: number | null;
  qualified_uplift_students_count: number | null;
  profiles: { full_name: string; avatar_url: string | null } | null;
  tutor_subject_competencies: {
    id: string;
    subject_name: string;
    curriculum: string;
    min_grade_level: string;
    max_grade_level: string;
    verification_status: string | null;
  }[];
  tier_definitions: { id: number; public_name: string; min_rate: number; max_rate: number } | null;
  institution_id: string | null;
  schools_institutions: { id: string; name: string } | null;
}

// Loads the signed-in tutor's own profile — tutorId should be auth user id
// (== tutor_profiles.id, they share a primary key with profiles/auth.users).
export async function fetchTutorDashboard(tutorId: string): Promise<TutorDashboardData | null> {
  const { data, error } = await supabase
    .from('tutor_profiles')
    .select(`
      id,
      headline,
      hourly_rate,
      currency_code,
      is_verified,
      onboarding_status,
      avg_rating,
      total_reviews_count,
      total_completed_hours,
      total_sessions_completed,
      teaching_mode,
      is_dispatch_active,
      current_sub_tier_id,
      repeat_student_rate_pct,
      avg_grade_uplift_pct,
      qualified_uplift_students_count,
      institution_id,
      profiles!tutor_profiles_id_fkey ( full_name, avatar_url ),
      tutor_subject_competencies ( id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status ),
      tier_definitions!tutor_profiles_current_tier_id_fkey ( id, public_name, min_rate, max_rate ),
      schools_institutions ( id, name )
    `)
    .eq('id', tutorId)
    .maybeSingle();

  if (error) throw error;
  if (!data) return null;

  const row = data as unknown as TutorDashboardRow;

  // Hours taught outside Tutorlage, recorded by an admin (the tutor reads only her own total). Before the database has the function, or on any error: 0.
  let priorHours = 0;
  try {
    const { data: ph, error: phError } = await supabase.rpc('tutor_prior_hours_total', { p_tutor: tutorId });
    if (!phError) priorHours = Number(ph) || 0;
  } catch {
    priorHours = 0;
  }

  return {
    id: row.id,
    name: row.profiles?.full_name ?? 'Tutorlage Tutor',
    avatarUrl: row.profiles?.avatar_url ?? null,
    headline: row.headline,
    hourlyRate: row.hourly_rate,
    currencyCode: row.currency_code.trim(),
    verified: row.is_verified ?? false,
    onboardingStatus: row.onboarding_status,
    rating: row.avg_rating ?? 0,
    reviewsCount: row.total_reviews_count ?? 0,
    totalCompletedHours: row.total_completed_hours ?? 0,
    priorHours,
    totalSessionsCompleted: row.total_sessions_completed ?? 0,
    teachingMode: row.teaching_mode,
    isDispatchActive: row.is_dispatch_active,
    tier: row.tier_definitions
      ? {
          id: row.tier_definitions.id,
          publicName: row.tier_definitions.public_name,
          minRate: Number(row.tier_definitions.min_rate),
          maxRate: Number(row.tier_definitions.max_rate),
        }
      : null,
    currentSubTierId: row.current_sub_tier_id,
    repeatStudentRatePct: Number(row.repeat_student_rate_pct ?? 0),
    avgGradeUpliftPct: Number(row.avg_grade_uplift_pct ?? 0),
    qualifiedUpliftStudentsCount: row.qualified_uplift_students_count ?? 0,
    institutionId: row.institution_id,
    institutionName: row.schools_institutions?.name ?? null,
    subjects: row.tutor_subject_competencies.map((c) => ({
      id: c.id,
      subjectName: c.subject_name,
      curriculum: c.curriculum,
      minGradeLevel: c.min_grade_level,
      maxGradeLevel: c.max_grade_level,
      verificationStatus: competencyStatus(c.verification_status),
    })),
  };
}

// Progression thresholds within one tier (e.g. the 4 sub-tiers A-D inside
// "Peer-to-Peer Tutors"), used to compute a real "progress to next sub-tier"
// indicator on TeachGoScreen instead of a fabricated percentage.
export async function fetchSubTierDefinitions(tierId: number): Promise<SubTierDefinition[]> {
  const { data, error } = await supabase
    .from('sub_tier_definitions')
    .select('id, tier_id, sub_tier_code, max_allowed_rate, min_hours, min_rating, min_repeat_rate_pct, min_written_reviews, min_distinct_students_uplift, required_grade_uplift_pct')
    .eq('tier_id', tierId)
    .order('min_hours');

  if (error) throw error;

  return (data ?? []).map((row) => ({
    id: row.id,
    tierId: row.tier_id,
    subTierCode: row.sub_tier_code,
    maxAllowedRate: Number(row.max_allowed_rate),
    minHours: row.min_hours ?? 0,
    minRating: Number(row.min_rating ?? 0),
    minRepeatRatePct: Number(row.min_repeat_rate_pct ?? 0),
    minWrittenReviews: row.min_written_reviews ?? 0,
    minDistinctStudentsUplift: row.min_distinct_students_uplift ?? 0,
    requiredGradeUpliftPct: Number(row.required_grade_uplift_pct ?? 0),
  }));
}

// The public review list for one tutor. Since migration 20261020170000 the reviews table is no longer open to the public (it also holds
// the learner's account id), so the list comes from public_tutor_reviews(), which returns only id, rating, comment and date. Until that
// migration is applied the function does not exist and the table is still open, so the old read is used then; once it IS applied the old
// read would show nothing, which is why the function is tried first.
export async function fetchTutorReviews(tutorId: string): Promise<TutorReview[]> {
  const viaFunction = await supabase.rpc('public_tutor_reviews', { p_tutor_id: tutorId });
  let data = viaFunction.data as { id: string; rating: number; comment: string | null; created_at: string }[] | null;
  if (viaFunction.error) {
    if (!isMissingDatabaseFunction(viaFunction.error)) throw viaFunction.error;
    const direct = await supabase
      .from('reviews')
      .select('id, rating, comment, created_at')
      .eq('tutor_id', tutorId)
      .order('created_at', { ascending: false });
    if (direct.error) throw direct.error;
    data = direct.data;
  }

  return (data ?? []).map((row) => ({
    id: row.id,
    rating: row.rating,
    comment: row.comment,
    createdAt: row.created_at,
  }));
}

// Public availability (RLS: "Public can view tutor availability" — qual true).
export async function fetchTutorAvailability(tutorId: string): Promise<TutorAvailabilitySlot[]> {
  const { data, error } = await supabase
    .from('tutor_availability')
    .select('id, day_of_week, start_time, end_time')
    .eq('tutor_id', tutorId)
    .order('day_of_week');

  if (error) throw error;

  return (data ?? []).map((row) => ({
    id: row.id,
    dayOfWeek: row.day_of_week,
    startTime: row.start_time,
    endTime: row.end_time,
  }));
}

// Creates one recurring weekly slot for the signed-in tutor (RLS: "Tutors
// manage own availability" — auth.uid() = tutor_id).
export async function addTutorAvailabilitySlot(
  tutorId: string,
  dayOfWeek: number,
  startTime: string,
  endTime: string
): Promise<TutorAvailabilitySlot> {
  const { data, error } = await supabase
    .from('tutor_availability')
    .insert({ tutor_id: tutorId, day_of_week: dayOfWeek, start_time: startTime, end_time: endTime })
    .select('id, day_of_week, start_time, end_time')
    .single();

  if (error) throw error;

  return {
    id: data.id,
    dayOfWeek: data.day_of_week,
    startTime: data.start_time,
    endTime: data.end_time,
  };
}

// Removes one of the signed-in tutor's own slots (RLS enforces ownership).
export async function deleteTutorAvailabilitySlot(slotId: string): Promise<void> {
  const { error } = await supabase.from('tutor_availability').delete().eq('id', slotId);
  if (error) throw error;
}

// The hours editor's one Save: inserts the new (already joined) ranges first, THEN removes the rows they replace, so a failure half
// way never leaves the tutor with fewer open hours than before. Returns the tutor's rows as they now are. RLS enforces ownership.
export async function saveTutorAvailabilityChanges(
  tutorId: string,
  inserts: { dayOfWeek: number; startTime: string; endTime: string }[],
  deleteIds: string[]
): Promise<TutorAvailabilitySlot[]> {
  if (inserts.length > 0) {
    const { error } = await supabase
      .from('tutor_availability')
      .insert(inserts.map((r) => ({ tutor_id: tutorId, day_of_week: r.dayOfWeek, start_time: r.startTime, end_time: r.endTime })));
    if (error) throw error;
  }
  if (deleteIds.length > 0) {
    const { error } = await supabase.from('tutor_availability').delete().in('id', deleteIds);
    if (error) throw error;
  }
  return fetchTutorAvailability(tutorId);
}

interface TutorSessionRow {
  id: string;
  scheduled_start: string;
  duration_hours: number;
  status: string | null;
  profiles: { full_name: string } | null;
  student_subject_enrollments: { subject_name: string } | null;
}

// The signed-in tutor's own upcoming sessions (RLS: auth.uid() = tutor_id).
// Used to mark availability slots as booked and to list what's coming up on
// the dashboard calendar.
export async function fetchUpcomingTutorSessions(tutorId: string): Promise<TutorSession[]> {
  const { data, error } = await supabase
    .from('sessions')
    .select(`
      id,
      scheduled_start,
      duration_hours,
      status,
      profiles!sessions_student_id_fkey ( full_name ),
      student_subject_enrollments ( subject_name )
    `)
    .eq('tutor_id', tutorId)
    .eq('status', 'scheduled')
    .gte('scheduled_start', upcomingLookbackIso())
    .order('scheduled_start');

  if (error) throw error;

  // Upcoming = booked and not over yet, so a session that has just started still counts (lib/sessionTiming.ts).
  return ((data ?? []) as unknown as TutorSessionRow[])
    .map((row) => ({
      id: row.id,
      studentName: row.profiles?.full_name ?? 'Student',
      subjectName: row.student_subject_enrollments?.subject_name ?? null,
      scheduledStart: row.scheduled_start,
      durationHours: Number(row.duration_hours),
      status: row.status,
    }))
    .filter((s) => isUpcomingSession(s));
}

// Updates the signed-in tutor's own editable profile fields (RLS: "Tutors
// (can) update own profile" — auth.uid() = id). teaching_mode is
// deliberately not editable here — the teaching_mode enum currently only
// has one value ('online'), so there's nothing to choose between yet.
export async function updateTutorProfile(
  tutorId: string,
  updates: { headline?: string; hourlyRate?: number; isDispatchActive?: boolean; institutionId?: string | null }
): Promise<void> {
  const patch: Record<string, unknown> = {};
  if (updates.headline !== undefined) patch.headline = updates.headline;
  if (updates.hourlyRate !== undefined) patch.hourly_rate = updates.hourlyRate;
  if (updates.isDispatchActive !== undefined) patch.is_dispatch_active = updates.isDispatchActive;
  if (updates.institutionId !== undefined) patch.institution_id = updates.institutionId;

  const { error } = await supabase.from('tutor_profiles').update(patch).eq('id', tutorId);
  if (error) throw error;
}

// Adds one subject a tutor teaches (RLS: "Tutors manage own competencies" —
// auth.uid() = tutor_id). This is the thing that actually makes a tutor
// show up in subject-filtered search results (see fetchTutors above) — an
// empty tutor_subject_competencies table is why the seeded tutor never
// matched any subject search before this existed.
export async function addTutorSubjectCompetency(
  tutorId: string,
  competency: { subjectName: string; curriculum: string; minGradeLevel: string; maxGradeLevel: string }
): Promise<TutorSubjectCompetency> {
  // verification_status defaults to 'pending', which the "Public can view
  // verified tutor competencies" RLS policy hides from search entirely, so
  // before the 19 Oct 2026 approval migration a subject a tutor added had to be
  // stored as 'verified' to be seen at all (the tutor's own document
  // verification was the trust gate). That migration makes the database store
  // every tutor-added subject as 'pending' whatever is sent here, and an admin
  // approves it (admin_review_tutor_subject). The status is therefore read back
  // from the stored row, never assumed: the editor's wording follows it.
  const { data, error } = await supabase
    .from('tutor_subject_competencies')
    .insert({
      tutor_id: tutorId,
      subject_name: competency.subjectName,
      curriculum: competency.curriculum,
      min_grade_level: competency.minGradeLevel,
      max_grade_level: competency.maxGradeLevel,
      verification_status: 'verified',
    })
    .select('id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status')
    .single();

  if (error) throw error;

  return {
    id: data.id,
    subjectName: data.subject_name,
    curriculum: data.curriculum,
    minGradeLevel: data.min_grade_level,
    maxGradeLevel: data.max_grade_level,
    verificationStatus: competencyStatus(data.verification_status),
  };
}

// The reason an admin gave for not approving a subject, by subject id. The notes live in their own table, tutor_subject_reviews,
// because the subject table is readable by the public; the database lets a tutor read only the reviews of their own subjects, so no
// filter is needed here. A separate, tolerant read: the table only exists once the 19 Oct 2026 migration is applied, so a failure
// here means "no reasons yet", never an error on the Teaching tab, and no main query selects from it.
export async function fetchSubjectReviewNotes(): Promise<Record<string, string>> {
  const { data, error } = await supabase.from('tutor_subject_reviews').select('competency_id, review_note');
  if (error) {
    console.error('fetchSubjectReviewNotes failed:', error);
    return {};
  }
  const notes: Record<string, string> = {};
  for (const row of (data ?? []) as { competency_id: string; review_note: string | null }[]) {
    if (row.review_note) notes[row.competency_id] = row.review_note;
  }
  return notes;
}

// Logs a subject a tutor typed that isn't on the official `subjects` list —
// the self-expanding taxonomy idea: instead of blocking the tutor from
// teaching it, addTutorSubjectCompetency above still adds it to their
// profile immediately, and this just records it as a candidate for the
// official list (admin review, not built yet — see subject_candidates RLS,
// which already grants admins read/update via is_active_admin() for when
// that screen exists). Best-effort: SubjectCompetencyEditor.tsx doesn't let
// a failure here block the real subject add.
export async function logSubjectCandidate(tutorId: string, subjectName: string, curriculum: string): Promise<void> {
  const { error } = await supabase
    .from('subject_candidates')
    .insert({ subject_name: subjectName, curriculum, requested_by: tutorId });

  if (error) throw error;
}

// A tutor no longer deletes a subject row (recruitment standards, 9 Dec 2026): stopping an offer is tutor_stop_offering, in
// recruitmentData.ts, which keeps the history.

// Finds the student's existing enrollment for this subject/grade this
// academic year, or creates one — student_subject_enrollments has no unique
// constraint to upsert against, so this is a real find-then-insert rather
// than a single atomic call. Not exported: only ever needed as part of
// creating a session request.
async function findOrCreateStudentEnrollment(
  studentId: string,
  subjectName: string,
  gradeLevel: string
): Promise<string> {
  const academicYear = new Date().getFullYear();

  const { data: existing, error: findError } = await supabase
    .from('student_subject_enrollments')
    .select('id')
    .eq('student_id', studentId)
    .eq('subject_name', subjectName)
    .eq('grade_level', gradeLevel)
    .eq('academic_year', academicYear)
    .maybeSingle();

  if (findError) throw findError;
  if (existing) return existing.id;

  const { data: created, error: insertError } = await supabase
    .from('student_subject_enrollments')
    .insert({ student_id: studentId, subject_name: subjectName, grade_level: gradeLevel, academic_year: academicYear })
    .select('id')
    .single();

  if (insertError) throw insertError;
  return created.id;
}

// Creates a real, anonymous tutoring request — what "Send Request" on
// PricesPage.tsx does. RLS ("Learners or their guardians create session
// requests"): the requester is the signed-in user, and the learner is either
// themselves (an adult with a date of birth on file) or a learner they're
// the consenting guardian of (backlog 7k). tutor_id is deliberately left
// unset (defaults to NULL): no tutor is chosen up front — any qualifying
// tutor can browse and claim it (see fetchAvailableRequests/
// acceptAvailableRequest below). requestedStart is a real timestamp: "now"
// for instant requests, or the chosen ISO date + time combined.
export async function createSessionRequest(params: {
  studentId: string; // the learner the session is for
  requestedById: string; // the signed-in user — the learner themselves, or their guardian
  subjectName: string;
  gradeLevel: string;
  minSubTierId: string; // the Model 3 price level chosen as a floor (backlog 12a)
  institutionId?: string | null;
  scheduleType: 'now' | 'scheduled';
  scheduledDate: string; // ISO date, e.g. from BookingFormState.scheduledDate
  scheduledTime: string; // "HH:MM", South African time
  durationHours?: number;
  // The curriculum the learner follows, when their school follows several. Sent only when set, so a request still works on a
  // database without the 19 Oct 2026 migration; empty means any curriculum of the school.
  curriculumId?: string | null;
  paystackReference: string;
  // "Book again" (keep or swap, master 7aa): address the request to a tutor the learner has had a session with. The
  // database checks that (and the level, the subject and the 3-waiting limit) and refuses with a plain sentence if not.
  requestedTutorId?: string | null;
  // Sent from a tutor's own booking page (/t/CODE/book): the notices then never point the family to another tutor.
  viaTutorPage?: boolean;
  // A price a family names, rand an hour (PM line 128 F4; the database refuses it while that is switched off).
  familyPriceRand?: number | null;
}): Promise<{ id: string; requestedStart: string; chargedAmount: number }> {
  const {
    studentId,
    requestedById,
    subjectName,
    gradeLevel,
    minSubTierId,
    institutionId,
    scheduleType,
    scheduledDate,
    scheduledTime,
    durationHours = 1,
    curriculumId = null,
    paystackReference,
    requestedTutorId = null,
    viaTutorPage = false,
    familyPriceRand = null,
  } = params;

  const requestedStart = requestStartIso(scheduleType, scheduledDate, scheduledTime);

  let enrollmentId: string | null = null;
  if (subjectName.trim() && gradeLevel.trim()) {
    enrollmentId = await findOrCreateStudentEnrollment(studentId, subjectName.trim(), gradeLevel.trim());
  }

  // The database decides everything money- and status-related on insert
  // (guard_session_request_insert, backlog 7i): payment_status starts at
  // 'initiated', the price comes from the chosen level (and tier_id is derived
  // from it), and tutor/status fields are reset. Tutors only see a request
  // once server/index.ts has confirmed the card check with Paystack and the
  // database has marked it 'card_verified' (backlog 7a) — the browser can't
  // update this row. The price itself is charged when a tutor accepts.
  const { data, error } = await supabase
    .from('session_requests')
    .insert({
      student_id: studentId,
      enrollment_id: enrollmentId,
      min_sub_tier_id: minSubTierId,
      institution_id: institutionId ?? null,
      requested_by_profile_id: requestedById,
      requested_start: requestedStart,
      duration_hours: durationHours,
      paystack_reference: paystackReference,
      // Only sent when set, so an ordinary request still works on a database without the keep-or-swap migration.
      ...(requestedTutorId ? { requested_tutor_id: requestedTutorId } : {}),
      ...(viaTutorPage ? { via_tutor_page: true } : {}),
      ...(familyPriceRand ? { family_price_rand: familyPriceRand } : {}),
      // Same for the curriculum answer (session_requests.curriculum_id exists only after the 19 Oct 2026 migration).
      ...(curriculumId ? { curriculum_id: curriculumId } : {}),
    })
    .select('id, requested_start, charged_amount')
    .single();

  if (error) throw error;
  return { id: data.id, requestedStart: data.requested_start, chargedAmount: Number(data.charged_amount) };
}

// A booking from a tutor's own page that is confirmed without the tutor accepting (PM line 81 C). One database step: it either books and charges, or does
// nothing at all. The same reference sent again answers with the booking already made.
export async function confirmPageBooking(params: {
  studentId: string;
  subjectName: string;
  gradeLevel: string;
  tutorId: string;
  levelId: string;
  date: string; // "YYYY-MM-DD"
  time: string; // "HH:MM", South African time
  durationHours: number;
  reference: string;
  expectedRand: number; // the price the family saw; the database refuses any other
}): Promise<unknown> {
  const enrollmentId = await findOrCreateStudentEnrollment(params.studentId, params.subjectName.trim(), params.gradeLevel.trim());
  const { data, error } = await supabase.rpc('confirm_page_booking', {
    p_student: params.studentId,
    p_enrollment: enrollmentId,
    p_tutor: params.tutorId,
    p_level: params.levelId,
    p_start: requestStartIso('scheduled', params.date, params.time),
    p_hours: params.durationHours,
    p_reference: params.reference,
    p_expected_rand: params.expectedRand,
  });
  if (error) throw error;
  return data;
}

// A MONTHLY PLAN (PM line 91, 28 Nov 2026): one database step books every lesson or none, charged price by price from credit. The same reference answers the same
// plan again, so a retry after a lost connection can never book or charge twice. Throws the database's own error.
export async function confirmLessonPlan(params: {
  studentId: string;
  subjectName: string;
  gradeLevel: string;
  tutorId: string;
  levelId: string;
  from: string; // the first day of the plan's four weeks, "YYYY-MM-DD"
  starts: string[]; // ISO times in order
  prices: number[]; // what the family saw for each lesson; the database refuses any other
  reference: string;
  agreementVersion: string;
  choices: Record<string, string>; // where, and the contact choice (an approved tutor only)
  // A custom package the tutor accepted: its own id and the enrolment it was asked for.
  request?: { id: string; enrollmentId: string };
}): Promise<unknown> {
  const enrollmentId = params.request?.enrollmentId ?? await findOrCreateStudentEnrollment(params.studentId, params.subjectName.trim(), params.gradeLevel.trim());
  const { data, error } = await supabase.rpc('confirm_lesson_plan', {
    p_student: params.studentId,
    p_enrollment: enrollmentId,
    p_tutor: params.tutorId,
    p_level: params.levelId,
    p_from: params.from,
    p_starts: params.starts,
    p_prices: params.prices,
    p_reference: params.reference,
    p_agreement: params.agreementVersion,
    p_choices: params.choices,
    p_request: params.request?.id ?? null,
  });
  if (error) throw error;
  return data;
}

// A CUSTOM PACKAGE: the family asks the tutor. Nothing is booked, held or charged. Throws the database's own error.
export async function requestCustomPlan(params: {
  studentId: string;
  subjectName: string;
  gradeLevel: string;
  tutorId: string;
  levelId: string;
  from: string;
  starts: string[];
  price: number;
  reference: string;
  mode: string | null;
  place: string | null;
}): Promise<unknown> {
  const enrollmentId = await findOrCreateStudentEnrollment(params.studentId, params.subjectName.trim(), params.gradeLevel.trim());
  const { data, error } = await supabase.rpc('request_custom_plan', {
    p_student: params.studentId,
    p_enrollment: enrollmentId,
    p_tutor: params.tutorId,
    p_level: params.levelId,
    p_from: params.from,
    p_starts: params.starts,
    p_price: params.price,
    p_reference: params.reference,
    p_mode: params.mode,
    p_place: params.place,
  });
  if (error) throw error;
  return data;
}

// AN IN-PERSON PACKAGE WITH ITS DISTANCE (travel charging): the same request, and the tutor agrees the travel by accepting. Throws the database's own error.
export async function requestVisitPlan(params: {
  studentId: string;
  subjectName: string;
  gradeLevel: string;
  tutorId: string;
  levelId: string;
  from: string;
  starts: string[];
  price: number;
  reference: string;
  place: string;
  distanceKm: number;
}): Promise<unknown> {
  const enrollmentId = await findOrCreateStudentEnrollment(params.studentId, params.subjectName.trim(), params.gradeLevel.trim());
  const { data, error } = await supabase.rpc('request_visit_plan', {
    p_student: params.studentId,
    p_enrollment: enrollmentId,
    p_tutor: params.tutorId,
    p_level: params.levelId,
    p_from: params.from,
    p_starts: params.starts,
    p_price: params.price,
    p_reference: params.reference,
    p_place: params.place,
    p_distance_km: params.distanceKm,
  });
  if (error) throw error;
  return data;
}

interface AvailableRequestRow {
  id: string;
  student_id: string;
  requested_start: string;
  duration_hours: number;
  enrollment_id: string | null;
  charged_amount: number;
  currency_code: string;
  institution_id: string | null;
  student_subject_enrollments: { subject_name: string; grade_level: string } | null;
  tier_definitions: { id: number; public_name: string } | null;
  level: { id: string; max_allowed_rate: number; commission_rate_pct: number | null } | null;
}

// Anonymous, unclaimed pending requests a tutor can browse and claim (RLS:
// "Tutors view unclaimed pending requests" — tutor_id is null, status =
// 'pending', and the card checked ('card_verified'; 'paid' for requests paid
// up front before 7a)). Filtered client-side to requests this tutor is
// actually positioned to take (claim_session_request re-checks all of it): under
// Model 3, a request at this tutor's level or below (older requests without
// a level: same tier); same institution (null on either side is a
// wildcard); and — when the request named a subject — one this tutor
// actually teaches (case-insensitive, like the database check).
interface TutorInboxRow {
  id: string;
  requested_start: string;
  duration_hours: number;
  enrollment_id: string | null;
  charged_amount: number;
  currency_code: string;
  institution_id: string | null;
  subject_name: string | null;
  grade_level: string | null;
  tier_id: number | null;
  tier_name: string | null;
  level_id: string | null;
  level_commission_pct: number | null;
  sent_to_you: boolean;
  expires_at: string | null;
  exact_share?: number | null;
}

// Since keep-or-swap (master 7db, migration 20261014200000) a tutor reads waiting requests only through this database
// function. It returns just what a tutor needs (no learner id, no payer id, no Paystack reference, no card record), only to
// an approved tutor, and only requests that tutor could actually accept: the level, the institution and the subject are
// checked in the database, the same as at acceptance. Requests addressed to another tutor, and requests from a learner who
// parted with this tutor either way, are never returned.
// While that migration is not applied the function does not exist; then the older read of the table is used, so this screen
// works before and after the migration (the order of events is: publish this code, then apply the migration).
export async function fetchAvailableRequests(tutorId: string): Promise<AvailableSessionRequest[]> {
  const inbox = await supabase.rpc('available_requests_for_tutor');
  if (!inbox.error) {
    const rows = (inbox.data ?? []) as TutorInboxRow[];
    const own = rows.some((row) => row.sent_to_you) ? await fetchMyRequestDiscounts() : new Map<string, number>();
    const named = rows.length > 0 ? await fetchFamilyNamed(supabase) : new Map<string, number>(); // empty while family prices are switched off
    return rows.map((row) => {
      const chargedAmount = Number(row.charged_amount);
      const commissionPct = row.level_commission_pct != null ? Number(row.level_commission_pct) : null;
      const exactShare = row.exact_share != null ? Number(row.exact_share) : undefined;
      return {
        id: row.id,
        sentToYou: !!row.sent_to_you,
        expiresAt: row.expires_at ?? null,
        subjectName: row.subject_name ?? null,
        gradeLevel: row.grade_level ?? null,
        tierId: row.tier_id ?? null,
        tierName: row.tier_name ?? null,
        levelId: row.level_id ?? null,
        requestedStart: row.requested_start,
        durationHours: Number(row.duration_hours),
        enrollmentId: row.enrollment_id,
        chargedAmount,
        tutorPayout:
          exactShare !== undefined
            ? exactShare
            : commissionPct != null
              ? (Math.round(chargedAmount * 100) - Math.round(chargedAmount * commissionPct)) / 100
              : null,
        exactShare,
        commissionPct: commissionPct ?? null,
        currencyCode: row.currency_code,
        ownDiscountRand: own.get(row.id) ?? 0,
        familyPriceRand: named.get(row.id),
      };
    });
  }
  if (!isMissingDatabaseFunction(inbox.error)) throw inbox.error;
  return fetchAvailableRequestsFromTable(tutorId);
}

// Requests waiting for this tutor that carry the tutor's own discount code, so the amount shown is the amount the tutor will receive. Any doubt (an older
// database, an error): none, and the list is shown as before.
async function fetchMyRequestDiscounts(): Promise<Map<string, number>> {
  try {
    const { data, error } = await supabase.rpc('my_request_discounts');
    if (error || !Array.isArray(data)) return new Map();
    return new Map((data as { request_id: string; discount_rand: number }[]).map((d) => [d.request_id, Number(d.discount_rand) || 0]));
  } catch {
    return new Map();
  }
}

async function fetchAvailableRequestsFromTable(tutorId: string): Promise<AvailableSessionRequest[]> {
  const { data: tutorProfile, error: tutorError } = await supabase
    .from('tutor_profiles')
    .select(`
      current_tier_id,
      institution_id,
      tutor_subject_competencies ( subject_name ),
      level:sub_tier_definitions!tutor_profiles_current_sub_tier_id_fkey ( max_allowed_rate )
    `)
    .eq('id', tutorId)
    .single();

  if (tutorError) throw tutorError;

  const mySubjects = new Set(
    ((tutorProfile.tutor_subject_competencies ?? []) as { subject_name: string }[]).map((c) => c.subject_name.toLowerCase())
  );
  const myLevelRate = Number((tutorProfile.level as unknown as { max_allowed_rate: number } | null)?.max_allowed_rate ?? 0);

  const { data, error } = await supabase
    .from('session_requests')
    .select(`
      id,
      student_id,
      requested_start,
      duration_hours,
      enrollment_id,
      charged_amount,
      currency_code,
      institution_id,
      student_subject_enrollments ( subject_name, grade_level ),
      tier_definitions ( id, public_name ),
      level:sub_tier_definitions!session_requests_min_sub_tier_id_fkey ( id, max_allowed_rate, commission_rate_pct )
    `)
    .is('tutor_id', null)
    .eq('status', 'pending')
    // A pending request paid from a wallet is 'card_verified' too (send_request_wallet); it becomes 'wallet_paid' only once accepted.
    .in('payment_status', ['card_verified', 'paid'])
    .order('requested_start');

  if (error) throw error;

  const rows = (data ?? []) as unknown as AvailableRequestRow[];

  return rows
    .filter((row) => {
      const levelMatches = row.level
        ? Number(row.level.max_allowed_rate) <= myLevelRate
        : row.tier_definitions === null || row.tier_definitions.id === tutorProfile.current_tier_id;
      const institutionMatches =
        row.institution_id === null || tutorProfile.institution_id === null || row.institution_id === tutorProfile.institution_id;
      const subjectMatches =
        !row.student_subject_enrollments || mySubjects.has(row.student_subject_enrollments.subject_name.toLowerCase());
      // A tutor account can book for itself from the Learn tab; never offer that request back to
      // it (claim_session_request refuses it too, 20261005200000).
      const notMine = row.student_id !== tutorId;
      return levelMatches && institutionMatches && subjectMatches && notMine;
    })
    .map((row) => {
      const chargedAmount = Number(row.charged_amount);
      const commissionPct = row.level?.commission_rate_pct != null ? Number(row.level.commission_rate_pct) : null;
      return {
        id: row.id,
        sentToYou: false,
        expiresAt: null,
        subjectName: row.student_subject_enrollments?.subject_name ?? null,
        gradeLevel: row.student_subject_enrollments?.grade_level ?? null,
        tierId: row.tier_definitions?.id ?? null,
        tierName: row.tier_definitions?.public_name ?? null,
        levelId: row.level?.id ?? null,
        requestedStart: row.requested_start,
        durationHours: Number(row.duration_hours),
        enrollmentId: row.enrollment_id,
        chargedAmount,
        // What the tutor would earn: the price less Tutorlage's commission for
        // the level, as claim_session_request computes it. Paystack's fee comes
        // out of Tutorlage's commission (paystack_fee_bearer = 'account', CEO
        // 2026-09-30), so this is what reaches the tutor's bank account.
        tutorPayout:
          commissionPct != null
            ? (Math.round(chargedAmount * 100) - Math.round(chargedAmount * commissionPct)) / 100
            : null,
        commissionPct: commissionPct ?? null,
        currencyCode: row.currency_code,
      };
    });
}

// Accepting a request goes through server/index.ts (acceptRequest in
// payments.ts), not the database directly: the learner's card is charged at
// that moment, and the charge needs Paystack's secret key (backlog 7a).

// The tutor's payout account, if they've added one (RLS: "Tutors view own
// payout account"). Only the bank, the last 4 digits and the validation
// result are stored — never the full account number or the ID number.
export async function fetchMyPayoutAccount(tutorId: string): Promise<PayoutAccount | null> {
  const { data, error } = await supabase
    .from('tutor_payout_accounts')
    .select('bank_name, account_holder_name, account_number_last4, validation_status, paystack_subaccount_code')
    .eq('tutor_id', tutorId)
    .maybeSingle();
  if (error) throw error;
  if (!data) return null;
  return {
    bankName: data.bank_name,
    accountHolderName: data.account_holder_name,
    last4: data.account_number_last4,
    validationStatus: data.validation_status,
    canReceivePayments: !!data.paystack_subaccount_code,
  };
}

interface StudentSessionRow {
  id: string;
  scheduled_start: string;
  duration_hours: number;
  status: string | null;
  tutor_profiles: { profiles: { full_name: string } | null } | null;
  student_subject_enrollments: { subject_name: string } | null;
}

// Upcoming sessions for the given learners — the signed-in student's own
// (RLS: "Students view own sessions"), or a guardian's learners' ("Parents
// view linked student sessions") — the student-side mirror of
// fetchUpcomingTutorSessions. sessions.tutor_id references tutor_profiles,
// not profiles directly, so getting the tutor's name is a two-hop embed.
export async function fetchUpcomingStudentSessions(studentIds: string[]): Promise<StudentSession[]> {
  if (studentIds.length === 0) return [];
  const { data, error } = await supabase
    .from('sessions')
    .select(`
      id,
      scheduled_start,
      duration_hours,
      status,
      tutor_profiles!sessions_tutor_id_fkey ( profiles!tutor_profiles_id_fkey ( full_name ) ),
      student_subject_enrollments ( subject_name )
    `)
    .in('student_id', studentIds)
    .eq('status', 'scheduled')
    .gte('scheduled_start', upcomingLookbackIso())
    .order('scheduled_start');

  if (error) throw error;

  // Upcoming = booked and not over yet: a session that has just started (an "as soon as possible" one is booked at the time
  // it was requested) still counts, and a cancelled one never does (lib/sessionTiming.ts).
  return ((data ?? []) as unknown as StudentSessionRow[])
    .map((row) => ({
      id: row.id,
      tutorName: row.tutor_profiles?.profiles?.full_name ?? 'Tutor',
      subjectName: row.student_subject_enrollments?.subject_name ?? null,
      scheduledStart: row.scheduled_start,
      durationHours: Number(row.duration_hours),
      status: row.status,
    }))
    .filter((s) => isUpcomingSession(s));
}

// --- Session lifecycle (backlog 7m and item 10) -------------------------------

// The tutor's sessions that still need something from them: an upcoming one
// (add or change the meeting link) or one that has ended in the last two weeks
// but isn't marked complete yet. RLS: "Tutors view own sessions". For a
// session a parent or guardian booked, their name and phone come from
// my_session_guardian_contacts() — the tutor can't read parent profiles
// directly, and legal spec §5 requires the parent to be reachable.
export async function fetchTutorManagedSessions(tutorId: string): Promise<TutorManagedSession[]> {
  const twoWeeksAgo = new Date(Date.now() - 14 * 24 * 3600_000).toISOString();
  const contactsRequest = supabase.rpc('my_session_guardian_contacts');
  const { data, error } = await supabase
    .from('sessions')
    .select(`
      id,
      scheduled_start,
      duration_hours,
      status,
      meeting_url,
      ended_early_at,
      profiles!sessions_student_id_fkey ( full_name ),
      student_subject_enrollments ( subject_name )
    `)
    .eq('tutor_id', tutorId)
    .eq('status', 'scheduled')
    .gte('scheduled_start', twoWeeksAgo)
    .order('scheduled_start');

  if (error) throw error;
  // A failure here shouldn't hide the tutor's sessions, so it's logged, not thrown.
  const { data: contacts, error: contactsError } = await contactsRequest;
  if (contactsError) console.error('my_session_guardian_contacts failed:', contactsError);
  const contactBySession = new Map(
    ((contacts ?? []) as { session_id: string; guardian_name: string; guardian_phone: string | null }[])
      .map((c) => [c.session_id, c]),
  );

  return ((data ?? []) as unknown as (TutorSessionRow & { meeting_url: string | null; ended_early_at?: string | null })[]).map((row) => {
    const contact = contactBySession.get(row.id);
    return {
      id: row.id,
      studentName: row.profiles?.full_name ?? 'Student',
      subjectName: row.student_subject_enrollments?.subject_name ?? null,
      scheduledStart: row.scheduled_start,
      durationHours: Number(row.duration_hours),
      status: row.status,
      meetingUrl: row.meeting_url,
      endedEarlyAt: row.ended_early_at ?? null,
      guardianName: contact?.guardian_name,
      guardianPhone: contact?.guardian_phone ?? undefined,
    };
  });
}

// Only the session's own tutor can set it (set_session_meeting_link checks),
// and only an https:// link; the learner is notified.
export async function setSessionMeetingLink(sessionId: string, url: string): Promise<void> {
  const { error } = await supabase.rpc('set_session_meeting_link', { p_session_id: sessionId, p_url: url.trim() });
  if (error) throw error;
}

// Marks a session complete once its scheduled time has ended. This is what
// makes tier progression run: the database recalculates the tutor's stats and
// level straight after (trigger_session_completed → fn_recalculate_tutor_tier).
// The learner (or whoever booked) answers "Yes, all fine" to the early-end check-in (acknowledge_early_end).
export async function acknowledgeEarlyEnd(sessionId: string): Promise<void> {
  const { error } = await supabase.rpc('acknowledge_early_end', { p_session_id: sessionId });
  if (error) throw error;
}

export async function completeSession(sessionId: string): Promise<void> {
  const { error } = await supabase.rpc('complete_session', { p_session_id: sessionId });
  if (error) throw error;
}

interface StudentSessionDetailRow {
  id: string;
  student_id: string;
  tutor_id: string;
  scheduled_start: string;
  duration_hours: number;
  status: string | null;
  meeting_url: string | null;
  ended_early_at?: string | null;
  early_end_ack_at?: string | null;
  tutor_profiles: { profiles: { full_name: string } | null } | null;
  student_subject_enrollments: { subject_name: string } | null;
}

// Upcoming sessions plus those completed in the last 30 days, for the given
// learners. With `history` (the "Sessions & history" page, 16 Oct 2026) there is no 30-day limit
// and cancelled sessions are included too.
async function fetchSessionDetailRows(studentIds: string[], history = false): Promise<StudentSessionDetailRow[]> {
  if (studentIds.length === 0) return [];
  const thirtyDaysAgo = new Date(Date.now() - 30 * 24 * 3600_000).toISOString();
  let query = supabase
    .from('sessions')
    .select(`
      id,
      student_id,
      tutor_id,
      scheduled_start,
      duration_hours,
      status,
      meeting_url,
      ended_early_at,
      early_end_ack_at,
      tutor_profiles!sessions_tutor_id_fkey ( profiles!tutor_profiles_id_fkey ( full_name ) ),
      student_subject_enrollments ( subject_name )
    `)
    .in('student_id', studentIds)
    // The database's session_status labels are scheduled, completed, cancelled_by_tutor and cancelled_by_student (there is no "cancelled").
    .in('status', history ? ['scheduled', 'completed', 'cancelled_by_tutor', 'cancelled_by_student'] : ['scheduled', 'completed']);
  if (!history) query = query.gte('scheduled_start', thirtyDaysAgo);
  const { data, error } = await query.order('scheduled_start', { ascending: false });

  if (error) throw error;
  return (data ?? []) as unknown as StudentSessionDetailRow[];
}

function toSessionDetail(row: StudentSessionDetailRow, hasReview: boolean): StudentSessionDetail {
  return {
    id: row.id,
    tutorId: row.tutor_id,
    learnerId: row.student_id,
    tutorName: row.tutor_profiles?.profiles?.full_name ?? 'Tutor',
    subjectName: row.student_subject_enrollments?.subject_name ?? null,
    scheduledStart: row.scheduled_start,
    durationHours: Number(row.duration_hours),
    status: row.status,
    meetingUrl: row.meeting_url,
    endedEarlyAt: row.ended_early_at ?? null,
    earlyEndAckAt: row.early_end_ack_at ?? null,
    hasReview,
  };
}

// The learner's own sessions, each flagged with whether they've reviewed it.
export async function fetchStudentSessionDetails(studentId: string, history = false): Promise<StudentSessionDetail[]> {
  const rows = await fetchSessionDetailRows([studentId], history);
  const { data: reviews, error: reviewError } = await supabase
    .from('reviews')
    .select('session_id')
    .eq('student_id', studentId);
  if (reviewError) throw reviewError;
  const reviewed = new Set((reviews ?? []).map((r) => r.session_id));

  return rows.map((row) => toSessionDetail(row, reviewed.has(row.id)));
}

// A parent's or guardian's view of their learners' sessions (backlog 7k).
// RLS: "Parents view linked student sessions". Rating stays with the learner,
// who took the session, so reviews aren't looked up here.
export async function fetchLearnerSessionDetails(
  learners: { id: string; name: string }[],
  history = false,
): Promise<StudentSessionDetail[]> {
  const nameById = new Map(learners.map((l) => [l.id, l.name]));
  const rows = await fetchSessionDetailRows(learners.map((l) => l.id), history);
  return rows.map((row) => ({ ...toSessionDetail(row, false), learnerName: nameById.get(row.student_id) }));
}

// Requests the signed-in person sent that nobody has accepted yet, for the "Sessions & history" page. RLS: "Students
// view own session requests" (the learner, or whoever sent it). Only a request whose card check has passed is shown (an
// unfinished one, still at the card step, is not "waiting for a tutor"), and only while its end time (30 minutes after
// its start) is ahead, so one the five-minute expiry job has not yet marked expired does not linger on the page.
export async function fetchMyWaitingRequests(
  requestedById: string,
  learnerNames: Map<string, string> = new Map(),
): Promise<WaitingRequest[]> {
  const endCutoff = new Date(Date.now() - 30 * 60_000).toISOString();
  const { data, error } = await supabase
    .from('session_requests')
    .select(`
      id,
      student_id,
      requested_start,
      duration_hours,
      charged_amount,
      currency_code,
      student_subject_enrollments ( subject_name )
    `)
    .eq('requested_by_profile_id', requestedById)
    .eq('status', 'pending')
    // Waiting for a tutor: a card-verified, free or wallet request is 'card_verified' (free and wallet ones carry their own flag; the screen
    // asks which, through useFreeIds / useWalletIds). 'wallet_paid' and 'wallet_refunded' only come after acceptance, so are never waiting.
    .eq('payment_status', 'card_verified')
    .is('tutor_id', null)
    .gt('requested_start', endCutoff)
    .order('requested_start', { ascending: true });
  if (error) throw error;
  type Row = {
    id: string;
    student_id: string;
    requested_start: string;
    duration_hours: number;
    charged_amount: number;
    currency_code: string;
    student_subject_enrollments: { subject_name: string } | null;
  };
  return ((data ?? []) as unknown as Row[]).map((row) => ({
    id: row.id,
    learnerId: row.student_id,
    learnerName: learnerNames.get(row.student_id),
    subjectName: row.student_subject_enrollments?.subject_name ?? null,
    requestedStart: row.requested_start,
    durationHours: Number(row.duration_hours),
    amount: Number(row.charged_amount),
    currencyCode: String(row.currency_code).trim(),
  }));
}

// Cancels an upcoming session. The database decides who may, when, and what comes back (cancel_session): the learner, whoever booked, the learner's
// guardian, or the tutor, any time before the session starts. A family cancelling on the day of the lesson gets no refund (CEO, 28 Nov 2026), and the
// database does that only when noRefundOk says the family was told and confirmed; otherwise it refuses and cancels nothing (see lib/cancelRule.ts).
// The extra argument is sent only when true, so the call also works against a database that does not know it yet.
export async function cancelSession(sessionId: string, reason?: string, noRefundOk = false): Promise<void> {
  const { error } = await supabase.rpc('cancel_session', { p_session_id: sessionId, p_reason: reason ?? null, ...(noRefundOk ? { p_no_refund_ok: true } : {}) });
  if (error) throw error;
}

// What cancelling this booked session would return to the family right now (my_cancel_terms). null = not known: the screen keeps its ordinary words.
export async function fetchCancelTerms(sessionId: string): Promise<CancelTerms | null> {
  try {
    const { data, error } = await supabase.rpc('my_cancel_terms', { p_sessions: [sessionId] });
    return error ? null : parseCancelTerms(data, sessionId);
  } catch {
    return null;
  }
}

// Cancels a request that is still waiting for a tutor (4 Nov 2026). The database function cancel_waiting_request checks who may (the person
// who made it, the learner, the learner's guardian) and that no tutor has taken it; a price held in a wallet goes straight back.
export async function cancelWaitingRequest(requestId: string): Promise<void> {
  const { error } = await supabase.rpc('cancel_waiting_request', { p_request_id: requestId });
  if (error) throw error;
}

// One review per completed session, by that session's learner — the database
// enforces both ("Students review their own completed sessions" + a unique
// index). Submitting it updates the tutor's rating and level straight away.
export async function submitReview(params: {
  sessionId: string;
  tutorId: string;
  studentId: string;
  rating: number;
  comment: string;
}): Promise<void> {
  const { error } = await supabase.from('reviews').insert({
    session_id: params.sessionId,
    tutor_id: params.tutorId,
    student_id: params.studentId,
    rating: params.rating,
    comment: params.comment.trim() || null,
  });
  if (error) throw error;
}

// Reports a problem with a session (backlog 7u). The database checks the
// caller is the session's learner, the person who booked it, or its tutor,
// and within 14 days of the session; an open report stops the session from
// completing automatically until an admin has looked at it.
export async function reportSessionProblem(sessionId: string, reason: ProblemReason, description: string): Promise<void> {
  const { error } = await supabase.rpc('report_session_problem', {
    p_session_id: sessionId,
    p_reason: reason,
    p_description: description.trim(),
  });
  if (error) throw error;
}

// The signed-in user's latest notifications (RLS: "Users view own notifications").
export async function fetchMyNotifications(profileId: string): Promise<AppNotification[]> {
  const { data, error } = await supabase
    .from('notifications')
    .select('id, type, title, body, created_at, read_at')
    .eq('profile_id', profileId)
    .order('created_at', { ascending: false })
    .limit(30);
  if (error) throw error;
  return (data ?? []).map((n) => ({
    id: n.id,
    type: n.type,
    title: n.title,
    body: n.body,
    createdAt: n.created_at,
    readAt: n.read_at,
  }));
}

export async function markNotificationsRead(ids: string[]): Promise<void> {
  if (ids.length === 0) return;
  const { error } = await supabase
    .from('notifications')
    .update({ read_at: new Date().toISOString() })
    .in('id', ids)
    .is('read_at', null);
  if (error) throw error;
}

// ---- "Tell me when a tutor is available" (master 7cz; needs migration 20261014090000 and FEATURES.tutorWaitlist) ----
// The only writes are the two database functions; the table can only be read (own rows). The person is told through
// the notification bell, so nothing here stores a phone number or an address.
export async function joinTutorWaitlist(params: {
  studentId: string; // the learner the lessons are for (the signed-in learner, or a learner they look after)
  subject: string;
  gradeLevel: string | null;
  institutionId: string | null;
}): Promise<string> {
  const { data, error } = await supabase.rpc('join_tutor_waitlist', {
    p_student: params.studentId,
    p_subject: params.subject,
    p_grade: params.gradeLevel,
    p_institution: params.institutionId,
  });
  if (error) throw error;
  return data as string;
}

export async function leaveTutorWaitlist(entryId: string): Promise<void> {
  const { error } = await supabase.rpc('leave_tutor_waitlist', { p_id: entryId });
  if (error) throw error;
}

// The signed-in user's own open entries (RLS: "Read own waiting-list entries").
export async function fetchMyOpenWaitlistEntries(): Promise<WaitlistEntry[]> {
  const { data, error } = await supabase
    .from('tutor_waitlist')
    .select('id, student_id, subject, grade_level, institution_id, created_at')
    .is('notified_at', null)
    .order('created_at', { ascending: false });
  if (error) throw error;
  return (data ?? []).map((row: any) => ({
    id: row.id,
    studentId: row.student_id,
    subject: row.subject,
    gradeLevel: row.grade_level,
    institutionId: row.institution_id,
    createdAt: row.created_at,
  }));
}

// ---- Keep or swap (master 7aa, 7da, 7db; needs migration 20261014200000 and FEATURES.keepOrSwap) ----------------------------------
// The tutors a learner has had a session with, what they chose about each, and any request waiting for or ended by that
// tutor. Only the learner (an adult) or the person who looks after them gets rows; anyone else gets none. Before the migration
// is applied the function does not exist: the list is simply empty.
export async function fetchMyTutors(learnerId: string): Promise<MyTutor[]> {
  const { data, error } = await supabase.rpc('my_tutors', { p_learner: learnerId });
  if (error) {
    if (isMissingDatabaseFunction(error)) return [];
    throw error;
  }
  return ((data ?? []) as any[]).map(mapMyTutorRow);
}

// "Keep" or "try someone else" about a tutor the learner has had a session with. The tutor is never told.
export async function setTutorChoice(learnerId: string, tutorId: string, choice: 'keep' | 'avoid'): Promise<void> {
  const { error } = await supabase.rpc('set_tutor_choice', { p_learner: learnerId, p_tutor: tutorId, p_choice: choice });
  if (error) throw error;
}

export async function clearTutorChoice(learnerId: string, tutorId: string): Promise<void> {
  const { error } = await supabase.rpc('clear_tutor_choice', { p_learner: learnerId, p_tutor: tutorId });
  if (error) throw error;
}

// What this learner chose about this tutor, if anything (RLS: the learner, or the person who looks after them; a tutor can
// never read it). null when nothing was chosen, and also before the migration is applied (the table does not exist yet).
export async function fetchTutorChoice(learnerId: string, tutorId: string): Promise<'keep' | 'avoid' | null> {
  const { data, error } = await supabase
    .from('learner_tutor_choices')
    .select('choice')
    .eq('learner_id', learnerId)
    .eq('tutor_id', tutorId)
    .maybeSingle();
  if (error) {
    const code = (error as { code?: string }).code;
    if (code === '42P01' || code === 'PGRST205') return null;
    throw error;
  }
  return data?.choice === 'keep' || data?.choice === 'avoid' ? data.choice : null;
}

// One tap: a request addressed to a tutor goes to any available tutor instead. Still waiting: it becomes an ordinary
// request. Expired or declined: sent again once as a new ordinary request with the card already checked (no second R1
// check), while its session time is still ahead. Returns the request that is now waiting.
export async function resendRequestToAnyone(requestId: string): Promise<string> {
  const { data, error } = await supabase.rpc('resend_request_to_anyone', { p_request_id: requestId });
  if (error) throw error;
  return data as string;
}

// A tutor says they cannot take a request addressed to them. The learner is told, and nothing is charged.
export async function declineSessionRequest(requestId: string): Promise<void> {
  const { error } = await supabase.rpc('decline_session_request', { p_request_id: requestId });
  if (error) throw error;
}

// A tutor ends a pairing privately; the learner is told in neutral words. Undone with resumeTutorPairing.
export async function endTutorPairing(learnerId: string): Promise<void> {
  const { error } = await supabase.rpc('end_tutor_pairing', { p_learner: learnerId });
  if (error) throw error;
}

export async function resumeTutorPairing(learnerId: string): Promise<void> {
  const { error } = await supabase.rpc('resume_tutor_pairing', { p_learner: learnerId });
  if (error) throw error;
}

// The learners this tutor has ended a pairing with (RLS: a tutor reads only their own).
export async function fetchMyEndedPairings(): Promise<string[]> {
  const { data, error } = await supabase.from('tutor_ended_pairings').select('learner_id');
  if (error) {
    if (isMissingDatabaseFunction(error) || (error as { code?: string }).code === '42P01' || (error as { code?: string }).code === 'PGRST205') return [];
    throw error;
  }
  return (data ?? []).map((r: { learner_id: string }) => r.learner_id);
}

export interface TaughtLearner {
  learnerId: string;
  name: string;
  lastSessionAt: string;
  lastSubject: string | null;
}

// The learners a tutor has finished a session with in the last 90 days (RLS: a tutor reads their own sessions), one row each,
// newest first. Used only to let the tutor say they cannot carry on with a learner.
export async function fetchLearnersITaught(tutorId: string): Promise<TaughtLearner[]> {
  const since = new Date(Date.now() - 90 * 24 * 3600_000).toISOString();
  const { data, error } = await supabase
    .from('sessions')
    .select(`
      student_id,
      scheduled_start,
      profiles!sessions_student_id_fkey ( full_name ),
      student_subject_enrollments ( subject_name )
    `)
    .eq('tutor_id', tutorId)
    .eq('status', 'completed')
    .gte('scheduled_start', since)
    .order('scheduled_start', { ascending: false });
  if (error) throw error;
  const seen = new Map<string, TaughtLearner>();
  for (const row of (data ?? []) as any[]) {
    if (seen.has(row.student_id)) continue;
    seen.set(row.student_id, {
      learnerId: row.student_id,
      name: row.profiles?.full_name ?? 'Learner',
      lastSessionAt: row.scheduled_start,
      lastSubject: row.student_subject_enrollments?.subject_name ?? null,
    });
  }
  return [...seen.values()];
}

// The price levels with their prices and the minimums a tutor must have reached to be at each (the ladder is public: the
// same table fn_recalculate_tutor_tier reads). Shown on the request page (CEO, 17 Oct 2026), all 16 except the levels of a tier
// kept off until a real tutor reaches it (visibleLadder, 20 Oct and 9 Dec 2026). Read once and kept.
let ladderCache: LadderRow[] | null = null;
export async function fetchPriceLadder(): Promise<LadderRow[]> {
  if (ladderCache) return ladderCache;
  const { data, error } = await supabase
    .from('sub_tier_definitions')
    .select(
      'id, tier_id, max_allowed_rate, min_hours, min_rating, min_repeat_rate_pct, min_written_reviews, min_distinct_students_uplift, required_grade_uplift_pct, tier_definitions ( public_name, positioning_quote, currency_code )',
    )
    .order('max_allowed_rate');
  if (error) throw error;
  // How many REAL tutors are in each tier (tutors_in_tiers: verified, not declined, and not a test, Demo, review or admin account; a number per
  // tier and nothing about a person). Used for the tiers that stay off the ladder until somebody is in them (TIERS_HIDDEN_UNTIL_REACHED;
  // CEO, 20 Oct and 9 Dec 2026). A call that fails (or a database that does not have the function yet) counts as none, so the tiers stay hidden.
  const tutorsInTier = new Map<number, number>();
  try {
    const { data: counts, error: countError } = await supabase.rpc('tutors_in_tiers');
    if (!countError) {
      for (const c of (counts ?? []) as { tier_id: number; tutors: number }[]) tutorsInTier.set(Number(c.tier_id), Number(c.tutors));
    }
  } catch {
    // none counted: the tiers stay hidden
  }
  // What can start a tutor at each level (the admin app sets it). A failed read just means no credential lines are shown.
  const credentialsByLevel = new Map<string, string[]>();
  try {
    const { data: defs } = await supabase
      .from('credential_definitions')
      .select('label, entry_sub_tier_id')
      .not('entry_sub_tier_id', 'is', null)
      .order('label');
    for (const def of (defs ?? []) as { label: string; entry_sub_tier_id: string }[]) {
      credentialsByLevel.set(def.entry_sub_tier_id, [...(credentialsByLevel.get(def.entry_sub_tier_id) ?? []), def.label]);
    }
  } catch {
    // no credential lines
  }
  const allRows = (data ?? []).map((row) => {
    const tier = (row as any).tier_definitions as { public_name: string; positioning_quote: string | null; currency_code: string } | null;
    return {
      id: row.id as string,
      tierId: row.tier_id as number,
      tierName: tier?.public_name ?? '',
      tierQuote: tier?.positioning_quote ?? '',
      price: Number(row.max_allowed_rate),
      currencyCode: (tier?.currency_code ?? 'ZAR').trim(),
      minHours: row.min_hours ?? 0,
      minRating: Number(row.min_rating ?? 0),
      minRepeatRatePct: Number(row.min_repeat_rate_pct ?? 0),
      minReviews: row.min_written_reviews ?? 0,
      minUpliftStudents: row.min_distinct_students_uplift ?? 0,
      requiredUpliftPct: Number(row.required_grade_uplift_pct ?? 0),
      credentials: credentialsByLevel.get(row.id as string) ?? [],
    } satisfies LadderRow;
  });
  const rows = visibleLadder(allRows, tutorsInTier);
  if (rows.length > 0) ladderCache = rows;
  return rows;
}

// The price level a learner paid last time, in the shape the request page uses ("book again at the same price", master 7aa:
// the same price rules; repeat pricing stays on hold). The ladder is public. null if it cannot be read: the learner then
// picks a level in the usual way.
export async function fetchPriceLevelById(levelId: string): Promise<PriceLevel | null> {
  const { data, error } = await supabase
    .from('sub_tier_definitions')
    .select('id, tier_id, max_allowed_rate, tier_definitions ( public_name, currency_code )')
    .eq('id', levelId)
    .maybeSingle();
  if (error || !data) return null;
  const tier = (data as any).tier_definitions as { public_name: string; currency_code: string } | null;
  return {
    id: data.id,
    tierId: data.tier_id,
    tierName: tier?.public_name ?? '',
    price: Number(data.max_allowed_rate),
    currencyCode: (tier?.currency_code ?? 'ZAR').trim(),
    tutors: 0,
  };
}
