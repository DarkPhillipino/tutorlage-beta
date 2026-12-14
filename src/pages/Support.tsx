import React, { Suspense, lazy, useEffect, useRef, useState } from 'react';
import { Link, useLocation } from 'react-router-dom';
import { GraduationCap, History, Lightbulb, Megaphone, MessageSquare, UserPlus, type LucideIcon } from 'lucide-react';
import { AboutTopBar } from './AboutPublic';
import { Footer } from '../components/Footer';
import type { SuggestionFormProps } from '../components/SuggestionForm';
import { useAuth } from '../lib/AuthContext';
import { siteUrl } from '../lib/siteUrl';
import type { SuggestionCategory } from '../lib/platformSuggestions';
import { BUSINESS_INFO, SAFETY_EMAIL, SUPPORT_EMAIL } from '../lib/businessInfo';
import { RECOMMEND_PATH, SUPPORT_COPY, shareAddress, supportCards, type SupportAction } from '../lib/support';
import { countingRole, trackCommunity } from '../lib/communityAnalytics';

// The public /support address, "Help shape Tutorlage" (PM line 195, build plan section 5.7): the same navy top bar and site footer as /about. Anyone can read
// it. Sending a message needs a sign-in, as the Suggestions box always has (plan section 10).

// The form and the database client it needs are fetched only when a signed-in person asks for the form: a visitor who is not signed in downloads neither.
const SupportForm = lazy(async () => {
  const [{ SuggestionForm }, { suggestionDb }] = await Promise.all([import('../components/SuggestionForm'), import('../lib/suggestionDb')]);
  return { default: (props: Omit<SuggestionFormProps, 'client'>) => <SuggestionForm {...props} client={suggestionDb} /> };
});

const ICONS: Record<SupportAction, LucideIcon> = {
  spread_word: Megaphone,
  share_feedback: MessageSquare,
  learn_with_us: GraduationCap,
  recommend_tutor: UserPlus,
  suggest_feature: Lightbulb,
  follow_progress: History,
};

const FORM_TITLES: Partial<Record<SuggestionCategory, string>> = { feature: 'Suggest a feature', website_problem: 'Report a website problem' };

// What another page hands over when it sends a person here (the not-found page and the Help box): which category to open the form on, and the page it is about.
export interface SupportArrival {
  category?: SuggestionCategory;
  page?: string;
}

const solid = 'inline-flex items-center justify-center min-h-11 px-5 rounded-xl bg-[#15803D] hover:bg-[#166534] text-white text-sm font-bold text-center cursor-pointer';
const textLink = 'font-bold text-[#15803D] underline underline-offset-4 break-words';

