import React, { useEffect, useRef, useState } from 'react';
import { Plus, Trash2, BookOpen, Check, Search, AlertCircle, Info } from 'lucide-react';
import { TeachingDialog } from './TeachingDialog';
import { CARD, HeadingRow, PRIMARY_BUTTON, SECONDARY_BUTTON } from './TeachingSummaryCards';
import { TutorSubjectCompetency } from '../types';
import { addTutorSubjectCompetency, fetchSubjectSuggestions, fetchGradeLevelSuggestions, logSubjectCandidate, fetchSubjectReviewNotes } from '../lib/queries';
import { getErrorMessage } from '../lib/errors';
import { competencyStatus, rejectedReasonLine, subjectAddedLine, subjectStatusLabel } from '../lib/subjectApproval';
import { capsGradeBand } from '../lib/subjectGradeDefaults';
import { SCHOOL_CURRICULA, isSchoolGrade } from '../lib/recruitment';
import { stopOfferingSubject } from '../lib/recruitmentData';
import { SubjectNeeds, VerifiedMarkNote, useEligibilityData } from './SubjectEligibility';

// The colours of the status shown beside each subject (waiting, approved, not approved).
const STATUS_STYLE = {
  pending: 'bg-amber-50 text-amber-700 border-amber-200',
  under_review: 'bg-amber-50 text-amber-700 border-amber-200',
  verified: 'bg-[#D1FAE5] text-[#08752F] border-[#A7F3D0]',
  rejected: 'bg-rose-50 text-rose-700 border-rose-200',
} as const;

// Tutorlage offers lessons for Grade R to Grade 12 only (recruitment standards, 9 Dec 2026), so there is no Tertiary curriculum here
// and the grade boxes stop at Grade 12.
const CURRICULUM_OPTIONS = SCHOOL_CURRICULA;

interface SubjectCompetencyEditorProps {
  tutorId: string;
  subjects: TutorSubjectCompetency[];
  onChange: (subjects: TutorSubjectCompetency[]) => void;
  // Told whether the Add a subject form holds a subject that has not been added (the Teaching page warns before a tab change loses it).
  onDirty?: (dirty: boolean) => void;
}

// The curriculum as people write it (caps -> CAPS); the stored value is unchanged.
const curriculumLabel = (value: string) => CURRICULUM_OPTIONS.find((c) => c.value === value)?.label ?? value;

