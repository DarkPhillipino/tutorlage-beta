import React, { useEffect, useRef, useState } from 'react';
import { Plus, Trash2, BookOpen, Check, Search, AlertCircle, Info } from 'lucide-react';
import { TutorSubjectCompetency } from '../types';
import { addTutorSubjectCompetency, deleteTutorSubjectCompetency, fetchSubjectSuggestions, fetchGradeLevelSuggestions, logSubjectCandidate, fetchSubjectReviewNotes } from '../lib/queries';
import { getErrorMessage } from '../lib/errors';
import { competencyStatus, rejectedReasonLine, subjectAddedLine, subjectStatusLabel } from '../lib/subjectApproval';
import { capsGradeBand } from '../lib/subjectGradeDefaults';

// The colours of the status shown beside each subject (waiting, approved, not approved).
const STATUS_STYLE = {
  pending: 'bg-amber-50 text-amber-700 border-amber-200',
  under_review: 'bg-amber-50 text-amber-700 border-amber-200',
  verified: 'bg-[#D1FAE5] text-[#08752F] border-[#A7F3D0]',
  rejected: 'bg-rose-50 text-rose-700 border-rose-200',
} as const;

// Curriculum is a fixed Postgres enum (see CLAUDE.md's routing table), not a
// reference table — hardcoded here the same way TIER_ICONS is hardcoded in
// TierSelectionPage.tsx.
const CURRICULUM_OPTIONS: { value: string; label: string }[] = [
  { value: 'caps', label: 'CAPS' },
  { value: 'ieb', label: 'IEB' },
  { value: 'cambridge', label: 'Cambridge' },
  { value: 'tertiary', label: 'Tertiary' },
  { value: 'primary_caps', label: 'Primary CAPS' },
  { value: 'other', label: 'Other' },
];

interface SubjectCompetencyEditorProps {
  tutorId: string;
  subjects: TutorSubjectCompetency[];
  onChange: (subjects: TutorSubjectCompetency[]) => void;
}

