import { useEffect, useState } from 'react';
import { supabase } from './supabaseClient';
import { fetchInPersonLessons, type InPersonClient } from './inPerson';

// session id -> place, for the in-person lessons among these sessions. Empty until the answer arrives.
export function useInPersonLessons(ids: string[]): Map<string, string> {
  const [found, setFound] = useState<Map<string, string>>(new Map());
  const key = ids.join(',');
  useEffect(() => {
    let cancelled = false;
    fetchInPersonLessons(supabase as unknown as InPersonClient, key ? key.split(',') : []).then((answer) => {
      if (!cancelled) setFound(answer);
    });
    return () => {
      cancelled = true;
    };
  }, [key]);
  return found;
}
