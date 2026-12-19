import React, { useCallback, useEffect, useRef, useState } from 'react';
import { ArrowLeft, CircleCheck, Loader2 } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import {
  BUCKET, PART_WORDS, PRACTICAL_COPY as COPY, REQUIRED_SENTENCE, appealPractical, bookPart, competencyWords, curriculumWords, deleteRecording, fileProblem, latestPart, loadScreen, loadViews,
  partState, practicalError, registerDemonstration, sendFile, setTrainingConsent, uploadPath, videoSeconds, withdrawPractical,
  type ConsentText, type Practical, type PracticalCourse, type PracticalScreen,
} from '../lib/academyPractical';

// ACADEMY, Part B (PM line 222): the practical task, inside the Foundations page. Mobile first, plain words, the same colours as the rest of the Academy.
// The required-part sentence is shown before anything can be started; consent A is an unticked box that keeps the upload button off; consent B is a separate
// unticked box that is never needed. Nothing here mentions booking a lesson, paying or a learner.

const CARD = 'bg-white border border-[#E0E6ED] rounded-xl p-4 md:p-6 min-w-0';
const PRIMARY = 'inline-flex items-center justify-center gap-2 min-h-12 w-full sm:w-auto px-5 rounded-lg bg-[#00852E] hover:bg-[#006F29] text-white text-[15px] font-semibold cursor-pointer disabled:opacity-60 disabled:cursor-default';
const SECONDARY = 'inline-flex items-center justify-center gap-2 min-h-11 w-full sm:w-auto px-4 rounded-lg border border-[#008C32] bg-white hover:bg-[#F0FAF5] text-[#006F29] text-[14px] font-semibold cursor-pointer disabled:opacity-60 disabled:cursor-default';
const FIELD = 'w-full min-h-11 rounded-lg border border-[#CBD5E1] bg-white px-3 text-[16px] md:text-[15px] text-[#0D1728]';
const LABEL = 'block text-[14px] font-semibold text-[#0D1728] mb-1';
const NOTE = 'text-[14px] text-[#475569]';

const when = (iso: string) => new Date(iso).toLocaleString('en-ZA', { weekday: 'short', day: 'numeric', month: 'long', hour: '2-digit', minute: '2-digit', timeZone: 'Africa/Johannesburg' });

export type PracticalClient = typeof supabase;
type Run = (work: () => Promise<unknown>) => Promise<boolean>;

const Spinner = () => <Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" />;

const ConsentBlock: React.FC<{ text: ConsentText; checked: boolean; onChange: (v: boolean) => void; disabled?: boolean }> = ({ text, checked, onChange, disabled }) => (
  <fieldset className="rounded-lg border border-[#E0E6ED] p-3 md:p-4 space-y-2" data-consent={text.kind}>
    <legend className="px-1 text-[15px] font-bold text-[#0D1728]">{text.heading}{text.required ? '' : ' (optional)'}</legend>
    <p className="text-[14px] leading-6 text-[#1E293B] whitespace-pre-line">{text.short}</p>
    <details>
      <summary className="cursor-pointer min-h-11 flex items-center text-[14px] font-semibold text-[#006F29]">See more</summary>
      <dl className="space-y-2 pb-1">
        {text.details.map((d) => (
          <div key={d.title}>
            <dt className="text-[14px] font-semibold text-[#0D1728]">{d.title}</dt>
            <dd className="text-[14px] leading-6 text-[#334155] whitespace-pre-line">{d.text}</dd>
          </div>
        ))}
      </dl>
    </details>
    <label className="flex items-start gap-3 min-h-11 cursor-pointer">
      <input type="checkbox" className="mt-1 w-5 h-5 shrink-0 accent-[#00852E]" checked={checked} disabled={disabled} onChange={(e) => onChange(e.target.checked)} />
      <span className="text-[14px] leading-6 text-[#0D1728]">{text.tick}</span>
    </label>
  </fieldset>
);

