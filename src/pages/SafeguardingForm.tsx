import React, { useCallback, useEffect, useRef, useState } from 'react';
import { AlertCircle, Check, ExternalLink, FileText, Loader2, RotateCcw, Trash2, Upload } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import { useAuth } from '../lib/AuthContext';
import {
  COPY, DOC_STATUS_LABEL, MAX_FILES, MISSING_LABEL, NRSO_FORMS_URL, NRSO_INFO_URL, PROVINCES, REUSE_FROM, ROLE_LABEL, ROLE_REQUIRED, STATUS_LABEL, STEPS, TITLES,
  cleanNames, fileProblem, formatBytes, licenceProblem, loadForm, phoneProblem, postalCodeProblem, readStep, removeDocument, requestCorrection,
  respondCorrection, reuseDocument, saveParticulars, submitForm, uploadDocument, writeStep,
  type Address, type FormDocument, type FormState, type Particulars, type Role,
} from '../lib/safeguardingForm';
import { FullAuthorisation, SafeguardingAuthorisation } from '../components/SafeguardingAuthorisation';

// SAFEGUARDING PHASE 2 (PM line 187): /safeguarding, the tutor's five-step form, shown by App.tsx inside the tutor's frame (header, bell, sidebar).
// While safeguarding_form_open is OFF it tells App (onClosed), which shows "not found".
// Colours: cream and white (60), navy (30), green for the one main action (10). Notices are the bell only; nothing here pops up.
const card = 'bg-white border border-[#E5E7EB] rounded-2xl shadow-[0_2px_6px_rgba(15,23,42,0.08)]';
const input = 'w-full min-h-[44px] rounded-xl border border-[#CBD5E1] bg-white px-3 text-[15px] text-[#0F172A] focus:outline-none focus:ring-2 focus:ring-[#15803D] disabled:bg-[#F1F5F9] disabled:text-[#64748B]';
const label = 'block text-[14px] font-semibold text-[#0F172A] mb-1';
const primary = 'min-h-[44px] px-5 rounded-xl bg-[#15803D] hover:bg-[#166534] text-white text-[15px] font-semibold disabled:opacity-50 focus:outline-none focus-visible:ring-2 focus-visible:ring-[#15803D] focus-visible:ring-offset-2';
const secondary = 'min-h-[44px] px-4 rounded-xl border border-[#0F172A]/20 bg-white text-[#0F172A] text-[14px] font-semibold hover:bg-[#F8FAFC] disabled:opacity-50';
const ROLES: Role[] = ['CERTIFIED_IDENTITY_DOCUMENT', 'SAPS_69I_REPORT', 'NRSO_CLEARANCE', 'NCPR_CLEARANCE'];
const ADDRESS_PARTS: { key: keyof Address; label: string; optional?: boolean }[] = [
  { key: 'unit', label: 'Unit or complex (optional)', optional: true }, { key: 'street', label: 'Street address' }, { key: 'suburb', label: 'Suburb' },
  { key: 'city', label: 'City or town' }, { key: 'province', label: 'Province' }, { key: 'postal_code', label: 'Postal code' }, { key: 'country', label: 'Country' },
];

function Note({ tone = 'info', children }: { tone?: 'info' | 'warn' | 'error' | 'ok'; children: React.ReactNode }) {
  const style = tone === 'warn' ? 'bg-[#FFF5DF] text-[#925B12]' : tone === 'error' ? 'bg-[#FDECEC] text-[#B42318]' : tone === 'ok' ? 'bg-[#EDF3EE] text-[#166534]' : 'bg-[#F1F5F9] text-[#334155]';
  return <div role={tone === 'error' ? 'alert' : undefined} className={`rounded-xl px-4 py-3 text-[14px] leading-relaxed ${style}`}>{children}</div>;
}

