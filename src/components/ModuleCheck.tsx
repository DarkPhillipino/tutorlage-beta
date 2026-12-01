import React, { useEffect, useState } from 'react';
import { type ScenarioQuestion, fetchModuleCheck, submitModuleCheck } from '../lib/tier1';
import { getErrorMessage } from '../lib/errors';

// The short check at the end of Module 7 (safeguarding) with the code of conduct tick. Every answer must be right; the database decides.
// Used on the Teach screen (Tier1Panel) and on the documents page of tutor sign-up (SafeguardingCard).
export const ModuleCheck: React.FC<{ onPassed: () => void }> = ({ onPassed }) => {
  const [questions, setQuestions] = useState<ScenarioQuestion[] | null>(null);
  const [answers, setAnswers] = useState<Record<number, number>>({});
  const [agree, setAgree] = useState(false);
  const [message, setMessage] = useState<string | null>(null);

  useEffect(() => {
    fetchModuleCheck().then(setQuestions).catch((e) => setMessage(getErrorMessage(e, 'Could not load the check.')));
  }, []);

  if (!questions) return <p className="text-slate-400">Loading the check…</p>;
  return (
    <div className="rounded-lg bg-slate-50 p-3 space-y-3">
      <p className="font-bold text-[#0F172A]">The check: what do you do first? Every answer must be right.</p>
      {questions.map((q) => (
        <fieldset key={q.id} className="space-y-1">
          <legend className="font-semibold text-[#0F172A] mb-1">{q.id}. {q.prompt}</legend>
          {q.options.map((o, i) => (
            <label key={i} className="flex items-start gap-2">
              <input type="radio" name={`mc${q.id}`} checked={answers[q.id] === i} onChange={() => setAnswers((a) => ({ ...a, [q.id]: i }))} className="mt-0.5" />
              <span>{o}</span>
            </label>
          ))}
        </fieldset>
      ))}
      <label className="flex items-start gap-2">
        <input type="checkbox" checked={agree} onChange={(e) => setAgree(e.target.checked)} className="mt-0.5" />
        <span>I have read Module 7 and I agree to follow Tutorlage's tutor code of conduct.</span>
      </label>
      {message && <p className="font-semibold text-amber-700">{message}</p>}
      <button
        disabled={Object.keys(answers).length < questions.length || !agree}
        onClick={async () => {
          setMessage(null);
          try {
            const r = await submitModuleCheck(answers, agree);
            if (r.passed) onPassed();
            else setMessage(`${r.right} of ${r.total} right. Read the module again and try once more.`);
          } catch (e) {
            setMessage(getErrorMessage(e, 'Could not check your answers.'));
          }
        }}
        className="text-xs font-bold px-3 py-1.5 rounded-lg bg-[#15803D] text-white disabled:opacity-50 cursor-pointer"
      >
        Check my answers
      </button>
    </div>
  );
};
