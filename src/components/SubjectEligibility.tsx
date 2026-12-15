import React, { useCallback, useEffect, useState } from 'react';
import { AlertCircle, CheckCircle2, X } from 'lucide-react';
import { TutorSubjectCompetency } from '../types';
import { getErrorMessage } from '../lib/errors';
import { fetchGradeLevelSuggestions } from '../lib/queries';
import {
  DeclarationVersion,
  ExceptionRequest,
  ResultsDocument,
  SubjectMark,
  TutorQualification,
  exceptionStatusLine,
  explanationProblem,
  hasPassingMark,
  markForSubject,
  markLine,
  markProblem,
  isSchoolGrade,
} from '../lib/recruitment';
import {
  acceptDeclaration,
  fetchCurrentDeclaration,
  fetchMyEvidenceDocuments,
  fetchMyExceptionRequests,
  fetchMyMarks,
  fetchMyQualifications,
  submitQualification,
  submitSubjectException,
  submitSubjectMark,
} from '../lib/recruitmentData';

const FIELD = 'w-full bg-slate-100 text-xs font-semibold text-[#0F172A] rounded-lg px-2.5 py-2 focus:outline-none focus:ring-2 focus:ring-[#15803D]/20';
const BUTTON = 'bg-[#15803D] hover:bg-[#166534] disabled:opacity-60 text-white text-xs font-bold px-3 py-2 rounded-lg transition-all cursor-pointer';
const LINK_BUTTON = 'text-[11px] font-bold text-[#15803D] hover:underline cursor-pointer';

const RESULTS_TYPES = new Set(['subject_results', 'matric_certificate', 'university_transcript', 'sace_certificate']);
const CERTIFICATE_TYPES = new Set(['teaching_qualification', 'university_transcript', 'matric_certificate', 'sace_certificate', 'subject_results', 'proof_of_experience', 'practicum_letter']);

const DOC_LABEL: Record<string, string> = {
  subject_results: 'Subject results',
  matric_certificate: 'Matric certificate',
  university_transcript: 'University transcript',
  sace_certificate: 'SACE certificate',
  teaching_qualification: 'Teaching qualification',
  proof_of_experience: 'Proof of experience',
  practicum_letter: 'Practicum letter',
};

export interface EligibilityData {
  marks: SubjectMark[];
  qualifications: TutorQualification[];
  exceptions: ExceptionRequest[];
  documents: ResultsDocument[];
  declaration: DeclarationVersion | null;
  loaded: boolean;
}

// The tutor's own recruitment records, read once and again after each change.
export function useEligibilityData(tutorId: string): { data: EligibilityData; reload: () => void } {
  const [data, setData] = useState<EligibilityData>({ marks: [], qualifications: [], exceptions: [], documents: [], declaration: null, loaded: false });
  const [count, setCount] = useState(0);
  const reload = useCallback(() => setCount((c) => c + 1), []);
  useEffect(() => {
    let cancelled = false;
    Promise.all([
      fetchMyMarks().catch(() => [] as SubjectMark[]),
      fetchMyQualifications().catch(() => [] as TutorQualification[]),
      fetchMyExceptionRequests().catch(() => [] as ExceptionRequest[]),
      fetchMyEvidenceDocuments(tutorId).catch(() => [] as ResultsDocument[]),
      fetchCurrentDeclaration().catch(() => null),
    ]).then(([marks, qualifications, exceptions, documents, declaration]) => {
      if (!cancelled) setData({ marks, qualifications, exceptions, documents, declaration, loaded: true });
    });
    return () => {
      cancelled = true;
    };
  }, [tutorId, count]);
  return { data, reload };
}

const docOption = (d: ResultsDocument) => `${DOC_LABEL[d.documentType] ?? d.documentType} · ${new Date(d.uploadedAt).toLocaleDateString('en-ZA')}`;

const Problem: React.FC<{ text: string | null }> = ({ text }) =>
  text ? (
    <div className="flex items-start gap-1.5 text-[11px] text-rose-600 font-semibold">
      <AlertCircle className="w-3.5 h-3.5 shrink-0 mt-px" />
      <span>{text}</span>
    </div>
  ) : null;

