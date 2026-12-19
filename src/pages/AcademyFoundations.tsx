import React, { useCallback, useEffect, useState } from 'react';
import { ArrowLeft, BookOpen, Check, CircleCheck, ClipboardList, Loader2, RefreshCw } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import { ProgressBar } from '../components/ProgressBar';
import { MarkdownText } from '../lib/miniMarkdown';
import { AssessmentView } from './SafeguardingCourse';
import AcademyPractical from './AcademyPractical';
import {
  ACADEMY_COPY, completeUnit, courseState, isAdvanced, isFoundations, loadCourse, loadCourses, logEvent, nextUnit, progressOfRow,
  startAssessment, startReadiness, startReview, submitAssessment,
  type Attempt, type CourseList, type CourseRow, type CourseDetail, type Result, type Unit,
} from '../lib/academy';

// ACADEMY PHASE 1B (PM line 210 (2)): the Foundations page. A list of the courses with progress, the part reader, the knowledge check, the readiness
// check after a fail, the delayed review and the result with reasons. Behind the database switch academy_enabled: the calls answer "not available" while
// it is OFF, and nothing but a plain "not open yet" shows. Progress is saved by the server. Plain text only (no pictures, no sound, no video), so it is
// light on mobile data and nothing needs a caption; if a recorded item is ever added to a course it must come with its transcript.
// Colours 60/30/10: white and pale grey surfaces, navy text and headings, one green for the action.

const CARD = 'bg-white border border-[#E0E6ED] rounded-xl p-4 md:p-6 min-w-0';
const PRIMARY = 'inline-flex items-center justify-center gap-2 min-h-12 w-full sm:w-auto px-5 rounded-lg bg-[#00852E] hover:bg-[#006F29] text-white text-[15px] font-semibold cursor-pointer disabled:opacity-60 disabled:cursor-default';
const SECONDARY = 'inline-flex items-center justify-center gap-2 min-h-12 w-full sm:w-auto px-5 rounded-lg border border-[#008C32] bg-white hover:bg-[#F0FAF5] text-[#006F29] text-[15px] font-semibold cursor-pointer disabled:opacity-60 disabled:cursor-default';
const PROSE = 'text-[16px] md:text-[15px] leading-6 text-[#1E293B] space-y-3 break-words [&_h2]:text-[19px] [&_h2]:leading-7 [&_h2]:font-bold [&_h2]:text-[#0D1728] [&_h2]:pt-2 [&_h3]:text-[16px] [&_h3]:font-bold [&_h3]:text-[#0D1728] '
  + '[&_ul]:list-disc [&_ul]:pl-5 [&_ul]:space-y-1.5 [&_ol]:list-decimal [&_ol]:pl-5 [&_ol]:space-y-1.5 [&_blockquote]:border-l-4 [&_blockquote]:border-[#008C32] [&_blockquote]:bg-[#F0FAF5] [&_blockquote]:rounded-r-lg [&_blockquote]:px-4 [&_blockquote]:py-3 '
  + '[&_table]:w-full [&_table]:text-[14px] [&_th]:text-left [&_th]:font-bold [&_th]:border-b [&_th]:border-[#CBD5E1] [&_th]:py-2 [&_th]:pr-3 [&_td]:border-b [&_td]:border-[#E2E8F0] [&_td]:py-2 [&_td]:pr-3 [&_td]:align-top';

type Loaded = Extract<CourseDetail, { available: true }>;
type View =
  | { kind: 'unit'; id: string }
  | { kind: 'start' }
  | { kind: 'cards' }
  | { kind: 'check'; attempt: Attempt; route: 'course' | 'test_out' | 'readiness' | 'review' }
  | { kind: 'result'; result: Result }
  | { kind: 'passed' };

const fmtDay = (iso: string) => new Date(iso).toLocaleDateString('en-ZA', { day: 'numeric', month: 'long', timeZone: 'Africa/Johannesburg' });

