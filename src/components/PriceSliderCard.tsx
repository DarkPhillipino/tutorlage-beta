import React, { useEffect, useState } from 'react';
import { supabase } from '../lib/supabaseClient';
import { getErrorMessage } from '../lib/errors';
import { PRICE_COPY, type PriceOptions, fetchPriceOptions, saveMyPrice } from '../lib/priceSlider';
import { PriceSliderView } from './PriceSliderView';

// On the Teaching page, only while the database says a tutor may set a price (switched off: nothing is shown).
export const PriceSliderCard: React.FC = () => {
  const [options, setOptions] = useState<PriceOptions | null>(null);
  const [value, setValue] = useState(0);
  const [busy, setBusy] = useState(false);
  const [note, setNote] = useState<string | null>(null);
  const take = (next: PriceOptions | null) => {
    setOptions(next);
    if (next) setValue(next.chosen ?? next.max);
  };
  useEffect(() => {
    let cancelled = false;
    fetchPriceOptions(supabase)
      .then((o) => { if (!cancelled) take(o); })
      .catch(() => undefined);
    return () => { cancelled = true; };
  }, []);
  if (!options) return null;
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
