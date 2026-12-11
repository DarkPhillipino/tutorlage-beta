import React from 'react';
import { Calendar, CalendarDays, CircleCheck, Clock, FileText, Layers, ShieldCheck, TriangleAlert } from 'lucide-react';
import { formatSaDateTime } from '../lib/saTime';
import { FEATURES } from '../lib/features';
import { availabilityTiles, docRows, docSummary, hoursLabel, weeklyHours, type DocFact, type DocRow, type StatusTone } from '../lib/teachingPageFacts';
import type { TutorAvailabilitySlot, TutorSession } from '../types';

// The summary cards on the right of the Teaching page (the CEO's specification, sections 13, 14, 16 and 17). Each shows the account's real facts and leads to the page's working editor
// through one button; none of them writes anything itself.

// Cards: 16px corners, 16px padding on a phone and 20px from 768px, one-pixel border and the specification's light shadow (section 4.3).
export const CARD = 'bg-white border border-[#E0E6ED] rounded-2xl p-4 md:p-5 min-w-0 shadow-[0_2px_8px_rgba(15,23,42,0.04)]';
export const PRIMARY_BUTTON = 'teaching-button inline-flex items-center justify-center gap-1.5 min-h-11 px-4 rounded-lg bg-[#00852E] hover:bg-[#006F29] text-white text-sm font-semibold cursor-pointer disabled:opacity-60';
export const SECONDARY_BUTTON = 'teaching-button inline-flex items-center justify-center gap-1.5 min-h-11 px-3.5 rounded-lg border border-[#008C32] bg-white hover:bg-[#F0FAF5] text-[#006F29] text-sm font-semibold cursor-pointer';

export type IconType = React.ComponentType<{ className?: string; strokeWidth?: number; 'aria-hidden'?: boolean | 'true' }>;

// On a narrow card the part on the right moves under the title rather than squeezing it to a word a line (the title keeps at least 9rem).
export const HeadingRow: React.FC<{ icon: IconType; title: string; right?: React.ReactNode }> = ({ icon: Icon, title, right }) => (
  <div className="flex flex-wrap items-center gap-x-2.5 gap-y-2 mb-3">
    <Icon className="w-[22px] h-[22px] md:w-6 md:h-6 text-[#008C32] shrink-0" strokeWidth={2} aria-hidden="true" />
    <h2 className="flex-1 min-w-[9rem] text-lg md:text-xl font-bold text-[#0D1728] leading-tight break-words">{title}</h2>
    {right}
  </div>
);

// ---- Weekly availability (Overview; implementation specification, 11 Dec 2026, section 7.5) ----

