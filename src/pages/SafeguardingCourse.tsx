import React, { useCallback, useEffect, useState } from 'react';
import { ArrowLeft, BookOpen, Check, CircleCheck, ClipboardList, Loader2 } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import { ProgressBar } from '../components/ProgressBar';
import { MarkdownText } from '../lib/miniMarkdown';
import {
  completeModule, loadCourse, nextModule, progressOf, startAssessment, submitAssessment,
  type Attempt, type Course, type CourseModule, type Result,
} from '../lib/safeguardingCourse';

// SAFEGUARDING PHASE 5a (CEO source s48 to s60): the course a tutor reads and is assessed on. Progress is saved by the server, so it resumes on any device.
// The page shows nothing of the course until a version has been approved.

const CARD = 'bg-white border border-[#E0E6ED] rounded-xl p-4 md:p-6 min-w-0';
const PRIMARY = 'inline-flex items-center justify-center gap-2 min-h-12 w-full sm:w-auto px-5 rounded-lg bg-[#00852E] hover:bg-[#006F29] text-white text-[15px] font-semibold cursor-pointer disabled:opacity-60 disabled:cursor-default';
const SECONDARY = 'inline-flex items-center justify-center gap-2 min-h-12 w-full sm:w-auto px-5 rounded-lg border border-[#008C32] bg-white hover:bg-[#F0FAF5] text-[#006F29] text-[15px] font-semibold cursor-pointer';
// The module text: 16px on a phone, 15px from 768px, 24px lines; headings, lists, boxes and tables come from the Markdown reader.
const PROSE = 'text-[16px] md:text-[15px] leading-6 text-[#1E293B] space-y-3 break-words [&_h2]:text-[19px] [&_h2]:leading-7 [&_h2]:font-bold [&_h2]:text-[#0D1728] [&_h2]:pt-2 [&_h3]:text-[16px] [&_h3]:font-bold [&_h3]:text-[#0D1728] '
  + '[&_ul]:list-disc [&_ul]:pl-5 [&_ul]:space-y-1.5 [&_ol]:list-decimal [&_ol]:pl-5 [&_ol]:space-y-1.5 [&_blockquote]:border-l-4 [&_blockquote]:border-[#008C32] [&_blockquote]:bg-[#F0FAF5] [&_blockquote]:rounded-r-lg [&_blockquote]:px-4 [&_blockquote]:py-3 '
  + '[&_table]:w-full [&_table]:text-[14px] [&_th]:text-left [&_th]:font-bold [&_th]:border-b [&_th]:border-[#CBD5E1] [&_th]:py-2 [&_th]:pr-3 [&_td]:border-b [&_td]:border-[#E2E8F0] [&_td]:py-2 [&_td]:pr-3 [&_td]:align-top';

type Loaded = Extract<Course, { available: true }>;
type View = { kind: 'module'; id: string } | { kind: 'start' } | { kind: 'assessment'; attempt: Attempt } | { kind: 'result'; result: Result } | { kind: 'done' };

export const Frame: React.FC<{ onBack: () => void; title: string; children: React.ReactNode }> = ({ onBack, title, children }) => (
  <div className="w-full max-w-[1080px] mx-auto space-y-4" data-safeguarding-course>
    <header>
      <button type="button" onClick={onBack} className="inline-flex items-center gap-1.5 min-h-11 text-[14px] font-semibold text-[#006F29] hover:underline">
        <ArrowLeft className="w-4 h-4" aria-hidden="true" /> Back to profile and verification
      </button>
      <h1 className="text-[26px] font-bold text-[#0D1728] leading-tight break-words">{title}</h1>
    </header>
    {children}
  </div>
);

