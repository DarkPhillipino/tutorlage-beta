import React, { useState } from 'react';
import { supabase } from '../lib/supabaseClient';
import { NO_CHOICES, PLAN_COPY as WORDS, contactReady, planCall, saParts, shortDate, type PlanChoices, type PlanClient, type PlanOffer, type PlanRequestView, type PlanView } from '../lib/monthlyPlan';
import { PlanContact } from './PlanAgreement';
import { OUTLINE_BUTTON } from './ConfirmBooking';
import { LINK_BUTTON, LINK_CARD, LINK_HEADING } from './LinkShell';

const client = supabase as unknown as PlanClient;

// One plan with a contact choice: what applies now, and "Change contact choice" (the parent may change it at any time).
const MyPlan: React.FC<{ plan: PlanView; directOffered: boolean; onChanged: () => void }> = ({ plan, directOffered, onChanged }) => {
  const [editing, setEditing] = useState(false);
  const [choices, setChoices] = useState<PlanChoices>(NO_CHOICES);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const save = async () => {
    setBusy(true);
    setProblem(null);
    const said = await planCall(client, 'set_plan_contact', { p_plan: plan.id, p_contact: choices.contact, p_detail: choices.contact === 'direct' ? choices.detail.trim() : null });
    setBusy(false);
    if (said) setProblem(said);
    else {
      setEditing(false);
      onChanged();
    }
  };
  return (
    <li className="border border-slate-200 rounded-xl px-3 py-3 space-y-1" data-my-plan>
      <p className="text-sm font-extrabold">{WORDS.planTitle(plan.learner, plan.subject)}</p>
      <p className="text-xs text-slate-700">{WORDS.planNext(plan.upcoming, plan.nextStart)}</p>
      {plan.mode && <p className="text-xs text-slate-700">{WORDS.planWhere(plan.mode, plan.place)}</p>}
      {plan.contact && <p className="text-xs font-semibold" data-my-contact>{WORDS.planContact(plan.contact, plan.contactDetail)}</p>}
      {plan.contact && !editing && (
        <button type="button" onClick={() => { setChoices(NO_CHOICES); setProblem(null); setEditing(true); }} className="text-xs font-bold text-[#15803D] underline py-1 cursor-pointer">{WORDS.changeContact}</button>
      )}
      {editing && (
        <div className="space-y-2">
          <PlanContact choices={choices} onChange={setChoices} disabled={busy} directOffered={directOffered} group={`contact-${plan.id}`} />
          {problem && <p role="alert" className="text-xs font-semibold text-rose-700">{problem}</p>}
          <button type="button" onClick={() => void save()} disabled={busy || !contactReady(choices)} className={LINK_BUTTON}>{WORDS.saveContact}</button>
          <button type="button" onClick={() => setEditing(false)} disabled={busy} className={OUTLINE_BUTTON}>{WORDS.keep}</button>
        </div>
      )}
    </li>
  );
};

// THE FAMILY'S OWN custom package requests and running plans with this tutor, above the booking form.
export const PlanMine: React.FC<{ name: string; offer: PlanOffer; onCheck: (r: PlanRequestView) => void; onChanged: () => void }> = ({ name, offer, onCheck, onChanged }) => {
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  if (offer.requests.length === 0 && offer.plans.length === 0) return null;
  const cancel = async (id: string) => {
    setBusy(true);
    setProblem(null);
    const said = await planCall(client, 'cancel_plan_request', { p_request: id });
    setBusy(false);
    if (said) setProblem(said);
    else onChanged();
  };
  return (
    <section className={`${LINK_CARD} space-y-3`} data-my-plans>
      <h2 className={LINK_HEADING}>{WORDS.mine(name)}</h2>
      {offer.requests.length > 0 && (
        <ul className="space-y-2">
          {offer.requests.map((r) => (
            <li key={r.id} className={`border rounded-xl px-3 py-3 space-y-2 ${r.status === 'accepted' ? 'border-[#15803D]' : 'border-slate-200'}`} data-my-request={r.status}>
              <p className="text-sm font-extrabold">{WORDS.requestTitle(r.starts.length, r.learner, r.travelRand > 0)}</p>
              <p className="text-xs text-slate-700">{r.starts.map((s) => `${shortDate(saParts(s).date)} ${saParts(s).time}`).join(', ')}</p>
              {offer.travel && r.mode === 'in_person' && r.travelRand > 0 && <p className="text-xs text-slate-700" data-my-travel>{WORDS.travelAsked(r.travelRand, r.travelPerVisit)}</p>}
              <p className="text-xs font-semibold">{WORDS.requestState(r.status, name)}</p>
              {r.status === 'accepted' && <button type="button" onClick={() => onCheck(r)} disabled={busy} className={LINK_BUTTON}>{WORDS.check}</button>}
              {(r.status === 'asked' || r.status === 'accepted') && <button type="button" onClick={() => void cancel(r.id)} disabled={busy} className={OUTLINE_BUTTON}>{WORDS.cancelRequest}</button>}
            </li>
          ))}
        </ul>
      )}
      {offer.plans.length > 0 && (
        <ul className="space-y-2">
          {offer.plans.map((p) => <MyPlan key={p.id} plan={p} directOffered={offer.contactAllowed} onChanged={onChanged} />)}
        </ul>
      )}
      {problem && <p role="alert" className="text-xs font-semibold text-rose-700">{problem}</p>}
    </section>
  );
};
