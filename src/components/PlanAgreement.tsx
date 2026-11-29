import React from 'react';
import { CONTACT_OPTIONS, PLAN_COPY as WORDS, kmProblem, planAgreement, travelPerVisit, type PlanChoices, type PlanTravel } from '../lib/monthlyPlan';
import { LINK_INPUT, LINK_LABEL } from './LinkShell';

export const planChoice = (on: boolean) =>
  `flex items-start gap-3 text-sm bg-[#FAF7F2] border rounded-xl px-3 py-3 cursor-pointer ${on ? 'border-[#0F172A]' : 'border-slate-200'}`;
const radio = 'mt-0.5 w-5 h-5 accent-[#15803D] shrink-0';

// WHERE (an approved tutor only): online or in person, neither pre-ticked, with the place, who must be there and what travel costs.
export const PlanWhere: React.FC<{ name: string; choices: PlanChoices; onChange: (c: PlanChoices) => void; disabled?: boolean; travel?: PlanTravel | null }> = ({ name, choices, onChange, disabled, travel = null }) => (
  <fieldset className="space-y-2" data-plan-where>
    <legend className="text-sm font-extrabold mb-1.5">{WORDS.where}</legend>
    <div className="grid grid-cols-2 gap-2">
      {(['online', 'in_person'] as const).map((m) => (
        <label key={m} className={`${planChoice(choices.mode === m)} font-bold`}>
          <input type="radio" name="planMode" checked={choices.mode === m} disabled={disabled} onChange={() => onChange({ ...choices, mode: m })} className={radio} />
          {m === 'online' ? WORDS.online : WORDS.inPerson}
        </label>
      ))}
    </div>
    <p className="text-xs text-slate-700" data-plan-travel>{travel ? WORDS.travelCharged(name, travel) : WORDS.travel(name)}</p>
    {choices.mode === 'in_person' && (
      <div className="space-y-2">
        <div>
          <label className={LINK_LABEL} htmlFor="planPlace">{WORDS.place}</label>
          <input id="planPlace" type="text" value={choices.place} maxLength={200} disabled={disabled} placeholder={WORDS.placeHint} onChange={(e) => onChange({ ...choices, place: e.target.value })} className={LINK_INPUT} />
        </div>
        {travel && (
          <div>
            <label className={LINK_LABEL} htmlFor="planKm">{WORDS.km}</label>
            <input id="planKm" type="text" inputMode="decimal" value={choices.km} maxLength={5} disabled={disabled} placeholder={WORDS.kmHint} onChange={(e) => onChange({ ...choices, km: e.target.value })} className={LINK_INPUT} />
            {choices.km.trim() !== '' && (
              <p className={`text-xs font-semibold mt-1 ${kmProblem(choices.km, travel) ? 'text-rose-700' : 'text-slate-700'}`} data-plan-km-answer role="status">
                {kmProblem(choices.km, travel) === 'missing' ? WORDS.kmMissing : kmProblem(choices.km, travel) === 'far' ? WORDS.kmFar(name, travel.limitKm)
                  : travelPerVisit(choices.km, travel) > 0 ? WORDS.travelEach(travelPerVisit(choices.km, travel), 1).split(',')[0] + '.' : WORDS.noTravel}
              </p>
            )}
          </div>
        )}
        <p className="text-xs text-slate-700">{WORDS.adultThere}</p>
      </div>
    )}
  </fieldset>
);

// The two contact choices of point 7, neither pre-ticked, with the number or app for direct contact.
export const PlanContact: React.FC<{ choices: PlanChoices; onChange: (c: PlanChoices) => void; disabled?: boolean; directOffered?: boolean; group?: string }> = ({ choices, onChange, disabled, directOffered = true, group = 'planContact' }) => (
  <div className="space-y-2 my-2" role="radiogroup" aria-label="Contact with the learner" data-plan-contact>
    {(['direct', 'parent'] as const).filter((c) => c === 'parent' || directOffered).map((c) => (
      <label key={c} className={planChoice(choices.contact === c)}>
        <input type="radio" name={group} checked={choices.contact === c} disabled={disabled} onChange={() => onChange({ ...choices, contact: c })} className={radio} />
        <span className="font-semibold">{CONTACT_OPTIONS[c]}</span>
      </label>
    ))}
    {choices.contact === 'direct' && directOffered && (
      <div>
        <label className={LINK_LABEL} htmlFor={`${group}Detail`}>{WORDS.detail}</label>
        <input id={`${group}Detail`} type="text" value={choices.detail} maxLength={80} disabled={disabled} onChange={(e) => onChange({ ...choices, detail: e.target.value })} className={LINK_INPUT} />
      </div>
    )}
  </div>
);

// The agreement the family accepts: page 2 of the manual agreement. For a tutor who is not approved, the earlier eight points with nothing to choose.
export const PlanAgreementText: React.FC<{
  listRand: number;
  visit: boolean;
  guardian: boolean;
  choices: PlanChoices;
  onChange: (c: PlanChoices) => void;
  disabled?: boolean;
}> = ({ listRand, visit, guardian, choices, onChange, disabled }) => (
  <ol className="list-decimal pl-5 space-y-2 text-xs leading-relaxed text-slate-800" data-plan-points>
    {planAgreement(listRand, visit).map((p) => (
      <li key={p.title}>
        <span className="font-bold">{p.title}</span> {p.contact && !guardian ? WORDS.contactForYourself : p.text}
        {p.contact && guardian && <PlanContact choices={choices} onChange={onChange} disabled={disabled} />}
        {p.after && <span className="block">{p.after}</span>}
      </li>
    ))}
  </ol>
);
