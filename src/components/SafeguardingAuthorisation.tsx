import React, { useId, useState } from 'react';
import { supabase } from '../lib/supabaseClient';
import { COPY, acceptAuthorisation } from '../lib/safeguardingForm';
import type { AuthorisationText } from '../lib/safeguardingConsent';

// SAFEGUARDING AUTHORISATION (PM line 199 (e), authorisation PDF s4): short summary, the full text on request, two unticked boxes, one button.
// Used by step 4 of the form and by "Give authorisation again" in the account window. The typed full name stays (PM line 187: the record of
// acceptance is the ticks, the name, the version and the time).
const primary = 'min-h-[44px] px-5 rounded-xl bg-[#15803D] hover:bg-[#166534] text-white text-[15px] font-semibold disabled:opacity-50 focus:outline-none focus-visible:ring-2 focus-visible:ring-[#15803D] focus-visible:ring-offset-2';
const input = 'w-full min-h-[44px] rounded-xl border border-[#CBD5E1] bg-white px-3 text-[15px] text-[#0F172A] focus:outline-none focus:ring-2 focus:ring-[#15803D]';
const box = 'flex items-start gap-3 text-[15px] leading-relaxed text-[#0F172A]';

export function FullAuthorisation({ text, label = 'Read full safeguarding authorisation' }: { text: AuthorisationText; label?: string }) {
  const [open, setOpen] = useState(false);
  const id = useId();
  return (
    <div>
      <button type="button" aria-expanded={open} aria-controls={id} onClick={() => setOpen(!open)}
        className="min-h-[44px] inline-flex items-center gap-2 text-left text-[14px] font-semibold text-[#15803D] hover:underline">
        {label} <span aria-hidden="true">{open ? '−' : '+'}</span>
      </button>
      {open && (
        <div id={id} tabIndex={0} role="region" aria-label={text.title} data-authorisation-text
          className="max-h-[360px] overflow-y-auto rounded-xl bg-[#FAF7F2] border border-[#E5E7EB] p-4 text-[14px] leading-relaxed text-[#0F172A]">
          <p className="font-bold mb-3">{text.title}</p>
          <p className="whitespace-pre-line">{text.body}</p>
        </div>
      )}
    </div>
  );
}

export function SafeguardingAuthorisation({ text, onAccepted }: { text: AuthorisationText; onAccepted: () => void | Promise<void> }) {
  const [accurate, setAccurate] = useState(false);
  const [authorise, setAuthorise] = useState(false);
  const [name, setName] = useState('');
  const [err, setErr] = useState<string | null>(null);
  const [sending, setSending] = useState(false);
  const nameId = useId();
  return (
    <div className="space-y-4" data-authorisation>
      <div>
        <p className="text-[13px] font-semibold text-[#64748B]">Protecting our learning community</p>
        <p className="text-[15px] text-[#0F172A] mt-1">Authorise Tutorlage to coordinate the applicable safeguarding enquiries on your behalf, where legally permitted.</p>
        <ul className="mt-2 list-disc pl-5 space-y-1 text-[14px] text-[#334155]">
          <li>Submit necessary information to relevant authorities.</li>
          <li>Receive and assess legally permitted screening results.</li>
          <li>Determine your tutoring eligibility.</li>
          <li>Handle your information confidentially.</li>
        </ul>
      </div>
      <FullAuthorisation text={text} />
      <label className={box}><input type="checkbox" className="w-5 h-5 mt-0.5 accent-[#15803D] shrink-0" checked={accurate} onChange={(e) => setAccurate(e.target.checked)} />I confirm that my submitted information is accurate and complete.</label>
      <label className={box}><input type="checkbox" className="w-5 h-5 mt-0.5 accent-[#15803D] shrink-0" checked={authorise} onChange={(e) => setAuthorise(e.target.checked)} />I have read, understood and accept the safeguarding screening authorisation.</label>
      <div>
        <label className="block text-[14px] font-semibold text-[#0F172A] mb-1" htmlFor={nameId}>Type your full name</label>
        <input id={nameId} className={input} autoComplete="name" maxLength={160} value={name} onChange={(e) => setName(e.target.value)} />
      </div>
      <p className="text-[13px] text-[#475569]">{COPY.signatureNote} <a href="/privacy" target="_blank" rel="noreferrer" className="font-semibold text-[#15803D] underline">{COPY.privacy}</a></p>
      {err && <div role="alert" className="rounded-xl px-4 py-3 text-[14px] bg-[#FDECEC] text-[#B42318]">{err}</div>}
      <button type="button" className={primary} disabled={!accurate || !authorise || name.trim().length < 2 || sending} onClick={async () => {
        setSending(true); setErr(null);
        try { await acceptAuthorisation(supabase, text.version, name, accurate, authorise); await onAccepted(); }
        catch (e) { setErr((e as Error).message); }
        finally { setSending(false); }
      }}>Authorise screening and continue</button>
      <p className="text-[13px] text-[#475569]">Your screening documents and confidential findings will not be displayed on your public tutor profile.</p>
    </div>
  );
}
