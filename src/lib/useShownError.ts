import { useCallback, useEffect, useRef, useState } from 'react';

// A form's error message that is always brought into view. On a phone the message sat at the top of the sign-up form, above the visible screen,
// so a tap on the button looked as if nothing happened (sign-up check of 28 Nov 2026). Each time a message is set, even the same one again, the
// element given the returned ref is scrolled to the middle of the screen and focused (so a screen reader says it). The element needs tabIndex={-1}.
export function revealElement(element: { scrollIntoView(o?: ScrollIntoViewOptions): void; focus(o?: FocusOptions): void } | null, reducedMotion: boolean): void {
  if (!element) return;
  element.scrollIntoView({ block: 'center', behavior: reducedMotion ? 'auto' : 'smooth' });
  element.focus({ preventScroll: true });
}

export function useShownError() {
  const [state, setState] = useState<{ text: string | null; count: number }>({ text: null, count: 0 });
  const ref = useRef<HTMLDivElement>(null);
  const setError = useCallback((text: string | null) => setState((s) => ({ text, count: text ? s.count + 1 : s.count })), []);
  useEffect(() => {
    if (state.count === 0) return;
    revealElement(ref.current, typeof window !== 'undefined' && !!window.matchMedia?.('(prefers-reduced-motion: reduce)').matches);
  }, [state.count]);
  return [state.text, setError, ref] as const;
}