const BookForm: React.FC<{ screen: Extract<PracticalScreen, { available: true }>; course: string; kind: Practical['kind']; busy: boolean; run: Run; client: PracticalClient }> = ({ screen, course, kind, busy, run, client }) => {
  const [subjectAt, setSubjectAt] = useState(0);
  const [grade, setGrade] = useState('');
  const [at, setAt] = useState('');
  const subject = screen.subjects[subjectAt];
  if (!subject) return <p className={NOTE}>{COPY.noSubjects}</p>;
  if (kind === 'demonstration' && !screen.upload_open) return <p className={NOTE}>Recorded demonstrations are not open yet.</p>;
  const chosen = subject.grades.includes(grade) ? grade : subject.grades[0] ?? '';
  const id = `${course}-${kind}`;
  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    void run(() => bookPart(client, { course, kind, subject: subject.key, curriculum: subject.curriculum, grade: chosen, when: kind === 'live_scenario' ? new Date(at).toISOString() : undefined }));
  };
  return (
    <form onSubmit={submit} className="space-y-3">
      <div className="grid sm:grid-cols-2 gap-3">
        <div>
          <label className={LABEL} htmlFor={`${id}-subject`}>Subject you will teach in it</label>
          <select id={`${id}-subject`} className={FIELD} value={subjectAt} onChange={(e) => setSubjectAt(Number(e.target.value))}>
            {screen.subjects.map((s, i) => <option key={`${s.key}|${s.curriculum}`} value={i}>{s.name} · {curriculumWords(s.curriculum)}</option>)}
          </select>
        </div>
        <div>
          <label className={LABEL} htmlFor={`${id}-grade`}>Grade</label>
          <select id={`${id}-grade`} className={FIELD} value={chosen} onChange={(e) => setGrade(e.target.value)}>
            {subject.grades.map((g) => <option key={g} value={g}>{g}</option>)}
          </select>
        </div>
        {kind === 'live_scenario' && (
          <div className="sm:col-span-2">
            <label className={LABEL} htmlFor={`${id}-when`}>Date and time (your time)</label>
            <input id={`${id}-when`} type="datetime-local" required className={FIELD} value={at} onChange={(e) => setAt(e.target.value)} />
          </div>
        )}
      </div>
      <button type="submit" className={PRIMARY} disabled={busy || !chosen || (kind === 'live_scenario' && !at)}>
        {busy && <Spinner />}{kind === 'live_scenario' ? 'Book the live scenario' : 'Start the demonstration'}
      </button>
    </form>
  );
};

const UploadForm: React.FC<{ screen: Extract<PracticalScreen, { available: true }>; submission: Practical; client: PracticalClient; onDone: () => Promise<unknown> }> = ({ screen, submission, client, onDone }) => {
  const consent = screen.consent ?? [];
  const a = consent.find((c) => c.kind === 'demonstration');
  const b = consent.find((c) => c.kind === 'reviewer_training');
  const [agreeA, setAgreeA] = useState(false);
  const [agreeB, setAgreeB] = useState(false);
  const [file, setFile] = useState<File | null>(null);
  const [problem, setProblem] = useState<string | null>(null);
  const [progress, setProgress] = useState<number | null>(null);
  const cancel = useRef<(() => void) | null>(null);
  const uploading = progress !== null;

  if (!screen.upload_open || !a) return <p className={NOTE}>Recorded demonstrations are not open yet.</p>;

  const choose = async (f: File | null) => {
    setFile(null);
    setProblem(null);
    if (!f) return;
    const wrong = fileProblem(f, await videoSeconds(f), screen.max_mb, screen.max_minutes);
    if (wrong) setProblem(wrong);
    else setFile(f);
  };

  const send = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!agreeA || !file) return;
    setProblem(null);
    setProgress(0);
    try {
      const { data } = await client.auth.getSession();
      const session = data.session;
      if (!session) throw new Error('Sign in again, then upload.');
      const path = uploadPath(session.user.id, submission.id, file.name);
      const signed = await client.storage.from(BUCKET).createSignedUploadUrl(path);
      if (signed.error || !signed.data) throw new Error('The video could not be uploaded just now. Open the page again and try once more.');
      const sending = sendFile(signed.data.signedUrl, file, { apikey: import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY, Authorization: `Bearer ${session.access_token}` }, setProgress);
      cancel.current = sending.cancel;
      await sending.done;
      cancel.current = null;
      await registerDemonstration(client, submission.id, path, a.version, agreeB && b ? b.version : null);
      await onDone();
    } catch (err) {
      setProblem((err as Error).message || practicalError(null));
    }
    setProgress(null);
  };

  return (
    <form onSubmit={send} className="space-y-3" data-upload>
      <p className="text-[15px] font-semibold text-[#0D1728]">{a.booking_notice?.includes(REQUIRED_SENTENCE) ? a.booking_notice : REQUIRED_SENTENCE}</p>
      <p className="rounded-xl bg-[#F8FAFC] border border-[#E0E6ED] px-4 py-3 text-[14px] text-[#334155]" data-practice-learner>{COPY.practiceLearner}</p>
      <ConsentBlock text={a} checked={agreeA} onChange={setAgreeA} disabled={uploading} />
      {b && <ConsentBlock text={b} checked={agreeB} onChange={setAgreeB} disabled={uploading} />}
      <div>
        <label className={LABEL} htmlFor={`video-${submission.id}`}>Your video (MP4, WebM or MOV, up to {screen.max_minutes} minutes and {screen.max_mb} MB)</label>
        <input id={`video-${submission.id}`} type="file" accept="video/mp4,video/webm,video/quicktime,.mp4,.webm,.mov" disabled={uploading}
          className="block w-full min-h-11 text-[14px] text-[#334155]" onChange={(e) => { void choose(e.target.files?.[0] ?? null); }} />
        <p className="mt-1 text-[13px] text-[#92400E] bg-[#FEF3C7] rounded-lg px-3 py-2">{COPY.dataWarning}</p>
      </div>
      {problem && <p role="alert" className="rounded-xl bg-[#FEF2F2] text-[#991B1B] px-4 py-3 text-[14px]">{problem}</p>}
      {uploading && (
        <div data-progress>
          <div className="flex justify-between text-[13px] text-[#475569] mb-1"><span>Uploading. Keep this page open.</span><span className="font-semibold text-[#0D1728]">{Math.round(progress * 100)}%</span></div>
          <div className="h-2 rounded-full bg-[#E2E8F0] overflow-hidden" role="progressbar" aria-label="Upload" aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(progress * 100)}>
            <div className="h-full bg-[#00852E] rounded-full" style={{ width: `${Math.round(progress * 100)}%` }} />
          </div>
        </div>
      )}
      <div className="flex flex-col sm:flex-row gap-3">
        <button type="submit" className={PRIMARY} disabled={!agreeA || !file || uploading}>{uploading && <Spinner />}Upload and send for review</button>
        {uploading && <button type="button" className={SECONDARY} onClick={() => cancel.current?.()}>Stop the upload</button>}
      </div>
    </form>
  );
};

