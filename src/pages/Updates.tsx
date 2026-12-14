import React from 'react';
import { AboutTopBar } from './AboutPublic';
import { Footer } from '../components/Footer';
import { UpdatesList } from '../components/UpdatesList';
import { UPDATES } from '../content/updates';

// The public /updates address, "What's New" (PM line 184, plan 5.6): the same navy top bar and site footer as /about, with no sign-in needed.
export default function Updates() {
  return (
    <div className="min-h-screen bg-[#FAF7F2] flex flex-col">
      <AboutTopBar current={null} />
      <main className="flex-1">
        <UpdatesList entries={UPDATES} />
      </main>
      <Footer flush />
    </div>
  );
}