const Frame: React.FC<{ onBack: () => void; backLabel: string; title: string; children: React.ReactNode }> = ({ onBack, backLabel, title, children }) => (
  <div className="w-full max-w-[1080px] mx-auto space-y-4" data-academy>
    <header>
      <button type="button" onClick={onBack} className="inline-flex items-center gap-1.5 min-h-11 text-[14px] font-semibold text-[#006F29] hover:underline">
        <ArrowLeft className="w-4 h-4" aria-hidden="true" /> {backLabel}
      </button>
      <h1 className="text-[24px] md:text-[26px] font-bold text-[#0D1728] leading-tight break-words">{title}</h1>
    </header>
    {children}
  </div>
);

const ErrorLine: React.FC<{ text: string | null }> = ({ text }) => (text ? <p role="alert" className="rounded-xl bg-[#FEF2F2] text-[#991B1B] px-4 py-3 text-[14px]">{text}</p> : null);

const STATE_WORDS: Record<ReturnType<typeof courseState>, string> = {
  done: 'Complete',
  practical: 'Knowledge check passed',
  in_progress: 'In progress',
  not_started: 'Not started',
};

const CourseListItem: React.FC<{ c: CourseRow; onOpen: (code: string) => void }> = ({ c, onOpen }) => {
  const state = courseState(c);
  const p = progressOfRow(c);
  return (
    <li className={`${CARD} flex flex-col gap-3 sm:flex-row sm:items-center`} data-academy-course={c.code}>
      <div className="flex-1 min-w-0 space-y-2">
        <h3 className="text-[17px] font-bold text-[#0D1728] leading-snug break-words">{c.title}</h3>
        <p className="text-[13px] text-[#475569]">About {c.minutes} minutes · {STATE_WORDS[state]}{c.reviews_due > 0 ? ` · ${c.reviews_due} quick ${c.reviews_due === 1 ? 'review' : 'reviews'} waiting` : ''}</p>
        <ProgressBar label="Progress" done={p.done} total={p.total} />
      </div>
      <button type="button" className={state === 'done' ? SECONDARY : PRIMARY} onClick={() => onOpen(c.code)}>
        {state === 'done' ? 'Open' : state === 'not_started' ? 'Start' : 'Continue'}
      </button>
    </li>
  );
};

const CourseListView: React.FC<{ list: Extract<CourseList, { available: true }>; onOpen: (code: string) => void; onPractical: () => void }> = ({ list, onOpen, onPractical }) => {
  const foundations = list.courses.filter((c) => isFoundations(c.code));
  const advanced = list.courses.filter((c) => isAdvanced(c.code));
  const doneCount = foundations.filter((c) => c.done).length;
  return (
    <div className="space-y-6">
      <section className={`${CARD} space-y-3`}>
        <p className="text-[15px] text-[#334155]">{ACADEMY_COPY.intro}</p>
        {foundations.length > 0 && <ProgressBar label="Courses complete" done={doneCount} total={foundations.length} />}
      </section>
      {list.courses.some((c) => c.knowledge_passed) && (
        <section className={`${CARD} flex flex-col gap-3 sm:flex-row sm:items-center`} data-practical-entry>
          <div className="flex-1 min-w-0">
            <h2 className="text-[17px] font-bold text-[#0D1728]">Your practical task</h2>
            <p className="text-[14px] text-[#475569]">{ACADEMY_COPY.practicalNext}</p>
          </div>
          <button type="button" className={PRIMARY} onClick={onPractical}>Open the practical task</button>
        </section>
      )}
      {foundations.length === 0 && advanced.length === 0 && <div className={CARD}><p className="text-[15px] text-[#334155]">The first courses are not open yet.</p></div>}
      {foundations.length > 0 && <ul className="space-y-3" aria-label="Foundations courses">{foundations.map((c) => <CourseListItem key={c.code} c={c} onOpen={onOpen} />)}</ul>}
      {advanced.length > 0 && (
        <section className="space-y-3" aria-labelledby="academy-advanced">
          <div>
            <h2 id="academy-advanced" className="text-[19px] font-bold text-[#0D1728]">{ACADEMY_COPY.advancedTitle}</h2>
            <p className="text-[14px] text-[#475569]">{ACADEMY_COPY.advancedIntro}</p>
          </div>
          <ul className="space-y-3">{advanced.map((c) => <CourseListItem key={c.code} c={c} onOpen={onOpen} />)}</ul>
        </section>
      )}
    </div>
  );
};

