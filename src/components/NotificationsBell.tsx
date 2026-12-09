import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Bell, Loader2 } from 'lucide-react';
import { AppNotification } from '../types';
import { fetchMyNotifications, markNotificationsRead } from '../lib/queries';
import { useAuth } from '../lib/AuthContext';
import { formatSaDateTime } from '../lib/saTime';

interface NotificationsBellProps {
  // Tapping a notification calls this (16 Oct 2026): App.tsx opens the "Sessions & history" page, or Teach for a tutor.
  onOpenNotification?: (notification: AppNotification) => void;
}

// The database has written notifications since the first session features
// (a tutor accepted, a meeting link was added, a session was cancelled or
// completed, a refund was processed or a card couldn't be charged), but no
// screen showed them. This is the one place they appear. Opening the list
// marks what's shown as read. Each one can be tapped to go to the sessions.
export const NotificationsBell: React.FC<NotificationsBellProps> = ({ onOpenNotification }) => {
  const { user } = useAuth();
  const [items, setItems] = useState<AppNotification[]>([]);
  const [isOpen, setIsOpen] = useState(false);
  const [isLoading, setIsLoading] = useState(false);

  const loadedOnce = useRef(false);
  const load = useCallback(async () => {
    if (!user) return;
    // The spinner is for the first load only: the 20-second refreshes happen quietly.
    if (!loadedOnce.current) setIsLoading(true);
    try {
      setItems(await fetchMyNotifications(user.id));
      loadedOnce.current = true;
    } catch (err) {
      console.error('fetchMyNotifications failed:', err);
    } finally {
      setIsLoading(false);
    }
  }, [user]);

  // Load on sign-in, then every 20 seconds while the page is open (CEO, 17 Oct 2026: a tutor's acceptance should be told at once;
  // it used to be every two minutes) and the moment the person comes back to the tab, so new ones show without a reload.
  useEffect(() => {
    load();
    const timer = window.setInterval(() => {
      if (document.visibilityState === 'visible') load();
    }, 20_000);
    const onBack = () => {
      if (document.visibilityState === 'visible') load();
    };
    window.addEventListener('focus', onBack);
    document.addEventListener('visibilitychange', onBack);
    return () => {
      window.clearInterval(timer);
      window.removeEventListener('focus', onBack);
      document.removeEventListener('visibilitychange', onBack);
    };
  }, [load]);

  const unread = items.filter((n) => !n.readAt);

  const toggle = async () => {
    const opening = !isOpen;
    setIsOpen(opening);
    if (opening && unread.length > 0) {
      const ids = unread.map((n) => n.id);
      try {
        await markNotificationsRead(ids);
        const now = new Date().toISOString();
        setItems((prev) => prev.map((n) => (ids.includes(n.id) ? { ...n, readAt: now } : n)));
      } catch (err) {
        console.error('markNotificationsRead failed:', err);
      }
    }
  };

  if (!user) return null;

  return (
    // On a phone the list hangs from the bottom edge of the whole header, between 16 px margins (it used to hang from the bell's right edge and
    // ran 21 px off the left of a 375 px screen); from "sm" up it hangs under the bell as before.
    <div className="sm:relative">
      <button
        onClick={toggle}
        onBlur={() => setTimeout(() => setIsOpen(false), 200)}
        className="relative w-9 h-9 rounded-full hover:bg-slate-100 flex items-center justify-center transition-colors cursor-pointer"
        aria-label={unread.length ? `Notifications, ${unread.length} new` : 'Notifications'}
      >
        <Bell className="w-5 h-5 text-[#0F172A]" />
        {unread.length > 0 && (
          <span className="absolute -top-1 -right-1 min-w-[20px] h-5 px-1 rounded-full bg-[#16A34A] ring-2 ring-white text-white text-[10px] font-bold flex items-center justify-center">
            {unread.length > 9 ? '9+' : unread.length}
          </span>
        )}
      </button>
      {isOpen && (
        // onMouseDown keeps the bell button from losing focus (and closing the list) before a tap on an item registers.
        <div
          onMouseDown={(e) => e.preventDefault()}
          className="absolute left-4 right-4 top-full mt-1 sm:left-auto sm:right-0 sm:top-auto sm:mt-2 sm:w-80 max-h-96 overflow-y-auto bg-white rounded-xl shadow-xl border border-slate-200 py-1 z-50"
        >
          {isLoading && items.length === 0 ? (
            <div className="flex items-center justify-center py-6 text-slate-400 text-xs">
              <Loader2 className="w-4 h-4 animate-spin mr-2" /> Loading…
            </div>
          ) : items.length === 0 ? (
            <p className="px-4 py-6 text-xs text-slate-500 text-center">Nothing new. Updates about your sessions and payments appear here.</p>
          ) : (
            items.map((n) => (
              <button
                key={n.id}
                type="button"
                onClick={() => {
                  setIsOpen(false);
                  onOpenNotification?.(n);
                }}
                className={`block w-full text-left px-4 py-3 border-b border-slate-100 last:border-0 hover:bg-slate-50 cursor-pointer ${n.readAt ? '' : 'bg-emerald-50/60'}`}
              >
                <div className="text-xs font-bold text-[#0F172A]">{n.title}</div>
                {n.body && <div className="text-[11px] text-slate-600 mt-0.5 leading-relaxed">{n.body}</div>}
                <div className="text-[10px] text-slate-500 mt-1">{formatSaDateTime(n.createdAt)}</div>
              </button>
            ))
          )}
        </div>
      )}
    </div>
  );
};