export default function SafeguardingForm({ onBack, onClosed }: { onBack: () => void; onClosed: () => void }) {
  const { user } = useAuth();
  const [form, setForm] = useState<FormState | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [step, setStepState] = useState<number>(readStep());
  const [draft, setDraft] = useState<Particulars>({});
  const [save, setSave] = useState<'idle' | 'saving' | 'saved' | 'error'>('idle');
  const [saveError, setSaveError] = useState<string | null>(null);
  const pending = useRef<Partial<Particulars>>({});
  const timer = useRef<number | null>(null);

  const reload = useCallback(async () => {
    try {
      const f = await loadForm(supabase);
      setForm(f);
      if (f.particulars) setDraft((d) => ({ ...f.particulars, ...d, ...pending.current }));
      setLoadError(null);
    } catch (e) {
      setLoadError((e as Error).message);
    }
  }, []);
  useEffect(() => {
    void reload();
  }, [reload]);

  const setStep = (n: number) => {
    setStepState(n);
    writeStep(n);
    window.scrollTo({ top: 0 });
    void flush(n);
  };

  const flush = useCallback(async (atStep?: number) => {
    if (timer.current) window.clearTimeout(timer.current);
    timer.current = null;
    const changes = pending.current;
    pending.current = {};
    if (Object.keys(changes).length === 0 && atStep === undefined) return;
    setSave('saving');
    try {
      const r = await saveParticulars(supabase, changes, atStep ?? step);
      setDraft((d) => ({ ...d, saved_at: r.saved_at }));
      setSave('saved');
      setSaveError(null);
      if (!form?.case) void reload();
    } catch (e) {
      pending.current = { ...changes, ...pending.current };
      setSave('error');
      setSaveError((e as Error).message);
    }
  }, [step, form?.case, reload]);

  const change = (patch: Partial<Particulars>) => {
    setDraft((d) => ({ ...d, ...patch }));
    pending.current = { ...pending.current, ...patch };
    setSave('idle');
    if (timer.current) window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => void flush(), 900);
  };

  const closed = !!form && !form.open;
  useEffect(() => {
    if (closed) onClosed();
  }, [closed]);

  if (loadError && !form) {
    return <div className="max-w-[880px] mx-auto w-full py-8"><Note tone="error">{loadError}</Note></div>;
  }
  if (!form || !user || closed) {
    return (
      <div className="flex items-center justify-center py-24 text-[#64748B]">
        <Loader2 className="w-5 h-5 animate-spin mr-2" aria-hidden="true" /><span className="text-sm font-semibold">Loading…</span>
      </div>
    );
  }

  const submitted = !!form.particulars?.submitted_at;
  const openOfficer = (form.corrections ?? []).filter((c) => c.direction === 'officer_to_tutor' && c.status === 'OPEN');
  const particularsOpen = !submitted || openOfficer.some((c) => c.section === 'particulars');

  return (
      <div className="w-full max-w-[880px] mx-auto space-y-5" data-safeguarding-form>
        <header className="space-y-2">
          <button type="button" onClick={onBack} className="text-[14px] font-semibold text-[#15803D] hover:underline">← Back to profile and verification</button>
          <h1 className="text-[26px] sm:text-[30px] font-bold text-[#0F172A] leading-tight">{COPY.title}</h1>
          <p className="text-[15px] text-[#475569] leading-relaxed">{COPY.intro}</p>
          {form.case && (
            <p className="text-[13px] text-[#475569]">
              Reference <span className="font-semibold text-[#0F172A]">{form.case.reference}</span> · {STATUS_LABEL[form.case.status] ?? form.case.status}
            </p>
          )}
        </header>

        {openOfficer.length > 0 && <Corrections form={form} onDone={reload} />}

        <nav aria-label="Form steps" className={`${card} p-3 sm:p-4`}>
          <p className="text-[13px] font-semibold text-[#475569] mb-2" aria-live="polite">Step {step} of 5: {STEPS[step - 1]}</p>
          <ol className="grid grid-cols-5 gap-1.5">
            {STEPS.map((s, i) => (
              <li key={s}>
                <button type="button" onClick={() => setStep(i + 1)} aria-current={step === i + 1 ? 'step' : undefined}
                  className={`w-full min-h-[44px] rounded-lg text-[12px] sm:text-[13px] font-semibold px-1 ${step === i + 1 ? 'bg-[#0F172A] text-white' : 'bg-[#F1F5F9] text-[#334155] hover:bg-[#E2E8F0]'}`}>
                  <span className="sm:hidden">{i + 1}</span><span className="hidden sm:inline">{i + 1}. {s}</span>
                </button>
              </li>
            ))}
          </ol>
          <p className="text-[12px] text-[#64748B] mt-2 min-h-[18px]" aria-live="polite">
            {save === 'saving' ? 'Saving…' : save === 'saved' ? 'Saved' : save === 'error' ? <span className="text-[#B42318]">Not saved: {saveError} <button type="button" className="underline font-semibold" onClick={() => void flush()}>Try again</button></span> : draft.saved_at ? 'All changes saved' : ''}
          </p>
        </nav>

        {step === 1 && <StepPersonal form={form} onDone={reload} />}
        {step === 2 && <StepParticulars draft={draft} change={change} locked={!particularsOpen} />}
        {step === 3 && <StepDocuments form={form} reload={reload} />}
        {step === 4 && <StepAuthorisation form={form} reload={reload} next={() => setStep(5)} />}
        {step === 5 && <StepReview form={form} reload={async () => { await flush(); await reload(); }} goTo={setStep} />}

        <div className="flex justify-between gap-3">
          <button type="button" className={secondary} disabled={step === 1} onClick={() => setStep(step - 1)}>Back</button>
          {/* While there is an authorisation waiting on step 4, its own button is the only way on: a second "continue" under it would lead past it. */}
          {step < 5 && !(step === 4 && form.authorisation_text?.approved && !form.authorisation) && <button type="button" className={primary} onClick={() => setStep(step + 1)}>Save and continue</button>}
        </div>
      </div>
  );
}