export default function Support() {
  const { user, profile, loading } = useAuth();
  const { known, role } = countingRole({ loading, user, profile });
  const arrival = (useLocation().state ?? null) as SupportArrival | null;
  const [form, setForm] = useState<{ category: SuggestionCategory; route: string; asked: number } | null>(
    arrival?.category ? { category: arrival.category, route: arrival.page ?? '/support', asked: 0 } : null,
  );
  const [shared, setShared] = useState<{ action: SupportAction; copied: boolean; address: string } | null>(null);
  const formRef = useRef<HTMLElement>(null);

  // A press on "Share feedback" or "Suggest a feature" brings the form into view, so the person sees that something happened.
  const asked = form?.asked;
  useEffect(() => {
    if (asked === undefined) return;
    formRef.current?.scrollIntoView({ block: 'start' });
    formRef.current?.focus({ preventScroll: true });
  }, [asked, user?.id]);

  // Counted once the account is known (communityAnalytics.ts), so the role is right.
  useEffect(() => {
    if (known) trackCommunity('support_journey_viewed', 'support', role, { oncePerLoad: 'support' });
  }, [known, role]);

  const selected = (action: SupportAction) => trackCommunity('support_action_selected', 'support', role, { action });

  const openForm = (category: SuggestionCategory) => setForm((f) => ({ category, route: '/support', asked: (f?.asked ?? 0) + 1 }));

  const share = async (action: SupportAction, path: string) => {
    const address = siteUrl(path);
    setShared(null);
    selected(action);
    trackCommunity('platform_share_initiated', 'support', role, { action });
    const outcome = await shareAddress(address, 'Tutorlage', navigator);
    if (outcome === 'copied') trackCommunity('platform_link_copied', 'support', role, { action });
    if (outcome === 'copied' || outcome === 'failed') setShared({ action, copied: outcome === 'copied', address });
  };

  const button = (action: SupportAction, label: string) => {
    if (action === 'spread_word') return <button type="button" className={solid} onClick={() => void share(action, '/')}>{label}</button>;
    if (action === 'recommend_tutor') return <button type="button" className={solid} onClick={() => void share(action, RECOMMEND_PATH)}>{label}</button>;
    if (action === 'learn_with_us') return <Link className={solid} to={user ? '/' : '/login'} onClick={() => selected(action)}>{label}</Link>;
    if (action === 'follow_progress') return <Link className={solid} to="/updates" onClick={() => selected(action)}>{label}</Link>;
    const category: SuggestionCategory = action === 'suggest_feature' ? 'feature' : 'general';
    if (!user && !loading) {
      return (
        <>
          <Link className={solid} to="/login" onClick={() => selected(action)}>{SUPPORT_COPY.signInFirst}</Link>
          <p className="mt-2 text-xs text-slate-600">
            {SUPPORT_COPY.orWrite} <a className={textLink} href={`mailto:${SUPPORT_EMAIL}`}>{SUPPORT_EMAIL}</a>
          </p>
        </>
      );
    }
    return <button type="button" className={solid} disabled={loading} onClick={() => { selected(action); openForm(category); }}>{label}</button>;
  };

  return (
    <div className="min-h-screen bg-[#FAF7F2] flex flex-col">
      <AboutTopBar current={null} />
      <main className="flex-1">
        <div className="max-w-5xl mx-auto px-4 sm:px-6 py-10 sm:py-14">
          <h1 className="font-serif text-3xl sm:text-4xl leading-tight text-[#0F172A]">{SUPPORT_COPY.heading}</h1>
          <p className="mt-3 max-w-2xl text-base text-slate-700 leading-relaxed">{SUPPORT_COPY.intro}</p>

          <ul className="mt-8 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
            {supportCards().map((card) => {
              const Icon = ICONS[card.action];
              return (
                <li key={card.action} data-support-card={card.action} className="flex flex-col rounded-2xl border border-slate-200 bg-white p-6">
                  <Icon className="w-7 h-7 text-[#15803D]" aria-hidden="true" />
                  <h2 className="mt-3 text-lg font-extrabold text-[#0F172A]">{card.title}</h2>
                  <p className="mt-1 mb-4 text-sm text-slate-600 leading-relaxed">{card.line}</p>
                  <div className="mt-auto flex flex-col items-stretch sm:items-start">{button(card.action, card.button)}</div>
                  <div role="status">
                    {shared?.action === card.action && (shared.copied
                      ? <p data-link-copied className="mt-2 text-sm font-bold text-[#15803D]">{SUPPORT_COPY.linkCopied}</p>
                      : <p className="mt-2 text-xs text-slate-700">{SUPPORT_COPY.copyByHand} <span className="select-all break-all font-semibold">{shared.address}</span></p>)}
                  </div>
                </li>
              );
            })}
          </ul>

          {form && user && (
            <section ref={formRef} tabIndex={-1} aria-labelledby="support-form-title" data-support-form className="mt-8 scroll-mt-24 rounded-2xl border border-slate-200 bg-white p-6 sm:p-8 focus:outline-none">
              <h2 id="support-form-title" className="text-xl font-extrabold text-[#0F172A]">{FORM_TITLES[form.category] ?? 'Share feedback'}</h2>
              <div className="max-w-2xl">
                <Suspense fallback={<p className="mt-4 text-sm text-slate-600">Loading the form…</p>}>
                  <SupportForm
                    category={form.category}
                    route={form.route}
                    asked={form.asked}
                    onSent={(category) => trackCommunity(category === 'feature' ? 'feature_suggestion_submitted' : 'feedback_submitted', 'support', role)}
                  />
                </Suspense>
              </div>
            </section>
          )}

          <p data-support-urgent className="mt-10 border-t border-slate-200 pt-6 text-sm text-slate-700 leading-relaxed">
            {SUPPORT_COPY.urgentStart}{' '}
            <a className={textLink} href={`mailto:${SAFETY_EMAIL}`}>{SAFETY_EMAIL}</a> or{' '}
            <a className={textLink} href={`mailto:${SUPPORT_EMAIL}`}>{SUPPORT_EMAIL}</a>, or phone us
            {BUSINESS_INFO.phone && (
              <> on <a className={`${textLink} whitespace-nowrap`} href={`tel:${BUSINESS_INFO.phone.replace(/\s+/g, '')}`}>{BUSINESS_INFO.phone}</a></>
            )}
            .
          </p>
        </div>
      </main>
      <Footer flush />
    </div>
  );
}
