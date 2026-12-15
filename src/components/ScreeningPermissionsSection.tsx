import React, { useCallback, useEffect, useRef, useState } from 'react';
import { supabase } from '../lib/supabaseClient';
import { CONSENT_COPY, loadConsent, withdrawConsent, type ConsentState } from '../lib/safeguardingConsent';
import { FullAuthorisation, SafeguardingAuthorisation } from './SafeguardingAuthorisation';

// SAFEGUARDING (PM line 199 (b), (d)): "Privacy and screening permissions" in a tutor's account window. It shows for anyone who has accepted
// the authorisation, whether or not the form is open, and shows nothing at all for anyone else (or if the database does not know the call).
const secondary = 'min-h-[44px] px-4 rounded-xl border border-[#0F172A]/20 bg-white text-[#0F172A] text-[14px] font-semibold hover:bg-[#F8FAFC] disabled:opacity-50 focus:outline-none focus-visible:ring-2 focus-visible:ring-[#15803D]';
const navy = 'min-h-[44px] px-4 rounded-xl bg-[#0F172A] hover:bg-[#1E293B] text-white text-[14px] font-semibold disabled:opacity-50 focus:outline-none focus-visible:ring-2 focus-visible:ring-[#15803D] focus-visible:ring-offset-2';
const day = (iso: string | null) => (iso ? new Date(iso).toLocaleDateString('en-ZA', { day: 'numeric', month: 'long', year: 'numeric' }) : '');

export function ScreeningPermissionsSection() {
  const [state, setState] = useState<ConsentState | null>(null);
  const [asking, setAsking] = useState(false);
  const [again, setAgain] = useState(false);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const cancelRef = useRef<HTMLButtonElement>(null);

  const load = useCallback(async () => {
    try {
      setState(await loadConsent(supabase));
    } catch (e) {
      console.error('my_safeguarding_consent failed:', e);
      setState({ show: false });
    }
  }, []);
  useEffect(() => {
    void load();
  }, [load]);
  useEffect(() => {
    if (asking) cancelRef.current?.focus();
  }, [asking]);

  if (!state || !state.show) return null;
  const withdrawn = state.status === 'WITHDRAWN';

  const confirm = async () => {
    setBusy(true);
    setErr(null);
    try {
      setState(await withdrawConsent(supabase));
      setAsking(false);
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setBusy(false);
    }
  };

  return (
    <section className="bg-white rounded-2xl p-4 border border-slate-200 space-y-3 lg:col-span-2" aria-label={CONSENT_COPY.heading} data-screening-permissions>
      <h4 className="text-[15px] font-bold text-[#0F172A]">{CONSENT_COPY.heading}</h4>
      <dl className="text-[14px] text-[#334155] space-y-1">
        <div>
          <dt className="inline font-semibold text-[#0F172A]">Screening authorisation: </dt>
          <dd className="inline">{withdrawn ? `Withdrawn on ${day(state.withdrawn_at)}` : 'Authorisation provided'} | Version {state.version}.0</dd>
        </div>
        <div>
          <dt className="inline font-semibold text-[#0F172A]">Screening status: </dt>
          <dd className="inline">{state.screening}</dd>
        </div>
      </dl>
      <p className="text-[12px] text-[#64748B]">Accepted on {day(state.accepted_at)} as “{state.typed_full_name}”.</p>
      <FullAuthorisation text={{ version: state.version, title: state.title, body: state.body }} label="Read the authorisation you accepted" />

      {!withdrawn ? (
        <>
          <p className="text-[14px] text-[#334155]">{CONSENT_COPY.canWithdraw}</p>
          <button type="button" className={secondary} onClick={() => { setErr(null); setAsking(true); }}>Withdraw screening consent</button>
        </>
      ) : (
        <>
          <div className="rounded-xl bg-[#FFF5DF] text-[#925B12] px-4 py-3 text-[14px] leading-relaxed" data-review>
            {state.restricted
              ? CONSENT_COPY.restrictedMessage.map((line) => <p key={line} className="[&+p]:mt-2">{line}</p>)
              : <p>{state.review ? CONSENT_COPY.review[state.review] : ''}</p>}
          </div>
          {state.current && !again && (
            <button type="button" className={secondary} onClick={() => setAgain(true)}>Give authorisation again</button>
          )}
          {state.current && again && (
            <div className="border-t border-slate-200 pt-3">
              <SafeguardingAuthorisation text={state.current} onAccepted={async () => { setAgain(false); await load(); }} />
              <button type="button" className={`${secondary} mt-3`} onClick={() => setAgain(false)}>Not now</button>
            </div>
          )}
        </>
      )}

      {asking && (
        <div className="fixed inset-0 z-[60] flex items-center justify-center p-4 bg-slate-900/60" onClick={() => !busy && setAsking(false)}>
          <div role="alertdialog" aria-modal="true" aria-labelledby="withdraw-title" aria-describedby="withdraw-text"
            className="bg-white rounded-2xl w-full max-w-md max-h-[calc(100dvh-2rem)] overflow-y-auto p-5 space-y-4 shadow-2xl border border-slate-200"
            onClick={(e) => e.stopPropagation()}
            onKeyDown={(e) => { if (e.key === 'Escape' && !busy) { e.stopPropagation(); setAsking(false); } }}>
            <h5 id="withdraw-title" className="text-[18px] font-bold text-[#0F172A]">{CONSENT_COPY.dialogTitle}</h5>
            <p id="withdraw-text" className="text-[14px] leading-relaxed text-[#334155]">{CONSENT_COPY.dialogText}</p>
            <div className="grid sm:grid-cols-2 gap-4 text-[14px]">
              <div>
                <p className="font-semibold text-[#0F172A] mb-1">What this may affect</p>
                <ul className="list-disc pl-5 space-y-1 text-[#334155]">{CONSENT_COPY.mayAffect.map((x) => <li key={x}>{x}</li>)}</ul>
              </div>
              <div>
                <p className="font-semibold text-[#0F172A] mb-1">What will not automatically change</p>
                <ul className="list-disc pl-5 space-y-1 text-[#334155]">{CONSENT_COPY.notChanged.map((x) => <li key={x}>{x}</li>)}</ul>
              </div>
            </div>
            {err && <div role="alert" className="rounded-xl px-4 py-3 text-[14px] bg-[#FDECEC] text-[#B42318]">{err}</div>}
            <div className="flex flex-wrap justify-end gap-2">
              <button type="button" ref={cancelRef} className={secondary} disabled={busy} onClick={() => setAsking(false)}>Cancel</button>
              <button type="button" className={navy} disabled={busy} onClick={() => void confirm()}>Confirm withdrawal</button>
            </div>
          </div>
        </div>
      )}
    </section>
  );
}