function StepPersonal({ form, onDone }: { form: FormState; onDone: () => void }) {
  const a = form.account;
  const [asking, setAsking] = useState(false);
  const [text, setText] = useState('');
  const [msg, setMsg] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);
  const rows: [string, string][] = [
    ['Full names and surname', a?.full_name || 'Not on your account'],
    ['Date of birth', a?.date_of_birth ? `${a.date_of_birth}${a.age != null ? ` (age ${a.age})` : ''}` : 'Not on your account'],
    ['Email', a?.email || ''],
    ['Phone', a?.phone_number || ''],
    ['Identity', a?.identity_verified ? 'Verified' : 'Not yet verified'],
  ];
  return (
    <section className={`${card} p-5 space-y-4`}>
      <h2 className="text-[19px] font-bold text-[#0F172A]">Personal information</h2>
      <p className="text-[14px] text-[#475569]">This comes from your account. {COPY.noIdNumber}</p>
      <dl className="divide-y divide-[#E5E7EB]">
        {rows.map(([k, v]) => (
          <div key={k} className="py-2.5 grid sm:grid-cols-[220px_1fr] gap-1"><dt className="text-[14px] text-[#64748B]">{k}</dt><dd className="text-[15px] font-semibold text-[#0F172A] break-words">{v}</dd></div>
        ))}
      </dl>
      {msg && <Note tone={msg.tone}>{msg.text}</Note>}
      {!asking ? (
        <button type="button" className={secondary} onClick={() => setAsking(true)}>Ask Tutorlage to correct this</button>
      ) : (
        <div className="space-y-2">
          <label className={label} htmlFor="sg-correct">What is wrong?</label>
          <textarea id="sg-correct" rows={3} maxLength={1000} value={text} onChange={(e) => setText(e.target.value)} className={`${input} py-2`} />
          <div className="flex gap-2">
            <button type="button" className={primary} disabled={text.trim().length < 3} onClick={async () => {
              try { await requestCorrection(supabase, 'personal_information', text.trim()); setMsg({ tone: 'ok', text: 'Sent. Tutorlage will check it and tell you by a notice.' }); setAsking(false); setText(''); onDone(); }
              catch (e) { setMsg({ tone: 'error', text: (e as Error).message }); }
            }}>Send</button>
            <button type="button" className={secondary} onClick={() => setAsking(false)}>Cancel</button>
          </div>
        </div>
      )}
    </section>
  );
}

