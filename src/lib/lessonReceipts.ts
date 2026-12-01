import type { SupabaseClient } from '@supabase/supabase-js';
import { formatSaDate, formatSaDateTime } from './saTime';
import { randExact } from './wallet';

// Lesson receipts (PM line 128 F5), switched off until the PM says. The database decides who may see what and works every figure (migration 20261215100000:
// my_receipt_details, set_my_receipt_details, my_lesson_receipt_lines, lesson_receipt); this only puts words to them. Nothing here is ever called a tax
// invoice, shows a VAT number or an address, or says a lesson cost nothing in any other word than R0.
export interface ReceiptDetails { name: string; address: string; accountName: string }
export interface ReceiptLine { sessionId: string; tutorName: string; fee: number; feeGivenUp: boolean }
export interface Receipt {
  number: string;
  bookedAt: string;
  lessonStart: string;
  hours: number;
  subject: string | null;
  status: 'booked' | 'completed' | 'cancelled';
  tutorName: string;
  price: number;
  ourDiscount: number;
  tutorDiscount: number;
  paid: number;
  paidWith: 'credit' | 'card';
  refundedToCredit: number;
  refundedToCard: number;
  cardRefundWaiting: boolean;
  fee: number;
  feeGivenUp: boolean;
  feeReturnedToTutor: number;
}

export const RECEIPT_COPY = {
  detailsTitle: 'Your details for receipts',
  detailsHelp: 'Each lesson’s receipt is in your name: you teach the lesson and Tutorlage collects the payment. We also keep your home address with our records of each lesson. Families never see your address.',
  name: 'Name and surname',
  address: 'Home address (street, area, town, postal code)',
  save: 'Save these details',
  saved: 'Saved.',
  missing: 'Not saved yet.',
  line: (r: ReceiptLine) => r.feeGivenUp
    ? `Taught by ${r.tutorName}, collected by Tutorlage. Cancelled and refunded: we kept no fee.`
    : `Taught by ${r.tutorName}, collected by Tutorlage, our fee ${randExact(r.fee)}.`,
  open: 'Receipt',
  close: 'Close receipt',
  print: 'Print or save',
  title: 'Receipt',
  past: 'Receipts for past lessons',
  gone: 'This receipt is not available.',
  failed: 'We could not open this receipt. Please try again.',
} as const;

// The receipt as label and value, in the order shown.
export function receiptRows(r: Receipt): [string, string][] {
  const rows: [string, string][] = [
    ['Receipt number', r.number],
    ['Booked', formatSaDate(r.bookedAt)],
    ['Lesson', `${r.subject ?? 'Tutoring session'}, ${formatSaDateTime(new Date(r.lessonStart))}, ${r.hours}h${r.status === 'cancelled' ? ' (cancelled)' : ''}`],
    ['Taught by', r.tutorName],
    ['Collected by', 'Tutorlage'],
    ['Lesson price', randExact(r.price)],
  ];
  if (r.ourDiscount > 0) rows.push(['Discount from Tutorlage', `-${randExact(r.ourDiscount)}`]);
  if (r.tutorDiscount > 0) rows.push(['Discount from your tutor', `-${randExact(r.tutorDiscount)}`]);
  rows.push([r.paid > 0 ? `Paid (${r.paidWith === 'card' ? 'by card' : 'from credit'})` : 'Paid', randExact(r.paid)]);
  rows.push(['Our fee, part of the lesson price', r.feeGivenUp ? 'None: cancelled and refunded' : randExact(r.fee)]);
  if (r.feeReturnedToTutor > 0) rows.push(['Of our fee, given back to the tutor', randExact(r.feeReturnedToTutor)]);
  if (r.refundedToCredit > 0) rows.push(['Refunded to lesson credit', randExact(r.refundedToCredit)]);
  if (r.refundedToCard > 0) rows.push([r.cardRefundWaiting ? 'Refund to the card, not yet complete' : 'Refunded to the card', randExact(r.refundedToCard)]);
  return rows;
}

