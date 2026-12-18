import React, { useEffect, useState } from 'react';
import { useNavigate, useParams, Link } from 'react-router-dom';
import { useFoundingGateOn } from '../lib/foundingGatePublic';
import { Loader2, AlertCircle, Mail, LockKeyhole } from 'lucide-react';
import { TutorSignupLayout } from '../components/TutorSignupLayout';
import { supabase } from '../lib/supabaseClient';
import { useAuth } from '../lib/AuthContext';
import { GoogleSignInButton } from '../components/GoogleSignInButton';
import { PasswordInput } from '../components/PasswordInput';
import { ROLE_LABELS, parseSignupRole, toSignInEmail } from '../lib/accountRules';
import { FEATURES } from '../lib/features';
import { describeSignInError } from '../lib/authHelpers';
import { ResendConfirmation } from '../lib/ResendConfirmation';

export default function SignIn() {
  const { role: rawRole } = useParams<{ role: string }>();
  // Founding tutors list: while its gate is ON, a tutor with no account is sent to the list page instead of the tutor sign-up (off today).
  const gateOn = useFoundingGateOn();
  const role = parseSignupRole(rawRole);
  const roleLabel = ROLE_LABELS[role];
  const navigate = useNavigate();
  const { session, loading: authLoading } = useAuth();

  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // Set when the password was right but the email address was never confirmed (master 7cl): the address that was
  // submitted, so "send the link again" goes to it even if the box is edited afterwards.
  const [unconfirmedAddress, setUnconfirmedAddress] = useState<string | null>(null);

  useEffect(() => {
    if (!authLoading && session) navigate('/', { replace: true });
  }, [authLoading, session, navigate]);

  // Errors from the Google button: not a sign-in answer, so there is nothing to confirm.
  const showError = (message: string) => {
    setUnconfirmedAddress(null);
    setError(message);
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setUnconfirmedAddress(null);
    setIsSubmitting(true);

    // Learners a guardian added may sign in with a sign-in name instead of an email.
    const address = toSignInEmail(email);
    const { error: signInError } = await supabase.auth.signInWithPassword({ email: address, password });

    setIsSubmitting(false);
    if (signInError) {
      const problem = describeSignInError(signInError, role === 'student' ? 'email or sign-in name' : 'email', address);
      setError(problem.text);
      if (problem.needsConfirmation) setUnconfirmedAddress(address);
      return;
    }
    navigate('/', { replace: true });
  };

  // THE SIGN-IN PAGES (redesign 18 Dec 2026 to the CEO's reference image): the same bar, photograph and white panel as the sign-up pages
  // (src/components/TutorSignupLayout.tsx, mode "signin"; styles under ".tutor-signup" in src/index.css). Layout only: same state, same
  // sign-in call, same error wording, same Google button, same "send the link again" box, same ids, same links.
  return (
    <TutorSignupLayout role={role} mode="signin" backTo="/login">
      <h1 className="ts-title">Welcome back</h1>
      <p className="ts-lead">Sign in to your account to continue.</p>

      {error && (
        <div role="alert" className="reg-alert">
          <AlertCircle className="w-4 h-4 shrink-0 mt-0.5" aria-hidden="true" />
          <span>{error}</span>
        </div>
      )}

      {unconfirmedAddress && (
        <ResendConfirmation key={unconfirmedAddress} email={unconfirmedAddress} className="mb-4" />
      )}

      <form onSubmit={handleSubmit} className="registration-form">
        <div>
          <label className="reg-label" htmlFor="email">
            {role === 'student' ? 'Email or sign-in name' : 'Email'}
          </label>
          <div className="reg-field">
            <span className="reg-icon"><Mail aria-hidden="true" /></span>
            <input
              id="email"
              type={role === 'student' ? 'text' : 'email'}
              inputMode="email"
              autoCapitalize="none"
              autoComplete="username"
              required
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              placeholder={role === 'student' ? 'you@example.com, or the name your parent gave you' : 'you@example.com'}
              className="registration-input has-icon"
            />
          </div>
        </div>

        <div>
          <label className="reg-label" htmlFor="password">Password</label>
          <div className="reg-field">
            <span className="reg-icon"><LockKeyhole aria-hidden="true" /></span>
            <PasswordInput
              id="password"
              required
              autoComplete="current-password"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              placeholder="••••••••"
              className="registration-input has-icon"
              toggleClassName="text-slate-600 hover:text-slate-900"
            />
          </div>
          <div className="reg-forgot">
            {/* What was typed travels in the router's state, not the address bar (no personal data in URLs). */}
            <Link to={`/forgot-password/${role}`} state={{ email }} className="reg-link">
              Forgot your password?
            </Link>
          </div>
        </div>

        <button type="submit" disabled={isSubmitting} className="create-account-button">
          {isSubmitting && <Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" />}
          <span>Sign In</span>
        </button>
      </form>

      {/* FEATURES.googleSignIn (src/lib/features.ts) hides Google, the "or" line included. */}
      {FEATURES.googleSignIn && (
        <>
          <div className="reg-or" aria-hidden="true">OR</div>
          <GoogleSignInButton role={role} label="Continue with Google" onError={showError} className="google-signup-button" />
        </>
      )}

      <p className="reg-foot">
        {role === 'tutor' && gateOn ? (
          <>
            New to Tutorlage?{' '}
            <Link to="/teach" className="reg-link">Join the founding tutors list</Link>
          </>
        ) : (
          <>
            Don&rsquo;t have an account?{' '}
            <Link to={`/signup/${role}`} className="reg-link">Sign Up<span className="sr-only"> as a {roleLabel}</span></Link>
          </>
        )}
      </p>
      <p className="reg-small">
        Not a {roleLabel}?{' '}
        <Link to="/login" className="reg-link">Choose a different role</Link>
      </p>
      <p className="reg-small" data-testid="privacy-note">
        How we look after your information:{' '}
        <Link to="/privacy" target="_blank" rel="noopener" className="reg-link">Privacy Policy</Link>
      </p>
    </TutorSignupLayout>
  );
}