function AddressFields({ id, value, onChange, disabled }: { id: string; value: Address | null | undefined; onChange: (a: Address) => void; disabled: boolean }) {
  const v = value ?? {};
  const pc = postalCodeProblem(v.postal_code);
  return (
    <div className="grid sm:grid-cols-2 gap-3">
      {ADDRESS_PARTS.map((p) => (
        <div key={p.key} className={p.key === 'street' ? 'sm:col-span-2' : ''}>
          <label className={label} htmlFor={`${id}-${p.key}`}>{p.label}</label>
          {p.key === 'province' ? (
            <select id={`${id}-${p.key}`} disabled={disabled} className={input} value={v.province ?? ''} onChange={(e) => onChange({ ...v, province: e.target.value })}>
              <option value="">Choose</option>{PROVINCES.map((x) => <option key={x}>{x}</option>)}
            </select>
          ) : (
            <input id={`${id}-${p.key}`} disabled={disabled} className={input} maxLength={120} value={v[p.key] ?? ''}
              placeholder={p.key === 'country' ? 'South Africa' : undefined} autoComplete={p.key === 'postal_code' ? 'postal-code' : p.key === 'street' ? 'address-line1' : 'off'}
              aria-invalid={p.key === 'postal_code' && !!pc} onChange={(e) => onChange({ ...v, [p.key]: e.target.value })} />
          )}
          {p.key === 'postal_code' && pc && <p className="text-[13px] text-[#B42318] mt-1">{pc}</p>}
        </div>
      ))}
    </div>
  );
}

function StepParticulars({ draft, change, locked }: { draft: Particulars; change: (p: Partial<Particulars>) => void; locked: boolean }) {
  const names = draft.other_surnames ?? [];
  const aliases = draft.aliases ?? [];
  const cell = phoneProblem(draft.cell_number);
  const tel = phoneProblem(draft.telephone_number);
  const lic = licenceProblem(draft.drivers_licence_number);
  return (
    <section className={`${card} p-5 space-y-5`}>
      <h2 className="text-[19px] font-bold text-[#0F172A]">Particulars</h2>
      {locked && <Note tone="warn">Your information was submitted. To change it, ask Tutorlage for a correction on the first step.</Note>}
      <div className="grid sm:grid-cols-2 gap-4">
        <div>
          <label className={label} htmlFor="sg-title">Title</label>
          <select id="sg-title" disabled={locked} className={input} value={draft.title ?? ''} onChange={(e) => change({ title: e.target.value || null })}>
            <option value="">Choose</option>{TITLES.map((t) => <option key={t}>{t}</option>)}
          </select>
        </div>
        <div>
          <label className={label} htmlFor="sg-occ">Profession or trade</label>
          <input id="sg-occ" disabled={locked} className={input} maxLength={120} value={draft.occupation ?? ''} onChange={(e) => change({ occupation: e.target.value })} />
        </div>
        <div>
          <label className={label} htmlFor="sg-cell">Cell number</label>
          <input id="sg-cell" type="tel" inputMode="tel" autoComplete="tel" disabled={locked} className={input} value={draft.cell_number ?? ''} aria-invalid={!!cell} onChange={(e) => change({ cell_number: e.target.value })} />
          {cell && <p className="text-[13px] text-[#B42318] mt-1">{cell}</p>}
        </div>
        <div>
          <label className={label} htmlFor="sg-tel">Other telephone number (optional)</label>
          <input id="sg-tel" type="tel" inputMode="tel" disabled={locked} className={input} value={draft.telephone_number ?? ''} aria-invalid={!!tel} onChange={(e) => change({ telephone_number: e.target.value })} />
          {tel && <p className="text-[13px] text-[#B42318] mt-1">{tel}</p>}
        </div>
      </div>

      <fieldset className="space-y-2">
        <legend className={label}>Have you used any other surname, name, alias or nickname?</legend>
        <div className="flex gap-4">
          {[true, false].map((yes) => (
            <label key={String(yes)} className="flex items-center gap-2 min-h-[44px] text-[15px] text-[#0F172A]">
              <input type="radio" name="sg-other" disabled={locked} checked={draft.has_other_names === yes}
                onChange={() => change(yes ? { has_other_names: true } : { has_other_names: false, other_surnames: [], aliases: [] })} className="w-5 h-5 accent-[#15803D] shrink-0" />
              {yes ? 'Yes' : 'No'}
            </label>
          ))}
        </div>
        {draft.has_other_names && (
          <div className="grid sm:grid-cols-2 gap-4">
            {([['other_surnames', 'Other surnames', names], ['aliases', 'Aliases or nicknames', aliases]] as const).map(([key, title, list]) => (
              <div key={key} className="space-y-2">
                <p className="text-[14px] font-semibold text-[#0F172A]">{title}</p>
                {[...list, ''].slice(0, 10).map((n, i) => (
                  <input key={i} aria-label={`${title} ${i + 1}`} disabled={locked} className={input} maxLength={80} value={n}
                    onChange={(e) => { const next = [...list]; next[i] = e.target.value; change({ [key]: e.target.value ? next : cleanNames(next) } as Partial<Particulars>); }} />
                ))}
              </div>
            ))}
          </div>
        )}
      </fieldset>

      <div className="space-y-2">
        <label className={label} htmlFor="sg-lic">Driver's licence number</label>
        <input id="sg-lic" disabled={locked || !!draft.no_drivers_licence} className={input} maxLength={30} value={draft.drivers_licence_number ?? ''} aria-invalid={!!lic}
          onChange={(e) => change({ drivers_licence_number: e.target.value })} />
        {lic && <p className="text-[13px] text-[#B42318]">{lic}</p>}
        <label className="flex items-center gap-2 min-h-[44px] text-[15px] text-[#0F172A]">
          <input type="checkbox" disabled={locked} checked={!!draft.no_drivers_licence} className="w-5 h-5 accent-[#15803D] shrink-0"
            onChange={(e) => change(e.target.checked ? { no_drivers_licence: true, drivers_licence_number: null } : { no_drivers_licence: false })} />
          I do not have a driver's licence
        </label>
      </div>

      <fieldset className="space-y-3">
        <legend className="text-[16px] font-bold text-[#0F172A]">Residential address</legend>
        <AddressFields id="sg-res" disabled={locked} value={draft.residential_address} onChange={(a) => change({ residential_address: a })} />
      </fieldset>
      <fieldset className="space-y-3">
        <legend className="text-[16px] font-bold text-[#0F172A]">Postal address</legend>
        <label className="flex items-center gap-2 min-h-[44px] text-[15px] text-[#0F172A]">
          <input type="checkbox" disabled={locked} checked={!!draft.postal_same_as_residential} className="w-5 h-5 accent-[#15803D] shrink-0"
            onChange={(e) => change(e.target.checked ? { postal_same_as_residential: true, postal_address: null } : { postal_same_as_residential: false })} />
          Same as residential address
        </label>
        {!draft.postal_same_as_residential && <AddressFields id="sg-post" disabled={locked} value={draft.postal_address} onChange={(a) => change({ postal_address: a })} />}
      </fieldset>
    </section>
  );
}

