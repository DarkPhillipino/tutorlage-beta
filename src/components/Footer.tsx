import React, { useState } from 'react';
import { Link } from 'react-router-dom';
import { BUSINESS_INFO, isBusinessInfoComplete } from '../lib/businessInfo';
import { COMPANY_DESCRIPTION } from '../lib/companyIdentity';
import { useAuth } from '../lib/AuthContext';
import { siteUrl } from '../lib/siteUrl';
import { BrandMark, BrandWords } from './BrandMark';

// Every link here goes somewhere real. The previous footer advertised pages and
// features that didn't exist (group classes, a whiteboard, campus ambassadors,
// educator certification, careers, press) and a campus list implying a
// presence Tutorlage doesn't have — all removed (backlog item 3; copy from
// Drake/marketing-gtm/site-copy-v1.md).
// `flush`: no gap above it, for the tutor's frame where the navy sidebar runs down to the footer.
// 11 Dec 2026 (startup positioning, plan 5.2): the company description sits under the logo and slogan; the words come from src/lib/companyIdentity.ts,
// shared with the start page's own footer. This footer is drawn in the signed-in app and on /about, never on the sign-up pages or /teach.
export const Footer: React.FC<{ flush?: boolean }> = ({ flush = false }) => {
  const showBusinessInfo = isBusinessInfoComplete();
  const { profile, signOut } = useAuth();
  const [askingAboutTutorAccount, setAskingAboutTutorAccount] = useState(false);

  // Master 7cr (12 Oct, from a tester's call to the CEO): "Become a tutor" always linked to the tutor sign-up
  // page, and that page sends anyone who is signed in straight back to the Learn page, so for every tester it
  // looked like a dead button. An account has one role, so a signed-in learner or parent can't become a tutor
  // on the account they have: say so, and offer the way (sign out, then sign up as a tutor). A tutor already is
  // one, so nothing is shown. Signed out, it is the plain link it always was.
  const role = profile?.role;
  const showTutorsColumn = role !== 'tutor';

  const handleSignOutForTutorAccount = async () => {
    await signOut();
    // A full load on the sign-up page, after the sign-out, so no signed-in screen can send the visitor elsewhere.
    window.location.assign(siteUrl('/signup/tutor'));
  };

  return (
    <footer className={`bg-[#0A192F] text-slate-300 border-t border-slate-800 pt-12 pb-8 ${flush ? '' : 'mt-12'}`}>
      <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">

        <div className="flex flex-col md:flex-row md:items-start justify-between pb-8 border-b border-slate-800 gap-8">
          <div>
            <span className="flex items-center gap-2 text-2xl font-extrabold text-white tracking-tight"><BrandMark className="w-10 h-10" /><BrandWords sloganClassName="text-[11px] text-slate-400" /></span>
            <p data-company-description className="mt-3 max-w-xs text-sm text-slate-400 leading-relaxed">{COMPANY_DESCRIPTION}</p>
          </div>

          <div className="grid grid-cols-2 gap-8 text-xs">
            <div>
              <h4 className="text-xs font-extrabold text-white uppercase tracking-wider mb-3">Learners</h4>
              <ul className="space-y-2 text-slate-400">
                <li><Link to="/" className="inline-block py-1 hover:text-white transition-colors">Book a session</Link></li>
              </ul>
            </div>
            {showTutorsColumn && (
              <div>
                <h4 className="text-xs font-extrabold text-white uppercase tracking-wider mb-3">Tutors</h4>
                <ul className="space-y-2 text-slate-400">
                  {role ? (
                    <li>
                      <button
                        type="button"
                        onClick={() => setAskingAboutTutorAccount((open) => !open)}
                        aria-expanded={askingAboutTutorAccount}
                        className="py-1 hover:text-white transition-colors cursor-pointer text-left"
                      >
                        Become a tutor
                      </button>
                      {askingAboutTutorAccount && (
                        <div className="mt-2 max-w-[16rem] space-y-2 text-slate-300">
                          <p>
                            A tutor account is separate from the one you're signed in with. Sign out, then sign up as a
                            tutor with a different email address.
                          </p>
                          <div className="flex flex-wrap gap-2">
                            <button
                              type="button"
                              onClick={handleSignOutForTutorAccount}
                              className="px-3 py-1.5 rounded-lg bg-[#15803D] hover:bg-[#166534] text-white font-bold cursor-pointer"
                            >
                              Sign out and sign up as a tutor
                            </button>
                            <button
                              type="button"
                              onClick={() => setAskingAboutTutorAccount(false)}
                              className="px-3 py-1.5 rounded-lg bg-slate-700 hover:bg-slate-600 text-white font-bold cursor-pointer"
                            >
                              Not now
                            </button>
                          </div>
                        </div>
                      )}
                    </li>
                  ) : (
                    <li><Link to="/signup/tutor" className="inline-block py-1 hover:text-white transition-colors">Become a tutor</Link></li>
                  )}
                </ul>
              </div>
            )}
          </div>
        </div>

        {/* ECTA s43 supplier details — only shown once every field is real. */}
        {showBusinessInfo && (
          <div className="py-6 border-b border-slate-800 text-xs text-slate-400 space-y-1">
            <h4 className="text-xs font-extrabold text-white uppercase tracking-wider mb-2">About this business</h4>
            <p>{BUSINESS_INFO.legalName} · Registration number {BUSINESS_INFO.registrationNumber}</p>
            <p>{BUSINESS_INFO.physicalAddress}</p>
            <p>
              <a href={`mailto:${BUSINESS_INFO.email}`} className="hover:text-white">{BUSINESS_INFO.email}</a>
              {' · '}
              {BUSINESS_INFO.phone}
            </p>
          </div>
        )}

        <div className="pt-6 flex flex-col sm:flex-row items-center justify-between text-xs text-slate-400 gap-3">
          <span>© {new Date().getFullYear()} {showBusinessInfo ? BUSINESS_INFO.legalName : 'Tutorlage'}</span>
          <div className="flex flex-wrap items-center justify-center gap-x-4 gap-y-1">
            <Link to="/about" className="inline-block py-1.5 hover:text-white">About</Link>
            <Link to="/updates" className="inline-block py-1.5 hover:text-white">What's New</Link>
            <Link to="/support" className="inline-block py-1.5 hover:text-white">Help shape Tutorlage</Link>
            <Link to="/terms" className="inline-block py-1.5 hover:text-white">Terms of Service</Link>
            <Link to="/privacy" className="inline-block py-1.5 hover:text-white">Privacy Policy</Link>
            <Link to="/refunds" className="inline-block py-1.5 hover:text-white">Refund Policy</Link>
            <Link to="/delivery" className="inline-block py-1.5 hover:text-white">Delivery Policy</Link>
            <Link to="/paia" className="inline-block py-1.5 hover:text-white">PAIA Manual</Link>
          </div>
        </div>

      </div>
    </footer>
  );
};
