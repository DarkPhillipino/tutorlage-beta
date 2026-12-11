import React, { useEffect, useState } from 'react';
import { supabase } from '../lib/supabaseClient';
import { getErrorMessage } from '../lib/errors';
import { acceptCurrentPolicies } from '../lib/queries';
import { siteUrl } from '../lib/siteUrl';
import { PRICE_COPY, PRICE_TERMS_COPY, type PriceOptions, fetchPriceState, priceFromText, saveMyPrice } from '../lib/priceSlider';
import { PriceSliderView } from './PriceSliderView';
import { PriceTermsView } from './PriceTermsView';

// On the Teaching page, only while the database says a tutor may set a price (switched off: nothing is shown). A tutor who may, once they accept the Terms
// that carry it, sees one accept line in its place (F3); the acceptance is recorded by the database, as every other one is. Since 11 Dec 2026 the price is typed or slid (the two kept in
// step), and a change that starts the waiting days is confirmed first. `onDirty` tells the page while a typed price is not saved.
export const PriceSliderCard: React.FC<{ onDirty?: (dirty: boolean) => void }> = ({ onDirty }) => {
  const [options, setOptions] = useState<PriceOptions | null>(null);
  const [needsTerms, setNeedsTerms] = useState(false);
  const [text, setText] = useState('');
  const [busy, setBusy] = useState(false);
  const [note, setNote] = useState<string | null>(null);
  const [confirming, setConfirming] = useState<'price' | 'level' | null>(null);
  const take = (next: PriceOptions | null) => {
    setOptions(next);
    if (next) setText(String(next.chosen ?? next.max));
  };
  const current = options ? String(options.chosen ?? options.max) : '';
  const dirty = !!options && text.trim() !== current;
  useEffect(() => { onDirty?.(dirty); }, [dirty, onDirty]);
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
      setConfirming(null);
    }
  };
  const typed = priceFromText(text, options.min, options.max);
  // With a limit on changes the tutor confirms first (the confirmation shows the figures); with none, saving is one step as before.
  const ask = (what: 'price' | 'level') => {
    if (what === 'price' && typed === null) return;
    if (options.changeDays > 0) setConfirming(what);
    else void save(what === 'level' ? null : typed);
  };
  return (
    <PriceSliderView
      options={options}
      text={text}
      busy={busy}
      note={note}
      onText={(t) => { setText(t); setNote(null); }}
      onSlide={(p) => { setText(String(p)); setNote(null); }}
      onSave={() => ask('price')}
      onLevel={() => ask('level')}
      confirming={confirming}
      onConfirm={() => void save(confirming === 'level' ? null : typed)}
      onCancel={() => setConfirming(null)}
    />
  );
};