type Busy = { role: Role; fraction: number; name: string; cancel: () => void } | null;
function StepDocuments({ form, reload }: { form: FormState; reload: () => Promise<void> }) {
  const [busy, setBusy] = useState<Busy>(null);
  const [errors, setErrors] = useState<Partial<Record<Role, { text: string; retry?: File }>>>({});
  const docs = form.documents ?? [];
  const token = async () => (await supabase.auth.getSession()).data.session?.access_token ?? '';
  const send = async (role: Role, file: File) => {
    const problem = fileProblem(file);
    if (problem) { setErrors((e) => ({ ...e, [role]: { text: problem } })); return; }
    setErrors((e) => ({ ...e, [role]: undefined }));
    const t = await token();
    const job = uploadDocument(t, role, file, (fraction) => setBusy((b) => (b ? { ...b, fraction } : b)));
    setBusy({ role, fraction: 0, name: file.name, cancel: job.cancel });
    try { await job.done; await reload(); }
    catch (e) { setErrors((x) => ({ ...x, [role]: { text: (e as Error).message, retry: file } })); }
    finally { setBusy(null); }
  };
  const remove = async (d: FormDocument) => {
    try { await removeDocument(await token(), d.id); await reload(); }
    catch (e) { setErrors((x) => ({ ...x, [d.role]: { text: (e as Error).message } })); }
  };
  const reuse = async (role: Role, id: string) => {
    try { await reuseDocument(supabase, id, role); await reload(); }
    catch (e) { setErrors((x) => ({ ...x, [role]: { text: (e as Error).message } })); }
  };
  const policeOnFile = (form.on_file ?? []).some((f) => f.type === 'police_clearance');
  return (
    <section className="space-y-4">
      {ROLES.map((role) => {
        const mine = docs.filter((d) => d.role === role);
        const fromSignUp = (form.on_file ?? []).filter((f) => f.type === REUSE_FROM[role] && !f.in_use);
        const err = errors[role];
        return (
          <article key={role} className={`${card} p-5 space-y-3`} data-doc-card={role}
            onDragOver={(e) => e.preventDefault()} onDrop={(e) => { e.preventDefault(); const f = e.dataTransfer.files?.[0]; if (f && !busy) void send(role, f); }}>
            <div className="flex items-start justify-between gap-3">
              <h2 className="text-[17px] font-bold text-[#0F172A]">{role === 'SAPS_69I_REPORT' ? COPY.saps69iHeading : ROLE_LABEL[role]}</h2>
              <span className={`shrink-0 text-[12px] font-semibold rounded-full px-2.5 py-1 ${ROLE_REQUIRED[role] ? 'bg-[#0F172A] text-white' : 'bg-[#F1F5F9] text-[#334155]'}`}>{ROLE_REQUIRED[role] ? 'Required' : 'If you have one'}</span>
            </div>
            {role === 'CERTIFIED_IDENTITY_DOCUMENT' && <p className="text-[14px] text-[#475569]">{form.account?.identity_verified ? COPY.identityVerified : COPY.identityNotVerified}</p>}
            {role === 'SAPS_69I_REPORT' && (
              <div className="space-y-2 text-[14px] text-[#475569]">
                <p>{COPY.saps69iText}</p>
                <p className="font-semibold text-[#0F172A]">{COPY.saps69iOfficial}</p>
                <ol className="list-decimal pl-5 space-y-1">{COPY.saps69iSteps.map((s) => <li key={s}>{s}</li>)}</ol>
                <p className="flex flex-wrap gap-x-4 gap-y-1">
                  <a className="inline-flex items-center gap-1 font-semibold text-[#15803D] underline" href={NRSO_INFO_URL} target="_blank" rel="noreferrer">Official NRSO instructions <ExternalLink className="w-3.5 h-3.5" aria-hidden="true" /></a>
                  <a className="inline-flex items-center gap-1 font-semibold text-[#15803D] underline" href={NRSO_FORMS_URL} target="_blank" rel="noreferrer">NRSO forms <ExternalLink className="w-3.5 h-3.5" aria-hidden="true" /></a>
                </p>
                <Note>{COPY.saps365Note}{policeOnFile ? ' Your SAPS 365 certificate from sign-up stays on your account; it is not needed here.' : ''}</Note>
              </div>
            )}
            {role === 'NRSO_CLEARANCE' && <p className="text-[14px] text-[#475569]">{COPY.nrsoCard}</p>}
            {role === 'NCPR_CLEARANCE' && <p className="text-[14px] text-[#475569]">{COPY.ncprCard}</p>}

            {mine.length > 0 && (
              <ul className="divide-y divide-[#E5E7EB] border border-[#E5E7EB] rounded-xl">
                {mine.map((d) => (
                  <li key={d.id} className="flex items-center gap-3 px-3 py-2.5">
                    <FileText className="w-5 h-5 text-[#64748B] shrink-0" aria-hidden="true" />
                    <div className="flex-1 min-w-0">
                      <p className="text-[14px] font-semibold text-[#0F172A] truncate">{d.file_name}</p>
                      <p className="text-[12px] text-[#64748B]">{[DOC_STATUS_LABEL[d.status] ?? d.status, formatBytes(d.bytes), d.reused ? 'from your account' : ''].filter(Boolean).join(' · ')}</p>
                    </div>
                    {d.status !== 'verified' && (
                      <button type="button" aria-label={`Remove ${d.file_name}`} className="min-w-[44px] min-h-[44px] flex items-center justify-center rounded-lg text-[#B42318] hover:bg-[#FDECEC]" onClick={() => void remove(d)}>
                        <Trash2 className="w-4 h-4" aria-hidden="true" />
                      </button>
                    )}
                  </li>
                ))}
              </ul>
            )}
            {fromSignUp.length > 0 && mine.length === 0 && (
              <div className="flex flex-wrap items-center gap-2">
                <p className="text-[14px] text-[#475569]">You already gave this when you signed up.</p>
                <button type="button" className={secondary} onClick={() => void reuse(role, fromSignUp[0].id)}>Use the one on my account</button>
              </div>
            )}
            {busy?.role === role ? (
              <div className="space-y-1" aria-live="polite">
                <p className="text-[13px] text-[#475569]">Uploading {busy.name}… {Math.round(busy.fraction * 100)}%</p>
                <div className="h-2 rounded-full bg-[#E5E7EB] overflow-hidden"><div className="h-full bg-[#15803D]" style={{ width: `${Math.round(busy.fraction * 100)}%` }} /></div>
                <button type="button" className="text-[13px] font-semibold underline text-[#334155]" onClick={busy.cancel}>Cancel</button>
              </div>
            ) : mine.length < MAX_FILES ? (
              <div className="flex flex-wrap gap-2">
                <label className={`${secondary} inline-flex items-center gap-2 cursor-pointer ${busy ? 'opacity-50 pointer-events-none' : ''}`}>
                  <Upload className="w-4 h-4" aria-hidden="true" /> {mine.length ? 'Add another file' : 'Choose a file'}
                  <input type="file" className="sr-only" accept=".pdf,.jpg,.jpeg,.png,application/pdf,image/jpeg,image/png" onChange={(e) => { const f = e.target.files?.[0]; e.target.value = ''; if (f) void send(role, f); }} />
                </label>
              </div>
            ) : <p className="text-[13px] text-[#475569]">You have added the most files for this document (5). Remove one to add another.</p>}
            <p className="text-[12px] text-[#64748B]">PDF, JPG or PNG, up to 10 MB a file, at most 5 files. On a phone you can choose a photo you took of the page.</p>
            {err && (
              <Note tone="error">
                <span className="inline-flex items-start gap-2"><AlertCircle className="w-4 h-4 mt-0.5 shrink-0" aria-hidden="true" />{err.text}</span>
                {err.retry && <button type="button" className="ml-2 inline-flex items-center gap-1 font-semibold underline" onClick={() => void send(role, err.retry as File)}><RotateCcw className="w-3.5 h-3.5" aria-hidden="true" />Try again</button>}
              </Note>
            )}
          </article>
        );
      })}
    </section>
  );
}

