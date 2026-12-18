import React, { useState } from 'react';
import { Link } from 'react-router-dom';
import { ArrowLeft, BookOpen, CalendarDays, Coins, GraduationCap, Layers, LockKeyhole, Menu, Send, ShieldCheck, Users, UsersRound, X } from 'lucide-react';
import { BrandMark } from './BrandMark';
import { ROLE_LABELS, type SignupRole } from '../lib/accountRules';

// THE SIGN-UP PAGES (tutor redesigned to the CEO's reference and spec "Tutor registration page redesign", 9 Dec 2026; student and parent brought into the same
// design on the CEO's word, 10 Dec 2026: same bar, photograph and panel, their own words on the left, no steps because theirs is one page). Layout only: the form, its checks and the
// sign-up call stay in src/pages/CreateAccount.tsx. Desktop (1024 px and up): a dark top bar, the library photograph with the recruitment words on the left (49 %),
// the off-white registration panel on the right (51 %). Below 1024 px the photograph goes and the registration panel is the whole page; the eligibility and the
// documents list stay in the form itself (CreateAccount), so they are on a phone too. The photograph is the one picture (public/images/auth/tutor-signup-library.webp);
// the cap, books and globe are IN it, never drawn here. Styles are in src/index.css under ".tutor-signup".

const PHOTO_URL = `${import.meta.env?.BASE_URL ?? '/'}images/auth/tutor-signup-library.webp`;

// The three real pages of the tutor's sign-up (src/components/TutorTypePage.tsx says "Step 2 of 3", TutorDocumentsPage.tsx "Step 3 of 3").
export const TUTOR_SIGNUP_STEPS = ['Your details', 'Tutor type', 'Documents'] as const;

// The section the page belongs to is green: Become a Tutor on the tutor's page (that very address, so aria-current="page"), Find a Tutor for a student or
// parent (the start page, where finding a tutor begins, so aria-current="true": the right section, not this address).
const navLinks = (role: SignupRole): { to: string; label: string; current?: 'page' | 'true' }[] => [
  { to: '/', label: 'Find a Tutor', current: role === 'tutor' ? undefined : 'true' },
  { to: '/signup/tutor', label: 'Become a Tutor', current: role === 'tutor' ? 'page' : undefined },
  { to: '/about', label: 'How it Works' },
];

const TopBar: React.FC<{ role: SignupRole; signUpTo?: string }> = ({ role, signUpTo = '/login' }) => {
  const [open, setOpen] = useState(false);
  const NAV_LINKS = navLinks(role);
  return (
    <header className="ts-nav">
      <div className="ts-nav-inner">
        <Link to="/" className="ts-logo" aria-label="Tutorlage, start page">
          <BrandMark className="w-9 h-9" />
          <span>Tutorlage</span>
        </Link>

        <nav aria-label="Main" className="ts-nav-links">
          {NAV_LINKS.map((l) => (
            <Link key={l.label} to={l.to} aria-current={l.current} className={l.current ? 'is-current' : undefined}>
              {l.label}
            </Link>
          ))}
        </nav>

        <span className="ts-nav-divider" aria-hidden="true" />

        <div className="ts-nav-buttons">
          <Link to={`/signin/${role}`} className="ts-btn-outline">Sign In</Link>
          <Link to={signUpTo} className="ts-btn-solid">Sign Up</Link>
        </div>

        <button
          type="button"
          className="ts-burger"
          aria-label={open ? 'Close menu' : 'Open menu'}
          aria-expanded={open}
          aria-controls="ts-mobile-menu"
          onClick={() => setOpen((v) => !v)}
        >
          {open ? <X className="w-6 h-6" aria-hidden="true" /> : <Menu className="w-6 h-6" aria-hidden="true" />}
        </button>
      </div>

      {open && (
        <nav id="ts-mobile-menu" aria-label="Main (menu)" className="ts-mobile-menu">
          {NAV_LINKS.map((l) => (
            <Link key={l.label} to={l.to} aria-current={l.current} className={l.current ? 'is-current' : undefined} onClick={() => setOpen(false)}>
              {l.label}
            </Link>
          ))}
          <div className="ts-mobile-buttons">
            <Link to={`/signin/${role}`} className="ts-btn-outline">Sign In</Link>
            <Link to={signUpTo} className="ts-btn-solid">Sign Up</Link>
          </div>
        </nav>
      )}
    </header>
  );
};

// The words on the photograph. The student and parent benefits only say what the site already stands behind (the same claims as the Learn dashboard's trust strip
// and the start page's "Send one request. A tutor who fits accepts it.").
const PANEL = {
  tutor: {
    label: 'Why teach on Tutorlage',
    lines: ['Teach. Earn.', 'Make an Impact.'],
    intro: 'Join Tutorlage as a tutor, share your knowledge, set your own schedule, and earn by helping students succeed.',
    benefits: [
      { Icon: CalendarDays, title: 'Flexible schedule', text: 'Teach when it suits you' },
      { Icon: Coins, title: 'Get paid securely', text: 'Earn for every completed session' },
      { Icon: UsersRound, title: 'Reach more learners', text: 'Connect with students across South Africa' },
    ],
  },
  student: {
    label: 'Why learn on Tutorlage',
    lines: ['Learn. Grow.', 'Reach Your Potential.'],
    intro: 'Join Tutorlage as a learner and get online lessons with a tutor who fits your subject, your grade and your time.',
    benefits: [
      { Icon: Send, title: 'Send one request', text: 'A tutor who fits accepts it' },
      { Icon: ShieldCheck, title: 'Checked tutors', text: 'Checked before they can accept' },
      { Icon: LockKeyhole, title: 'Secure & private', text: 'Your details are kept private' },
    ],
  },
  parent: {
    label: 'Why families use Tutorlage',
    lines: ['Learn. Grow.', 'Reach Their Potential.'],
    intro: 'Join Tutorlage as a parent or guardian and book online lessons for your child with a tutor who fits their subject, grade and time.',
    benefits: [
      { Icon: Send, title: 'Send one request', text: 'A tutor who fits accepts it' },
      { Icon: ShieldCheck, title: 'Checked tutors', text: 'Checked before they can accept' },
      { Icon: LockKeyhole, title: 'Secure & private', text: 'Your details are kept private' },
    ],
  },
} as const;

