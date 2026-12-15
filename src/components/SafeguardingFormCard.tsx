import React, { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { ShieldCheck } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import { CARD, HeadingRow, PRIMARY_BUTTON } from './TeachingSummaryCards';
import { COPY, SAFEGUARDING_PATH, STATUS_LABEL, loadForm, type FormState } from '../lib/safeguardingForm';

// SAFEGUARDING PHASE 2 (PM lines 187 (b) and 198 (a)): the way into the safeguarding form, on the Teaching page's Profile & verification tab. It shows NOTHING while the switch
// safeguarding_form_open is OFF (the database answers {open: false}), or on any doubt, so the tab is exactly as today.
export const SafeguardingFormCard: React.FC = () => {
  const navigate = useNavigate();
  const [form, setForm] = useState<FormState | null>(null);
  useEffect(() => {
    let live = true;
    loadForm(supabase).then((f) => live && setForm(f)).catch(() => live && setForm(null));
    return () => {
      live = false;
    };
  }, []);
  if (!form?.open) return null;
  const status = form.case?.status ?? 'NOT_STARTED';
  const openRequests = (form.corrections ?? []).filter((c) => c.direction === 'officer_to_tutor' && c.status === 'OPEN').length;
  const done = !!form.particulars?.submitted_at && openRequests === 0;
  return (
    <section data-safeguarding-card className={CARD} aria-label={COPY.title}>
      <HeadingRow icon={ShieldCheck} title={COPY.title} />
      <p className="text-[13px] text-slate-600 -mt-1.5 mb-3">
        {openRequests > 0 ? 'Tutorlage asked you to check part of your safeguarding information.' : done ? STATUS_LABEL[status] ?? 'Information received' : COPY.dashboardCard}
      </p>
      <button type="button" onClick={() => navigate(SAFEGUARDING_PATH)} className={PRIMARY_BUTTON}>
        {done ? 'View' : openRequests > 0 ? 'Check what to change' : 'Continue'}
      </button>
    </section>
  );
};
