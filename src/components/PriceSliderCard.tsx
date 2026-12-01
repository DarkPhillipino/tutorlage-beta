import React, { useEffect, useState } from 'react';
import { supabase } from '../lib/supabaseClient';
import { getErrorMessage } from '../lib/errors';
import { acceptCurrentPolicies } from '../lib/queries';
import { siteUrl } from '../lib/siteUrl';
import { PRICE_COPY, PRICE_TERMS_COPY, type PriceOptions, fetchPriceState, saveMyPrice } from '../lib/priceSlider';
import { PriceSliderView } from './PriceSliderView';
import { PriceTermsView } from './PriceTermsView';

// On the Teaching page, only while the database says a tutor may set a price (switched off: nothing is shown). A tutor who may, once they accept the Terms
// that carry it, sees one accept line in its place (F3); the acceptance is recorded by the database, as every other one is.
export const PriceSliderCard: React.FC = () => {
  const [options, setOptions] = useState<PriceOptions | null>(null);
  const [needsTerms, setNeedsTerms] = useState(false);
  const [value, setValue] = useState(0);
  const [busy, setBusy] = useState(false);
  const [note, setNote] = useState<string | null>(null);
  const take = (next: PriceOptions | null) => {
    setOptions(next);
    if (next) setValue(next.chosen ?? next.max);
  };
  useEffect(() => {
    let cancelled = false;
    fetchPriceState(supabase)
      .then((s) => { if (!cancelled) { take(s.options); setNeedsTerms(s.needsTerms); } })
      .catch(() => undefined);
    return () => { cancelled = true; };
  }, []);
  const accept = async () => {
    setBusy(true);
    setNote(null);
    try {
      await acceptCurrentPolicies();
      const s = await fetchPriceState(supabase);
      take(s.options);
      setNeedsTerms(s.needsTerms);
    } catch {
      setNote(PRICE_TERMS_COPY.failed);
    } finally {
      setBusy(false);
    }
  };
  if (!options) return needsTerms ? <PriceTermsView busy={busy} note={note} termsHref={siteUrl('/terms')} privacyHref={siteUrl('/privacy')} onAccept={() => void accept()} /> : null;
  const save = async (price: number | null) => {
    setBusy(true);
    setNote(null);
    try {
      take(await saveMyPrice(supabase, price));
      setNote(PRICE_COPY.saved);
    } catch (e) {
      setNote(getErrorMessage(e, 'We could not save your price. Please try again.'));
    } finally {
      setBusy(false);
    }
  };
  return <PriceSliderView options={options} value={value} busy={busy} note={note} onChange={(p) => { setValue(p); setNote(null); }} onSave={() => save(value)} onLevel={() => save(null)} />;
};
