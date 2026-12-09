import React, { useEffect, useState } from 'react';
import { Calendar, CalendarDays, CircleCheck, Clock, FileText, Landmark, Pencil, ShieldCheck, TriangleAlert } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import { fetchMyPayoutAccount } from '../lib/queries';
import { formatSaDateTime } from '../lib/saTime';
import { FEATURES } from '../lib/features';
import { availabilityTiles, docRows, docSummary, type DocFact, type DocRow } from '../lib/teachingPageFacts';
import type { PayoutAccount, TutorAvailabilitySlot, TutorSession } from '../types';

// The summary cards on the right of the Teaching page (the CEO's specification, sections 13, 14, 16 and 17). Each shows the account's real facts and leads to the page's working editor
// through one button; none of them writes anything itself.

export const CARD = 'bg-white border border-[#E0E6ED] rounded-xl md:rounded-2xl p-3.5 md:p-4 min-w-0 shadow-[0_2px_5px_rgba(15,23,42,0.03),0_6px_16px_rgba(15,23,42,0.025)]';
export const PRIMARY_BUTTON = 'teaching-button inline-flex items-center justify-center gap-1.5 min-h-11 md:min-h-10 px-4 rounded-lg bg-[#00852E] hover:bg-[#006F29] text-white text-sm font-semibold cursor-pointer disabled:opacity-60';
export const SECONDARY_BUTTON = 'teaching-button inline-flex items-center justify-center gap-1.5 min-h-11 md:min-h-9 px-3.5 rounded-lg border border-[#008C32] bg-white hover:bg-[#F0FAF5] text-[#006F29] text-sm font-semibold cursor-pointer';

const HeadingRow: React.FC<{ icon: React.ComponentType<{ className?: string; strokeWidth?: number; 'aria-hidden'?: boolean | 'true' }>; title: string; right?: React.ReactNode }> = ({ icon: Icon, title, right }) => (
  <div className="flex items-center gap-2.5 mb-3">
    <Icon className="w-[22px] h-[22px] md:w-6 md:h-6 text-[#008C32] shrink-0" strokeWidth={2} aria-hidden="true" />
    <h2 className="flex-1 min-w-0 text-lg md:text-xl font-bold text-[#0D1728] leading-tight">{title}</h2>
    {right}
  </div>
);

// ---- Your Availability ----

export const AvailabilityCard: React.FC<{ availability: TutorAvailabilitySlot[]; onSetHours: () => void }> = ({ availability, onSetHours }) => {
  const tiles = availabilityTiles(availability);
  return (
    <section id="tutor-availability" className={`${CARD} scroll-mt-24`} aria-label="Your availability" data-availability-card>
      <HeadingRow
        icon={CalendarDays}
        title="Your Availability"
        right={<button type="button" onClick={onSetHours} className={`${PRIMARY_BUTTON} !min-h-11 md:!min-h-9 shrink-0`}><Calendar className="w-[18px] h-[18px]" aria-hidden="true" /> Set Hours</button>}
      />
      <ul className="grid gap-1 sm:gap-1.5" style={{ gridTemplateColumns: 'repeat(7, minmax(0, 1fr))' }} data-availability-tiles>
        {tiles.map((t) => (
          <li
            key={t.day}
            aria-label={t.spoken}
            data-day={t.label}
            data-open={t.open ? 'true' : 'false'}
            className={`min-h-[54px] px-0.5 py-2 rounded-lg md:rounded-[10px] text-center min-w-0 flex flex-col items-center justify-center ${t.open ? 'bg-[#D1FAE5] text-[#075D30]' : 'bg-[#EEF2F6] text-[#566579]'}`}
          >
            <span className="text-xs md:text-[13px] font-bold leading-tight" aria-hidden="true">{t.label}</span>
            <span className="text-[10px] sm:text-[11px] min-[1500px]:text-xs font-medium leading-tight mt-0.5" aria-hidden="true">{t.times.includes('–') ? <>{t.times.split('–')[0]}–<wbr />{t.times.split('–').slice(1).join('–')}</> : t.times}</span>
            {t.more > 0 && <span className="text-[10px] font-semibold leading-none mt-0.5" aria-hidden="true">+{t.more} more</span>}
          </li>
        ))}
      </ul>
      <p className="text-[13px] text-slate-600 mt-2.5">Weekly hours in South African time. They repeat every week until you change them.</p>
    </section>
  );
};

// ---- Upcoming Sessions ----

export const UpcomingSessionsCard: React.FC<{ sessions: TutorSession[]; onViewAll: () => void }> = ({ sessions, onViewAll }) => {
  const next = sessions.slice(0, 3);
  return (
    <section className={CARD} aria-label="Upcoming sessions" data-upcoming-card>
      <HeadingRow
        icon={CalendarDays}
        title="Upcoming Sessions"
        right={<button type="button" onClick={onViewAll} className="teaching-button min-h-11 md:min-h-9 px-1 text-[13px] font-semibold text-[#006F29] hover:underline cursor-pointer shrink-0">View All</button>}
      />
      <div className="border-t border-[#E0E6ED] pt-3">
        {next.length === 0 ? (
          <div className="text-center py-3">
            <Calendar className="w-9 h-9 md:w-11 md:h-11 text-[#718096] mx-auto" strokeWidth={1.5} aria-hidden="true" />
            <p className="text-[15px] font-bold text-[#0D1728] mt-2">No upcoming sessions</p>
            <p className="text-[13px] text-slate-600 mt-0.5">When a learner books a lesson, it will show here.</p>
          </div>
        ) : (
          <ul className="space-y-2">
            {next.map((s) => (
              <li key={s.id} className="flex items-center gap-3 rounded-lg bg-[#F5F7F9] px-3 py-2.5">
                <Clock className="w-[18px] h-[18px] text-[#008C32] shrink-0" strokeWidth={2} aria-hidden="true" />
                <div className="min-w-0 flex-1">
                  <div className="text-sm font-semibold text-[#0D1728] truncate">{s.studentName}{s.subjectName ? ` · ${s.subjectName}` : ''}</div>
                  <div className="text-[13px] text-slate-600">{formatSaDateTime(s.scheduledStart)}</div>
                </div>
              </li>
            ))}
          </ul>
        )}
      </div>
    </section>
  );
};