const Recording: React.FC<{ item: Practical; busy: boolean; run: Run; client: PracticalClient; trainingText: ConsentText | undefined }> = ({ item, busy, run, client, trainingText }) => {
  const [views, setViews] = useState<{ at: string; who: string }[] | null>(null);
  const [confirming, setConfirming] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  return (
    <div className="rounded-lg border border-[#E0E6ED] p-3 md:p-4 space-y-3" data-recording={item.id}>
      <p className="text-[14px] font-semibold text-[#0D1728]">Your video, started {when(item.created_at)}</p>
      {item.delete_requested ? <p className={NOTE}>You asked for it to be deleted. It is removed within a day or so (later only while an appeal or an investigation is open).</p> : (
        <>
          <div className="flex flex-col sm:flex-row gap-2">
            <button type="button" className={SECONDARY} disabled={busy} onClick={() => { setProblem(null); loadViews(client, item.id).then(setViews).catch((e: Error) => setProblem(e.message)); }}>See when it was watched</button>
            {!confirming && <button type="button" className={SECONDARY} disabled={busy} onClick={() => setConfirming(true)}>Delete my video</button>}
          </div>
          {confirming && (
            <div className="rounded-lg bg-[#FEF3C7] px-3 py-3 space-y-2" role="alertdialog" aria-label="Delete my video">
              <p className="text-[14px] text-[#713F12]">{COPY.deleteWarning}</p>
              <div className="flex flex-col sm:flex-row gap-2">
                <button type="button" className={PRIMARY} disabled={busy} onClick={() => { void run(() => deleteRecording(client, item.id)).then(() => setConfirming(false)); }}>{busy && <Spinner />}Yes, delete it</button>
                <button type="button" className={SECONDARY} disabled={busy} onClick={() => setConfirming(false)}>Keep it</button>
              </div>
            </div>
          )}
          {trainingText && (
            <label className="flex items-start gap-3 min-h-11 cursor-pointer">
              <input type="checkbox" className="mt-1 w-5 h-5 shrink-0 accent-[#00852E]" checked={item.training_agreed} disabled={busy}
                onChange={(e) => { void run(() => setTrainingConsent(client, item.id, e.target.checked)); }} />
              <span className="text-[14px] leading-6 text-[#0D1728]">{trainingText.tick}</span>
            </label>
          )}
        </>
      )}
      {problem && <p role="alert" className="text-[14px] text-[#991B1B]">{problem}</p>}
      {views && (
        <ul className="text-[14px] text-[#334155] space-y-1" data-views>
          {views.length === 0 ? <li>Nobody has opened it yet.</li> : views.map((v) => <li key={v.at}>{when(v.at)}: {v.who === 'reviewer' ? 'a reviewer' : 'the Academy administrator'}</li>)}
        </ul>
      )}
    </div>
  );
};

