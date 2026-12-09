import { sourceSignupMetadata } from '../lib/visitCounter';
import React, { useEffect, useState } from 'react';
import { useLocation, useNavigate, useParams, Link } from 'react-router-dom';
import { ArrowLeft, ArrowRight, CalendarDays, Check, Loader2, GraduationCap, BookOpen, AlertCircle, LockKeyhole, Mail, MailCheck, Phone, Users } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import { useAuth } from '../lib/AuthContext';
import { GoogleSignInButton } from '../components/GoogleSignInButton';
import { PasswordInput } from '../components/PasswordInput';
import { fetchCurrentPolicyVersions, PolicyVersions } from '../lib/queries';
import { ADULT_AGE, COPY, ROLE_LABELS, ageFromIsoDate, isPlausibleDateOfBirth, parseSignupRole } from '../lib/accountRules';
import { FEATURES } from '../lib/features';
import { signupConfirmationRedirect } from '../lib/authRedirects';
import { MIN_PASSWORD_LENGTH, describeSignUpFault, noteSendStarted, signupResendKey, validateNewPassword } from '../lib/authHelpers';
import { logClientError } from '../lib/errorLog';
import { ResendConfirmation } from '../lib/ResendConfirmation';
import { forgetPromoCode, promoCheckMessage, promoSignupMetadata, recallPromoCode } from '../lib/promoCode';
import { usePromoCodeCheck } from '../lib/promoHooks';
import { PREFILL_EMAIL_HINT, PREFILL_NOTICE, fetchSignupPrefill, signupTokenFromSearch, type PrefillClient } from '../lib/signupPrefill';
import { checkSignupLink, type LinkDetails } from '../lib/signupByLink';
import { apiUrl } from '../lib/api';
import { LinkSignupForm } from '../components/LinkSignupForm';
import { useShownError } from '../lib/useShownError';
import { TutorSignupLayout } from '../components/TutorSignupLayout';

const inputClass = 'w-full bg-slate-100 text-[#0F172A] placeholder-slate-400 text-sm font-semibold px-4 py-3.5 rounded-xl border border-transparent focus:outline-none focus:border-[#15803D] focus:bg-white focus:ring-2 focus:ring-[#15803D]/20 transition-all';
const labelClass = 'block text-xs font-bold text-slate-500 mb-1.5';

const BUTTON_LABELS = { student: 'Student', tutor: 'Tutor', parent: 'Parent' } as const;

