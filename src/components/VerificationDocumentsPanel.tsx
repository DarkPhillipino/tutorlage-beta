import React, { useEffect, useRef, useState } from 'react';
import { FileCheck2, Upload, Loader2, AlertCircle, Link2 } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import { getErrorMessage } from '../lib/errors';
import { POLICE_MAX_AGE_MONTHS, addMonthsIso, fileProblem, formatIsoLong, linkProblem, normaliseLink, policeCertificateProblem, todayIsoSAST } from '../lib/tutorOnboarding';
import { addLinkDocument, isLinkUrl } from '../lib/tutorOnboardingData';
import { FoundingDocumentsGate } from './FoundingGate';
import { prepareFileForUpload } from '../lib/imageShrink';
import { useShownError } from '../lib/useShownError';
import { PhotoPreview } from './PhotoPreview';
import { judgePhoto, measurePhoto } from '../lib/captureCheck';

// Backlog 7h: tutors upload the documents Tutorlage checks before verifying
// them — identity, screening clearances (the CEO's 2026-09-30 decision:
// testers' existing school-screening documents), and results or teaching
// credentials. Files go to the private 'tutor-documents' bucket under the
// tutor's own folder; only the tutor and active admins can read them. Status
// is set by Tutorlage's review, never by the tutor (guard trigger).
//
// CEO, 17 Oct 2026: whatever proves qualification or experience can be added here at any time after sign-up, for example
// experience on another tutoring platform that was forgotten at sign-up. Proof of experience can be a link as well as a file.
const DOCUMENT_TYPES: { value: string; label: string }[] = [
  { value: 'identity_doc', label: 'ID document or passport' },
  { value: 'nrso_clearance', label: 'Sex offenders register clearance (NRSO)' },
  { value: 'child_protection_register_clearance', label: 'Child Protection Register clearance' },
  { value: 'police_clearance', label: 'Police clearance' },
  { value: 'subject_results', label: 'Subject results (matric or university)' },
  { value: 'matric_certificate', label: 'Matric certificate' },
  { value: 'university_transcript', label: 'University transcript' },
  { value: 'practicum_letter', label: 'Teaching practicum letter' },
  { value: 'teaching_qualification', label: 'Teaching qualification (degree, PGCE or Higher Certificate)' },
  { value: 'proof_of_experience', label: 'Proof of experience (including another tutoring platform)' },
  { value: 'sace_certificate', label: 'SACE registration' },
  { value: 'marking_appointment_letter', label: 'Exam marking or moderation appointment' },
  { value: 'proof_of_address', label: 'Proof of address' },
];
const TYPE_LABELS = Object.fromEntries(DOCUMENT_TYPES.map((d) => [d.value, d.label]));
const STATUS_LABELS: Record<string, string> = {
  pending: 'Waiting for review',
  under_review: 'Being reviewed',
  verified: 'Approved',
  rejected: 'Not accepted',
};

interface UploadedDocument {
  id: string;
  documentType: string;
  // The web address, for a document added as a link; null for an uploaded file.
  link: string | null;
  status: string | null;
  adminNotes: string | null;
  uploadedAt: string;
  // The date on a police clearance certificate (yyyy-mm-dd); null for other documents.
  issuedOn: string | null;
}

const hostOf = (link: string) => {
  try {
    return new URL(link).hostname.replace(/^www\./, '');
  } catch {
    return link;
  }
};