const Part: React.FC<{ screen: Extract<PracticalScreen, { available: true }>; course: PracticalCourse; kind: Practical['kind']; busy: boolean; run: Run; client: PracticalClient; reload: () => Promise<unknown> }> = ({ screen, course, kind, busy, run, client, reload }) => {
  const item = latestPart(screen.practicals, course.code, kind);
  const state = partState(kind === 'demonstration' ? course.demonstration_passed : course.live_passed, item);
  const [again, setAgain] = useState(false);
  const [reason, setReason] = useState('');
  const appealId = `appeal-${item?.id ?? ''}`;
  return (
    <section className="border-t border-[#E0E6ED] pt-4 space-y-3" data-part={`${course.code}:${kind}`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h3 className="text-[16px] font-bold text-[#0D1728]">{kind === 'demonstration' ? COPY.demonstrationTitle : COPY.liveTitle}</h3>
        <span className={`inline-flex items-center gap-1.5 text-[13px] font-semibold rounded-full px-3 py-1 ${state === 'passed' ? 'bg-[#DCFCE7] text-[#166534]' : 'bg-[#F1F5F9] text-[#334155]'}`} data-part-state>
          {state === 'passed' && <CircleCheck className="w-4 h-4" aria-hidden="true" />}{PART_WORDS[state]}
        </span>
      </div>
      {kind === 'live_scenario' && state !== 'passed' && <p className={NOTE}>{COPY.liveIntro}</p>}
      {state === 'not_started' && <BookForm screen={screen} course={course.code} kind={kind} busy={busy} run={run} client={client} />}
      {state === 'upload' && item && (
        <>
          <UploadForm screen={screen} submission={item} client={client} onDone={reload} />
          <button type="button" className={SECONDARY} disabled={busy} onClick={() => { void run(() => withdrawPractical(client, item.id)); }}>Withdraw this attempt</button>
        </>
      )}
      {state === 'booked' && item && (
        <div className="space-y-2">
          <p className="text-[15px] text-[#0D1728]">{item.booked_for ? `Booked for ${when(item.booked_for)}.` : 'Booked.'}</p>
          {item.meeting_link
            ? <p className="text-[15px]"><a className="inline-flex items-center min-h-11 font-semibold text-[#006F29] underline break-all" href={item.meeting_link} target="_blank" rel="noopener noreferrer">Open the call link</a></p>
            : <p className={NOTE}>A reviewer will send you the link. You will get a message in your bell.</p>}
          <button type="button" className={SECONDARY} disabled={busy} onClick={() => { void run(() => withdrawPractical(client, item.id)); }}>Withdraw this booking</button>
        </div>
      )}
      {state === 'waiting' && <p className={NOTE}>With a reviewer. You will get a message in your bell when there is a result.</p>}
      {state === 'not_yet' && item && (
        <div className="space-y-3">
          {(item.weak_competencies?.length ?? 0) > 0 && <p className="text-[15px] text-[#0D1728]">To work on: {item.weak_competencies!.map(competencyWords).join(', ')}.</p>}
          {item.appeal && <p className={NOTE}>{item.appeal.status === 'decided' ? (item.appeal.outcome === 'dismissed' ? 'Your appeal was looked at by another reviewer. The result stands.' : 'Your appeal was decided.') : 'Your appeal is waiting for a reviewer who took no part in the result.'}</p>}
          {item.can_appeal && (
            <form className="space-y-2" onSubmit={(e) => { e.preventDefault(); void run(() => appealPractical(client, item.id, reason)).then((ok) => { if (ok) setReason(''); }); }}>
              <label className={LABEL} htmlFor={appealId}>Ask for another reviewer to look at it (at least 20 characters)</label>
              <textarea id={appealId} rows={4} maxLength={2000} value={reason} onChange={(e) => setReason(e.target.value)} className="w-full rounded-lg border border-[#CBD5E1] p-3 text-[16px] md:text-[15px]" />
              <button type="submit" className={SECONDARY} disabled={busy || reason.trim().length < 20}>Send my appeal</button>
            </form>
          )}
          {again ? <BookForm screen={screen} course={course.code} kind={kind} busy={busy} run={run} client={client} />
            : <button type="button" className={PRIMARY} onClick={() => setAgain(true)}>Try this part again</button>}
        </div>
      )}
    </section>
  );
};

// `client` is only for the tests; the app passes nothing.
export default function AcademyPractical({ onBack, client = supabase }: { onBack: () => void; client?: PracticalClient }) {
  const [screen, setScreen] = useState<PracticalScreen | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const reload = useCallback(async () => { setScreen(await loadScreen(client)); }, [client]);
  useEffect(() => { reload().catch((e: Error) => setError(e.message)); }, [reload]);

  const run: Run = async (work) => {
    setBusy(true);
    setError(null);
    let ok = true;
    try { await work(); await reload(); } catch (e) { ok = false; setError((e as Error).message); }
    setBusy(false);
    return ok;
  };

  const training = screen?.available ? (screen.consent ?? []).find((c) => c.kind === 'reviewer_training') : undefined;
  const recordings = screen?.available ? screen.practicals.filter((p) => p.kind === 'demonstration' && p.has_recording) : [];

  return (
    <div className="w-full max-w-[820px] mx-auto space-y-4" data-academy data-practical>
      <header>
        <button type="button" onClick={onBack} className="inline-flex items-center gap-1.5 min-h-11 text-[14px] font-semibold text-[#006F29] hover:underline">
          <ArrowLeft className="w-4 h-4" aria-hidden="true" /> Back to the courses
        </button>
        <h1 className="text-[24px] md:text-[26px] font-bold text-[#0D1728] leading-tight">{COPY.title}</h1>
      </header>
      {error && <p role="alert" className="rounded-xl bg-[#FEF2F2] text-[#991B1B] px-4 py-3 text-[14px]">{error}</p>}
      {!screen && !error && <p className="flex items-center gap-2 text-sm text-[#475569] py-10"><Loader2 className="w-5 h-5 animate-spin" aria-hidden="true" /> Loading…</p>}
      {screen && !screen.available && <div className={CARD}><p className="text-[15px] text-[#334155]">This is not open yet.</p></div>}
      {screen?.available && (
        <>
          <section className={`${CARD} space-y-2`}>
            <p className="text-[16px] font-bold text-[#0D1728]" data-required-sentence>{REQUIRED_SENTENCE}</p>
            <p className="text-[15px] text-[#334155]">{COPY.intro}</p>
          </section>
          {screen.courses.length === 0 && <div className={CARD}><p className="text-[15px] text-[#334155]">Pass a course’s knowledge check first. Its practical task then appears here.</p></div>}
          {screen.courses.map((c) => (
            <article key={c.code} className={`${CARD} space-y-4`} data-practical-course={c.code}>
              <div className="flex flex-wrap items-center justify-between gap-2">
                <h2 className="text-[19px] font-bold text-[#0D1728] break-words">{c.title}</h2>
                {c.practical_passed && <span className="inline-flex items-center gap-1.5 text-[13px] font-semibold rounded-full px-3 py-1 bg-[#DCFCE7] text-[#166534]"><CircleCheck className="w-4 h-4" aria-hidden="true" />Practical passed</span>}
              </div>
              {!c.practical_passed && (
                <>
                  <Part screen={screen} course={c} kind="demonstration" busy={busy} run={run} client={client} reload={reload} />
                  <Part screen={screen} course={c} kind="live_scenario" busy={busy} run={run} client={client} reload={reload} />
                </>
              )}
            </article>
          ))}
          {recordings.length > 0 && (
            <section className={`${CARD} space-y-3`} aria-labelledby="my-videos">
              <h2 id="my-videos" className="text-[19px] font-bold text-[#0D1728]">Your videos</h2>
              {recordings.map((p) => <Recording key={p.id} item={p} busy={busy} run={run} client={client} trainingText={training} />)}
            </section>
          )}
        </>
      )}
    </div>
  );
}