// Lets a tutor add/remove the subjects they teach — the write side of
// tutor_subject_competencies (fetchTutorDashboard only ever read it). This
// is the thing that actually makes a tutor show up in subject-filtered
// search (see fetchTutors in queries.ts): with zero rows here, no subject
// search will ever match, no matter how complete the rest of the profile is.
// Since 19 Oct 2026 a subject the tutor adds waits for Tutorlage to approve it
// (the database stores it as pending); each subject shows where it stands, and
// a subject that was not approved shows the reason an admin gave.
export const SubjectCompetencyEditor: React.FC<SubjectCompetencyEditorProps> = ({ tutorId, subjects, onChange, onDirty }) => {
  const [subjectOptions, setSubjectOptions] = useState<string[]>([]);
  const [gradeLevelOptions, setGradeLevelOptions] = useState<string[]>([]);
  const [reviewNotes, setReviewNotes] = useState<Record<string, string>>({});
  const { data: eligibility, reload: reloadEligibility } = useEligibilityData(tutorId);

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
  const [stoppingId, setStoppingId] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [candidateNotice, setCandidateNotice] = useState<string | null>(null);
  // The Add a subject panel, and the subject waiting for "Remove" to be confirmed.
  const [addOpen, setAddOpen] = useState(false);
  const [toRemove, setToRemove] = useState<TutorSubjectCompetency | null>(null);
  useEffect(() => { onDirty?.(addOpen && subjectName.trim() !== ''); }, [addOpen, subjectName, onDirty]);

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
      .then((all) => {
        const names = all.filter(isSchoolGrade);
        // No range is chosen for the tutor (11 Dec 2026, specification 8.3: a ready-made Grade R to Adult range made it too easy to claim every level).
        setGradeLevelOptions(names);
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
    if (minIdx === -1 || maxIdx === -1) {
      setError('Choose the lowest and highest grade you teach.');
      return;
    }
    if (minIdx > maxIdx) {
      setError('Grade range is invalid — "from" must not be after "to".');
      return;
    }

    // Self-expanding taxonomy: a subject not on the official list isn't
    // blocked — it's added to the tutor's profile (waiting for Tutorlage to
    // approve it, like every subject) and separately logged as a candidate
    // for the official list.
    const known = subjectOptions.find((s) => s.toLowerCase() === trimmedName.toLowerCase());
    const isKnownSubject = !!known;

    // A subject that is not on Tutorlage's list cannot be approved, so it is not added to the profile: it is logged for Tutorlage to
    // consider adding to the list, and the tutor is told so.
    if (!known) {
      setIsSaving(true);
      try {
        await logSubjectCandidate(tutorId, trimmedName, curriculum);
        setCandidateNotice(`"${trimmedName}" is not on our subject list yet. We have noted it for Tutorlage to consider; it cannot be offered until it is added.`);
        setSubjectName('');
      } catch (e) {
        setError(getErrorMessage(e, 'Could not note that subject.'));
      } finally {
        setIsSaving(false);
      }
      return;
    }

    setIsSaving(true);
    try {
      const competency = await addTutorSubjectCompetency(tutorId, {
        subjectName: known,
        curriculum,
        minGradeLevel,
        maxGradeLevel,
      });
      onChange([...subjects, competency]);
      setSubjectName('');
      setGradesTouched(false);
      restoreGrades();
      setAddOpen(false);

      // The wording follows the status the database actually stored: approved rows are live, everything else waits.
      const status = competencyStatus(competency.verificationStatus);
      if (status !== 'verified') {
        setCandidateNotice(subjectAddedLine(trimmedName, status, isKnownSubject));
      }
      reloadEligibility();
    } catch (e) {
      setError(getErrorMessage(e, 'Could not add that subject.'));
    } finally {
      setIsSaving(false);
    }
  };

  // A tutor can no longer delete a subject row: stopping an offer moves it to a history the booking pages never read.
  const handleStop = async (s: TutorSubjectCompetency) => {
    setToRemove(null);
    setError(null);
    setStoppingId(s.id);
    try {
      await stopOfferingSubject(s.id);
      onChange(subjects.filter((x) => x.id !== s.id));
    } catch (e) {
      setError(getErrorMessage(e, 'Could not stop offering that subject.'));
    } finally {
      setStoppingId(null);
    }
  };

  const field = 'teaching-input min-w-0 w-full min-h-[46px] bg-[#F5F7F9] border border-[#E0E6ED] text-base md:text-sm font-semibold text-[#0D1728] rounded-[10px] px-3 focus:outline-none cursor-pointer';
  const label = 'block text-sm font-semibold text-[#0D1728] mb-1.5';
  const minIdx = gradeLevelOptions.indexOf(minGradeLevel);
  const maxIdx = gradeLevelOptions.indexOf(maxGradeLevel);
  const gradesBackwards = minIdx !== -1 && maxIdx !== -1 && minIdx > maxIdx;
  const canAdd = !isSaving && subjectName.trim() !== '' && minIdx !== -1 && maxIdx !== -1 && !gradesBackwards;
  const closeAdd = () => { setAddOpen(false); setError(null); };
  const notices = (
    <>
      {error && !addOpen && (
        <div className="flex items-center gap-1.5 mt-3 text-[13px] text-rose-700 font-semibold" role="alert">
          <AlertCircle className="w-4 h-4 shrink-0" aria-hidden="true" />
          <span>{error}</span>
        </div>
      )}
      {candidateNotice && (
        <div className="flex items-start gap-1.5 mt-3 text-[13px] text-[#006F29] font-semibold" role="status">
          <Info className="w-4 h-4 shrink-0 mt-px" aria-hidden="true" />
          <span>{candidateNotice}</span>
        </div>
      )}
    </>
  );
  return (
    <section className={CARD} aria-label="Subjects taught" data-subjects-card>
      <HeadingRow
        icon={BookOpen}
        title="Subjects taught"
        right={<button type="button" onClick={() => { setError(null); setCandidateNotice(null); setAddOpen(true); }} className={`${PRIMARY_BUTTON} shrink-0`} data-add-subject><Plus className="w-[18px] h-[18px]" aria-hidden="true" /> Add subject</button>}
      />
      <p className="text-[13px] text-slate-600 -mt-1.5 mb-3">Manage the subjects and grade levels you offer.</p>

      <div className="space-y-3">
        {subjects.length === 0 ? (
          <div className="rounded-xl p-4 border border-dashed border-[#CBD5E1] text-center">
            <p className="text-[13px] text-slate-600">No subjects added yet. Add one so learners searching for it can find you.</p>
          </div>
        ) : (
          subjects.map((s) => {
            const status = competencyStatus(s.verificationStatus);
            const reason = status === 'rejected' ? rejectedReasonLine(s.reviewNote ?? reviewNotes[s.id]) : null;
            return (
            <div key={s.id} data-subject-row className="rounded-xl p-3 sm:p-4 border border-[#E0E6ED]">
              <div className="min-h-[64px] flex items-start sm:items-center gap-3 md:gap-4">
              {/* a smaller tile on a phone, so a long subject name keeps its width and breaks between words */}
              <span className="w-10 h-10 sm:w-[52px] sm:h-[52px] rounded-xl bg-[#D1FAE5] flex items-center justify-center shrink-0" aria-hidden="true">
                <BookOpen className="w-5 h-5 sm:w-[26px] sm:h-[26px] text-[#008C32]" strokeWidth={2} />
              </span>
              <div className="min-w-0 flex-1">
                <div className="text-base sm:text-[17px] font-semibold text-[#0D1728] break-words">{s.subjectName}</div>
                <div className="text-sm text-slate-600 mt-0.5 break-words">{curriculumLabel(s.curriculum)} · {s.minGradeLevel} – {s.maxGradeLevel}</div>
                <div className="mt-1.5">
                  <span className={`inline-flex items-center gap-1 h-6 text-xs font-semibold px-2.5 rounded-full border ${STATUS_STYLE[status]}`}>
                    {status === 'verified' && <Check className="w-3 h-3" strokeWidth={2.5} aria-hidden="true" />}
                    {subjectStatusLabel(status)}
                  </span>
                </div>
                {reason && <div className="text-xs text-rose-700 mt-1">{reason}</div>}
              </div>
              <button
                type="button"
                onClick={() => setToRemove(s)}
                disabled={stoppingId === s.id}
                className="teaching-icon-button !w-11 !h-11 rounded-full border border-[#E0E6ED] text-slate-500 hover:bg-rose-50 hover:text-[#DC2626] hover:border-rose-200 disabled:opacity-50 shrink-0"
                aria-label={`Stop offering ${s.subjectName}`}
              >
                <Trash2 className="w-[18px] h-[18px]" aria-hidden="true" />
              </button>
              </div>
              {status === 'verified' ? <VerifiedMarkNote marks={eligibility.marks} subject={s.subjectName} /> : <SubjectNeeds subject={s} subjects={subjects} data={eligibility} reload={reloadEligibility} />}
            </div>
            );
          })
        )}
      </div>
      {notices}

      <TeachingDialog open={addOpen} onClose={closeAdd} title="Add a subject" lead="Select the subject and the grades you can teach.">
        <div>
          <label htmlFor="add-subject-name" className={label}>Subject</label>
          <div className="relative min-w-0">
            <Search className="w-[18px] h-[18px] text-slate-500 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" aria-hidden="true" />
            <input
              id="add-subject-name"
              type="text"
              list="subject-options"
              value={subjectName}
              onChange={(e) => handleSubjectChange(e.target.value)}
              placeholder="Search or type a new subject"
              className={`${field} !pl-10 !cursor-text`}
            />
          </div>
          <datalist id="subject-options">
            {subjectOptions.map((o) => (
              <option key={o} value={o} />
            ))}
          </datalist>
        </div>
        <div>
          <label htmlFor="add-subject-curriculum" className={label}>Curriculum</label>
          <select id="add-subject-curriculum" value={curriculum} onChange={(e) => setCurriculum(e.target.value)} className={field}>
            {CURRICULUM_OPTIONS.map((c) => (
              <option key={c.value} value={c.value}>{c.label}</option>
            ))}
          </select>
          {curriculum === 'primary_caps' && (
            <p className="text-xs text-slate-600 mt-1.5">Choose CAPS if you teach learners at any school. Primary CAPS only matches learners at schools listed as primary schools.</p>
          )}
        </div>
        <div className="grid grid-cols-1 min-[420px]:grid-cols-2 gap-3">
          <div>
            <label htmlFor="add-subject-min" className={label}>From grade</label>
            <select id="add-subject-min" value={minGradeLevel} onChange={(e) => moveGrade('min', e.target.value)} className={field} aria-invalid={gradesBackwards || undefined}>
              <option value="" disabled>Choose a grade</option>
              {gradeLevelOptions.map((g) => (
                <option key={g} value={g}>{g}</option>
              ))}
            </select>
          </div>
          <div>
            <label htmlFor="add-subject-max" className={label}>To grade</label>
            <select id="add-subject-max" value={maxGradeLevel} onChange={(e) => moveGrade('max', e.target.value)} className={field} aria-invalid={gradesBackwards || undefined}>
              <option value="" disabled>Choose a grade</option>
              {gradeLevelOptions.map((g) => (
                <option key={g} value={g}>{g}</option>
              ))}
            </select>
          </div>
        </div>
        {gradesBackwards && <p className="text-[13px] text-rose-700 font-semibold" role="alert">The "to" grade must not come before the "from" grade.</p>}
        {appliedBand && (
          <p className="text-xs text-slate-600">CAPS teaches this subject in {appliedBand.min} to {appliedBand.max}. Change the grades if you teach fewer.</p>
        )}
        <p className="flex items-start gap-2 text-[13px] text-slate-700 bg-[#F5F7F9] rounded-[10px] px-3 py-2.5">
          <Info className="w-4 h-4 text-[#008C32] shrink-0 mt-0.5" aria-hidden="true" />
          Only add subjects and grades you are qualified to teach and can teach confidently. Tutorlage checks each one.
        </p>
        {error && (
          <div className="flex items-center gap-1.5 text-[13px] text-rose-700 font-semibold" role="alert">
            <AlertCircle className="w-4 h-4 shrink-0" aria-hidden="true" />
            <span>{error}</span>
          </div>
        )}
        <div className="flex flex-wrap justify-end gap-2 pt-1">
          <button type="button" onClick={closeAdd} disabled={isSaving} className={SECONDARY_BUTTON}>Cancel</button>
          <button type="button" onClick={handleAdd} disabled={!canAdd} className={`${PRIMARY_BUTTON} disabled:cursor-not-allowed`} data-add-subject-submit>
            <Plus className="w-[18px] h-[18px]" aria-hidden="true" /> {isSaving ? 'Adding…' : 'Add subject'}
          </button>
        </div>
      </TeachingDialog>

      <TeachingDialog open={toRemove !== null} onClose={() => setToRemove(null)} title="Stop offering subject">
        {toRemove && (
          <>
            <p className="text-sm text-[#0D1728]">
              Stop offering <strong>{toRemove.subjectName}</strong> ({curriculumLabel(toRemove.curriculum)}, {toRemove.minGradeLevel} – {toRemove.maxGradeLevel})?
            </p>
            <p className="text-[13px] text-slate-600">Learners searching for this subject will no longer find you for it.{competencyStatus(toRemove.verificationStatus) === 'verified' ? ' If you add it again later, it may need Tutorlage’s approval again.' : ''}</p>
            <div className="flex flex-wrap justify-end gap-2">
              <button type="button" onClick={() => setToRemove(null)} className={SECONDARY_BUTTON}>Keep it</button>
              <button type="button" onClick={() => handleStop(toRemove)} className="teaching-button inline-flex items-center justify-center gap-1.5 min-h-11 px-4 rounded-lg bg-[#B91C1C] hover:bg-[#991B1B] text-white text-sm font-semibold cursor-pointer" data-confirm-remove>
                <Trash2 className="w-[18px] h-[18px]" aria-hidden="true" /> Stop offering
              </button>
            </div>
          </>
        )}
      </TeachingDialog>
    </section>
  );
};