// ---- Verification & Documents ----

const STATE_VIEW: Record<DocRow['state'], { text: string; cls: string; icon: React.ComponentType<{ className?: string; strokeWidth?: number; 'aria-hidden'?: boolean | 'true' }> }> = {
  approved: { text: 'Approved', cls: 'text-[#08752F]', icon: CircleCheck },
  waiting: { text: 'Waiting for review', cls: 'text-amber-700', icon: Clock },
  rejected: { text: 'Not accepted', cls: 'text-rose-700', icon: TriangleAlert },
};

export const DocumentsSummaryCard: React.FC<{ tutorId: string; reloadKey: number; onManage: () => void }> = ({ tutorId, reloadKey, onManage }) => {
  const [facts, setFacts] = useState<DocFact[] | null>(null);
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    if (!FEATURES.verificationDocuments) return;
    let live = true;
    supabase
      .from('tutor_verification_documents')
      .select('document_type, status')
      .eq('tutor_id', tutorId)
      .order('uploaded_at', { ascending: false })
      .then(({ data, error }) => {
        if (!live) return;
        if (error) { setFailed(true); return; }
        setFailed(false);
        setFacts((data ?? []).map((d) => ({ documentType: String(d.document_type), status: (d.status as string | null) ?? null })));
      });
    return () => { live = false; };
  }, [tutorId, reloadKey]);

  if (!FEATURES.verificationDocuments) return null;
  const rows = facts ? docRows(facts) : [];
  const sum = docSummary(rows);
  return (
    <section className={CARD} aria-label="Verification and documents" data-documents-card>
      <HeadingRow
        icon={ShieldCheck}
        title="Verification & Documents"
        right={facts && rows.length > 0 ? <span className={`shrink-0 inline-flex items-center h-6 px-2.5 rounded-full text-xs font-semibold ${sum.approved === sum.total ? 'bg-[#D1FAE5] text-[#08752F]' : 'bg-amber-50 text-amber-700'}`}>{sum.approved}/{sum.total} Approved</span> : null}
      />
      {failed ? (
        <p className="text-[13px] text-slate-600 mb-3">We could not read your documents just now. Open Manage Documents to see them.</p>
      ) : facts && rows.length === 0 ? (
        <p className="text-[13px] text-slate-600 mb-3">You have not added any documents yet. Tutorlage checks them before it verifies you.</p>
      ) : (
        <ul className="space-y-1">
          {rows.map((r) => {
            const v = STATE_VIEW[r.state];
            const StateIcon = v.icon;
            return (
              <li key={r.documentType} data-doc-state={r.state} className="flex items-center gap-2.5 min-h-10 rounded-lg bg-[#F5F7F9] px-3 py-1.5">
                <FileText className="w-[18px] h-[18px] text-slate-500 shrink-0" strokeWidth={2} aria-hidden="true" />
                <span className="flex-1 min-w-0 text-[13px] font-semibold text-[#0D1728]">{r.label}</span>
                <span className={`inline-flex items-center gap-1 text-xs md:text-[13px] font-semibold shrink-0 ${v.cls}`}>
                  <StateIcon className="w-4 h-4" strokeWidth={2} aria-hidden="true" /> {v.text}
                </span>
              </li>
            );
          })}
        </ul>
      )}
      <button type="button" onClick={onManage} className={`${SECONDARY_BUTTON} mt-3`}>Manage Documents</button>
    </section>
  );
};

// ---- Where You Get Paid ----

export const PayoutSummaryCard: React.FC<{ tutorId: string; reloadKey: number; onChange: () => void }> = ({ tutorId, reloadKey, onChange }) => {
  const [account, setAccount] = useState<PayoutAccount | null | undefined>(undefined);

  useEffect(() => {
    let live = true;
    fetchMyPayoutAccount(tutorId)
      .then((a) => { if (live) setAccount(a); })
      .catch(() => { if (live) setAccount(null); });
    return () => { live = false; };
  }, [tutorId, reloadKey]);

  if (account === undefined) return null;
  return (
    <section className={`${CARD} min-h-[110px]`} aria-label="Where you get paid" data-payout-card>
      <HeadingRow icon={Landmark} title="Where You Get Paid" />
      {account ? (
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="min-w-0">
            <div className="text-base md:text-lg font-bold text-[#0D1728] break-words">{account.bankName} <span className="text-sm md:text-base font-semibold text-slate-600">{account.last4 ? `••${account.last4}` : ''}</span></div>
            {account.validationStatus === 'recorded_test_mode' && <p className="text-xs text-amber-700 font-semibold mt-1">Saved in test mode (not checked with your bank).</p>}
          </div>
          <button type="button" onClick={onChange} className={SECONDARY_BUTTON}><Pencil className="w-[18px] h-[18px]" aria-hidden="true" /> Change Bank Details</button>
        </div>
      ) : (
        <div className="flex flex-wrap items-center justify-between gap-3">
          <p className="text-[13px] text-slate-600 min-w-0 flex-1">No bank details yet. Add them so your share of each lesson can be paid.</p>
          <button type="button" onClick={onChange} className={SECONDARY_BUTTON}>Add Bank Details</button>
        </div>
      )}
    </section>
  );
};
