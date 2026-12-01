import React, { useEffect, useState } from 'react';
import { Link2, MessageCircle } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import { fetchMyPublicProfile, type PublicPageClient } from '../lib/publicTutorPage';
import { whatsappShareLink } from '../lib/tutorCode';
import { siteUrl } from '../lib/siteUrl';
import {
  OWN_CODES_COPY as COPY, OWN_CODE_PATTERN, acceptTermsForCodes, changeOwnCode, createOwnCode, fetchCodePreview, fetchOwnCodes, ownCodeLink, ownCodeShareText, type CodePreview, type OwnCode, type OwnCodes, type TutorCodesClient,
} from '../lib/tutorCodes';

const db = supabase as unknown as TutorCodesClient & PublicPageClient;
const chip = (on: boolean) => `min-h-11 min-w-14 px-3 rounded-xl border text-xs font-bold cursor-pointer ${on ? 'bg-[#0F172A] border-[#0F172A] text-white' : 'bg-white border-slate-300 text-[#0F172A]'}`;
const small = 'min-h-11 px-3 rounded-lg bg-slate-100 hover:bg-slate-200 text-[#0F172A] text-xs font-bold cursor-pointer inline-flex items-center gap-1.5 disabled:opacity-60';
const label = 'block text-[11px] font-bold text-slate-600 mb-1';