const ModuleNav: React.FC<{ course: Loaded; view: View; onOpen: (v: View) => void }> = ({ course, view, onOpen }) => {
  const allRead = course.modules.every((m) => m.completed);
  const item = (on: boolean) => `w-full min-h-11 flex items-center gap-2.5 px-3 py-2 rounded-lg text-left text-[14px] leading-snug cursor-pointer disabled:cursor-default disabled:opacity-60 ${on ? 'bg-[#0D1728] text-white font-semibold' : 'text-[#1E293B] hover:bg-[#F1F5F9]'}`;
  const progress = progressOf(course);
  return (
    <nav aria-label="Course modules" className={`${CARD} lg:w-[240px] lg:shrink-0 lg:self-start !p-3 space-y-2`}>
      <div className="px-1 pt-1"><ProgressBar label="Your progress" done={progress.done} total={progress.total} /></div>
      <ol className="space-y-1">
        {course.modules.map((m) => {
          const on = view.kind === 'module' && view.id === m.id;
          return (
            <li key={m.id}>
              <button type="button" className={item(on)} aria-current={on ? 'step' : undefined} onClick={() => onOpen({ kind: 'module', id: m.id })}>
                {m.completed ? <CircleCheck className={`w-[18px] h-[18px] shrink-0 ${on ? 'text-white' : 'text-[#008C32]'}`} aria-label="Read" /> : <BookOpen className="w-[18px] h-[18px] shrink-0 opacity-60" aria-hidden="true" />}
                <span className="min-w-0 break-words">{m.sequence}. {m.title}</span>
              </button>
            </li>
          );
        })}
        <li>
          <button type="button" className={item(view.kind === 'start' || view.kind === 'assessment' || view.kind === 'result' || view.kind === 'done')} disabled={!allRead}
            onClick={() => onOpen(course.completion?.current ? { kind: 'done' } : { kind: 'start' })}>
            {course.completion?.current ? <CircleCheck className="w-[18px] h-[18px] shrink-0" aria-label="Passed" /> : <ClipboardList className="w-[18px] h-[18px] shrink-0 opacity-60" aria-hidden="true" />}
            <span>Assessment</span>
          </button>
        </li>
      </ol>
    </nav>
  );
};