function StepAuthorisation({ form, reload, next }: { form: FormState; reload: () => Promise<void>; next: () => void }) {
  const text = form.authorisation_text;
  const done = form.authorisation;
  return (
    <section className={`${card} p-5 space-y-4`}>
      <h2 className="text-[19px] font-bold text-[#0F172A]">Safeguarding authorisation</h2>
      {!text ? (
        <Note tone="warn">The authorisation text is not available yet.</Note>
      ) : done ? (
        <>
          <Note tone="ok"><span className="inline-flex items-center gap-2"><Check className="w-4 h-4" aria-hidden="true" />You accepted version {done.version} as “{done.typed_full_name}” on {new Date(done.accepted_at).toLocaleString('en-ZA')}.</span></Note>
          {done.version === text.version && <FullAuthorisation text={text} />}
          <p className="text-[13px] text-[#475569]">You can read it again, or withdraw your consent, under Settings.</p>
        </>
      ) : !text.approved ? (
        <>
          <Note tone="warn">This wording is being finalised. You can accept it as soon as it is approved; everything else in the form can be done now.</Note>
          <FullAuthorisation text={text} />
        </>
      ) : (
        <SafeguardingAuthorisation text={text} onAccepted={async () => { await reload(); next(); }} />
      )}
    </section>
  );
}

