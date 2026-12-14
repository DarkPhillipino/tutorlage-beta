import React, { useEffect, useRef, useState } from 'react';
import { CheckCircle2, Loader2 } from 'lucide-react';
import {
  SUGGESTION_CATEGORIES, SUGGESTION_COPY, SUGGESTION_MAX_CHARS, sendSuggestion, suggestionLength, type SuggestionCategory, type SuggestionClient,
} from '../lib/platformSuggestions';

export interface SuggestionFormProps {
  // The database client (the app passes suggestionDb from lib/suggestionDb.ts; a test hands in a fake). Not imported here, so this file loads under Node.
  client: SuggestionClient;
  // The category already chosen when the form is shown (the person may change it).
  category?: SuggestionCategory;
  // The page the message is about; left out, the address of the page the form is on. Only its path is sent (platformSuggestions.ts).
  route?: string | null;
  // Changes when the person asks for the form again (a second press on a button of /support): the category is chosen again and a finished form reopens.
  asked?: number;
  // Called once, after the database has taken the message.
  onSent?: (category: SuggestionCategory) => void;
  // Test only: draw a given state without running the effects (server-rendered markup has no effects).
  initialText?: string;
  initialStatus?: 'writing' | 'sent';
  initialError?: string | null;
  initialReference?: string | null;
}

// The one form for a message to the team: category, text (up to 1,000 characters), Send, and a thank-you with the reference. Used by the box at the foot of the
// Learn and Teach screens and by /support. What a person writes is shown only inside the box they type in and is never put on the page as HTML. The text stays
// in the box when a send fails.
export const SuggestionForm: React.FC<SuggestionFormProps> = ({
  client,
  category = 'general',
  route,
  asked = 0,
  onSent,
  initialText = '',
  initialStatus = 'writing',
  initialError = null,
  initialReference = null,
}) => {
  const [chosen, setChosen] = useState<SuggestionCategory>(category);
  const [text, setText] = useState(initialText);
  const [status, setStatus] = useState<'writing' | 'sending' | 'sent'>(initialStatus);
  const [error, setError] = useState<string | null>(initialError);
  const [reference, setReference] = useState<string | null>(initialReference);
  const sendingRef = useRef(false);
  const used = suggestionLength(text);

  // Asked for again (a button of /support): choose that category and reopen a finished form. Not when the form first appears, where the state already holds
  // it: an effect run then can land after the person's own choice and overwrite it.
  const applied = useRef({ category, asked });
  useEffect(() => {
    if (applied.current.category === category && applied.current.asked === asked) return;
    applied.current = { category, asked };
    setChosen(category);
    setStatus((s) => (s === 'sent' ? 'writing' : s));
  }, [category, asked]);

  const handleSend = async () => {
    if (sendingRef.current) return;
    sendingRef.current = true;
    setStatus('sending');
    setError(null);
    const result = await sendSuggestion(client, { body: text, category: chosen, route: route ?? (typeof window === 'undefined' ? null : window.location.pathname) });
    sendingRef.current = false;
    // ('message' in result), not result.ok: this project's type check is not in strict mode, where the true/false split does not narrow.
    if ('message' in result) {
      setError(result.message);
      setStatus('writing');
    } else {
      setText('');
      setReference(result.reference);
      setStatus('sent');
      onSent?.(chosen);
    }
  };

  if (status === 'sent') {
    return (
      <div role="status" data-suggestion-sent className="mt-4">
        <p className="flex items-start gap-2 text-sm font-bold text-[#15803D]">
          <CheckCircle2 className="w-4 h-4 mt-0.5 shrink-0" aria-hidden="true" />
          <span>
            {SUGGESTION_COPY.thanks}
            {reference && <> {SUGGESTION_COPY.reference} <span data-suggestion-reference className="whitespace-nowrap">{reference}</span></>}
          </span>
        </p>
        <button
          type="button"
          onClick={() => setStatus('writing')}
          className="mt-1 min-h-11 text-xs font-bold text-slate-600 hover:text-[#0F172A] underline cursor-pointer"
        >
          {SUGGESTION_COPY.another}
        </button>
      </div>
    );
  }

  return (
    <div className="mt-4">
      <label htmlFor="platform-suggestion-category" className="block text-xs font-bold text-[#0F172A] mb-1.5">{SUGGESTION_COPY.categoryLabel}</label>
      <select
        id="platform-suggestion-category"
        value={chosen}
        onChange={(e) => setChosen(e.target.value as SuggestionCategory)}
        disabled={status === 'sending'}
        className="w-full sm:w-72 min-h-11 bg-white border border-slate-300 rounded-xl px-3 text-sm text-[#0F172A] focus:outline-none focus:ring-2 focus:ring-[#15803D]/20 disabled:opacity-60"
      >
        {SUGGESTION_CATEGORIES.map((c) => <option key={c.value} value={c.value}>{c.label}</option>)}
      </select>
      <p id="platform-suggestion-privacy" className="mt-3 text-xs text-slate-600">{SUGGESTION_COPY.privacy}</p>
      <label htmlFor="platform-suggestion-text" className="sr-only">{SUGGESTION_COPY.label}</label>
      <textarea
        id="platform-suggestion-text"
        value={text}
        onChange={(e) => setText(e.target.value)}
        maxLength={SUGGESTION_MAX_CHARS}
        rows={4}
        disabled={status === 'sending'}
        placeholder={SUGGESTION_COPY.placeholder}
        aria-describedby="platform-suggestion-privacy platform-suggestion-count"
        className="mt-1.5 w-full bg-[#FAF7F2] border border-slate-200 rounded-xl px-4 py-3 text-sm text-[#0F172A] placeholder:text-slate-500 focus:outline-none focus:ring-2 focus:ring-[#15803D]/20 resize-y disabled:opacity-60"
      />
      <p id="platform-suggestion-count" className="mt-1 text-right text-[11px] text-slate-500" aria-live="off">{used} / {SUGGESTION_MAX_CHARS}</p>
      {error && (
        <p role="alert" data-suggestion-error className="mt-2 text-xs font-semibold text-rose-600">{error}</p>
      )}
      <button
        type="button"
        onClick={handleSend}
        disabled={status === 'sending' || text.trim().length === 0}
        className="mt-2 inline-flex items-center justify-center gap-2 min-h-11 px-5 bg-[#15803D] hover:bg-[#166534] disabled:opacity-60 text-white text-sm font-bold rounded-xl cursor-pointer disabled:cursor-not-allowed"
      >
        {status === 'sending' && <Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" />}
        {status === 'sending' ? SUGGESTION_COPY.sending : SUGGESTION_COPY.button}
      </button>
    </div>
  );
};