// `verified`: registration is over, so nothing here speaks of the police certificate's age (it counts only when a tutor registers).
const DocumentsPanelBody: React.FC<{ tutorId: string; verified: boolean }> = ({ tutorId, verified }) => {
  const [documents, setDocuments] = useState<UploadedDocument[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [documentType, setDocumentType] = useState(DOCUMENT_TYPES[0].value);
  const [isUploading, setIsUploading] = useState(false);
  const [linkText, setLinkText] = useState('');
  // A photo the tutor is looking at before it is sent, with the kind chosen when it was picked.
  const [preview, setPreview] = useState<{ file: File; type: string; warnings: string[] } | null>(null);
  // Police clearance only: the date on the certificate is asked for here too (while registering it must be from the last 10 months).
  const [issuedOn, setIssuedOn] = useState('');
  const [error, setError, errorRef] = useShownError();
  const [reloadCount, setReloadCount] = useState(0);
  const fileInput = useRef<HTMLInputElement>(null);

  useEffect(() => {
    setIsLoading(true);
    supabase
      .from('tutor_verification_documents')
      .select('id, document_type, document_url, status, admin_notes, uploaded_at, issued_on')
      .eq('tutor_id', tutorId)
      .order('uploaded_at', { ascending: false })
      .then(({ data, error: loadError }) => {
        if (loadError) {
          setError(getErrorMessage(loadError, 'Could not load your documents.'));
        } else {
          setDocuments(
            (data ?? []).map((d) => ({
              id: d.id,
              documentType: d.document_type,
              link: isLinkUrl(d.document_url) ? d.document_url : null,
              status: d.status,
              adminNotes: d.admin_notes,
              uploadedAt: d.uploaded_at,
              issuedOn: d.issued_on ?? null,
            }))
          );
        }
        setIsLoading(false);
      });
  }, [tutorId, reloadCount]);

  const handleUpload = async (chosen: File) => {
    setError(null);
    const isPolice = documentType === 'police_clearance';
    if (isPolice) {
      const dateProblem = policeCertificateProblem(issuedOn, todayIsoSAST(), !verified);
      if (dateProblem) {
        setError(dateProblem);
        return;
      }
    }
    setIsUploading(true);
    setPreview(null);
    try {
      // A phone photo is drawn again and made smaller before it leaves the phone, as on the sign-up page.
      const file = await prepareFileForUpload(chosen, { reencode: true });
      const problem = fileProblem(file);
      if (problem) throw new Error(problem);
      const facts = file.type.startsWith('image/') ? await measurePhoto(file) : null;
      if (facts) {
        const judged = judgePhoto(facts);
        if (judged.stop) throw new Error(judged.stop);
        setPreview({ file, type: documentType, warnings: judged.warnings });
        return;
      }
      await send(file, documentType);
    } catch (e) {
      setError(getErrorMessage(e, 'Upload failed — try again.'));
    } finally {
      setIsUploading(false);
      if (fileInput.current) fileInput.current.value = '';
    }
  };

  const sendPreview = async () => {
    if (!preview) return;
    const dateProblem = preview.type === 'police_clearance' ? policeCertificateProblem(issuedOn, todayIsoSAST(), !verified) : null;
    if (dateProblem) {
      setError(dateProblem);
      return;
    }
    setError(null);
    setIsUploading(true);
    try {
      await send(preview.file, preview.type);
    } catch (e) {
      setError(getErrorMessage(e, 'Upload failed — try again.'));
    } finally {
      setIsUploading(false);
    }
  };

  const send = async (file: File, kind: string) => {
    const police = kind === 'police_clearance';
    const extension = file.type === 'application/pdf' ? 'pdf' : file.type === 'image/png' ? 'png' : 'jpg';
    const path = `${tutorId}/${crypto.randomUUID()}.${extension}`;
    const { error: uploadError } = await supabase.storage
      .from('tutor-documents')
      .upload(path, file, { contentType: file.type, upsert: false });
    if (uploadError) throw uploadError;

    // document_url holds the private storage path, not a public URL.
    const { error: insertError } = await supabase
      .from('tutor_verification_documents')
      .insert({ tutor_id: tutorId, document_type: kind, document_url: path, ...(police ? { issued_on: issuedOn } : {}) });
    if (insertError) {
      await supabase.storage.from('tutor-documents').remove([path]);
      throw insertError;
    }
    if (police) setIssuedOn('');
    setPreview(null);
    setReloadCount((c) => c + 1);
  };

  const handleAddLink = async () => {
    setError(null);
    const problem = linkProblem(linkText);
    if (problem) {
      setError(problem);
      return;
    }
    setIsUploading(true);
    try {
      await addLinkDocument(supabase, tutorId, normaliseLink(linkText));
      setLinkText('');
      setReloadCount((c) => c + 1);
    } catch (e) {
      setError(getErrorMessage(e, 'We could not save that link. Please try again.'));
    } finally {
      setIsUploading(false);
    }
  };

  return (
    <div>
      <h4 className="text-[11px] font-bold text-slate-500 uppercase tracking-wider mb-2 flex items-center gap-1.5">
        <FileCheck2 className="w-3.5 h-3.5" />
        Verification Documents
      </h4>
      <div className="bg-white rounded-2xl p-4 border border-slate-200 space-y-3">
        <p className="text-[11px] text-slate-500">
          {verified ? 'Tutorlage checks each document you add.' : 'Tutorlage checks these before you can accept requests.'} Only you and Tutorlage's review team can see them.
        </p>
        <p className="text-[11px] text-slate-500">
          Forgot something at sign-up? Add it here at any time. Your teaching qualification, your years of teaching and your experience on
          other tutoring platforms can start you at a higher level.
        </p>

        {isLoading ? (
          <div className="flex items-center text-slate-400 text-xs">
            <Loader2 className="w-4 h-4 animate-spin mr-2" /> Loading…
          </div>
        ) : documents.length > 0 ? (
          <ul className="space-y-1.5">
            {documents.map((d) => (
              <li key={d.id} className="flex items-center justify-between gap-2 text-xs">
                <span className="font-semibold text-[#0F172A] truncate">
                  {TYPE_LABELS[d.documentType] ?? d.documentType}
                  {d.link && <span className="font-normal text-slate-500"> · link to {hostOf(d.link)}</span>}
                  {d.documentType === 'police_clearance' && d.issuedOn && (
                    <span className="font-normal text-slate-500"> · issued {formatIsoLong(d.issuedOn)}</span>
                  )}
                </span>
                <span className={`shrink-0 font-bold ${d.status === 'verified' ? 'text-[#15803D]' : d.status === 'rejected' ? 'text-rose-600' : 'text-slate-500'}`}>
                  {STATUS_LABELS[d.status ?? 'pending'] ?? d.status}
                </span>
              </li>
            ))}
          </ul>
        ) : (
          <p className="text-xs text-slate-500">No documents uploaded yet.</p>
        )}

        <div className="flex flex-col sm:flex-row gap-2">
          <select
            value={documentType}
            onChange={(e) => setDocumentType(e.target.value)}
            aria-label="Document type"
            className="flex-1 bg-slate-100 text-xs font-semibold text-[#0F172A] rounded-lg px-2.5 py-2 focus:outline-none cursor-pointer"
          >
            {DOCUMENT_TYPES.map((d) => (
              <option key={d.value} value={d.value}>{d.label}</option>
            ))}
          </select>
          <input
            ref={fileInput}
            type="file"
            accept="application/pdf,image/*"
            className="hidden"
            onChange={(e) => {
              const file = e.target.files?.[0];
              if (file) handleUpload(file);
            }}
          />
          <button
            onClick={() => fileInput.current?.click()}
            disabled={isUploading}
            className="flex items-center justify-center gap-1.5 bg-[#0F172A] hover:bg-slate-800 disabled:opacity-60 text-white text-xs font-bold px-3 py-2 rounded-lg cursor-pointer shrink-0"
          >
            {isUploading ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Upload className="w-3.5 h-3.5" />}
            Upload
          </button>
        </div>
        {documentType === 'police_clearance' && (
          <div>
            <label className="block text-[11px] font-bold text-slate-500 mb-1" htmlFor="police-issued-on">
              {verified ? 'Date on the certificate' : `Date on the certificate (it must be from the last ${POLICE_MAX_AGE_MONTHS} months)`}
            </label>
            <input
              id="police-issued-on"
              type="date"
              value={issuedOn}
              min={verified ? undefined : addMonthsIso(todayIsoSAST(), -POLICE_MAX_AGE_MONTHS) ?? undefined}
              max={todayIsoSAST()}
              disabled={isUploading}
              onChange={(e) => {
                setIssuedOn(e.target.value);
                setError(null);
              }}
              className="bg-slate-100 text-xs font-semibold text-[#0F172A] rounded-lg px-2.5 py-2 focus:outline-none"
            />
            <p className="text-[10px] text-slate-500 mt-1">
              {verified ? 'Enter this date first, then upload.' : 'Enter this date first, then upload. You need a current certificate to accept requests.'}
            </p>
          </div>
        )}
        <p className="text-[10px] text-slate-500">PDF, JPG or PNG, up to 5 MB.</p>

        {documentType === 'proof_of_experience' && (
          <div>
            <label className="block text-[11px] font-bold text-slate-500 mb-1" htmlFor="experience-link">
              Or paste a link, for example your profile on another tutoring platform
            </label>
            <div className="flex gap-2">
              <input
                id="experience-link"
                type="url"
                inputMode="url"
                value={linkText}
                disabled={isUploading}
                onChange={(e) => {
                  setLinkText(e.target.value);
                  setError(null);
                }}
                placeholder="https://"
                className="flex-1 min-w-0 bg-slate-100 text-xs font-semibold text-[#0F172A] placeholder-slate-400 rounded-lg px-2.5 py-2 focus:outline-none"
              />
              <button
                type="button"
                onClick={handleAddLink}
                disabled={isUploading || !linkText.trim()}
                className="flex items-center justify-center gap-1.5 bg-[#0F172A] hover:bg-slate-800 disabled:opacity-60 text-white text-xs font-bold px-3 py-2 rounded-lg cursor-pointer shrink-0"
              >
                <Link2 className="w-3.5 h-3.5" />
                Add link
              </button>
            </div>
          </div>
        )}

        {preview && <PhotoPreview file={preview.file} warnings={preview.warnings} busy={isUploading} onSend={sendPreview} onAgain={() => setPreview(null)} />}

        {error && (
          <div ref={errorRef} role="alert" tabIndex={-1} className="flex items-center gap-1.5 text-[11px] text-rose-600 font-semibold">
            <AlertCircle className="w-3.5 h-3.5 shrink-0" />
            <span>{error}</span>
          </div>
        )}
      </div>
    </div>
  );
};

// Founding tutors list (CEO, 10 Nov 2026; the gate is off until he says on): a tutor whose place has not opened sees the plain sentence here instead of the upload
// (the database refuses the upload as well). With the gate off, or if the database cannot say, this is the panel exactly as before.
export const VerificationDocumentsPanel: React.FC<{ tutorId: string; verified: boolean }> = ({ tutorId, verified }) => (
  <FoundingDocumentsGate>
    <DocumentsPanelBody tutorId={tutorId} verified={verified} />
  </FoundingDocumentsGate>
);