function StepReview({ form, reload, goTo }: { form: FormState; reload: () => Promise<void>; goTo: (n: number) => void }) {
  const [err, setErr] = useState<string | null>(null);
  const [missing, setMissing] = useState<string[] | null>(null);
  const [sending, setSending] = useState(false);
  const docs = form.documents ?? [];
  const submitted = !!form.particulars?.submitted_at;
  const list = missing ?? form.missing ?? [];
  const stepOf = (m: string) => (['full_name', 'date_of_birth'].includes(m) ? 1 : m === 'certified_identity_document' ? 3 : m === 'authorisation' ? 4 : 2);
  return (
    <section className={`${card} p-5 space-y-4`}>
      <h2 className="text-[19px] font-bold text-[#0F172A]">Review and submit</h2>
      <ul className="space-y-2 text-[15px]">
        <li><span className="font-semibold">Personal information:</span> {form.account?.full_name ?? '—'}{form.account?.identity_verified ? ' (identity verified)' : ''}</li>
        <li><span className="font-semibold">Documents received:</span> {ROLES.filter((r) => docs.some((d) => d.role === r)).map((r) => ROLE_LABEL[r]).join(', ') || 'none yet'}</li>
        <li><span className="font-semibold">Still to come:</span> {ROLES.filter((r) => ROLE_REQUIRED[r] && !docs.some((d) => d.role === r)).map((r) => ROLE_LABEL[r]).join(', ') || 'nothing required'}</li>
        <li><span className="font-semibold">Authorisation:</span> {form.authorisation ? `accepted (version ${form.authorisation.version})` : 'not yet accepted'}</li>
        {/* "APPROVED" is about the pathway in the policy, never about this tutor: nothing here may read as ready or cleared. */}
        <li><span className="font-semibold">Screening checks this is for:</span> {(form.pathways ?? []).map((p) => `${p.type.startsWith('NRSO') ? 'NRSO (Form 8)' : 'Child Protection Register (Form 29)'}${p.status === 'APPROVED' ? '' : ' (not yet available)'}`).join(' and ') || '—'}</li>
      </ul>
      {list.length > 0 && !submitted && (
        <Note tone="warn">
          <p className="font-semibold mb-1">Still needed before you can submit:</p>
          <ul className="space-y-1">{list.map((m) => <li key={m}><button type="button" className="underline text-left min-h-[32px]" onClick={() => goTo(stepOf(m))}>{MISSING_LABEL[m] ?? m}</button></li>)}</ul>
        </Note>
      )}
      {submitted ? (
        <div className="space-y-2"><Note tone="ok">{COPY.submitted}</Note><Note>{COPY.pending}</Note></div>
      ) : (
        <>
          {err && <Note tone="error">{err}</Note>}
          <div className="flex flex-wrap gap-2">
            <button type="button" className={secondary} onClick={() => goTo(2)}>Edit personal particulars</button>
            <button type="button" className={secondary} onClick={() => goTo(3)}>Replace supporting document</button>
            <button type="button" className={secondary} onClick={() => goTo(4)}>Review authorisation</button>
          </div>
          <button type="button" className={primary} disabled={sending} onClick={async () => {
            setSending(true); setErr(null);
            try { const r = await submitForm(supabase); setMissing(r.submitted ? [] : r.missing ?? []); await reload(); } catch (e) { setErr((e as Error).message); } finally { setSending(false); }
          }}>Submit safeguarding information</button>
        </>
      )}
    </section>
  );
}

