import { useEffect } from 'react';
import { useLocation } from 'react-router-dom';
import { useAuth } from '../lib/AuthContext';
import { countPage, fileAccountSource } from '../lib/visitCounter';

// Counts public pages for visitors, and files the first source with a NEW account (made in the last 14 days) once it is signed in. Shows nothing.
export function SourceTracker() {
  const { pathname, search } = useLocation();
  const { session, loading } = useAuth();
  const userId = session?.user.id ?? null;
  const createdAt = session?.user.created_at ?? null;

  // "To stop being counted, open tutorlage.com/?nocount=1" (Privacy Policy §11) holds for a signed-in person too: the choice is kept the moment the
  // address is opened, whoever is signed in.
  useEffect(() => {
    if (!search.includes('nocount=')) return;
    void import('../lib/foundingList').then((f) => f.countingSwitchedOff(search, window.localStorage)).catch(() => undefined);
  }, [search]);

  useEffect(() => {
    if (!loading && !userId) void countPage(pathname);
  }, [pathname, loading, userId]);

  useEffect(() => {
    if (userId) void fileAccountSource(userId, createdAt);
  }, [userId, createdAt]);

  return null;
}
