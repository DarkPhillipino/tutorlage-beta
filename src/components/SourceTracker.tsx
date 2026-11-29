import { useEffect } from 'react';
import { useLocation } from 'react-router-dom';
import { useAuth } from '../lib/AuthContext';
import { countPage } from '../lib/visitCounter';
import { SOURCE_ACCOUNT_KEY } from '../lib/visitSource';

// Counts public pages for visitors, and files the first source with a newly signed-in account (once per account on this browser; the database
// ignores accounts older than 14 days). Shows nothing.
export function SourceTracker() {
  const { pathname } = useLocation();
  const { session, loading } = useAuth();
  const userId = session?.user.id ?? null;

  useEffect(() => {
    if (!loading && !userId) void countPage(pathname);
  }, [pathname, loading, userId]);

  useEffect(() => {
    if (!userId) return;
    void (async () => {
      try {
        if (window.localStorage.getItem(SOURCE_ACCOUNT_KEY) === userId) return;
        const visitor = window.localStorage.getItem('tutorlage.founding.visitor');
        const { supabase } = await import('../lib/supabaseClient');
        const { error } = await supabase.rpc('record_my_source', { p_visitor: visitor });
        if (!error) window.localStorage.setItem(SOURCE_ACCOUNT_KEY, userId);
      } catch {
        // Not recorded this time; tried again at the next start.
      }
    })();
  }, [userId]);

  return null;
}