function Corrections({ form, onDone }: { form: FormState; onDone: () => void }) {
  const open = (form.corrections ?? []).filter((c) => c.direction === 'officer_to_tutor' && c.status === 'OPEN');
  const [text, setText] = useState<Record<string, string>>({});
  const [err, setErr] = useState<string | null>(null);
  return (
    <section className={`${card} p-5 space-y-3 border-[#925B12]/30`}>
      <h2 className="text-[17px] font-bold text-[#0F172A]">Tutorlage asked you to check</h2>
      {open.map((c) => (
        <div key={c.id} className="space-y-2">
          <Note tone="warn">{c.message}</Note>
          <label className={label} htmlFor={`sg-r-${c.id}`}>Your answer (after you have made the change)</label>
          <textarea id={`sg-r-${c.id}`} rows={2} maxLength={1000} className={`${input} py-2`} value={text[c.id] ?? ''} onChange={(e) => setText({ ...text, [c.id]: e.target.value })} />
          <button type="button" className={secondary} disabled={!(text[c.id] ?? '').trim()} onClick={async () => {
            try { await respondCorrection(supabase, c.id, (text[c.id] ?? '').trim()); onDone(); } catch (e) { setErr((e as Error).message); }
          }}>Send answer</button>
        </div>
      ))}
      {err && <Note tone="error">{err}</Note>}
    </section>
  );
}