// Lets a tutor add/remove the subjects they teach — the write side of
// tutor_subject_competencies (fetchTutorDashboard only ever read it). This
// is the thing that actually makes a tutor show up in subject-filtered
// search (see fetchTutors in queries.ts): with zero rows here, no subject
// search will ever match, no matter how complete the rest of the profile is.
// Since 19 Oct 2026 a subject the tutor adds waits for Tutorlage to approve it
// (the database stores it as pending); each subject shows where it stands, and
// a subject that was not approved shows the reason an admin gave.
export const SubjectCompetencyEditor: React.FC<SubjectCompetencyEditorProps> = ({ tutorId, subjects, onChange }) => {
  const [subjectOptions, setSubjectOptions] = useState<string[]>([]);
  const [gradeLevelOptions, setGradeLevelOptions] = useState<string[]>([]);
  const [reviewNotes, setReviewNotes] = useState<Record<string, string>>({});

  const rejectedIds = subjects.filter((s) => s.verificationStatus === 'rejected').map((s) => s.id).join(',');
  useEffect(() => {
    if (!rejectedIds) return;
    let cancelled = false;
    fetchSubjectReviewNotes().then((notes) => {
      if (!cancelled) setReviewNotes(notes);
    });
    return () => {
      cancelled = true;
    };
  }, [rejectedIds]);

  const [subjectName, setSubjectName] = useState('');
  const [curriculum, setCurriculum] = useState(CURRICULUM_OPTIONS[0].value);
  const [minGradeLevel, setMinGradeLevel] = useState('');
  const [maxGradeLevel, setMaxGradeLevel] = useState('');
  // True once the tutor has moved a grade box herself; until then a Grade R to 9 subject sets the boxes to the grades CAPS teaches it in.
  const [gradesTouched, setGradesTouched] = useState(false);
  const [isSaving, setIsSaving] = useState(false);
  const [deletingId, setDeletingId] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [candidateNotice, setCandidateNotice] = useState<string | null>(null);

  useEffect(() => {
    fetchSubjectSuggestions()
      .then((names) => {
        setSubjectOptions(names);
      })
      .catch((err) => {
        console.error('fetchSubjectSuggestions failed:', err);
        setSubjectOptions([]);
      });
    fetchGradeLevelSuggestions()
      .then((names) => {
        setGradeLevelOptions(names);
        setMinGradeLevel((prev) => prev || names[0] || '');
        setMaxGradeLevel((prev) => prev || names[names.length - 1] || '');
      })
      .catch((err) => {
        console.error('fetchGradeLevelSuggestions failed:', err);
        setGradeLevelOptions([]);
      });
  }, []);

  // The grade boxes follow a CAPS Grade R to 9 subject until the tutor moves one herself: the subject sets its own grades, and any other
  // subject (or a clear box, or adding it) puts the boxes back to what they were before. Tutorlage still approves the grades that are saved.
  const beforeBand = useRef<{ min: string; max: string } | null>(null);
  const restoreGrades = () => {
    if (!beforeBand.current) return;
    setMinGradeLevel(beforeBand.current.min);
    setMaxGradeLevel(beforeBand.current.max);
    beforeBand.current = null;
  };
  const handleSubjectChange = (value: string) => {
    setSubjectName(value);
    if (gradesTouched || gradeLevelOptions.length === 0) return;
    const band = capsGradeBand(value, gradeLevelOptions);
    if (band) {
      if (!beforeBand.current) beforeBand.current = { min: minGradeLevel, max: maxGradeLevel };
      setMinGradeLevel(band.min);
      setMaxGradeLevel(band.max);
    } else {
      restoreGrades();
    }
  };
  const moveGrade = (which: 'min' | 'max', value: string) => {
    setGradesTouched(true);
    beforeBand.current = null;
    if (which === 'min') setMinGradeLevel(value);
    else setMaxGradeLevel(value);
  };
  const appliedBand = gradesTouched ? null : capsGradeBand(subjectName, gradeLevelOptions);

  const handleAdd = async () => {
    setError(null);
    setCandidateNotice(null);
    const trimmedName = subjectName.trim();
    if (!trimmedName) {
      setError('Enter a subject.');
      return;
    }
    const minIdx = gradeLevelOptions.indexOf(minGradeLevel);
    const maxIdx = gradeLevelOptions.indexOf(maxGradeLevel);
    if (minIdx === -1 || maxIdx === -1 || minIdx > maxIdx) {
      setError('Grade range is invalid — "from" must not be after "to".');
      return;
    }

    // Self-expanding taxonomy: a subject not on the official list isn't
    // blocked — it's added to the tutor's profile (waiting for Tutorlage to
    // approve it, like every subject) and separately logged as a candidate
    // for the official list.
    const isKnownSubject = subjectOptions.some((s) => s.toLowerCase() === trimmedName.toLowerCase());

    setIsSaving(true);
    try {
      const competency = await addTutorSubjectCompetency(tutorId, {
        subjectName: trimmedName,
        curriculum,
        minGradeLevel,
        maxGradeLevel,
      });
      onChange([...subjects, competency]);
      setSubjectName('');
      setGradesTouched(false);
      restoreGrades();

      if (!isKnownSubject) {
        logSubjectCandidate(tutorId, trimmedName, curriculum).catch((e) =>
          console.error('logSubjectCandidate failed:', e)
        );
      }
      // The wording follows the status the database actually stored: approved rows are live, everything else waits.
      const status = competencyStatus(competency.verificationStatus);
      if (!isKnownSubject || status !== 'verified') {
        setCandidateNotice(subjectAddedLine(trimmedName, status, isKnownSubject));
      }
    } catch (e) {
      setError(getErrorMessage(e, 'Could not add that subject.'));
    } finally {
      setIsSaving(false);
    }
  };

  const handleDelete = async (id: string) => {
    setError(null);
    setDeletingId(id);
    try {
      await deleteTutorSubjectCompetency(id);
      onChange(subjects.filter((s) => s.id !== id));
    } catch (e) {
      setError(getErrorMessage(e, 'Could not remove that subject.'));
    } finally {
      setDeletingId(null);
    }
  };

  const field = 'teaching-input min-w-0 w-full min-h-11 md:min-h-[42px] bg-[#F5F7F9] border border-[#E0E6ED] text-base md:text-sm font-semibold text-[#0D1728] rounded-lg md:rounded-[10px] px-3 focus:outline-none cursor-pointer';
  return (
    <section aria-label="Subjects taught" data-subjects-card>
      <h2 className="flex items-center gap-2.5 text-lg md:text-xl font-bold text-[#0D1728] mb-2.5">
        <BookOpen className="w-[22px] h-[22px] md:w-6 md:h-6 text-[#008C32]" strokeWidth={2} aria-hidden="true" />
        Subjects Taught
      </h2>

      <div className="space-y-2 mb-2.5">
        {subjects.length === 0 ? (
          <div className="bg-white rounded-xl p-4 border border-[#E0E6ED] text-center">
            <p className="text-[13px] text-slate-600">No subjects added yet — add one below so students searching for it can find you.</p>
          </div>
        ) : (
          subjects.map((s) => {
            const status = competencyStatus(s.verificationStatus);
            const reason = status === 'rejected' ? rejectedReasonLine(s.reviewNote ?? reviewNotes[s.id]) : null;
            return (
            <div key={s.id} className="bg-white rounded-xl p-3 border border-[#E0E6ED] min-h-[82px] flex items-center gap-3 shadow-[0_2px_5px_rgba(15,23,42,0.03)]">
              <span className="w-12 h-12 rounded-xl bg-[#D1FAE5] flex items-center justify-center shrink-0" aria-hidden="true">
                <BookOpen className="w-6 h-6 md:w-[26px] md:h-[26px] text-[#008C32]" strokeWidth={2} />
              </span>
              <div className="min-w-0 flex-1">
                <div className="text-base font-bold text-[#0D1728] break-words">{s.subjectName}</div>
                <div className="text-[13px] text-slate-600 mt-0.5">{s.curriculum} · {s.minGradeLevel} – {s.maxGradeLevel}</div>
                <div className="mt-1">
                  <span className={`inline-flex items-center gap-1 h-[22px] text-xs font-semibold px-2.5 rounded-full border ${STATUS_STYLE[status]}`}>
                    {status === 'verified' && <Check className="w-3 h-3" strokeWidth={2.5} aria-hidden="true" />}
                    {subjectStatusLabel(status)}
                  </span>
                </div>
                {reason && <div className="text-xs text-rose-700 mt-1">{reason}</div>}
              </div>
              <button
                type="button"
                onClick={() => handleDelete(s.id)}
                disabled={deletingId === s.id}
                className="teaching-icon-button !w-11 !h-11 md:!w-[34px] md:!h-[34px] rounded-full border border-[#E0E6ED] text-slate-500 hover:bg-rose-50 hover:text-[#DC2626] hover:border-rose-200 disabled:opacity-50 shrink-0"
                aria-label={`Remove ${s.subjectName}`}
              >
                <Trash2 className="w-[18px] h-[18px]" aria-hidden="true" />
              </button>
            </div>
            );
          })
        )}
      </div>

      <div className="bg-white rounded-xl p-3 border border-[#E0E6ED] space-y-2.5">
        <div className="grid grid-cols-1 sm:grid-cols-[7fr_3fr] gap-2.5">
          <div className="relative min-w-0">
            <Search className="w-[18px] h-[18px] text-slate-500 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" aria-hidden="true" />
            <input
              type="text"
              list="subject-options"
              aria-label="Subject"
              value={subjectName}
              onChange={(e) => handleSubjectChange(e.target.value)}
              placeholder="e.g. Mathematics, or type a new subject"
              className={`${field} !pl-10 !cursor-text`}
            />
          </div>
          <datalist id="subject-options">
            {subjectOptions.map((s) => (
              <option key={s} value={s} />
            ))}
          </datalist>
          <select
            aria-label="Curriculum"
            value={curriculum}
            onChange={(e) => setCurriculum(e.target.value)}
            className={field}
          >
            {CURRICULUM_OPTIONS.map((c) => (
              <option key={c.value} value={c.value}>{c.label}</option>
            ))}
          </select>
        </div>
        <div className="grid grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] sm:grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)_auto] items-center gap-2.5">
          <select
            aria-label="Lowest grade"
            value={minGradeLevel}
            onChange={(e) => moveGrade('min', e.target.value)}
            className={field}
          >
            {gradeLevelOptions.map((g) => (
              <option key={g} value={g}>{g}</option>
            ))}
          </select>
          <span className="text-sm text-slate-600">to</span>
          <select
            aria-label="Highest grade"
            value={maxGradeLevel}
            onChange={(e) => moveGrade('max', e.target.value)}
            className={field}
          >
            {gradeLevelOptions.map((g) => (
              <option key={g} value={g}>{g}</option>
            ))}
          </select>
          <button
            type="button"
            onClick={handleAdd}
            disabled={isSaving}
            className="teaching-button col-span-3 sm:col-span-1 inline-flex items-center justify-center gap-1.5 min-h-11 md:min-h-[42px] bg-[#00852E] hover:bg-[#006F29] disabled:opacity-60 text-white text-sm font-semibold px-4 rounded-lg cursor-pointer"
          >
            <Plus className="w-[18px] h-[18px]" aria-hidden="true" />
            Add Subject
          </button>
        </div>
        {appliedBand && (
          <p className="text-xs text-slate-600">
            CAPS teaches this subject in {appliedBand.min} to {appliedBand.max}. Change the grades if you teach fewer.
          </p>
        )}
        {curriculum === 'primary_caps' && (
          <p className="text-xs text-slate-600">
            Choose CAPS if you teach learners at any school. Primary CAPS only matches learners at schools listed as primary schools.
          </p>
        )}
      </div>

      {error && (
        <div className="flex items-center gap-1.5 mt-2 text-[13px] text-rose-600 font-semibold">
          <AlertCircle className="w-4 h-4 shrink-0" aria-hidden="true" />
          <span>{error}</span>
        </div>
      )}
      {candidateNotice && (
        <div className="flex items-start gap-1.5 mt-2 text-[13px] text-[#006F29] font-semibold">
          <Info className="w-4 h-4 shrink-0 mt-px" aria-hidden="true" />
          <span>{candidateNotice}</span>
        </div>
      )}
    </section>
  );
};