// The tutor reads the same receipt: "your tutor" would be wrong for them.
export const forTutor = (rows: [string, string][]): [string, string][] => rows.map(([k, v]) => [k === 'Discount from your tutor' ? 'Your discount' : k, v]);

export function parseDetails(raw: unknown): ReceiptDetails | null {
  const d = raw as Record<string, unknown> | null;
  if (!d || d.open !== true) return null;
  return { name: typeof d.name === 'string' ? d.name : '', address: typeof d.address === 'string' ? d.address : '', accountName: typeof d.account_name === 'string' ? d.account_name : '' };
}

export function parseLines(raw: unknown): ReceiptLine[] {
  if (!Array.isArray(raw)) return [];
  return (raw as Record<string, unknown>[])
    .filter((x) => x && typeof x.session_id === 'string' && typeof x.tutor_name === 'string' && Number.isFinite(Number(x.fee_rand)))
    .map((x) => ({ sessionId: x.session_id as string, tutorName: x.tutor_name as string, fee: Number(x.fee_rand), feeGivenUp: x.fee_given_up === true }));
}

export function parseReceipt(raw: unknown): Receipt | null {
  const d = raw as Record<string, unknown> | null;
  if (!d || typeof d.number !== 'string' || typeof d.tutor_name !== 'string') return null;
  const n = (k: string) => Number(d[k] ?? 0) || 0;
  return {
    number: d.number,
    bookedAt: String(d.booked_at ?? ''),
    lessonStart: String(d.lesson_start ?? ''),
    hours: n('hours'),
    subject: typeof d.subject === 'string' ? d.subject : null,
    status: d.status === 'completed' || d.status === 'cancelled' ? d.status : 'booked',
    tutorName: d.tutor_name,
    price: n('price'),
    ourDiscount: n('our_discount'),
    tutorDiscount: n('tutor_discount'),
    paid: n('paid'),
    paidWith: d.paid_with === 'card' ? 'card' : 'credit',
    refundedToCredit: n('refunded_to_credit'),
    refundedToCard: n('refunded_to_card'),
    cardRefundWaiting: d.card_refund_waiting === true,
    fee: n('fee'),
    feeGivenUp: d.fee_given_up === true,
    feeReturnedToTutor: n('fee_returned_to_tutor'),
  };
}

// null: not asked (switched off, not a tutor, or a database without it).
export async function fetchReceiptDetails(db: Pick<SupabaseClient, 'rpc'>): Promise<ReceiptDetails | null> {
  const { data, error } = await db.rpc('my_receipt_details');
  return error ? null : parseDetails(data);
}

export async function saveReceiptDetails(db: Pick<SupabaseClient, 'rpc'>, name: string, address: string): Promise<ReceiptDetails> {
  const { data, error } = await db.rpc('set_my_receipt_details', { p_name: name, p_address: address });
  if (error) throw error;
  const next = parseDetails(data);
  if (!next) throw new Error('We could not save your details. Please try again.');
  return next;
}

// The lines for some lessons, by lesson. Empty when switched off, on a database without it, or on any failure: the lesson list never depends on this.
export async function fetchReceiptLines(db: Pick<SupabaseClient, 'rpc'>, ids: string[]): Promise<Map<string, ReceiptLine>> {
  if (ids.length === 0) return new Map();
  try {
    const { data, error } = await db.rpc('my_lesson_receipt_lines', { p_sessions: ids.slice(0, 500) });
    return new Map(error ? [] : parseLines(data).map((l) => [l.sessionId, l]));
  } catch {
    return new Map();
  }
}

export async function fetchReceipt(db: Pick<SupabaseClient, 'rpc'>, sessionId: string): Promise<Receipt | null> {
  const { data, error } = await db.rpc('lesson_receipt', { p_session: sessionId });
  if (error) throw error;
  return parseReceipt(data);
}
