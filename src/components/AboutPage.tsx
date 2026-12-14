import React from 'react';
import { Link } from 'react-router-dom';
import { ArrowRight, BookOpen, CircleCheck, GraduationCap, Headphones, Mail, Phone, ShieldCheck } from 'lucide-react';
import { BUSINESS_INFO, SAFETY_EMAIL, SUPPORT_EMAIL, isBusinessInfoComplete } from '../lib/businessInfo';
import { useAuth } from '../lib/AuthContext';
import { countingRole, trackCommunity, useSeen } from '../lib/communityAnalytics';
import { useFoundingGateOn } from '../lib/foundingGatePublic';

// THE ABOUT PAGE (redesign to the CEO's spec "About page redesign", 10 Dec 2026). Shown at the public /about (pages/AboutPublic.tsx, with its own navy top bar
// and the site footer) and inside the signed-in app (App.tsx, view 'about'). Sections in order: hero photograph, navy founder statement, two audience cards,
// four numbered steps, the safety and support panel, a closing call to action. Styles are in src/index.css under ".about-page".
//
// EVERY LINE MUST BE TRUE TODAY. The tutor-checking lines are the CEO's approved wording (21 Oct 2026), the same as the start page (pages/Landing.tsx), and are
// true by construction: approving a tutor is refused without an ID document and a police clearance certificate on file, subject by subject. Left out on purpose:
// any "qualified" or "certified" claim about tutors, and anything about card payments (not open yet). The old "Easy to book", "One clear price", "Learning pays"
// and "Flexible learning" cards were folded into the audience cards and the steps (spec section 8).
//
// The photograph is ONE picture (public/images/about/, from the CEO's supplied image); the cap, books, globe and flag are in it, never drawn here. The fade into
// the cream is a CSS gradient, never baked into the file.
//
// 11 Dec 2026 (CEO directive on startup positioning; PM lines 182 to 184, plan 5.3): "Where we are today" is ADDED between the safety panel and the closing call
// to action; nothing was removed. 14 Dec 2026 (PM line 195): the plan's "Help shape Tutorlage" section follows it, with its one button to /support.

const BASE = import.meta.env?.BASE_URL ?? '/';
const HERO_DESKTOP = `${BASE}images/about/about-hero-desktop.webp`;
const HERO_MOBILE = `${BASE}images/about/about-hero-mobile.webp`;

const STEPS = [
  { title: 'Find or request', body: 'Choose a subject, grade and budget.' },
  { title: 'Get matched', body: 'Connect with a suitable tutor.' },
  { title: 'Book a session', body: 'Choose a convenient day and time.' },
  { title: 'Learn and grow', body: 'Attend your tutoring session.' },
];

// Where we are today (plan 5.3). Every date is proved, and a date that cannot be proved is dropped, never guessed (PM line 182 (g)):
//  - October: registration number 2026/791986/07, registered 2 Oct 2026 (src/lib/businessInfo.ts, in git since 3 Oct 2026);
//  - November: the first real tutors were approved on 18 Nov 2026 (production, read by the PM on 11 Dec; plan 11.2), and booking through a tutor's own page
//    was published by 29 Nov 2026 (pages/TutorBook.tsx, commit b97a40a of 25 Nov, inside the publish e8b5d48 "published on 29 Nov");
//  - December: the learner home (4b2b26e), the tutor home (abf6ff0) and the four price levels (ac05a87) were published on 9 Dec 2026.
// The plan writes each as "Month: sentence"; here the month is its own label, so each sentence starts with a capital letter.
const MILESTONES = [
  { when: 'October 2026', dateTime: '2026-10', text: 'Tutorlage (Pty) Ltd is registered in South Africa.' },
  { when: 'November 2026', dateTime: '2026-11', text: "Our first tutors are approved, and families can book a tutor through the tutor's own public page." },
  { when: 'December 2026', dateTime: '2026-12', text: 'New home screens for learners and tutors, and prices grouped into four levels.' },
];