const UnitNav: React.FC<{ course: Loaded; view: View; onOpen: (v: View) => void }> = ({ course, view, onOpen }) => {
  const allRead = course.units.every((u) => !u.required || u.completed);
  const item = (on: boolean) => `w-full min-h-11 flex items-center gap-2.5 px-3 py-2 rounded-lg text-left text-[14px] leading-snug cursor-pointer disabled:cursor-default disabled:opacity-60 ${on ? 'bg-[#0D1728] text-white font-semibold' : 'text-[#1E293B] hover:bg-[#F1F5F9]'}`;
  const read = course.units.filter((u) => u.required && u.completed).length;
  const total = course.units.filter((u) => u.required).length;
  const checkOn = view.kind === 'start' || view.kind === 'check' || view.kind === 'result' || view.kind === 'cards' || view.kind === 'passed';
  return (
    <nav aria-label="Course parts" className={`${CARD} lg:w-[240px] lg:shrink-0 lg:self-start !p-3 space-y-2`}>
      <div className="px-1 pt-1"><ProgressBar label="Parts read" done={read} total={total} /></div>
      <ol className="space-y-1">
        {course.units.map((u) => {
          const on = view.kind === 'unit' && view.id === u.id;
          return (
            <li key={u.id}>
              <button type="button" className={item(on)} aria-current={on ? 'step' : undefined} onClick={() => onOpen({ kind: 'unit', id: u.id })}>
                {u.completed ? <CircleCheck className={`w-[18px] h-[18px] shrink-0 ${on ? 'text-white' : 'text-[#008C32]'}`} aria-label="Read" /> : <BookOpen className="w-[18px] h-[18px] shrink-0 opacity-60" aria-hidden="true" />}
                <span className="min-w-0 break-words">{u.sequence}. {u.title}</span>
              </button>
            </li>
          );
        })}
        <li>
          <button type="button" className={item(checkOn)} disabled={!allRead && !course.knowledge_passed && !course.can_test_out && !course.needs_readiness}
            onClick={() => onOpen(course.knowledge_passed ? { kind: 'passed' } : course.needs_readiness ? { kind: 'cards' } : { kind: 'start' })}>
            {course.knowledge_passed ? <CircleCheck className="w-[18px] h-[18px] shrink-0" aria-label="Passed" /> : <ClipboardList className="w-[18px] h-[18px] shrink-0 opacity-60" aria-hidden="true" />}
            <span>Knowledge check</span>
          </button>
        </li>
      </ol>
    </nav>
  );
};

