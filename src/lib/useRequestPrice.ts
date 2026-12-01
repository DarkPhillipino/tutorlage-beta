import { useEffect, useState } from 'react';
import { supabase } from './supabaseClient';
import { type RequestPriceOptions, fetchRequestPriceOptions, readNamedPrice } from './requestPrice';

// What the request screen knows about the price: nothing while switched off. `text` is what is typed; it is emptied when the level or the tutor changes.
export function useRequestPrice(levelId: string | undefined, tutorId: string | null) {
  const [answer, setAnswer] = useState<{ key: string; options: RequestPriceOptions | null }>({ key: '', options: null });
  const [typed, setTyped] = useState<{ key: string; text: string }>({ key: '', text: '' });
  const key = levelId ? `${levelId}|${tutorId ?? ''}` : '';
  useEffect(() => {
    if (!key) return undefined;
    let live = true;
    fetchRequestPriceOptions(supabase, levelId!, tutorId).then((options) => { if (live) setAnswer({ key, options }); });
    return () => { live = false; };
  }, [key]);
  // an answer for another level or tutor is never shown
  const options = answer.key === key ? answer.options : null;
  const text = typed.key === key ? typed.text : '';
  return { options, text, named: readNamedPrice(text, options), setText: (value: string) => setTyped({ key, text: value }) };
}