export default function CreateAccount() {
  const { role: rawRole } = useParams<{ role: string }>();
  const role = parseSignupRole(rawRole);
  const roleLabel = ROLE_LABELS[role];
  const navigate = useNavigate();
  const { session, loading: authLoading } = useAuth();

  const [firstName, setFirstName] = useState('');
  const [surname, setSurname] = useState('');
  const [email, setEmail] = useState('');
  const [phoneNumber, setPhoneNumber] = useState('');
  const [dateOfBirth, setDateOfBirth] = useState('');
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [accepted, setAccepted] = useState(false);
  // PROMO CODES (CEO, 5 Nov 2026): optional, for the people who pay (parents and learners). Pre-filled from a link tutorlage.com/?code=XYZ (remembered by
  // src/main.tsx before any redirect). A wrong code never blocks the sign-up: it is told in one line and sent along anyway, so an admin can see it.
  const [promoCode, setPromoCode] = useState(() => (role === 'tutor' ? '' : recallPromoCode() ?? ''));
  const promoCheck = usePromoCodeCheck(role === 'tutor' ? '' : promoCode);
  const promoMessage = promoCheckMessage(promoCheck);
  const [versions, setVersions] = useState<PolicyVersions | null>(null);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [error, setError, errorRef] = useShownError();
  const [needsEmailConfirmation, setNeedsEmailConfirmation] = useState(false);

  useEffect(() => {
    if (!authLoading && session) navigate('/', { replace: true });
  }, [authLoading, session, navigate]);

  // THE WAITING LIST IS THE FIRST STAGE OF SIGN-UP (17 Nov 2026): a person on the founding tutors list opens tutorlage.com/signup/tutor?k=<token> from the second message and the
  // boxes fill in from what they gave the list; they type only their password. Tutor sign-up only. Any doubt (no token, a bad or used token, no answer) leaves the empty form
  // exactly as it has always been, with no message. A box the person has already typed in is never overwritten. Nothing is ticked for them. See src/lib/signupPrefill.ts.
  const { search } = useLocation();
  const prefillToken = role === 'tutor' ? signupTokenFromSearch(search) : null;
  const [prefilled, setPrefilled] = useState(false);
  const [prefilledEmail, setPrefilledEmail] = useState('');
  useEffect(() => {
    if (!prefillToken) return undefined;
    let cancelled = false;
    void fetchSignupPrefill(supabase as unknown as PrefillClient, prefillToken).then((p) => {
      if (cancelled || !p) return;
      setFirstName((v) => v || p.firstName);
      setSurname((v) => v || p.surname);
      setEmail((v) => v || p.email);
      setPhoneNumber((v) => v || p.phone);
      setDateOfBirth((v) => v || p.dateOfBirth);
      setPrefilledEmail(p.email);
      setPrefilled(true);
    });
    return () => {
      cancelled = true;
    };
  }, [prefillToken]);

  // ONE-STEP SIGN-UP FROM THE PERSONAL LINK (job T, 18 Nov 2026; src/lib/signupByLink.ts): the Worker is asked whether this link can make the account already confirmed. While the database switch
  // signup_link_confirms is off (its default) it always says no, and nothing below changes: the form above is the form. If it says yes, the person sees their details, "Is this the right
  // email?", a password and the Terms (src/components/LinkSignupForm.tsx). "No, change my details", or any doubt, goes back to this form.
  const [oneStep, setOneStep] = useState<LinkDetails | null>(null);
  const [useFullForm, setUseFullForm] = useState(false);
  const [switchNote, setSwitchNote] = useState<string | null>(null);
  useEffect(() => {
    if (!prefillToken) return undefined;
    let cancelled = false;
    void checkSignupLink(prefillToken, apiUrl).then((d) => {
      if (!cancelled && d) setOneStep(d);
    });
    return () => {
      cancelled = true;
    };
  }, [prefillToken]);

  // The versions the checkbox accepts are recorded with the account (ECTA).
  useEffect(() => {
    fetchCurrentPolicyVersions()
      .then(setVersions)
      .catch((e) => console.error('fetchCurrentPolicyVersions failed:', e));
  }, []);

  const age = isPlausibleDateOfBirth(dateOfBirth) ? ageFromIsoDate(dateOfBirth) : null;
  // Legal spec §3: a learner under 18 can't finish on their own.
  const isUnder18Learner = role === 'student' && age !== null && age < ADULT_AGE;

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);

    if (age === null) {
      setError('Enter your real date of birth.');
      return;
    }
    if (isUnder18Learner) return;
    if (age < ADULT_AGE && role === 'tutor') {
      setError(COPY.tutorUnder18);
      return;
    }
    if (age < ADULT_AGE && role === 'parent') {
      setError(COPY.parentUnder18);
      return;
    }
    // Same rule as the "set a new password" page (src/lib/authHelpers.ts): the two boxes match, then the length.
    const passwordProblem = validateNewPassword(password, confirmPassword);
    if (passwordProblem) {
      setError(passwordProblem);
      return;
    }
    if (!accepted) {
      setError('Please accept the Terms of Service and the Privacy Policy to create an account.');
      return;
    }

    setIsSubmitting(true);

    // The on_auth_user_created DB trigger reads this metadata and creates
    // the matching profiles + tutor/student/parent rows, and records the
    // Terms/Privacy acceptance, automatically — no separate insert needed on
    // our end. If the versions couldn't be loaded, acceptance is simply asked
    // for again on first sign-in (AccountGate).
    const { data, error: signUpError } = await supabase.auth.signUp({
      email,
      password,
      options: {
        // Where the confirmation email's link returns to: this same site (local or GitHub Pages), whose
        // login page signs the person straight in. Supabase uses its Site URL instead if this address
        // isn't on its allow list. "Send the link again" uses the same function (ResendConfirmation).
        emailRedirectTo: signupConfirmationRedirect(),
        data: {
          first_name: firstName,
          surname,
          phone_number: phoneNumber,
          role,
          date_of_birth: dateOfBirth,
          ...sourceSignupMetadata(),
          // The database attaches a valid code to the new account (or keeps what was typed for an admin). It travels in the sign-up metadata, so
          // it survives the e-mail confirmation step.
          ...(role !== 'tutor' ? promoSignupMetadata(promoCode) : {}),
          ...(versions && {
            accepted_terms_version: versions.termsVersion,
            accepted_privacy_version: versions.privacyVersion,
          }),
        },
      },
    });

    setIsSubmitting(false);

    if (signUpError) {
      // The database refuses sign-ups that break the age rules; Supabase
      // reports that as a generic database error, so name the likely reason.
      // A fault on OUR side (the confirmation email could not be sent, the hourly email cap, a server error) gets a plain sentence and is also
      // written to the error log, so the admin app's alerts tell the CEO (burst-readiness, 4 Nov 2026).
      const fault = describeSignUpFault(signUpError);
      if (fault?.log) logClientError(signUpError, 'logged');
      setError(
        /database error/i.test(signUpError.message)
          ? (role === 'tutor'
            // Founding tutors list (switch off until the CEO says on): while it is on, a tutor account is refused for someone whose place has not opened, and Supabase
            // reports that as the same generic database error, so name both likely reasons.
            ? 'We could not create this tutor account. Tutoring places open in groups: if you have not joined the founding tutors list yet, join it first (tutorlage.com/teach). Otherwise check your date of birth, because tutors must be 18 or older.'
            : 'We could not create this account. Check your date of birth — tutors and parents must be 18 or older.')
          : fault?.text ?? signUpError.message,
      );
      return;
    }

    // The account has the code now (or the typed text): the link's remembered code has done its job.
    forgetPromoCode();

    if (data.session) {
      navigate('/', { replace: true });
    } else {
      // Email confirmation is required before a session is issued. The sign-up has just made Supabase send the first
      // email, and it refuses another to this address for a minute, so the "send again" button starts that minute
      // already counted down (master 7cl). It also keeps the page from being used to test who has an account.
      noteSendStarted(signupResendKey(email), Date.now());
      setNeedsEmailConfirmation(true);
    }
  };

  const RoleIcon = role === 'tutor' ? GraduationCap : role === 'parent' ? Users : BookOpen;
  const showOneStep = role === 'tutor' && !!prefillToken && !!oneStep && !useFullForm;

  if (needsEmailConfirmation) {
    return (
      <div className="min-h-screen flex items-center justify-center bg-[#FAF7F2] px-6">
        <div className="w-full max-w-md bg-white rounded-2xl p-8 shadow-sm border border-slate-200/80 text-center">
          <div className="w-14 h-14 bg-emerald-100 rounded-full flex items-center justify-center text-[#15803D] mx-auto mb-4">
            <MailCheck className="w-7 h-7" />
          </div>
          <h1 className="font-serif text-2xl text-[#0F172A] mb-2">Check your email</h1>
          <p className="text-sm text-slate-500 mb-6">
            We've sent a confirmation link to <span className="font-semibold text-[#0F172A]">{email}</span>. Confirm your account, then sign in below.
          </p>
          {/* Master 7cx: the documents can only be uploaded once the person is signed in, so say what happens next. */}
          {role === 'tutor' && FEATURES.tutorOnboarding && (
            <p className="text-xs text-slate-500 leading-relaxed mb-5 bg-slate-50 border border-slate-200 rounded-xl px-4 py-3 text-left">
              <span className="font-bold text-[#0F172A]">What happens next:</span> when you sign in, you'll choose beginner or experienced tutor and
              upload your documents. Have a clear photo of your ID or passport ready, and your police clearance certificate (issued in the last 10
              months).
            </p>
          )}
          {/* Master 7cl: nothing used to happen if the email never came. */}
          <ResendConfirmation key={email.trim()} email={email} className="mb-4" />
          {/* The "send again" answer is deliberately neutral, so say where to go if an account was already there. */}
          <p className="text-xs text-slate-500 leading-relaxed mb-6">
            Already have an account with this address?{' '}
            <Link to={`/signin/${role}`} className="font-bold text-[#15803D] hover:underline">
              Sign in
            </Link>
            , or{' '}
            <Link to={`/forgot-password/${role}`} state={{ email }} className="font-bold text-[#15803D] hover:underline">
              reset your password
            </Link>
            .
          </p>
          <Link
            to={`/signin/${role}`}
            className="inline-block w-full bg-[#15803D] hover:bg-[#166534] text-white font-bold py-3 px-6 rounded-xl transition-all text-sm"
          >
            Go to Sign In
          </Link>
        </div>
      </div>
    );
  }

  // THE TUTOR'S PAGE (redesign 9 Dec 2026, CEO's reference and spec): the same state, checks and sign-up call as the form below, shown in the new two-column layout
  // (src/components/TutorSignupLayout.tsx). Student and parent keep the form below exactly as it was. Same ids, same wording of every error, same Terms box.
  if (role === 'tutor') {
    return (
      <TutorSignupLayout backTo="/signin/tutor">
        <h1 className="ts-title">Join Tutorlage</h1>
        <p className="ts-lead">
          {FEATURES.tutorOnboarding
            ? "Start by creating your account. Next, you'll tell us what kind of tutor you are and upload your documents."
            : 'Start by creating your account. Your subjects, rate tier, and availability are set up next, from your Teaching dashboard.'}
        </p>

        {showOneStep && oneStep && prefillToken && (
          <LinkSignupForm
            details={oneStep}
            token={prefillToken}
            versions={versions}
            onUseFullForm={(message) => {
              // Hand over to the form below with the details filled in (a box already typed in is kept).
              setFirstName((v) => v || oneStep.firstName);
              setSurname((v) => v || oneStep.surname);
              setEmail((v) => v || oneStep.email);
              setPhoneNumber((v) => v || oneStep.phone);
              setDateOfBirth((v) => v || oneStep.dateOfBirth);
              setSwitchNote(message ?? null);
              setUseFullForm(true);
            }}
          />
        )}

        {!showOneStep && switchNote && (
          <p data-switch-note="true" role="status" className="mb-4 bg-amber-50 border border-amber-200 rounded-xl px-4 py-3 text-xs font-semibold text-amber-900 leading-relaxed">{switchNote}</p>
        )}

        {!showOneStep && prefilled && (
          <p data-prefilled="true" role="status" className="mb-4 bg-emerald-50 border border-emerald-200 rounded-xl px-4 py-3 text-xs font-semibold text-emerald-900 leading-relaxed">{PREFILL_NOTICE}</p>
        )}

        {!showOneStep && error && (
          <div ref={errorRef} role="alert" tabIndex={-1} className="reg-alert">
            <AlertCircle className="w-4 h-4 shrink-0 mt-0.5" aria-hidden="true" />
            <span>{error}</span>
          </div>
        )}

        {!showOneStep && (
          <form onSubmit={handleSubmit} className="registration-form">
            <div className="name-fields">
              <div>
                <label className="reg-label" htmlFor="firstName">First name</label>
                <input id="firstName" type="text" required autoComplete="given-name" value={firstName} onChange={(e) => setFirstName(e.target.value)} placeholder="Thandiwe" className="registration-input" />
              </div>
              <div>
                <label className="reg-label" htmlFor="surname">Surname</label>
                <input id="surname" type="text" required autoComplete="family-name" value={surname} onChange={(e) => setSurname(e.target.value)} placeholder="Nkosi" className="registration-input" />
              </div>
            </div>

            <div>
              <label className="reg-label" htmlFor="email">Email</label>
              <div className="reg-field">
                <span className="reg-icon"><Mail aria-hidden="true" /></span>
                <input id="email" type="email" required autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} placeholder="you@example.com" className="registration-input has-icon" />
              </div>
              {prefilledEmail && email.trim().toLowerCase() === prefilledEmail.toLowerCase() && (
                <p className="reg-help">{PREFILL_EMAIL_HINT}</p>
              )}
            </div>

            <div>
              <label className="reg-label" htmlFor="phoneNumber">Phone number</label>
              <div className="reg-field">
                <span className="reg-icon"><Phone aria-hidden="true" /></span>
                <input id="phoneNumber" type="tel" autoComplete="tel" value={phoneNumber} onChange={(e) => setPhoneNumber(e.target.value)} placeholder="081 234 5678" className="registration-input has-icon" />
              </div>
            </div>

            <div>
              <label className="reg-label" htmlFor="dateOfBirth">Date of birth</label>
              <div className="reg-field">
                <span className="reg-icon"><CalendarDays aria-hidden="true" /></span>
                <input id="dateOfBirth" type="date" required autoComplete="bday" value={dateOfBirth} onChange={(e) => setDateOfBirth(e.target.value)} className="registration-input has-icon" />
              </div>
              <p className="reg-help">You must be {ADULT_AGE} or older to register as a tutor. {COPY.dateOfBirthWhy}</p>
            </div>

            <div>
              <label className="reg-label" htmlFor="password">Password</label>
              <div className="reg-field">
                <span className="reg-icon"><LockKeyhole aria-hidden="true" /></span>
                <PasswordInput id="password" required autoComplete="new-password" value={password} onChange={(e) => setPassword(e.target.value)} placeholder={`At least ${MIN_PASSWORD_LENGTH} characters`} className="registration-input has-icon" toggleClassName="text-slate-600 hover:text-slate-900" />
              </div>
            </div>

            <div>
              <label className="reg-label" htmlFor="confirmPassword">Confirm password</label>
              <div className="reg-field">
                <span className="reg-icon"><LockKeyhole aria-hidden="true" /></span>
                <PasswordInput id="confirmPassword" required autoComplete="new-password" value={confirmPassword} onChange={(e) => setConfirmPassword(e.target.value)} placeholder="Re-enter your password" className="registration-input has-icon" toggleClassName="text-slate-600 hover:text-slate-900" />
              </div>
            </div>

            {/* Legal spec §1: never pre-ticked; the account can't be created without it. */}
            <label className="reg-check">
              <input type="checkbox" checked={accepted} onChange={(e) => setAccepted(e.target.checked)} />
              <span>
                {COPY.acceptTermsLead}{' '}
                <Link to="/terms" target="_blank" className="reg-link">Terms of Service</Link>
                {' '}and the{' '}
                <Link to="/privacy" target="_blank" className="reg-link">Privacy Policy</Link>.
              </span>
            </label>
            <p className="reg-legal">{COPY.termsSummary}</p>

            <button type="submit" disabled={isSubmitting} className="create-account-button">
              {isSubmitting && <Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" />}
              <span>Create Tutor Account</span>
              {!isSubmitting && <ArrowRight className="w-5 h-5" aria-hidden="true" />}
            </button>

            {/* The documents the next pages ask for (src/lib/tutorOnboarding.ts), kept in view here and on a phone, where the picture panel is not shown. */}
            {FEATURES.tutorOnboarding && (
              <section aria-labelledby="ts-needs-heading" className="reg-needs" data-tutor-documents>
                <h2 id="ts-needs-heading">What you'll need</h2>
                <ul>
                  <li><Check aria-hidden="true" /> Valid ID or passport</li>
                  <li><Check aria-hidden="true" /> Police clearance certificate (issued in the last 10 months)</li>
                  <li><Check aria-hidden="true" /> Academic results or proof of experience</li>
                </ul>
                <p>These documents will be requested during your tutor application, after you create your account.</p>
              </section>
            )}
          </form>
        )}

        {/* FEATURES.googleSignIn (src/lib/features.ts) hides Google, the "or" line and the note included. */}
        {!showOneStep && FEATURES.googleSignIn && (
          <>
            <div className="reg-or" aria-hidden="true">OR</div>
            <GoogleSignInButton role={role} label="Sign up with Google" onError={setError} className="google-signup-button" />
            <p className="reg-help" style={{ textAlign: 'center' }}>
              With Google, we'll ask for your date of birth and your acceptance of our terms right after.
            </p>
          </>
        )}

        <p className="reg-foot">
          Already have an account?{' '}
          <Link to="/signin/tutor" className="reg-link">Sign in</Link>
        </p>
      </TutorSignupLayout>
    );
  }

  return (
    <div className="min-h-screen flex items-center justify-center bg-[#FAF7F2] px-6 py-12">
      <div className="w-full max-w-md">
        <Link
          to={`/signin/${role}`}
          className="inline-flex items-center space-x-1.5 text-sm font-bold text-slate-600 hover:text-[#0F172A] mb-6"
        >
          <ArrowLeft className="w-4 h-4" />
          <span>Back</span>
        </Link>

        <div className="bg-white rounded-2xl p-8 shadow-sm border border-slate-200/80">

          <div className="flex items-center space-x-2 mb-1">
            <div className="w-10 h-10 rounded-xl bg-emerald-100 text-[#15803D] flex items-center justify-center shrink-0">
              <RoleIcon className="w-5 h-5" />
            </div>
            <span className="text-xs font-bold text-[#15803D] uppercase tracking-wider">
              Creating a {roleLabel} account
            </span>
          </div>

          <h1 className="font-serif text-3xl text-[#0F172A] mb-6">
            Join Tutorlage
          </h1>

          {showOneStep && oneStep && prefillToken && (
            <LinkSignupForm
              details={oneStep}
              token={prefillToken}
              versions={versions}
              onUseFullForm={(message) => {
                // Hand over to the form below with the details filled in (a box already typed in is kept).
                setFirstName((v) => v || oneStep.firstName);
                setSurname((v) => v || oneStep.surname);
                setEmail((v) => v || oneStep.email);
                setPhoneNumber((v) => v || oneStep.phone);
                setDateOfBirth((v) => v || oneStep.dateOfBirth);
                setSwitchNote(message ?? null);
                setUseFullForm(true);
              }}
            />
          )}

          {!showOneStep && switchNote && (
            <p data-switch-note="true" role="status" className="mb-4 bg-amber-50 border border-amber-200 rounded-xl px-4 py-3 text-xs font-semibold text-amber-900 leading-relaxed">{switchNote}</p>
          )}

          {!showOneStep && prefilled && (
            <p data-prefilled="true" role="status" className="mb-4 bg-emerald-50 border border-emerald-200 rounded-xl px-4 py-3 text-xs font-semibold text-emerald-900 leading-relaxed">{PREFILL_NOTICE}</p>
          )}

          {!showOneStep && error && (
            <div ref={errorRef} role="alert" tabIndex={-1} className="mb-4 flex items-start space-x-2 bg-rose-50 border border-rose-200 rounded-xl px-4 py-3 text-xs font-semibold text-rose-700">
              <AlertCircle className="w-4 h-4 shrink-0 mt-0.5" />
              <span>{error}</span>
            </div>
          )}

          {!showOneStep && (
          <form onSubmit={handleSubmit} className="space-y-3">
            <div className="grid grid-cols-2 gap-3">
              <div>
                <label className={labelClass} htmlFor="firstName">First name</label>
                <input id="firstName" type="text" required value={firstName} onChange={(e) => setFirstName(e.target.value)} placeholder="Thandiwe" className={inputClass} />
              </div>
              <div>
                <label className={labelClass} htmlFor="surname">Surname</label>
                <input id="surname" type="text" required value={surname} onChange={(e) => setSurname(e.target.value)} placeholder="Nkosi" className={inputClass} />
              </div>
            </div>

            <div>
              <label className={labelClass} htmlFor="email">Email</label>
              <input id="email" type="email" required value={email} onChange={(e) => setEmail(e.target.value)} placeholder="you@example.com" className={inputClass} />
              {prefilledEmail && email.trim().toLowerCase() === prefilledEmail.toLowerCase() && (
                <p className="text-[11px] text-slate-600 mt-1.5 leading-relaxed">{PREFILL_EMAIL_HINT}</p>
              )}
            </div>

            <div>
              <label className={labelClass} htmlFor="phoneNumber">Phone number</label>
              <input id="phoneNumber" type="tel" value={phoneNumber} onChange={(e) => setPhoneNumber(e.target.value)} placeholder="081 234 5678" className={inputClass} />
            </div>

            <div>
              <label className={labelClass} htmlFor="dateOfBirth">Date of birth</label>
              <input id="dateOfBirth" type="date" required value={dateOfBirth} onChange={(e) => setDateOfBirth(e.target.value)} className={inputClass} />
              <p className="text-[11px] text-slate-600 mt-1.5 leading-relaxed">{COPY.dateOfBirthWhy}</p>
            </div>

            {isUnder18Learner ? (
              <div className="bg-emerald-50 border border-emerald-200 rounded-xl px-4 py-4">
                <p className="text-sm font-bold text-[#0F172A] mb-1">{COPY.learnerUnder18Title}</p>
                <p className="text-xs text-slate-600 leading-relaxed mb-3">{COPY.learnerUnder18Body}</p>
                <Link to="/signup/parent" className="text-xs font-bold text-[#15803D] hover:underline">
                  Create a parent or guardian account →
                </Link>
              </div>
            ) : (
              <>
                <div>
                  <label className={labelClass} htmlFor="password">Password</label>
                  <PasswordInput id="password" required value={password} onChange={(e) => setPassword(e.target.value)} placeholder={`At least ${MIN_PASSWORD_LENGTH} characters`} className={inputClass} />
                </div>

                <div>
                  <label className={labelClass} htmlFor="confirmPassword">Confirm password</label>
                  <PasswordInput id="confirmPassword" required value={confirmPassword} onChange={(e) => setConfirmPassword(e.target.value)} placeholder="••••••••" className={inputClass} />
                </div>

                {/* Student and parent only: the tutor's page is the branch above, which has no code box. */}
                {(
                  <div data-promo-code>
                    <label className={labelClass} htmlFor="promoCode">Code (optional)</label>
                    <input
                      id="promoCode"
                      type="text"
                      autoComplete="off"
                      autoCapitalize="characters"
                      maxLength={40}
                      value={promoCode}
                      onChange={(e) => setPromoCode(e.target.value)}
                      placeholder="If someone gave you a code"
                      className={inputClass}
                    />
                    {promoMessage && (
                      <p role="status" data-promo-message={promoMessage.tone} className={`text-[11px] mt-1.5 leading-relaxed font-semibold ${promoMessage.tone === 'good' ? 'text-[#15803D]' : 'text-slate-600'}`}>
                        {promoMessage.text}
                      </p>
                    )}
                  </div>
                )}

                {/* Legal spec §1: never pre-ticked; the account can't be created without it. */}
                <label className="flex items-start space-x-2.5 text-sm text-slate-600 cursor-pointer pt-1">
                  <input
                    type="checkbox"
                    checked={accepted}
                    onChange={(e) => setAccepted(e.target.checked)}
                    className="mt-0.5 w-4 h-4 accent-[#15803D] shrink-0"
                  />
                  <span>
                    {COPY.acceptTermsLead}{' '}
                    <Link to="/terms" target="_blank" className="font-bold text-[#15803D] hover:underline">Terms of Service</Link>
                    {' '}and the{' '}
                    <Link to="/privacy" target="_blank" className="font-bold text-[#15803D] hover:underline">Privacy Policy</Link>.
                  </span>
                </label>
                <p className="text-[11px] text-slate-600 leading-relaxed">{COPY.termsSummary}</p>

                <button
                  type="submit"
                  disabled={isSubmitting}
                  className="w-full bg-[#15803D] hover:bg-[#166534] disabled:opacity-60 disabled:cursor-not-allowed text-white font-bold py-3.5 px-6 rounded-xl transition-all shadow-md hover:shadow-lg active:scale-[0.99] flex items-center justify-center space-x-2 text-sm cursor-pointer mt-2"
                >
                  {isSubmitting && <Loader2 className="w-4 h-4 animate-spin" />}
                  <span>Create {BUTTON_LABELS[role]} Account</span>
                </button>
              </>
            )}
          </form>
          )}

          {/* FEATURES.googleSignIn (src/lib/features.ts) hides Google, the "or" line and the note included. */}
          {!showOneStep && FEATURES.googleSignIn && (
            <>
              <div className="flex items-center gap-3 my-5">
                <div className="flex-1 h-px bg-slate-200" />
                <span className="text-[11px] font-bold text-slate-600 uppercase tracking-wider">or</span>
                <div className="flex-1 h-px bg-slate-200" />
              </div>

              <GoogleSignInButton role={role} label={`Sign up with Google`} onError={setError} />
              <p className="text-[11px] text-slate-600 mt-2 text-center">
                With Google, we'll ask for your date of birth and your acceptance of our terms right after.
              </p>
            </>
          )}

          <p className="text-center text-xs text-slate-500 mt-6">
            Already have an account?{' '}
            <Link to={`/signin/${role}`} className="font-bold text-[#15803D] hover:underline">
              Sign in
            </Link>
          </p>
        </div>
      </div>
    </div>
  );
}
