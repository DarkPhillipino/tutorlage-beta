import { useEffect } from 'react';
import { useLocation } from 'react-router-dom';
import { useAuth } from '../lib/AuthContext';
import { countPage, fileAccountSource } from '../lib/visitCounter';

// Counts public pages for visitors, and files the first source with a NEW account (made in the last 14 days) once it is signed in. Shows nothing.
export function SourceTracker() {
  const { pathname } = useLocation();
  const { session, loading } = useAuth();
  const userId = session?.user.id ?? null;
  const createdAt = session?.user.created_at ?? null;

  useEffect(() => {
    if (!loading && !userId) void countPage(pathname);
  }, [pathname, loading, userId]);

  useEffect(() => {
    if (userId) void fileAccountSource(userId, createdAt);
  }, [userId, createdAt]);

  return null;
}