const SAFETY_POINTS = [
  "Learners under 18 book through a parent or guardian's account.",
  'Every tutor is 18 or older and has given us their ID and a police clearance certificate.',
  'Our team approves each tutor, subject by subject, before they can take a request.',
];

interface Props {
  // Inside the signed-in app the page is a view, not an address: these open the Learn or Teach screen and the Teaching page. Without them (the public /about)
  // the buttons are plain links.
  onOpenApp?: () => void;
  onOpenTeaching?: () => void;
}

type Action = { label: string; to?: string; onClick?: () => void };

const ActionLink: React.FC<{ action: Action; className: string; children: React.ReactNode }> = ({ action, className, children }) =>
  action.onClick ? (
    <button type="button" onClick={action.onClick} className={className}>{children}</button>
  ) : (
    <Link to={action.to ?? '/'} className={className}>{children}</Link>
  );

export const AboutPage: React.FC<Props> = ({ onOpenApp, onOpenTeaching }) => {
  const { user, profile, loading } = useAuth();
  const gateOn = useFoundingGateOn();
  const signedIn = !!user;
  const isTutor = signedIn && profile?.role === 'tutor';
  // Counted (communityAnalytics.ts): "Where we are today" being viewed.
  const counting = countingRole({ loading, user, profile });
  const todayRef = useSeen<HTMLElement>(() => trackCommunity('startup_section_viewed', 'about', counting.role, { oncePerLoad: 'about' }), counting.known);

  // Who sees which button. Signed out: find a tutor (the start page), become a tutor (the tutor sign-up, or the founding list while its gate is on), get started
  // (sign in or join). Signed in: an account has one role, so a learner or parent is not offered the tutor sign-up (it would send them straight back, Footer.tsx
  // master 7cr), and a tutor is offered their Teaching page instead of finding a tutor.
  const openApp: Action = onOpenApp ? { label: '', onClick: onOpenApp } : { label: '', to: '/' };
  const findTutor: Action | null = isTutor ? null : { ...openApp, label: 'Find a Tutor' };
  const tutorAction: Action | null = !signedIn
    ? { label: gateOn ? 'Join the founding tutors list' : 'Become a Tutor', to: gateOn ? '/teach' : '/signup/tutor' }
    : isTutor
      ? { label: 'Open your Teaching page', ...(onOpenTeaching ? { onClick: onOpenTeaching } : { to: '/teaching' }) }
      : null;
  const getStarted: Action = signedIn ? { ...openApp, label: 'Get Started' } : { label: 'Get Started', to: '/login' };
  const phone = isBusinessInfoComplete() ? BUSINESS_INFO.phone : null;

  return (
    <div className="about-page">
      {/* 1. Hero: the photograph comes first in the markup, so on a phone it sits above the words. */}
      <section className="about-hero" aria-labelledby="about-hero-title">
        <div className="about-hero__image">
          <img
            src={HERO_DESKTOP}
            srcSet={`${HERO_MOBILE} 800w, ${HERO_DESKTOP} 1600w`}
            sizes="(max-width: 767px) 100vw, 62vw"
            width={1600}
            height={1066}
            alt="A graduation cap on two hardcover books beside a globe in a library, with the South African flag behind"
            loading="eager"
            fetchPriority="high"
            decoding="async"
          />
        </div>
        <div className="about-hero__content">
          <div className="about-hero__text">
            <p className="about-eyebrow">About Tutorlage</p>
            <h1 id="about-hero-title" className="about-hero__title">
              Connecting learners with the <span className="about-accent">right tutors</span>
            </h1>
            <p className="about-hero__description">
              Tutorlage connects learners with knowledgeable, verified tutors while creating meaningful earning opportunities for high-performing
              students and qualified educators.
            </p>
            <div className="about-hero__actions">
              {findTutor && (
                <ActionLink action={findTutor} className="about-btn about-btn--primary">
                  <span>{findTutor.label}</span>
                  <ArrowRight className="about-icon about-icon--btn" aria-hidden="true" />
                </ActionLink>
              )}
              {tutorAction && (
                <ActionLink action={tutorAction} className={`about-btn ${findTutor ? 'about-btn--secondary' : 'about-btn--primary'}`}>
                  <GraduationCap className="about-icon about-icon--cap" aria-hidden="true" />
                  <span>{tutorAction.label}</span>
                </ActionLink>
              )}
            </div>
          </div>
        </div>
      </section>

      {/* 2. Why Tutorlage exists: the founder's words on navy. */}
      <section className="about-founder" aria-labelledby="about-founder-title">
        <div className="about-founder__inner">
          <p className="about-eyebrow about-eyebrow--light">Our purpose</p>
          <h2 id="about-founder-title" className="about-founder__title">Why Tutorlage exists</h2>
          <p className="about-founder__text">
            I founded Tutorlage to turn academic achievement into opportunity. Talented students deserve a way to earn from their knowledge, and
            learners deserve affordable access to people who genuinely understand their subjects.
          </p>
          <span className="about-founder__line" aria-hidden="true" />
          <p className="about-founder__name">Pakiso Daniel Setunku</p>
          <p className="about-founder__role">Director and founder</p>
        </div>
      </section>

      {/* 3. Who we serve: two cards. */}
      <section className="about-section about-serve" aria-labelledby="about-serve-title">
        <div className="about-container">
          <h2 id="about-serve-title" className="about-section__title">Who we serve</h2>
          <div className="about-cards">
            <article className="about-card" data-audience="learners">
              <span className="about-card__icon"><BookOpen className="about-icon about-icon--card" aria-hidden="true" /></span>
              <h3 className="about-card__title">For learners</h3>
              <p className="about-card__body">
                Affordable academic support for South African learners from Grade R to Grade 12, with flexible online and approved in-person
                lessons. Sessions start from R50 an hour, and you see the price before you send a request.
              </p>
              {findTutor && (
                <ActionLink action={findTutor} className="about-card__link">
                  <span>{findTutor.label}</span>
                  <ArrowRight className="about-icon about-icon--link" aria-hidden="true" />
                </ActionLink>
              )}
            </article>
            <article className="about-card" data-audience="tutors">
              <span className="about-card__icon"><GraduationCap className="about-icon about-icon--card" aria-hidden="true" /></span>
              <h3 className="about-card__title">For tutors</h3>
              <p className="about-card__body">
                An opportunity for high-performing students and qualified educators to earn from their knowledge through flexible tutoring. You
                choose your working hours and teach the subjects you are approved for.
              </p>
              {tutorAction && (
                <ActionLink action={tutorAction} className="about-card__link">
                  <span>{tutorAction.label}</span>
                  <ArrowRight className="about-icon about-icon--link" aria-hidden="true" />
                </ActionLink>
              )}
            </article>
          </div>
          <p className="about-roadmap">
            Today we serve South African learners. We plan to expand globally and to serve anyone who is seeking an education, from personal
            learning and home schooling to tertiary education.
          </p>
        </div>
      </section>

      {/* 4. How it works: numbered circles joined by a line (HTML and CSS only). Across from 768 px, down the page below that. */}
      <section className="about-section about-steps-section" aria-labelledby="about-steps-title">
        <div className="about-container">
          <h2 id="about-steps-title" className="about-section__title">How it works</h2>
          <ol className="about-steps">
            {STEPS.map((s, i) => (
              <li key={s.title} className="about-step">
                <span className="about-step__number" aria-hidden="true">{i + 1}</span>
                <div className="about-step__text">
                  <h3 className="about-step__title"><span className="sr-only">Step {i + 1}: </span>{s.title}</h3>
                  <p className="about-step__body">{s.body}</p>
                </div>
              </li>
            ))}
          </ol>
        </div>
      </section>

      {/* 5. Safety and support. */}
      <section className="about-section about-safety-section" aria-labelledby="about-safety-title">
        <div className="about-container">
          <div className="about-safety">
            <h2 id="about-safety-title" className="about-safety__title">
              <ShieldCheck className="about-icon about-icon--shield" aria-hidden="true" />
              <span>Safety and support</span>
            </h2>
            <div className="about-safety__grid">
              <ul className="about-safety__list">
                {SAFETY_POINTS.map((p) => (
                  <li key={p} className="about-safety__row">
                    <CircleCheck className="about-icon about-icon--check" aria-hidden="true" />
                    <span>{p}</span>
                  </li>
                ))}
              </ul>
              <ul className="about-safety__list about-safety__contacts">
                <li className="about-safety__row">
                  <Mail className="about-icon about-icon--contact" aria-hidden="true" />
                  <span>
                    Safety concerns:{' '}
                    <a href={`mailto:${SAFETY_EMAIL}`} className="about-safety__link">{SAFETY_EMAIL}</a>
                  </span>
                </li>
                <li className="about-safety__row">
                  <Headphones className="about-icon about-icon--contact" aria-hidden="true" />
                  <span>
                    Questions and support:{' '}
                    <a href={`mailto:${SUPPORT_EMAIL}`} className="about-safety__link">{SUPPORT_EMAIL}</a>
                  </span>
                </li>
                {phone && (
                  <li className="about-safety__row">
                    <Phone className="about-icon about-icon--contact" aria-hidden="true" />
                    <span>
                      <a href={`tel:${phone.replace(/\s+/g, '')}`} className="about-safety__link">{phone}</a>, Monday to Friday, 9 am to 5 pm South African
                      time (SAST)
                    </span>
                  </li>
                )}
              </ul>
            </div>
          </div>
        </div>
      </section>

      {/* 6. Where we are today: a short dated list (plan 5.3). */}
      <section ref={todayRef} className="about-section about-today-section" aria-labelledby="about-today-title">
        <div className="about-container">
          <h2 id="about-today-title" className="about-section__title">Where we are today</h2>
          <ol className="about-today">
            {MILESTONES.map((m) => (
              <li key={m.when} className="about-today__row">
                <span className="about-today__when"><time dateTime={m.dateTime}>{m.when}</time></span>
                <p className="about-today__text">{m.text}</p>
              </li>
            ))}
          </ol>
          <p className="about-today__more">
            We release improvements often.{' '}
            <Link to="/updates" className="about-today__link">See what's new</Link>.
          </p>
        </div>
      </section>

      {/* 7. Help shape Tutorlage (plan 5.3): on cream, one green button, to /support. */}
      <section className="about-section about-shape-section" aria-labelledby="about-shape-title">
        <div className="about-container">
          <h2 id="about-shape-title" className="about-section__title">Help shape Tutorlage</h2>
          <p className="about-shape__text">
            Tutorlage grows with the people who use it. Tell us what works and what doesn't, suggest a feature, or share Tutorlage with a family or tutor who could use it.
          </p>
          <Link to="/support" className="about-btn about-btn--primary">Help shape Tutorlage</Link>
        </div>
      </section>

      {/* 8. The closing call to action. */}
      <section className="about-cta" aria-labelledby="about-cta-title">
        <div className="about-container about-cta__inner">
          <h2 id="about-cta-title" className="about-cta__title">Learning without limits</h2>
          <p className="about-cta__text">Find the right academic support or turn your knowledge into opportunity.</p>
          <ActionLink action={getStarted} className="about-btn about-btn--primary about-cta__button">
            <span>{getStarted.label}</span>
            <ArrowRight className="about-icon about-icon--btn" aria-hidden="true" />
          </ActionLink>
        </div>
      </section>
    </div>
  );
};
