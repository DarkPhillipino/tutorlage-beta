import React, { useEffect } from 'react';
import { AboutTopBar } from './AboutPublic';
import { Footer } from '../components/Footer';
import { UpdatesList } from '../components/UpdatesList';
import { UPDATES } from '../content/updates';
import { useAuth } from '../lib/AuthContext';
import { countingRole, trackCommunity } from '../lib/communityAnalytics';

// The public /updates address, "What's New" (PM line 184, plan 5.6): the same navy top bar and site footer as /about, with no sign-in needed.
export default function Updates() {
  const { known, role } = countingRole(useAuth());
  // Counted once the account is known (communityAnalytics.ts), so the role is right.
  useEffect(() => {
    if (known) trackCommunity('changelog_viewed', 'updates', role, { oncePerLoad: 'updates' });
  }, [known, role]);
  return (
    <div className="min-h-screen bg-[#FAF7F2] flex flex-col">
      <AboutTopBar current={null} />
      <main className="flex-1">
        <UpdatesList entries={UPDATES} onOpened={(id) => trackCommunity('changelog_entry_opened', 'updates', role, { oncePerLoad: id })} />
      </main>
      <Footer flush />
    </div>
  );
}