const UnitView: React.FC<{ unit: Unit; count: number; busy: boolean; onDone: () => void }> = ({ unit, count, busy, onDone }) => (
  <article className={`${CARD} flex-1 max-w-[800px]`} data-academy-unit>
    <p className="text-[13px] font-semibold text-[#475569]">Part {unit.sequence} of {count} · about {unit.minutes} minutes</p>
    <h2 className="text-[22px] md:text-[26px] font-bold text-[#0D1728] leading-tight mt-1 mb-4 break-words">{unit.title}</h2>
    <div className={PROSE}><MarkdownText source={unit.content} /></div>
    <div className="border-t border-[#E0E6ED] mt-6 pt-4">
      <button type="button" className={PRIMARY} disabled={busy} onClick={onDone}>
        {busy ? <Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" /> : <Check className="w-4 h-4" aria-hidden="true" />}
        {unit.completed ? 'Continue' : 'I have read this. Continue'}
      </button>
    </div>
  </article>
);

const StartView: React.FC<{ course: Loaded; busy: boolean; onBegin: (route: 'course' | 'test_out') => void }> = ({ course, busy, onBegin }) => {
  const unitsDone = course.units.every((u) => !u.required || u.completed);
  return (
    <div className={`${CARD} flex-1 max-w-[800px] space-y-3`} data-academy-start>
      <h2 className="text-[22px] md:text-[26px] font-bold text-[#0D1728]">Knowledge check</h2>
      <p className="text-[15px] text-[#334155]">
        You need {course.pass_pct}% correct, and every question marked as important for a learner’s safety or wellbeing must be right. If you do not pass, you will be shown which topics to
        work on and a few short questions to show you are ready. There is no waiting time.
      </p>
      {unitsDone && <button type="button" className={PRIMARY} disabled={busy} onClick={() => onBegin('course')}>{busy && <Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" />} Start the knowledge check</button>}
      {!unitsDone && <p className="text-[14px] text-[#92400E] bg-[#FEF3C7] rounded-lg px-3 py-2">Read every part first.</p>}
      {course.can_test_out && !course.knowledge_passed && (
        <div className="border-t border-[#E0E6ED] pt-3 space-y-2">
          <p className="text-[14px] text-[#475569]">Already confident in this? You can take the same check without reading the parts.</p>
          <button type="button" className={SECONDARY} disabled={busy} onClick={() => onBegin('test_out')}>Skip ahead and take the check</button>
        </div>
      )}
    </div>
  );
};

const CardsView: React.FC<{ course: Loaded; busy: boolean; onReady: () => void }> = ({ course, busy, onReady }) => (
  <div className="flex-1 max-w-[800px] space-y-4" data-academy-cards>
    <div className={`${CARD} space-y-2`}>
      <h2 className="text-[22px] md:text-[26px] font-bold text-[#0D1728]">Topics to work on</h2>
      <p className="text-[15px] text-[#334155]">
        {course.last_attempt ? `You answered ${course.last_attempt.score} of ${course.last_attempt.total} correctly. ` : ''}
        Read the short cards below. Then answer a few fresh questions on the same topics. After that you can take the check again.
      </p>
    </div>
    {course.remediation.map((card) => (
      <article key={card.objective} className={CARD}>
        <h3 className="text-[17px] font-bold text-[#0D1728] mb-2 break-words">{card.title}</h3>
        <div className={PROSE}><MarkdownText source={card.content} /></div>
      </article>
    ))}
    <div className={CARD}>
      <button type="button" className={PRIMARY} disabled={busy} onClick={onReady}>{busy && <Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" />} I have read the cards. Show the questions</button>
    </div>
  </div>
);

const ResultView: React.FC<{ result: Result; busy: boolean; onNext: () => void; onCards: () => void; onBackToCourse: () => void; onPractical: () => void }> = ({ result, busy, onNext, onCards, onBackToCourse, onPractical }) => {
  const heading = result.route === 'review' ? 'Review finished'
    : result.route === 'readiness' ? (result.passed ? 'You are ready' : 'Not quite yet')
      : result.passed ? 'Knowledge check passed' : 'Not passed yet';
  const body = result.route === 'review' ? `You answered ${result.score} of ${result.total} correctly. A review is for practice and never changes your result.`
    : result.route === 'readiness' ? (result.passed ? `You answered ${result.score} of ${result.total} correctly. You can take the check again now, with new questions.`
      : `You answered ${result.score} of ${result.total} correctly. Read the cards once more, then try the questions again.`)
      : result.passed ? `You answered ${result.score} of ${result.total} correctly.`
        : `You answered ${result.score} of ${result.total} correctly. You need ${result.pass_pct}%${result.critical_passed ? '.' : ', and every question marked as important for safety or wellbeing must be right.'}`;
  return (
    <div className="flex-1 max-w-[800px] space-y-4" data-academy-result>
      <div className={`${CARD} space-y-3`}>
        {result.passed && result.route !== 'review' ? <CircleCheck className="w-9 h-9 text-[#008C32]" aria-hidden="true" /> : null}
        <h2 className="text-[22px] md:text-[26px] font-bold text-[#0D1728]">{heading}</h2>
        <p className="text-[15px] text-[#334155]">{body}</p>
        {result.practical_next && <p className="text-[14px] text-[#334155] bg-[#F0FAF5] rounded-lg px-3 py-2">{ACADEMY_COPY.practicalNext}</p>}
        <div className="flex flex-col sm:flex-row gap-3">
          {result.practical_next && <button type="button" className={PRIMARY} onClick={onPractical}>Open the practical task</button>}
          {(result.route === 'course' || result.route === 'test_out') && !result.passed && <button type="button" className={PRIMARY} disabled={busy} onClick={onCards}>See the topics to work on</button>}
          {result.route === 'readiness' && result.passed && <button type="button" className={PRIMARY} disabled={busy} onClick={onNext}>Take the knowledge check again</button>}
          {result.route === 'readiness' && !result.passed && <button type="button" className={PRIMARY} disabled={busy} onClick={onCards}>Back to the cards</button>}
          <button type="button" className={SECONDARY} onClick={onBackToCourse}>Back to the course</button>
        </div>
      </div>
      {result.wrong.length > 0 && <h3 className="text-[16px] font-bold text-[#0D1728]">Questions to look at again</h3>}
      {result.wrong.map((w) => (
        <div key={w.n} className={CARD}>
          <p className="text-[15px] font-semibold text-[#0D1728] break-words">{w.question}</p>
          <p className="text-[14px] text-[#334155] mt-2 break-words">{w.explanation}</p>
        </div>
      ))}
    </div>
  );
};

const PassedView: React.FC<{ course: Loaded; busy: boolean; onReview: (id: string) => void; onPractical: () => void }> = ({ course, busy, onReview, onPractical }) => (
  <div className={`${CARD} flex-1 max-w-[800px] space-y-3`} data-academy-passed>
    <CircleCheck className="w-10 h-10 text-[#008C32]" aria-hidden="true" />
    <h2 className="text-[22px] md:text-[26px] font-bold text-[#0D1728]">{course.done ? 'Course complete' : 'Knowledge check passed'}</h2>
    {!course.done && <p className="text-[15px] text-[#334155]">{ACADEMY_COPY.practicalNext}</p>}
    {!course.done && <button type="button" className={PRIMARY} onClick={onPractical}>Open the practical task</button>}
    {course.reviews_due.length > 0 && (
      <div className="border-t border-[#E0E6ED] pt-3 space-y-2">
        <h3 className="text-[16px] font-bold text-[#0D1728]">Quick reviews waiting</h3>
        <p className="text-[14px] text-[#475569]">{ACADEMY_COPY.reviewNote}</p>
        <div className="flex flex-col sm:flex-row gap-2">
          {course.reviews_due.map((r) => (
            <button key={r.id} type="button" className={SECONDARY} disabled={busy} onClick={() => onReview(r.id)}><RefreshCw className="w-4 h-4" aria-hidden="true" /> Review from {fmtDay(r.due_at)}</button>
          ))}
        </div>
      </div>
    )}
  </div>
);

const CourseView: React.FC<{ code: string; onList: () => void; onPractical: () => void }> = ({ code, onList, onPractical }) => {
  const [course, setCourse] = useState<CourseDetail | null>(null);
  const [view, setView] = useState<View | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const open = (v: View) => { setError(null); setView(v); window.scrollTo({ top: 0 }); };
  const entry = (c: Loaded): View => {
    if (c.knowledge_passed) return { kind: 'passed' };
    if (c.needs_readiness) return { kind: 'cards' };
    const next = nextUnit(c.units);
    return next ? { kind: 'unit', id: next.id } : { kind: 'start' };
  };
  const refresh = useCallback(async () => {
    const c = await loadCourse(supabase, code);
    setCourse(c);
    return c;
  }, [code]);

  useEffect(() => {
    let live = true;
    loadCourse(supabase, code)
      .then((c) => { if (!live) return; setCourse(c); if (c.available) setView(entry(c)); })
      .catch((e: Error) => live && setError(e.message));
    return () => { live = false; };
  }, [code]);

  const run = async (work: () => Promise<void>) => {
    setBusy(true);
    setError(null);
    try { await work(); } catch (e) { setError((e as Error).message); }
    setBusy(false);
  };

  if (!course) {
    return (
      <Frame onBack={onList} backLabel="Back to the courses" title={ACADEMY_COPY.title}>
        {error ? <ErrorLine text={error} /> : <p className="flex items-center gap-2 text-sm text-[#475569] py-10"><Loader2 className="w-5 h-5 animate-spin" aria-hidden="true" /> Loading…</p>}
      </Frame>
    );
  }
  if (!course.available || !view) {
    return (
      <Frame onBack={onList} backLabel="Back to the courses" title={ACADEMY_COPY.title}>
        <ErrorLine text={error} />
        <div className={CARD}><p className="text-[15px] text-[#334155]">This course is not open yet.</p></div>
      </Frame>
    );
  }

  const finishUnit = (u: Unit) => run(async () => {
    if (!u.completed) await completeUnit(supabase, u.id);
    const fresh = await refresh();
    if (!fresh.available) return;
    const after = fresh.units.find((x) => x.sequence > u.sequence && x.required && !x.completed) ?? nextUnit(fresh.units);
    open(after ? { kind: 'unit', id: after.id } : fresh.knowledge_passed ? { kind: 'passed' } : { kind: 'start' });
  });
  const begin = (route: 'course' | 'test_out') => run(async () => {
    const attempt = await startAssessment(supabase, code, route);
    open({ kind: 'check', attempt, route });
  });
  const beginReadiness = () => run(async () => {
    const attempt = await startReadiness(supabase, code);
    open({ kind: 'check', attempt, route: 'readiness' });
  });
  const beginReview = (id: string) => run(async () => {
    const attempt = await startReview(supabase, id);
    open({ kind: 'check', attempt, route: 'review' });
  });
  const send = (attempt: Attempt, answers: number[]) => run(async () => {
    const result = await submitAssessment(supabase, attempt.attempt_id, answers);
    await refresh();
    open({ kind: 'result', result });
  });
  const afterResult = async () => {
    const c = await refresh().catch(() => null);
    if (c && c.available) open(entry(c));
  };

  const current = view.kind === 'unit' ? course.units.find((u) => u.id === view.id) : undefined;
  const requiredCount = course.units.length;

  return (
    <Frame onBack={onList} backLabel="Back to the courses" title={course.title}>
      <ErrorLine text={error} />
      <div className="flex flex-col lg:flex-row gap-4 lg:gap-5">
        <UnitNav course={course} view={view} onOpen={open} />
        {current && <UnitView key={current.id} unit={current} count={requiredCount} busy={busy} onDone={() => finishUnit(current)} />}
        {view.kind === 'start' && <StartView course={course} busy={busy} onBegin={begin} />}
        {view.kind === 'cards' && <CardsView course={course} busy={busy} onReady={beginReadiness} />}
        {view.kind === 'check' && <AssessmentView attempt={view.attempt} busy={busy} onSubmit={(a) => send(view.attempt, a)} />}
        {view.kind === 'result' && (
          <ResultView result={view.result} busy={busy}
            onNext={() => begin('course')}
            onCards={() => { void afterResult(); }}
            onBackToCourse={() => { void afterResult(); }}
            onPractical={onPractical} />
        )}
        {view.kind === 'passed' && <PassedView course={course} busy={busy} onReview={beginReview} onPractical={onPractical} />}
      </div>
    </Frame>
  );
};

export default function AcademyFoundations({ onBack }: { onBack: () => void }) {
  const [list, setList] = useState<CourseList | null>(null);
  const [code, setCode] = useState<string | null>(null);
  const [practical, setPractical] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(() => {
    loadCourses(supabase).then(setList).catch((e: Error) => setError(e.message));
  }, []);
  useEffect(() => {
    load();
    void logEvent(supabase, 'academy_opened');
  }, [load]);

  const openPractical = () => { setCode(null); setPractical(true); window.scrollTo({ top: 0 }); };
  if (practical) return <AcademyPractical onBack={() => { setPractical(false); load(); window.scrollTo({ top: 0 }); }} />;
  if (code) return <CourseView key={code} code={code} onList={() => { setCode(null); load(); window.scrollTo({ top: 0 }); }} onPractical={openPractical} />;
  return (
    <Frame onBack={onBack} backLabel="Back to my dashboard" title={ACADEMY_COPY.title}>
      <ErrorLine text={error} />
      {!list && !error && <p className="flex items-center gap-2 text-sm text-[#475569] py-10"><Loader2 className="w-5 h-5 animate-spin" aria-hidden="true" /> Loading…</p>}
      {list && !list.available && <div className={CARD}><p className="text-[15px] text-[#334155]">This is not open yet.</p></div>}
      {list && list.available && <CourseListView list={list} onOpen={(c) => { setCode(c); window.scrollTo({ top: 0 }); }} onPractical={openPractical} />}
    </Frame>
  );
}
