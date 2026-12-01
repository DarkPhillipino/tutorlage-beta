import React, { useEffect, useState } from 'react';
import { supabase } from '../lib/supabaseClient';
import { getErrorMessage } from '../lib/errors';
import { RECEIPT_COPY, type ReceiptDetails, fetchReceiptDetails, saveReceiptDetails } from '../lib/lessonReceipts';
import { ReceiptDetailsView } from './ReceiptDetailsView';

// On the Teaching page, only while the database says receipts are on (switched off: nothing is shown and nothing asked).
export const ReceiptDetailsCard: React.FC = () => {
  const [saved, setSaved] = useState<ReceiptDetails | null>(null);
  const [name, setName] = useState('');
  const [address, setAddress] = useState('');
  const [busy, setBusy] = useState(false);
  const [note, setNote] = useState<string | null>(null);
  const take = (next: ReceiptDetails | null) => {
    setSaved(next);
    if (next) {
      setName(next.name || next.accountName);
      setAddress(next.address);
    }
  };
  useEffect(() => {
    let cancelled = false;
    fetchReceiptDetails(supabase)
      .then((d) => { if (!cancelled) take(d); })
      .catch(() => undefined);
    return () => { cancelled = true; };
  }, []);
  if (!saved) return null;
  const save = async () => {
    setBusy(true);
    setNote(null);
    try {
      take(await saveReceiptDetails(supabase, name, address));
      setNote(RECEIPT_COPY.saved);
    } catch (e) {
      setNote(getErrorMessage(e, 'We could not save your details. Please try again.'));
    } finally {
      setBusy(false);
    }
  };
  return <ReceiptDetailsView saved={saved} name={name} address={address} busy={busy} note={note} onName={(v) => { setName(v); setNote(null); }} onAddress={(v) => { setAddress(v); setNote(null); }} onSave={save} />;
};