// ---- "Enter your mark" -------------------------------------------------------------------------------------------------------------
const MarkForm: React.FC<{ subject: string; docs: ResultsDocument[]; onDone: () => void }> = ({ subject, docs, onDone }) => {
  const resultDocs = docs.filter((d) => RESULTS_TYPES.has(d.documentType));
  const [mark, setMark] = useState('');
  const [source, setSource] = useState('matric');
  const [documentId, setDocumentId] = useState(resultDocs[0]?.id ?? '');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const send = async () => {
    const problem = markProblem(mark) ?? (documentId ? null : 'Choose the results document that shows this mark.');
    if (problem) return setError(problem);
    setBusy(true);
    setError(null);
    try {
      await submitSubjectMark(subject, Number(mark.trim().replace(',', '.')), source, documentId);
      onDone();
    } catch (e) {
      setError(getErrorMessage(e, 'Could not save your mark.'));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="space-y-2">
      <p className="text-[11px] text-slate-600">Enter the mark your results document shows for {subject}. Tutorlage checks it against the document: 70% or more is needed.</p>
      {resultDocs.length === 0 ? (
        <p className="text-[11px] text-amber-700 font-semibold">Upload your results in "Verification Documents" first (choose Subject results), then come back here.</p>
      ) : (
        <>
          <div className="flex gap-2 flex-wrap">
            <input aria-label={`Your mark for ${subject}`} inputMode="decimal" value={mark} onChange={(e) => setMark(e.target.value)} placeholder="Mark %" className={`${FIELD} !w-24`} />
            <select aria-label="Where the mark is from" value={source} onChange={(e) => setSource(e.target.value)} className={`${FIELD} !w-auto cursor-pointer`}>
              <option value="matric">Matric</option>
              <option value="university">University</option>
              <option value="other">Other</option>
            </select>
            <select aria-label="Results document" value={documentId} onChange={(e) => setDocumentId(e.target.value)} className={`${FIELD} flex-1 min-w-[10rem] cursor-pointer`}>
              {resultDocs.map((d) => (
                <option key={d.id} value={d.id}>{docOption(d)}</option>
              ))}
            </select>
          </div>
          <button onClick={send} disabled={busy} className={BUTTON}>Send for checking</button>
        </>
      )}
      <Problem text={error} />
    </div>
  );
};

// ---- "Other qualification" --------------------------------------------------------------------------------------------------------
const QualificationForm: React.FC<{ docs: ResultsDocument[]; onDone: () => void }> = ({ docs, onDone }) => {
  // A teaching qualification or transcript is offered first; results and letters follow.
  const certDocs = docs.filter((d) => CERTIFICATE_TYPES.has(d.documentType)).sort((x, y) => Number(y.documentType === 'teaching_qualification') - Number(x.documentType === 'teaching_qualification'));
  const [name, setName] = useState('');
  const [type, setType] = useState('bachelors');
  const [institution, setInstitution] = useState('');
  const [country, setCountry] = useState('South Africa');
  const [year, setYear] = useState('');
  const [nqf, setNqf] = useState('');
  const [documentId, setDocumentId] = useState(certDocs[0]?.id ?? '');
  const [equivalencyId, setEquivalencyId] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const foreign = country.trim() !== '' && country.trim().toLowerCase() !== 'south africa';

  const send = async () => {
    const yearNum = Number(year);
    const problem = !name.trim()
      ? 'Enter the name of the qualification.'
      : !institution.trim() || !country.trim()
        ? 'Enter the awarding institution and its country.'
        : !Number.isInteger(yearNum) || yearNum < 1950 || yearNum > new Date().getFullYear()
          ? 'Enter the year you completed it.'
          : !documentId
            ? 'Upload the certificate in "Verification Documents" first, then choose it here.'
            : null;
    if (problem) return setError(problem);
    setBusy(true);
    setError(null);
    try {
      await submitQualification({
        name: name.trim(),
        type,
        institution: institution.trim(),
        country: country.trim(),
        year: yearNum,
        nqf: nqf ? Number(nqf) : null,
        documentId,
        equivalencyDocumentId: foreign && equivalencyId ? equivalencyId : null,
      });
      onDone();
    } catch (e) {
      setError(getErrorMessage(e, 'Could not save your qualification.'));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="space-y-2">
      <p className="text-[11px] text-slate-600">
        A completed tertiary qualification (NQF level 5 or higher) lets you offer subjects without a mark. Tutorlage checks the certificate and confirms the level.
      </p>
      <input aria-label="Qualification name" value={name} onChange={(e) => setName(e.target.value)} placeholder="e.g. BSc Mathematics" className={FIELD} />
      <div className="flex gap-2 flex-wrap">
        <select aria-label="Type of qualification" value={type} onChange={(e) => setType(e.target.value)} className={`${FIELD} !w-auto cursor-pointer`}>
          <option value="higher_certificate">Higher certificate</option>
          <option value="diploma">Diploma</option>
          <option value="bachelors">Bachelor's degree</option>
          <option value="teaching_qualification">Teaching qualification</option>
          <option value="honours">Honours</option>
          <option value="masters">Master's</option>
          <option value="doctorate">Doctorate</option>
          <option value="other">Other</option>
        </select>
        <input aria-label="Year completed" inputMode="numeric" value={year} onChange={(e) => setYear(e.target.value)} placeholder="Year completed" className={`${FIELD} !w-32`} />
        <input aria-label="NQF level if you know it" inputMode="numeric" value={nqf} onChange={(e) => setNqf(e.target.value)} placeholder="NQF level (if known)" className={`${FIELD} !w-40`} />
      </div>
      <div className="flex gap-2 flex-wrap">
        <input aria-label="Awarding institution" value={institution} onChange={(e) => setInstitution(e.target.value)} placeholder="Awarding institution" className={`${FIELD} flex-1 min-w-[10rem]`} />
        <input aria-label="Country" value={country} onChange={(e) => setCountry(e.target.value)} placeholder="Country" className={`${FIELD} !w-40`} />
      </div>
      <select aria-label="Certificate document" value={documentId} onChange={(e) => setDocumentId(e.target.value)} className={`${FIELD} cursor-pointer`}>
        {certDocs.length === 0 && <option value="">No documents uploaded yet</option>}
        {certDocs.map((d) => (
          <option key={d.id} value={d.id}>{docOption(d)}</option>
        ))}
      </select>
      {foreign && (
        <div>
          <p className="text-[11px] text-slate-600 mb-1">Studied outside South Africa? Add the SAQA equivalency letter if you have one.</p>
          <select aria-label="Equivalency document" value={equivalencyId} onChange={(e) => setEquivalencyId(e.target.value)} className={`${FIELD} cursor-pointer`}>
            <option value="">No equivalency letter yet</option>
            {certDocs.map((d) => (
              <option key={d.id} value={d.id}>{docOption(d)}</option>
            ))}
          </select>
        </div>
      )}
      <button onClick={send} disabled={busy} className={BUTTON}>Send for checking</button>
      <Problem text={error} />
    </div>
  );
};

// ---- exception request ------------------------------------------------------------------------------------------------------------
const ExceptionForm: React.FC<{ subject: TutorSubjectCompetency; docs: ResultsDocument[]; existing: ExceptionRequest | null; onDone: () => void }> = ({ subject, docs, existing, onDone }) => {
  const [grades, setGrades] = useState<string[]>([]);
  const [explanation, setExplanation] = useState(existing?.status === 'more_info_requested' ? existing.explanation : '');
  const [picked, setPicked] = useState<string[]>([]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    fetchGradeLevelSuggestions().then((g) => setGrades(g.filter(isSchoolGrade))).catch(() => setGrades([]));
  }, []);
  const [min, setMin] = useState(subject.minGradeLevel);
  const [max, setMax] = useState(subject.maxGradeLevel);

  const send = async () => {
    const problem = explanationProblem(explanation);
    if (problem) return setError(problem);
    setBusy(true);
    setError(null);
    try {
      await submitSubjectException({ subject: subject.subjectName, curriculum: subject.curriculum, minGrade: min, maxGrade: max, explanation: explanation.trim(), documentIds: picked });
      onDone();
    } catch (e) {
      setError(getErrorMessage(e, 'Could not send your request.'));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="space-y-2">
      {existing && <p className="text-[11px] font-semibold text-slate-700">{exceptionStatusLine(existing)}</p>}
      {(!existing || existing.status === 'more_info_requested' || existing.status === 'rejected' || existing.status === 'withdrawn') && (
        <>
          <p className="text-[11px] text-slate-600">
            No 70% mark or degree? Tell us why you can teach {subject.subjectName}. A person at Tutorlage reads it and may approve it for some grades.
          </p>
          <div className="flex items-center gap-2 flex-wrap">
            <select aria-label="Lowest grade you ask for" value={min} onChange={(e) => setMin(e.target.value)} className={`${FIELD} !w-auto cursor-pointer`}>
              {grades.map((g) => <option key={g} value={g}>{g}</option>)}
            </select>
            <span className="text-xs text-slate-500">to</span>
            <select aria-label="Highest grade you ask for" value={max} onChange={(e) => setMax(e.target.value)} className={`${FIELD} !w-auto cursor-pointer`}>
              {grades.map((g) => <option key={g} value={g}>{g}</option>)}
            </select>
          </div>
          <textarea aria-label="Why you can teach this subject" value={explanation} onChange={(e) => setExplanation(e.target.value)} rows={4} maxLength={2000} placeholder="Your experience, study or results in this subject" className={FIELD} />
          {docs.length > 0 && (
            <div className="space-y-1">
              <p className="text-[11px] text-slate-600">Attach documents that back it up (optional):</p>
              {docs.map((d) => (
                <label key={d.id} className="flex items-center gap-2 text-[11px] text-slate-700 cursor-pointer">
                  <input type="checkbox" checked={picked.includes(d.id)} onChange={(e) => setPicked(e.target.checked ? [...picked, d.id] : picked.filter((x) => x !== d.id))} />
                  {docOption(d)}
                </label>
              ))}
            </div>
          )}
          <button onClick={send} disabled={busy} className={BUTTON}>Send request</button>
        </>
      )}
      <Problem text={error} />
    </div>
  );
};

// ---- the competency declaration ---------------------------------------------------------------------------------------------------
export const DeclarationDialog: React.FC<{ declaration: DeclarationVersion; subjects: TutorSubjectCompetency[]; onClose: () => void; onDone: () => void }> = ({ declaration, subjects, onClose, onDone }) => {
  // Each of the tutor's subjects can be left out; none is ticked for them and the confirmation box starts unticked.
  const [chosen, setChosen] = useState<string[]>(subjects.map((s) => s.id));
  const [agreed, setAgreed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const send = async () => {
    const selections = subjects.filter((s) => chosen.includes(s.id)).map((s) => ({ subject: s.subjectName, curriculum: s.curriculum, min_grade: s.minGradeLevel, max_grade: s.maxGradeLevel }));
    if (selections.length === 0) return setError('Choose at least one subject.');
    if (!agreed) return setError('Tick the box to confirm the declaration.');
    setBusy(true);
    setError(null);
    try {
      await acceptDeclaration(declaration.version, selections);
      onDone();
    } catch (e) {
      setError(getErrorMessage(e, 'Could not save your declaration.'));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="fixed inset-0 z-50 bg-black/40 flex items-end sm:items-center justify-center p-3" role="dialog" aria-modal="true" aria-label={declaration.title}>
      <div className="bg-white rounded-2xl w-full max-w-lg max-h-[92vh] overflow-y-auto p-4 space-y-3">
        <div className="flex items-start justify-between gap-2">
          <h3 className="text-sm font-extrabold text-[#0F172A]">{declaration.title}</h3>
          <button onClick={onClose} aria-label="Close" className="p-1 rounded-full hover:bg-slate-100 cursor-pointer"><X className="w-4 h-4 text-slate-500" /></button>
        </div>
        <p className="text-xs text-slate-600">{declaration.intro}</p>
        <div className="space-y-1">
          {subjects.map((s) => (
            <label key={s.id} className="flex items-center gap-2 text-xs font-semibold text-[#0F172A] cursor-pointer">
              <input type="checkbox" checked={chosen.includes(s.id)} onChange={(e) => setChosen(e.target.checked ? [...chosen, s.id] : chosen.filter((x) => x !== s.id))} />
              {s.subjectName} <span className="text-[10px] font-normal text-slate-500">{s.curriculum} · {s.minGradeLevel} to {s.maxGradeLevel}</span>
            </label>
          ))}
        </div>
        <div className="bg-slate-50 rounded-xl p-3 border border-slate-200 space-y-1.5">
          <h4 className="text-xs font-bold text-[#0F172A]">{declaration.heading}</h4>
          {declaration.body.split('\n').map((line, i) => (
            <p key={i} className="text-[11px] text-slate-600">{line}</p>
          ))}
        </div>
        <label className="flex items-start gap-2 text-[11px] text-slate-700 cursor-pointer">
          <input type="checkbox" className="mt-0.5" checked={agreed} onChange={(e) => setAgreed(e.target.checked)} />
          <span>{declaration.acknowledgement}</span>
        </label>
        <Problem text={error} />
        <div className="flex justify-end gap-2">
          <button onClick={onClose} className="text-xs font-bold text-slate-600 px-3 py-2 cursor-pointer">Not now</button>
          <button onClick={send} disabled={busy} className={BUTTON}>Confirm</button>
        </div>
      </div>
    </div>
  );
};

// ---- the "how to get this approved" panel under a subject that is not approved ----------------------------------------------------
type Route = 'mark' | 'qualification' | 'exception';

export const SubjectNeeds: React.FC<{
  subject: TutorSubjectCompetency;
  subjects: TutorSubjectCompetency[];
  data: EligibilityData;
  reload: () => void;
}> = ({ subject, subjects, data, reload }) => {
  const [route, setRoute] = useState<Route | null>(null);
  const [showDeclaration, setShowDeclaration] = useState(false);
  const mark = markForSubject(data.marks, subject.subjectName);
  const exception = data.exceptions.find((e) => e.subjectName === subject.subjectName && e.curriculum === subject.curriculum) ?? null;
  const qualified = data.qualifications.some((q) => q.status === 'verified' && (q.confirmedNqfLevel ?? 0) >= 5);
  const pendingQualification = data.qualifications.find((q) => q.status === 'pending' || q.status === 'more_documents') ?? null;
  const done = () => {
    setRoute(null);
    reload();
  };
  if (!data.loaded || hasPassingMark(data.marks, subject.subjectName)) return null;

  return (
    <div className="mt-2 pt-2 border-t border-slate-100 space-y-2">
      <p className="text-[11px] font-semibold text-slate-700">To get this approved, choose one:</p>
      {mark && <p className="text-[11px] text-slate-600">{markLine(mark)}</p>}
      {pendingQualification && <p className="text-[11px] text-slate-600">Your {pendingQualification.name} is waiting for Tutorlage to check it.</p>}
      {exception && exception.status !== 'withdrawn' && <p className="text-[11px] text-slate-600">{exceptionStatusLine(exception)}</p>}
      <div className="flex flex-wrap gap-x-4 gap-y-1">
        <button className={LINK_BUTTON} onClick={() => setRoute(route === 'mark' ? null : 'mark')}>Enter your mark (70% or more)</button>
        {qualified ? (
          data.declaration && (
            <button className={LINK_BUTTON} onClick={() => setShowDeclaration(true)}>I hold a qualification: confirm my declaration</button>
          )
        ) : (
          <button className={LINK_BUTTON} onClick={() => setRoute(route === 'qualification' ? null : 'qualification')}>I have a degree or diploma</button>
        )}
        <button className={LINK_BUTTON} onClick={() => setRoute(route === 'exception' ? null : 'exception')}>Ask for an exception</button>
      </div>
      {route === 'mark' && <MarkForm subject={subject.subjectName} docs={data.documents} onDone={done} />}
      {route === 'qualification' && <QualificationForm docs={data.documents} onDone={done} />}
      {route === 'exception' && <ExceptionForm subject={subject} docs={data.documents} existing={exception} onDone={done} />}
      {showDeclaration && data.declaration && (
        <DeclarationDialog
          declaration={data.declaration}
          subjects={subjects.filter((s) => s.verificationStatus !== 'verified')}
          onClose={() => setShowDeclaration(false)}
          onDone={() => {
            setShowDeclaration(false);
            reload();
          }}
        />
      )}
    </div>
  );
};

export const VerifiedMarkNote: React.FC<{ marks: SubjectMark[]; subject: string }> = ({ marks, subject }) =>
  hasPassingMark(marks, subject) ? (
    <div className="flex items-center gap-1 text-[10px] text-[#15803D] font-semibold mt-1">
      <CheckCircle2 className="w-3 h-3" /> Mark checked
    </div>
  ) : null;
