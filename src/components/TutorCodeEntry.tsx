import React, { useState } from 'react';
import { JOIN_COPY as COPY, OWN_CODE_PATTERN, joinMessage, joinTutorCode, type TutorCodesClient } from '../lib/tutorCodes';
import { LINK_CARD, LINK_INPUT, LINK_LABEL } from './LinkShell';

// A TUTOR'S OWN CODE, TYPED ON THAT TUTOR'S PAGE (PM lines 123 and 124, 30 Nov 2026). Shown only where the tutor has a code open to new families. A family
// whose next lessons are already discounted sees nothing new (one discount at a time). A word from a shared link (?discount=WORD) opens the box filled in;
// nothing is joined until the family taps Apply. The database decides everything; the price shown under it is asked again after a code is accepted.
export const TutorCodeEntry: React.FC<{
  client: TutorCodesClient; tutorId: string; name: string; discounted: boolean; onJoined: () => void; linkCode?: string | null;
}> = ({ client, tutorId, name, discounted, onJoined, linkCode }) => {
  const fromLink = linkCode && OWN_CODE_PATTERN.test(linkCode) ? linkCode.toUpperCase() : '';
  const [open, setOpen] = useState(fromLink !== '');
  const [code, setCode] = useState(fromLink);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ tone: 'good' | 'note'; text: string } | null>(null);

  // Already discounted and nothing said yet: the price box says what applies.
  if (discounted && !message) return null;

  const apply = async () => {
    if (!code.trim() || busy) return;
    setBusy(true);
    setMessage(null);
    const result = await joinTutorCode(client, code, tutorId);
    setMessage(joinMessage(result, name));
    setBusy(false);
    if (result.joined) onJoined();
  };

  return (
    <section className={`${LINK_CARD} space-y-2`} data-own-code>
      {!open && !message ? (
        <button type="button" onClick={() => setOpen(true)} className="min-h-11 text-sm font-bold text-[#15803D] underline underline-offset-2 cursor-pointer">
          {COPY.open(name)}
        </button>
      ) : (
        <>
          {message?.tone !== 'good' && (
            <form className="flex items-end gap-2" onSubmit={(e) => { e.preventDefault(); void apply(); }}>
              <div className="flex-1 min-w-0">
                <label className={LINK_LABEL} htmlFor="tutorDiscountCode">{COPY.label}</label>
                <input id="tutorDiscountCode" value={code} onChange={(e) => { setCode(e.target.value); setMessage(null); }} maxLength={32} autoCapitalize="characters" autoComplete="off" spellCheck={false} className={LINK_INPUT} />
              </div>
              <button type="submit" disabled={busy || !code.trim()} className="min-h-11 px-4 rounded-xl bg-[#0F172A] text-white text-sm font-bold cursor-pointer disabled:opacity-50">
                {busy ? COPY.applying : COPY.apply}
              </button>
            </form>
          )}
          {message && (
            <p role="status" data-own-code-answer={message.tone} className={`text-sm font-semibold ${message.tone === 'good' ? 'text-[#166534]' : 'text-slate-700'}`}>{message.text}</p>
          )}
        </>
      )}
    </section>
  );
};
