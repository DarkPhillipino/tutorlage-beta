import React, { useEffect, useState } from 'react';
import { supabase } from '../lib/supabaseClient';
import { formatSaDate } from '../lib/saTime';
import { CENTS_COPY, fetchTutorCents, type TutorCents, type TutorCentsClient } from '../lib/tutorCents';
import { TutorCentsView } from './TutorCentsView';

// On a tutor's earnings screen, only once something has been worked to the cent (switched off: nothing is shown).
export const TutorCentsCard: React.FC<{ version: number }> = ({ version }) => {
  const [data, setData] = useState<TutorCents | null>(null);
  useEffect(() => {
    let live = true;
    fetchTutorCents(supabase as unknown as TutorCentsClient).then((c) => { if (live) setData(c); });
    return () => { live = false; };
  }, [version]);
  return data ? <TutorCentsView data={data} copy={CENTS_COPY} formatDay={formatSaDate} /> : null;
};
