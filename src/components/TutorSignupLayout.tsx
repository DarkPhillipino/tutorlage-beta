import React, { useState } from 'react';
import { Link } from 'react-router-dom';
import { ArrowLeft, CalendarDays, Coins, GraduationCap, Menu, UsersRound, X } from 'lucide-react';
import { BrandMark } from './BrandMark';

// THE TUTOR SIGN-UP PAGE (redesign to the CEO's reference and spec "Tutor registration page redesign", 9 Dec 2026). Layout only: the form, its checks and the
// sign-up call stay in src/pages/CreateAccount.tsx. Desktop (1024 px and up): a dark top bar, the library photograph with the recruitment words on the left (49 %),
// the off-white registration panel on the right (51 %). Below 1024 px the photograph goes and the registration panel is the whole page; the eligibility and the
// documents list stay in the form itself (CreateAccount), so they are on a phone too. The photograph is the one picture (public/images/auth/tutor-signup-library.webp);
// the cap, books and globe are IN it, never drawn here. Styles are in src/index.css under ".tutor-signup".

const PHOTO_URL = `${import.meta.env?.BASE_URL ?? '/'}images/auth/tutor-signup-library.webp`;

// The three real pages of the tutor's sign-up (src/components/TutorTypePage.tsx says "Step 2 of 3", TutorDocumentsPage.tsx "Step 3 of 3").
export const TUTOR_SIGNUP_STEPS = ['Your details', 'Tutor type', 'Documents'] as const;

const NAV_LINKS: { to: string; label: string; current?: boolean }[] = [
  { to: '/', label: 'Find a Tutor' },
  { to: '/signup/tutor', label: 'Become a Tutor', current: true },
  { to: '/about', label: 'How it Works' },
];

const TopBar: React.FC = () => {
  const [open, setOpen] = useState(false);
  return (
    <header className="ts-nav">
      <div className="ts-nav-inner">
        <Link to="/" className="ts-logo" aria-label="Tutorlage, start page">
          <BrandMark className="w-9 h-9" />
          <span>Tutorlage</span>
        </Link>

        <nav aria-label="Main" className="ts-nav-links">
          {NAV_LINKS.map((l) => (
            <Link key={l.label} to={l.to} aria-current={l.current ? 'page' : undefined} className={l.current ? 'is-current' : undefined}>
              {l.label}
            </Link>
          ))}
        </nav>

        <span className="ts-nav-divider" aria-hidden="true" />

        <div className="ts-nav-buttons">
          <Link to="/signin/tutor" className="ts-btn-outline">Sign In</Link>
          <Link to="/login" className="ts-btn-solid">Sign Up</Link>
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
            <Link key={l.label} to={l.to} aria-current={l.current ? 'page' : undefined} className={l.current ? 'is-current' : undefined} onClick={() => setOpen(false)}>
              {l.label}
            </Link>
          ))}
          <div className="ts-mobile-buttons">
            <Link to="/signin/tutor" className="ts-btn-outline">Sign In</Link>
            <Link to="/login" className="ts-btn-solid">Sign Up</Link>
          </div>
        </nav>
      )}
    </header>
  );
};

const BENEFITS = [
  { Icon: CalendarDays, title: 'Flexible schedule', text: 'Teach when it suits you' },
  { Icon: Coins, title: 'Get paid securely', text: 'Earn for every completed session' },
  { Icon: UsersRound, title: 'Reach more learners', text: 'Connect with students across South Africa' },
];

const RecruitmentPanel: React.FC = () => (
  <aside className="ts-recruit" style={{ ['--ts-photo' as string]: `url("${PHOTO_URL}")` }} aria-label="Why teach on Tutorlage">
    <div className="ts-recruit-content">
      <div className="ts-headline">
        <span>Teach. Earn.</span>
        <span className="ts-headline-accent">Make an Impact.</span>
      </div>
      <div className="ts-intro">Join Tutorlage as a tutor, share your knowledge, set your own schedule, and earn by helping students succeed.</div>
      <ul className="ts-benefits">
        {BENEFITS.map(({ Icon, title, text }) => (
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

interface Props {
  backTo: string;
  step?: number;
  children: React.ReactNode;
}

export const TutorSignupLayout: React.FC<Props> = ({ backTo, step = 1, children }) => (
  <div className="tutor-signup">
    <TopBar />
    <div className="ts-layout">
      <RecruitmentPanel />
      <main className="ts-register">
        <div className="ts-register-content">
          <Link to={backTo} className="ts-back">
            <ArrowLeft className="w-[18px] h-[18px]" aria-hidden="true" />
            <span>Back</span>
          </Link>
          <Progress step={step} />
          <div className="ts-kicker">
            <span className="ts-kicker-icon"><GraduationCap aria-hidden="true" /></span>
            <span>Creating a Tutor account</span>
          </div>
          {children}
        </div>
      </main>
    </div>
  </div>
);