// The sign-in pages (10 Dec follow-up, CEO's reference image of 18 Dec 2026): the same words for every role, because the person has an account already.
const SIGNIN_PANEL = {
  label: 'Welcome back to Tutorlage',
  lines: ['Welcome back to', 'Tutorlage.'],
  intro: 'Sign in to continue teaching, learning, and growing with South Africa\u2019s tutoring platform.',
  benefits: [
    { Icon: CalendarDays, title: 'Manage your schedule', text: 'View and edit your upcoming sessions' },
    { Icon: Layers, title: 'Track your progress', text: 'Sessions, payments and performance in one place' },
    { Icon: UsersRound, title: 'Teach or learn anywhere', text: 'Connect with verified tutors and students across SA' },
  ],
} as const;

const RecruitmentPanel: React.FC<{ role: SignupRole; mode: LayoutMode }> = ({ role, mode }) => {
  const panel = mode === 'signin' ? SIGNIN_PANEL : PANEL[role];
  return (
  <aside className="ts-recruit" style={{ ['--ts-photo' as string]: `url("${PHOTO_URL}")` }} aria-label={panel.label}>
    <div className="ts-recruit-content">
      <div className="ts-headline">
        <span>{panel.lines[0]}</span>
        <span className="ts-headline-accent">{panel.lines[1]}</span>
      </div>
      <div className="ts-intro">{panel.intro}</div>
      <ul className="ts-benefits">
        {panel.benefits.map(({ Icon, title, text }) => (
          <li key={title} className="ts-benefit">
            <span className="ts-benefit-icon"><Icon aria-hidden="true" /></span>
            <span>
              <span className="ts-benefit-title">{title}</span>
              <span className="ts-benefit-text">{text}</span>
            </span>
          </li>
        ))}
      </ul>
    </div>
  </aside>
  );
};

// Three circles joined by lines. Only the first is "current" on this page; the others are what comes next after the account is made.
const Progress: React.FC<{ step: number }> = ({ step }) => (
  <ol className="ts-steps" aria-label="Tutor sign-up steps">
    {TUTOR_SIGNUP_STEPS.map((label, i) => {
      const n = i + 1;
      return (
        <li key={label} className={`ts-step${n === step ? ' is-active' : ''}`} aria-current={n === step ? 'step' : undefined}>
          <span className="ts-step-circle" aria-hidden="true">{n}</span>
          <span className="ts-step-label">{label}<span className="sr-only">, step {n} of 3</span></span>
        </li>
      );
    })}
  </ol>
);

export type LayoutMode = 'signup' | 'signin';

interface Props {
  role?: SignupRole;
  // 'signin' puts the same bar, photograph and panel round the sign-in pages: their own words on the left, no steps, "Sign Up" in the bar goes to this role's sign-up.
  mode?: LayoutMode;
  backTo: string;
  step?: number;
  children: React.ReactNode;
}

const ROLE_ICON = { tutor: GraduationCap, student: BookOpen, parent: Users } as const;

// (The name stays TutorSignupLayout: it was the tutor's first, and the class names in src/index.css keep the "ts-" prefix.)
export const TutorSignupLayout: React.FC<Props> = ({ role = 'tutor', mode = 'signup', backTo, step = 1, children }) => {
  const RoleIcon = mode === 'signin' ? GraduationCap : ROLE_ICON[role];
  return (
  <div className="tutor-signup" data-signup-role={role} data-auth-mode={mode}>
    <TopBar role={role} signUpTo={mode === 'signin' ? `/signup/${role}` : undefined} />
    <div className="ts-layout">
      <RecruitmentPanel role={role} mode={mode} />
      <main className="ts-register">
        <div className="ts-register-content">
          <Link to={backTo} className="ts-back">
            <ArrowLeft className="w-[18px] h-[18px]" aria-hidden="true" />
            <span>Back</span>
          </Link>
          {/* Only the tutor's sign-up has later pages (type, then documents); a student or parent account is made on this one page, so no steps are shown. */}
          {mode === 'signup' && role === 'tutor' && <Progress step={step} />}
          <div className="ts-kicker">
            <span className="ts-kicker-icon"><RoleIcon aria-hidden="true" /></span>
            <span>{mode === 'signin' ? 'Signing in to Tutorlage' : `Creating a ${role === 'tutor' ? 'Tutor' : ROLE_LABELS[role]} account`}</span>
          </div>
          {children}
        </div>
      </main>
    </div>
  </div>
  );
};
