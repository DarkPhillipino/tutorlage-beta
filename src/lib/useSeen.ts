// WHEN A SECTION COUNTS AS VIEWED (the community counts, communityAnalytics.ts). Kept apart so that the start page can use it on its own.

import { useEffect, useRef, type RefObject } from 'react';

// "Viewed" means at least half of the element was on screen. An element taller than the screen counts when it fills half of the screen.
export const halfSeen = (visible: number, height: number, screen: number): boolean => height > 0 && visible >= Math.min(height, screen) / 2;

// Put the returned ref on an element; onSeen runs once, the first time the element is viewed. Nothing is watched until `ready`.
export function useSeen<T extends Element>(onSeen: () => void, ready = true): RefObject<T> {
  const ref = useRef<T>(null);
  const call = useRef(onSeen);
  call.current = onSeen;
  useEffect(() => {
    const element = ref.current;
    if (!ready || !element || typeof IntersectionObserver === 'undefined') return;
    const watcher = new IntersectionObserver(
      (entries) => {
        if (!entries.some((e) => e.isIntersecting && halfSeen(e.intersectionRect.height, e.boundingClientRect.height, window.innerHeight))) return;
        watcher.disconnect();
        call.current();
      },
      { threshold: Array.from({ length: 21 }, (_, i) => i / 20) },
    );
    watcher.observe(element);
    return () => watcher.disconnect();
  }, [ready]);
  return ref;
}
