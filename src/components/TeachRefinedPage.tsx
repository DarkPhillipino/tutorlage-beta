import React from 'react';
import { ChevronDown } from 'lucide-react';
import { BrandMark, BrandWords } from './BrandMark';
import { TEACH_COPY, type TeachTreatment } from '../lib/teachExperiment';

// THE REFINED /teach PAGE (spec Part A, 10 Dec 2026): one centred column, no photographs, no navigation, no animation. Used ONLY for the treatment side
// of an experiment (or a tester's preview) when a change other than wording is switched on; the control is the original page in pages/FoundingTutors.tsx.
// Every part below is switched by its own flag. Styles: the ".teach-page" block at the end of src/index.css (scoped to this page).

// The spec's lucide icons (lucide-react 0.546, ISC licence), drawn here instead of imported: other pages use the same icons, so the build would put each
// in a file of its own, and /teach (where adverts land) would wait for five more downloads, also on the control (measured 10 Dec: about 100 ms on a
// slow phone). Same shapes, same 24x24 grid and stroke as the library draws them.
type IconProps = { className?: string; strokeWidth?: number };
const icon = (paths: React.ReactNode) => function TeachIcon({ className, strokeWidth = 2 }: IconProps) {
  return (
    <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={strokeWidth}
      strokeLinecap="round" strokeLinejoin="round" className={className} aria-hidden="true" focusable="false">{paths}</svg>
  );
};
export const ArrowRightIcon = icon(<><path d="M5 12h14" /><path d="m12 5 7 7-7 7" /></>);
const GraduationCapIcon = icon(<><path d="M21.42 10.922a1 1 0 0 0-.019-1.838L12.83 5.18a2 2 0 0 0-1.66 0L2.6 9.08a1 1 0 0 0 0 1.832l8.57 3.908a2 2 0 0 0 1.66 0z" /><path d="M22 10v6" /><path d="M6 12.5V16a6 3 0 0 0 12 0v-3.5" /></>);
const CalendarDaysIcon = icon(<><path d="M8 2v4" /><path d="M16 2v4" /><rect width="18" height="18" x="3" y="4" rx="2" /><path d="M3 10h18" /><path d="M8 14h.01" /><path d="M12 14h.01" /><path d="M16 14h.01" /><path d="M8 18h.01" /><path d="M12 18h.01" /><path d="M16 18h.01" /></>);
const BookOpenIcon = icon(<><path d="M12 7v14" /><path d="M3 18a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h5a4 4 0 0 1 4 4 4 4 0 0 1 4-4h5a1 1 0 0 1 1 1v13a1 1 0 0 1-1 1h-6a3 3 0 0 0-3 3 3 3 0 0 0-3-3z" /></>);
const WalletIcon = icon(<><path d="M19 7V4a1 1 0 0 0-1-1H5a2 2 0 0 0 0 4h15a1 1 0 0 1 1 1v4h-3a2 2 0 0 0 0 4h3a1 1 0 0 0 1-1v-2a1 1 0 0 0-1-1" /><path d="M3 5v14a2 2 0 0 0 2 2h15a1 1 0 0 0 1-1v-4" /></>);

const BENEFIT_ICONS = [CalendarDaysIcon, BookOpenIcon, WalletIcon] as const;

export interface TeachRefinedProps {
  flags: TeachTreatment;
  title: string;
  intro: string;
  signUpLabel: string;
  moreLabel: string;
  signUpHref: string;
  privacyHref: string;
  countingNote: string;
  privacyLink: string;
  moreOpen: boolean;
  onToggleMore: () => void;
  onSignUp: () => void;
  /** The "How it works" information, exactly as the original page shows it. */
  more: React.ReactNode;
}

export const TeachRefinedPage: React.FC<TeachRefinedProps> = ({
  flags, title, intro, signUpLabel, moreLabel, signUpHref, privacyHref, countingNote, privacyLink, moreOpen, onToggleMore, onSignUp, more,
}) => {
  const words = title.split(' ');
  const last = words.pop() ?? '';
  const notice = (
    <p className="teach-notice">
      {countingNote}{' '}
      <a href={privacyHref} target="_blank" rel="noopener noreferrer">{privacyLink}</a>
    </p>
  );
  return (
    <div className="teach-page">
      <header className="teach-header">
        <span className="inline-flex items-center gap-2 text-2xl font-extrabold tracking-tight"><BrandMark className="w-10 h-10" /><BrandWords /></span>
      </header>
      <main className="teach-main">
        <section className="teach-hero" aria-labelledby="founding-heading">
          {flags.showIntroPill && (
            <p className="teach-intro-pill"><GraduationCapIcon strokeWidth={1.8} />{TEACH_COPY.introPill}</p>
          )}
          <h1 id="founding-heading" className={`teach-headline${flags.enhancedHeadline ? ' teach-headline--enhanced' : ''}`}>
            {flags.enhancedHeadline ? (
              <>
                {words.join(' ')}{' '}
                <span className="teach-headline-highlight">
                  {last}
                  <svg className="teach-headline-underline" viewBox="0 0 200 20" preserveAspectRatio="none" aria-hidden="true" focusable="false">
                    <path d="M4 14 Q100 1 196 11" fill="none" stroke="currentColor" strokeWidth="5" strokeLinecap="round" />
                  </svg>
                </span>
              </>
            ) : title}
          </h1>
          <p className="teach-description" data-teach-description>{intro}</p>
          <div className="teach-actions">
            <a href={signUpHref} data-sign-up onClick={onSignUp} className="teach-primary-cta">
              {signUpLabel}
              {flags.improvedPrimaryCTA && <ArrowRightIcon strokeWidth={2.2} />}
            </a>
            <button type="button" onClick={onToggleMore} aria-expanded={moreOpen} aria-controls="founding-more" className="teach-secondary-cta">
              {moreLabel}
              <ChevronDown aria-hidden="true" focusable="false" className={moreOpen ? 'teach-chevron-open' : undefined} />
            </button>
          </div>
          {flags.showBenefits && (
            <ul className="teach-benefits" aria-label="Why tutor on Tutorlage">
              {TEACH_COPY.benefits.map((b, i) => {
                const Icon = BENEFIT_ICONS[i];
                return (
                  <li key={b} className="teach-benefit"><Icon strokeWidth={1.8} /><span>{b}</span></li>
                );
              })}
            </ul>
          )}
        </section>
        {moreOpen && <div className="teach-more">{more}</div>}
        {!flags.repositionPrivacyNotice && <div className="teach-notice-inline">{notice}</div>}
      </main>
      {flags.repositionPrivacyNotice && <footer className="teach-footer">{notice}</footer>}
    </div>
  );
};