export const ModuleView: React.FC<{ module: CourseModule; count: number; busy: boolean; onDone: () => void }> = ({ module, count, busy, onDone }) => (
  <article className={`${CARD} flex-1 max-w-[800px]`} data-course-module>
    <p className="text-[13px] font-semibold text-[#475569]">Module {module.sequence} of {count} · about {module.minutes} minutes</p>
    <h2 className="text-[22px] md:text-[26px] font-bold text-[#0D1728] leading-tight mt-1 mb-4 break-words">{module.title}</h2>
    <div className={PROSE}><MarkdownText source={module.content} /></div>
    <div className="border-t border-[#E0E6ED] mt-6 pt-4">
      <button type="button" className={PRIMARY} disabled={busy} onClick={onDone}>
        {busy ? <Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" /> : <Check className="w-4 h-4" aria-hidden="true" />}
        {module.completed ? 'Continue' : 'I have read this. Continue'}
      </button>
    </div>
  </article>
);

export const AssessmentView: React.FC<{ attempt: Attempt; busy: boolean; onSubmit: (answers: number[]) => void }> = ({ attempt, busy, onSubmit }) => {
  const [chosen, setChosen] = useState<Record<number, number>>({});
  const answered = Object.keys(chosen).length;
  const all = answered === attempt.questions.length;
  return (
    <form className="flex-1 max-w-[800px] space-y-4" data-course-assessment onSubmit={(e) => { e.preventDefault(); if (all) onSubmit(attempt.questions.map((q) => chosen[q.n])); }}>
      {attempt.questions.map((q) => (
        <fieldset key={q.n} className={CARD}>
          <legend className="sr-only">Question {q.n}</legend>
          <p className="text-[16px] font-semibold text-[#0D1728] mb-3 break-words">{q.n}. {q.question}</p>
          <div className="space-y-2">
            {q.options.map((option, i) => (
              <label key={i} className={`flex items-center gap-3 min-h-12 px-3 py-2 rounded-lg border cursor-pointer text-[15px] leading-snug ${chosen[q.n] === i ? 'border-[#008C32] bg-[#F0FAF5]' : 'border-[#E0E6ED] bg-white hover:bg-[#F8FAFC]'}`}>
                <input type="radio" name={`q${q.n}`} className="w-4 h-4 accent-[#00852E] shrink-0" checked={chosen[q.n] === i} onChange={() => setChosen((c) => ({ ...c, [q.n]: i }))} />
                <span className="min-w-0 break-words">{option}</span>
              </label>
            ))}
          </div>
        </fieldset>
      ))}
      <div className={`${CARD} space-y-3`}>
        <ProgressBar label="Questions answered" done={answered} total={attempt.questions.length} />
        <button type="submit" className={PRIMARY} disabled={!all || busy}>
          {busy && <Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" />} Send my answers
        </button>
      </div>
    </form>
  );
};

export const ResultView: React.FC<{ result: Result; onAgain: () => void; onReview: () => void }> = ({ result, onAgain, onReview }) => (
  <div className="flex-1 max-w-[800px] space-y-4" data-course-result>
    <div className={CARD}>
      <h2 className="text-[22px] font-bold text-[#0D1728]">Not passed yet</h2>
      <p className="text-[15px] text-[#334155] mt-2">
        You answered {result.score} of {result.total} correctly. You need {result.pass_mark}
        {result.critical_passed ? '.' : ', and every question about a child’s safety must be right.'} You may try again as often as you like.
      </p>
      <div className="flex flex-col sm:flex-row gap-3 mt-4">
        <button type="button" className={PRIMARY} onClick={onAgain}>Try again</button>
        <button type="button" className={SECONDARY} onClick={onReview}>Read the modules again</button>
      </div>
    </div>
    {result.wrong.map((w) => (
      <div key={w.n} className={CARD}>
        <p className="text-[15px] font-semibold text-[#0D1728] break-words">{w.question}</p>
        <p className="text-[14px] text-[#334155] mt-2 break-words">{w.explanation}</p>
      </div>
    ))}
  </div>
);

// A certificate's dates always carry the year.
const fullDate = (iso: string) => new Date(iso).toLocaleDateString('en-ZA', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'Africa/Johannesburg' });

export const DoneView: React.FC<{ course: Loaded; onBack: () => void }> = ({ course, onBack }) => {
  const done = course.completion!;
  const rows: [string, string][] = [
    ['Completed on', fullDate(done.completed_at)],
    ['Course version', String(course.version)],
    ['Result', `${done.score} of ${done.total}`],
    ['Renew by', fullDate(done.renewal_due_at)],
  ];
  return (
    <div className={`${CARD} flex-1 max-w-[800px]`} data-course-done>
      <CircleCheck className="w-10 h-10 text-[#008C32]" aria-hidden="true" />
      <h2 className="text-[22px] md:text-[26px] font-bold text-[#0D1728] mt-3">Safeguarding training completed</h2>
      <p className="text-[15px] text-[#334155] mt-1">You have completed Tutorlage’s safeguarding and professional conduct course.</p>
      <dl className="mt-4 divide-y divide-[#E0E6ED] border-y border-[#E0E6ED]">
        {rows.map(([k, v]) => (
          <div key={k} className="flex justify-between gap-4 py-2.5 text-[14px]"><dt className="text-[#475569]">{k}</dt><dd className="font-semibold text-[#0D1728] text-right">{v}</dd></div>
        ))}
      </dl>
      <p className="text-[14px] text-[#334155] mt-4">This course is one requirement. Your checklist shows any others that remain.</p>
      <button type="button" className={`${PRIMARY} mt-4`} onClick={onBack}>See my checklist</button>
    </div>
  );
};

export default function SafeguardingCourse({ onBack }: { onBack: () => void }) {
  const [course, setCourse] = useState<Course | null>(null);
  const [view, setView] = useState<View | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    const c = await loadCourse(supabase);
    setCourse(c);
    return c;
  }, []);
  const open = (v: View) => { setError(null); setView(v); window.scrollTo({ top: 0 }); };

  useEffect(() => {
    let live = true;
    loadCourse(supabase)
      .then((c) => {
        if (!live) return;
        setCourse(c);
        if (c.available) {
          const next = nextModule(c.modules);
          setView(c.completion?.current ? { kind: 'done' } : next ? { kind: 'module', id: next.id } : { kind: 'start' });
        }
      })
      .catch((e: Error) => live && setError(e.message));
    return () => { live = false; };
  }, []);

  const run = async (work: () => Promise<void>) => {
    setBusy(true);
    setError(null);
    try { await work(); } catch (e) { setError((e as Error).message); }
    setBusy(false);
  };

  if (!course) {
    return (
      <Frame onBack={onBack} title="Safeguarding training">
        {error ? <p role="alert" className="rounded-xl bg-[#FEF2F2] text-[#991B1B] px-4 py-3 text-[14px]">{error}</p>
          : <p className="flex items-center gap-2 text-sm text-[#475569] py-10"><Loader2 className="w-5 h-5 animate-spin" aria-hidden="true" /> Loading…</p>}
      </Frame>
    );
  }
  if (!course.available || !view) {
    return (
      <Frame onBack={onBack} title="Safeguarding training">
        <div className={CARD}><p className="text-[15px] text-[#334155]">The course is not open yet.</p></div>
      </Frame>
    );
  }

  const finishModule = (m: CourseModule) => run(async () => {
    if (!m.completed) await completeModule(supabase, m.id);
    const fresh = await load();
    if (!fresh.available) return;
    const next = fresh.modules.find((x) => x.sequence > m.sequence && !x.completed) ?? nextModule(fresh.modules);
    open(next ? { kind: 'module', id: next.id } : fresh.completion?.current ? { kind: 'done' } : { kind: 'start' });
  });
  const begin = () => run(async () => open({ kind: 'assessment', attempt: await startAssessment(supabase) }));
  const send = (attempt: Attempt, answers: number[]) => run(async () => {
    const result = await submitAssessment(supabase, attempt.attempt_id, answers);
    await load();
    open(result.passed ? { kind: 'done' } : { kind: 'result', result });
  });
  const current = view.kind === 'module' ? course.modules.find((m) => m.id === view.id) : undefined;

  return (
    <Frame onBack={onBack} title={course.title}>
      {error && <p role="alert" className="rounded-xl bg-[#FEF2F2] text-[#991B1B] px-4 py-3 text-[14px]">{error}</p>}
      <div className="flex flex-col lg:flex-row gap-4 lg:gap-5">
        <ModuleNav course={course} view={view} onOpen={open} />
        {current && <ModuleView key={current.id} module={current} count={course.modules.length} busy={busy} onDone={() => finishModule(current)} />}
        {view.kind === 'start' && (
          <div className={`${CARD} flex-1 max-w-[800px]`} data-course-start>
            <h2 className="text-[22px] md:text-[26px] font-bold text-[#0D1728]">Assessment</h2>
            <p className="text-[15px] text-[#334155] mt-2">
              {course.questions_per_attempt} questions. You need {course.pass_mark} correct, and every question about a child’s safety must be right. You may try as often as you like.
            </p>
            {course.completion && !course.completion.current && <p className="text-[14px] text-[#92400E] bg-[#FEF3C7] rounded-lg px-3 py-2 mt-3">Your earlier completion has expired. Take the assessment again to renew it.</p>}
            <button type="button" className={`${PRIMARY} mt-4`} disabled={busy} onClick={begin}>
              {busy && <Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" />} Start the assessment
            </button>
          </div>
        )}
        {view.kind === 'assessment' && <AssessmentView attempt={view.attempt} busy={busy} onSubmit={(a) => send(view.attempt, a)} />}
        {view.kind === 'result' && <ResultView result={view.result} onAgain={begin} onReview={() => open({ kind: 'module', id: course.modules[0].id })} />}
        {view.kind === 'done' && course.completion && <DoneView course={course} onBack={onBack} />}
      </div>
    </Frame>
  );
}