// The seven days and the week's total, read from the SAVED weekly times. "Edit hours" opens the Availability tab, where the editor is. Four days on the first row and three on the
// second when the card is narrow, so the times stay readable (section 20.5); seven in a row once the card is 400px wide (index.css).
export const AvailabilityCard: React.FC<{ availability: TutorAvailabilitySlot[]; onEditHours: () => void }> = ({ availability, onEditHours }) => {
  const tiles = availabilityTiles(availability);
  const total = weeklyHours(availability);
  return (
    <section id="tutor-availability" className={`${CARD} teaching-cq scroll-mt-24`} aria-label="Weekly availability" data-availability-card>
      <HeadingRow
        icon={CalendarDays}
        title="Weekly availability"
        right={<button type="button" onClick={onEditHours} className={`${SECONDARY_BUTTON} shrink-0`} data-edit-hours><Calendar className="w-[18px] h-[18px]" aria-hidden="true" /> Edit hours</button>}
      />
      <ul className="teaching-days grid gap-1.5 sm:gap-2" data-availability-tiles>
        {tiles.map((t) => (
          <li
            key={t.day}
            aria-label={t.spoken}
            data-day={t.label}
            data-open={t.open ? 'true' : 'false'}
            className={`min-h-[64px] sm:min-h-[72px] px-0.5 py-2 rounded-[10px] md:rounded-xl text-center min-w-0 flex flex-col items-center justify-center ${t.open ? 'bg-[#D1FAE5] text-[#075D30]' : 'bg-[#EEF2F6] text-[#566579]'}`}
          >
            <span className="text-[13px] font-bold leading-tight" aria-hidden="true">{t.label}</span>
            <span className="text-xs min-[1500px]:text-[13px] font-medium leading-tight mt-0.5" aria-hidden="true">{t.times.includes('–') ? <>{t.times.split('–')[0]}–<wbr />{t.times.split('–').slice(1).join('–')}</> : t.times}</span>
            {t.more > 0 && <span className="text-[11px] font-semibold leading-none mt-0.5" aria-hidden="true">+{t.more} more</span>}
          </li>
        ))}
      </ul>
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 border-t border-[#E0E6ED] mt-3 pt-3 min-h-[44px]" data-weekly-total>
        <span className="text-sm text-slate-700">Total weekly availability</span>
        <span className="text-base font-bold text-[#006F29]">{hoursLabel(total)}</span>
      </div>
      <p className="text-[13px] text-slate-600 mt-1">South African Standard Time (UTC+2). Your hours repeat every week until you change them.</p>
    </section>
  );
};

// ---- Teaching status (Overview; section 7.4) ----

export interface StatusRowView { key: string; label: string; icon: IconType; text: string; tone: StatusTone; action?: { label: string; onClick: () => void } }

const TONE_CLASS: Record<StatusTone, string> = {
  good: 'bg-[#D1FAE5] text-[#08752F]',
  neutral: 'bg-[#F1F5F9] text-slate-700',
  warn: 'bg-[#FEF3C7] text-[#92400E]',
  bad: 'bg-rose-50 text-[#B91C1C]',
};

// One card for the statuses a tutor checks most. Every row is read from the account by the page; a row that needs the tutor's action carries a link to where it is done.
export const TeachingStatusCard: React.FC<{ rows: StatusRowView[] }> = ({ rows }) => (
  <section className={CARD} aria-label="Teaching status" data-status-card>
    <HeadingRow icon={Layers} title="Teaching status" />
    <ul className="divide-y divide-[#E0E6ED] border-t border-[#E0E6ED]">
      {rows.map((r) => {
        const Icon = r.icon;
        return (
          <li key={r.key} data-status-row={r.key} className="flex flex-wrap items-center gap-x-3 gap-y-1.5 min-h-[50px] py-2">
            <Icon className="w-5 h-5 text-[#008C32] shrink-0" strokeWidth={2} aria-hidden="true" />
            <span className="flex-1 min-w-[8rem] text-sm font-semibold text-[#0D1728]">{r.label}</span>
            <span className="ml-auto flex flex-wrap items-center justify-end gap-2 min-w-0">
              <span className={`inline-flex items-center min-h-[26px] px-3 rounded-full text-[13px] font-semibold text-center ${TONE_CLASS[r.tone]}`} data-status-text>{r.text}</span>
              {r.action && (
                <button type="button" onClick={r.action.onClick} className="teaching-button min-h-11 md:min-h-8 px-1 text-[13px] font-semibold text-[#006F29] hover:underline cursor-pointer">{r.action.label}</button>
              )}
            </span>
          </li>
        );
      })}
    </ul>
  </section>
);

// ---- Upcoming Sessions ----

export const UpcomingSessionsCard: React.FC<{ sessions: TutorSession[]; onViewAll: () => void }> = ({ sessions, onViewAll }) => {
  const next = sessions.slice(0, 3);
  return (
    <section className={CARD} aria-label="Upcoming sessions" data-upcoming-card>
      <HeadingRow
        icon={CalendarDays}
        title="Upcoming sessions"
        right={<button type="button" onClick={onViewAll} className="teaching-button min-h-11 md:min-h-9 px-1 text-[13px] font-semibold text-[#006F29] hover:underline cursor-pointer shrink-0">View all</button>}
      />
      <div className="border-t border-[#E0E6ED] pt-3">
        {next.length === 0 ? (
          <div className="text-center py-6 md:py-8">
            <Calendar className="w-11 h-11 md:w-12 md:h-12 text-[#718096] mx-auto" strokeWidth={1.5} aria-hidden="true" />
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
        {/* Section 18.1: the instruction sits by the sessions it concerns. */}
        {next.length > 0 && <p className="text-[13px] text-slate-600 mt-2.5" data-video-call-tip>Start the video call from Sessions when it is time. It opens 15 minutes before the session starts.</p>}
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

// The documents are read once by the workspace (TeachingProfilePanel) and handed in, so this card and the Overview's status row always agree.
export const DocumentsSummaryCard: React.FC<{ facts: DocFact[] | null; failed: boolean; onManage: () => void }> = ({ facts, failed, onManage }) => {
  if (!FEATURES.verificationDocuments) return null;
  const rows = facts ? docRows(facts) : [];
  const sum = docSummary(rows);
  return (
    <section className={CARD} aria-label="Verification and documents" data-documents-card>
      <HeadingRow
        icon={ShieldCheck}
        title="Verification & documents"
        right={facts && rows.length > 0 ? <span className={`shrink-0 inline-flex items-center h-7 px-3 rounded-full text-[13px] font-semibold ${sum.approved === sum.total ? 'bg-[#D1FAE5] text-[#08752F]' : 'bg-amber-50 text-amber-700'}`}>{sum.approved}/{sum.total} approved</span> : null}
      />
      <p className="text-[13px] text-slate-600 -mt-1.5 mb-3">Manage the documents required to verify your teaching account. They stay private.</p>
      {failed ? (
        <p className="text-[13px] text-slate-600 mb-3">We could not read your documents just now. Open Manage Documents to see them.</p>
      ) : facts && rows.length === 0 ? (
        <p className="text-[13px] text-slate-600 mb-3">You have not added any documents yet. Tutorlage checks them before it verifies you.</p>
      ) : (
        <ul className="space-y-2">
          {rows.map((r) => {
            const v = STATE_VIEW[r.state];
            const StateIcon = v.icon;
            return (
              <li key={r.documentType} data-doc-state={r.state} className="flex flex-wrap items-center gap-x-2.5 gap-y-1 min-h-[52px] rounded-[10px] bg-[#F5F7F9] px-3 py-2">
                <FileText className="w-5 h-5 text-slate-500 shrink-0" strokeWidth={2} aria-hidden="true" />
                <span className="flex-1 min-w-[9rem] text-sm font-semibold text-[#0D1728]">{r.label}</span>
                <span className={`inline-flex items-center gap-1 text-xs md:text-[13px] font-semibold shrink-0 ${v.cls}`}>
                  <StateIcon className="w-4 h-4" strokeWidth={2} aria-hidden="true" /> {v.text}
                </span>
              </li>
            );
          })}
        </ul>
      )}
      <button type="button" onClick={onManage} className={`${SECONDARY_BUTTON} mt-3`}>Manage documents</button>
    </section>
  );
};