// A TUTOR'S OWN DISCOUNT CODES, on the Teaching page (PM lines 123 and 124, 30 Nov 2026): make one (seeing first what the family pays and what the tutor
// receives), share it, switch it off or open it again, and see how often it has been used. Nothing shows while the feature is switched off, for anyone who is
// not a tutor, or on a database without it.
export const OwnDiscountCodes: React.FC<{ client?: TutorCodesClient & PublicPageClient }> = ({ client = db }) => {
  const [data, setData] = useState<OwnCodes | null>(null);
  const [page, setPage] = useState<string | null | undefined>(undefined); // the tutor's page address, for the link to share; null: the page is off
  const [word, setWord] = useState('');
  const [percent, setPercent] = useState<number | null>(null);
  const [lessons, setLessons] = useState(1);
  const [typed, setTyped] = useState('');          // a size typed by hand (where the database allows any size)
  const [asked, setAsked] = useState<CodePreview | null>(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [copied, setCopied] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    fetchOwnCodes(client).then((d) => {
      if (!live) return;
      setData(d);
      if (d) fetchMyPublicProfile(client).then((m) => { if (live) setPage(m?.isPublic ? m.code ?? null : null); });
    });
    return () => { live = false; };
  }, [client]);

  const listed = data?.preview.find((p) => p.percent === percent) ?? null;
  const askFor = data && data.maxPercent > 0 && percent !== null && !listed ? percent : null;
  useEffect(() => {
    if (askFor === null) return;
    let live = true;
    const timer = window.setTimeout(() => { fetchCodePreview(client, askFor).then((p) => { if (live) setAsked(p); }); }, 250);
    return () => { live = false; window.clearTimeout(timer); };
  }, [client, askFor]);

  if (!data) return null;
  const free = data.maxPercent > 0; // any size, with the fee secured when a lesson is booked
  const preview = listed ?? (asked && asked.percent === percent ? asked : null);
  const lessonsOk = Number.isInteger(lessons) && lessons >= 1 && lessons <= data.maxLessons;
  const ready = OWN_CODE_PATTERN.test(word.trim()) && !!preview && lessonsOk && !busy;
  const renewable = (c: OwnCode) => data.termsOk && (free ? c.percent <= data.maxPercent : data.percents.includes(c.percent)) && c.lessons <= data.maxLessons;

  const run = async (work: () => ReturnType<typeof createOwnCode>, done?: () => void) => {
    setBusy(true);
    setProblem(null);
    const result = await work();
    if ('problem' in result) setProblem(result.problem);
    else {
      if (result.codes) setData(result.codes);
      done?.();
    }
    setBusy(false);
  };
  const create = () => {
    if (!OWN_CODE_PATTERN.test(word.trim())) { setProblem(COPY.badCode); return; }
    if (!preview || !lessonsOk) return;
    void run(() => createOwnCode(client, word, preview.percent, lessons), () => { setWord(''); setPercent(null); setTyped(''); setLessons(1); });
  };
  const copy = (c: OwnCode, link: string) => {
    try {
      void navigator.clipboard?.writeText(link);
      setCopied(c.id);
      window.setTimeout(() => setCopied(null), 2500);
    } catch {
      setCopied(null);
    }
  };

  return (
    <div className="bg-white rounded-2xl p-4 border border-slate-200 space-y-3" data-own-codes>
      <h2 className="text-[11px] font-bold text-slate-500 uppercase tracking-wider">{COPY.title}</h2>
      <p className="text-xs text-slate-600">{free ? COPY.whatOpen : COPY.what}</p>
      <p className="text-xs text-slate-600">{COPY.where}</p>
      {page === null && data.canMake && <p className="text-xs font-semibold text-amber-800" data-own-codes-page-off>{COPY.pageOff}</p>}

      {data.codes.length === 0 ? (
        <p className="text-xs font-semibold text-[#0F172A]" data-own-codes-none>{data.canMake ? COPY.none : COPY.notYet}</p>
      ) : (
        <ul className="space-y-2">
          {data.codes.map((c) => {
            const link = page ? ownCodeLink(page, c.code) : null;
            return (
              <li key={c.id} className="border border-slate-200 rounded-xl p-3 space-y-1" data-own-code-row={c.state}>
                <p className="text-sm font-extrabold text-[#0F172A] tracking-wide break-all">{c.code}</p>
                <p className="text-xs text-slate-700">{COPY.line(c)}</p>
                <p className={`text-xs font-semibold ${c.state === 'open' ? 'text-[#166534]' : 'text-amber-800'}`}>{COPY.state(c)}</p>
                <p className="text-xs text-slate-600" data-own-code-use>{COPY.use(c)}</p>
                <div className="flex flex-wrap gap-2 pt-1">
                  {c.state === 'open' && link && (
                    <>
                      <button type="button" onClick={() => copy(c, link)} className={small}><Link2 className="w-3.5 h-3.5" aria-hidden="true" /> {copied === c.id ? COPY.copied : COPY.copy}</button>
                      <a href={whatsappShareLink(ownCodeShareText(c, link))} target="_blank" rel="noopener noreferrer" className={small}><MessageCircle className="w-3.5 h-3.5" aria-hidden="true" /> {COPY.whatsapp}</a>
                    </>
                  )}
                  {c.state === 'open' ? (
                    <button type="button" disabled={busy} onClick={() => void run(() => changeOwnCode(client, c.id, 'off'))} className={small}>{COPY.off}</button>
                  ) : data.canMake && renewable(c) && (
                    <button type="button" disabled={busy} onClick={() => void run(() => changeOwnCode(client, c.id, 'renew'))} className={small}>{COPY.renew(data.joinDays)}</button>
                  )}
                </div>
              </li>
            );
          })}
        </ul>
      )}

      {data.canMake && !data.termsOk && (
        <div className="space-y-2 border-t border-slate-200 pt-3" data-own-codes-accept>
          <p className="text-xs font-semibold text-[#0F172A]">{COPY.acceptFirst}</p>
          <p className="flex flex-wrap gap-x-3 text-xs">
            <a href={siteUrl('/terms')} target="_blank" rel="noopener noreferrer" className="inline-flex items-center min-h-11 font-bold text-[#15803D] underline">{COPY.acceptTerms}</a>
            <a href={siteUrl('/privacy')} target="_blank" rel="noopener noreferrer" className="inline-flex items-center min-h-11 font-bold text-[#15803D] underline">{COPY.acceptPrivacy}</a>
          </p>
          <button type="button" disabled={busy} onClick={() => void run(() => acceptTermsForCodes(client))} className="w-full min-h-11 rounded-xl bg-[#15803D] text-white text-sm font-bold cursor-pointer disabled:opacity-50">{busy ? COPY.accepting : COPY.accept}</button>
        </div>
      )}

      {data.canMake && data.termsOk && data.percents.length > 0 && (
        <form className="space-y-3 border-t border-slate-200 pt-3" onSubmit={(e) => { e.preventDefault(); create(); }} data-own-code-form>
          <div>
            <label className={label} htmlFor="ownCodeWord">{COPY.code}</label>
            <input id="ownCodeWord" value={word} onChange={(e) => { setWord(e.target.value); setProblem(null); }} maxLength={32} autoCapitalize="characters" autoComplete="off" spellCheck={false}
              className="w-full min-h-11 px-3 rounded-xl border border-slate-300 text-sm font-semibold uppercase" aria-describedby="ownCodeHint" />
            <p id="ownCodeHint" className="text-[11px] text-slate-600 mt-1">{COPY.codeHint}</p>
          </div>
          <fieldset>
            <legend className={label}>{COPY.size}</legend>
            <div className="flex flex-wrap gap-2">
              {data.percents.map((p) => <button key={p} type="button" aria-pressed={percent === p} onClick={() => { setPercent(p); setTyped(''); setProblem(null); }} className={chip(percent === p)}>{p}%</button>)}
            </div>
            {free && (
              <div className="mt-2">
                <label className={label} htmlFor="ownCodePercent">{COPY.otherSize}</label>
                <input id="ownCodePercent" value={typed} inputMode="numeric" maxLength={3} autoComplete="off"
                  onChange={(e) => {
                    const v = e.target.value.replace(/\D/g, '');
                    const n = Number(v);
                    setTyped(v); setProblem(null); setPercent(v && n >= 1 && n <= data.maxPercent ? n : null);
                  }}
                  className="w-24 min-h-11 px-3 rounded-xl border border-slate-300 text-sm font-semibold" />
                {typed && percent === null && <p className="text-[11px] font-semibold text-amber-800 mt-1" data-own-code-size-problem>{COPY.sizeRange(data.maxPercent)}</p>}
              </div>
            )}
          </fieldset>
          <fieldset>
            <legend className={label}>{COPY.lessons}</legend>
            {data.maxLessons <= 6 ? (
              <div className="flex flex-wrap gap-2">
                {Array.from({ length: data.maxLessons }, (_, i) => i + 1).map((n) => <button key={n} type="button" aria-pressed={lessons === n} onClick={() => setLessons(n)} className={chip(lessons === n)}>{n}</button>)}
              </div>
            ) : (
              <input aria-label={COPY.lessons} value={lessons || ''} inputMode="numeric" maxLength={4} autoComplete="off"
                onChange={(e) => { setLessons(Number(e.target.value.replace(/\D/g, ''))); setProblem(null); }}
                className="w-24 min-h-11 px-3 rounded-xl border border-slate-300 text-sm font-semibold" />
            )}
          </fieldset>
          {preview && (
            <div className="bg-[#FAF7F2] rounded-xl px-3 py-2 space-y-1" data-own-code-sum>
              <p className="text-sm font-bold text-[#0F172A]">{COPY.sum(preview, data.priceRand, data.shareRand)}</p>
              {preview.youPay > 0 && (
                <div data-own-code-owe>
                  <p className="text-xs font-semibold text-amber-800">{COPY.youPay(preview.youPay, data.balanceRand, preview.youHold)}</p>
                  <a href="/?view=wallet" className="inline-flex items-center min-h-11 text-xs font-bold text-[#15803D] underline underline-offset-2">{COPY.addMoney}</a>
                </div>
              )}
              {preview.familyPays === 0 && <p className="text-xs text-slate-700" data-own-code-uncounted>{COPY.notCounted}</p>}
            </div>
          )}
          <p className="text-[11px] text-slate-600">{COPY.terms(data.joinDays, data.useDays)}</p>
          <button type="submit" disabled={!ready} className="w-full min-h-11 rounded-xl bg-[#15803D] text-white text-sm font-bold cursor-pointer disabled:opacity-50">{busy ? COPY.creating : COPY.create}</button>
        </form>
      )}
      {problem && <p role="alert" className="text-xs font-bold text-rose-700" data-own-code-problem>{problem}</p>}
      <span role="status" aria-live="polite" className="sr-only">{copied ? COPY.copied : ''}</span>
    </div>
  );
};
