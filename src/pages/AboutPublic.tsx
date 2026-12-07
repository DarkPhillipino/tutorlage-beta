import React from 'react';
import { Link } from 'react-router-dom';
import { AboutPage } from '../components/AboutPage';
import { HelpMenu } from '../components/HelpMenu';
import { useAuth } from '../lib/AuthContext';
import { BrandMark, BrandWords } from '../components/BrandMark';

// The public /about address (so a visitor, a parent or a payment provider's reviewer can read it without signing in). The same page
// also sits in the signed-in app's menu. PM line 151, fault 12: it has the same kind of top bar as the rest of the site (the name, Help, and a way in), not only a
// "Back to Tutorlage" link in an empty cream page.
export default function AboutPublic() {
  const { user } = useAuth();
  return (
    <div className="min-h-screen bg-[#FAF7F2]">
      <header className="bg-white border-b border-slate-200 sticky top-0 z-40 shadow-xs">
        <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 flex items-center justify-between h-16">
          <Link to="/" className="inline-flex items-center gap-1.5 sm:gap-2 text-xl sm:text-3xl font-extrabold tracking-tight text-[#0F172A] hover:text-[#15803D] transition-colors">
            <BrandMark className="w-8 h-8 sm:w-11 sm:h-11" />
            <BrandWords sloganClassName="text-[10px] sm:text-xs text-slate-600" />
          </Link>
          <div className="flex items-center space-x-0.5 sm:space-x-3">
            <HelpMenu label="Help" />
            <Link to={user ? '/' : '/login'} className="px-4 py-2 rounded-full text-sm font-bold bg-[#0F172A] text-white hover:bg-slate-800 transition-all whitespace-nowrap">
              {user ? 'Open Tutorlage' : 'Sign in'}
            </Link>
          </div>
        </div>
      </header>
      <div className="px-4 py-8 sm:py-12">
        <div className="max-w-3xl mx-auto mb-4">
          <Link to="/" className="text-sm font-bold text-[#15803D] hover:underline">
            Back to Tutorlage
          </Link>
        </div>
        <AboutPage />
      </div>
    </div>
  );
}
