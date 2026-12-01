import React, { useEffect, useState } from 'react';
import { supabase } from '../lib/supabaseClient';
import { type TutorStatus, fetchTutorStatus } from '../lib/tutorStatus';
import { TutorStatusView } from './TutorStatusView';

export const TutorStatusCard: React.FC = () => {
  const [status, setStatus] = useState<TutorStatus | null>(null);
  useEffect(() => {
    let cancelled = false;
    fetchTutorStatus(supabase)
      .then((s) => { if (!cancelled) setStatus(s); })
      .catch(() => undefined);
    return () => { cancelled = true; };
  }, []);
  return <TutorStatusView status={status} />;
};
