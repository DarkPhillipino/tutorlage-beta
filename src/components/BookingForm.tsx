import React, { useEffect, useState } from 'react';
import { MapPin, CalendarDays, ChevronDown, ArrowRight, Search, GraduationCap } from 'lucide-react';
import { BookingFormState } from '../types';
import { fetchSubjectSuggestions } from '../lib/queries';
import { describeSchedule } from '../lib/requestSchedule';

// The graduation cap and books picture (public/images/education-hero-v2.webp), a transparent decorative image: empty alt text, never text inside it.
const HERO_IMAGE_URL = `${import.meta.env?.BASE_URL ?? '/'}images/education-hero-v2.webp`;

interface BookingFormProps {
  formState: BookingFormState;
  setFormState: React.Dispatch<React.SetStateAction<BookingFormState>>;
  gradeLevel: string; // account-level, read-only here — see onChangeGradeLevel
  onChangeGradeLevel: () => void;
  // The words on the grade button when no grade is showing (a parent must choose a learner first); default "Set in account".
  gradeSetLabel?: string;
  onChangeInstitution: () => void;
  onOpenScheduleModal: () => void;
  onSeePrices: () => void;
}

export const BookingForm: React.FC<BookingFormProps> = ({
  formState,
  setFormState,
  gradeLevel,
  onChangeGradeLevel,
  gradeSetLabel = 'Set in account',
  onChangeInstitution,
  onOpenScheduleModal,
  onSeePrices,
}) => {
  const [showSubjectSuggestions, setShowSubjectSuggestions] = useState(false);
  const [subjectOptions, setSubjectOptions] = useState<string[]>([]);

  useEffect(() => {
    fetchSubjectSuggestions()
      .then(setSubjectOptions)
      .catch((err) => {
        console.error('fetchSubjectSuggestions failed:', err);
        setSubjectOptions([]);
      });
  }, []);

  const filteredSubjects = subjectOptions.filter(s =>
    s.toLowerCase().includes(formState.subject.toLowerCase())
  );

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    onSeePrices();
  };

  const scheduleText = formState.scheduleType === 'now' ? 'Schedule session' : describeSchedule(formState);

  return (
    <div
      id="book-a-tutor"
      className="dash-hero relative isolate overflow-hidden rounded-[24px] p-5 sm:p-[30px] lg:min-h-[560px] xl:min-h-[600px] h-full flex flex-col shadow-[0_4px_16px_rgba(15,23,42,0.06),0_1px_3px_rgba(15,23,42,0.04)] scroll-mt-28"
    >
      {/* Decorative layers: behind the content, never catch a tap */}
      <span aria-hidden="true" className="dash-hero-curve pointer-events-none absolute -z-10" />
      <img
        src={HERO_IMAGE_URL}
        alt=""
        width={640}
        height={638}
        decoding="async"
        draggable={false}
        className="dash-hero-art pointer-events-none select-none absolute right-3 top-4 sm:right-6 sm:top-5 w-[104px] sm:w-[150px] lg:w-[clamp(150px,12.5vw,215px)] h-auto object-contain"
      />

      {/* Institution: top-left, wraps before it reaches the picture */}
      <div className="dash-hero-inst relative z-10 pr-[116px] sm:pr-[176px] lg:pr-[clamp(170px,14vw,240px)] text-sm sm:text-base">
        <div className="flex items-start gap-2 text-white font-semibold min-w-0">
          <MapPin className="w-[18px] h-[18px] mt-0.5 text-[#22C55E] shrink-0" aria-hidden="true" />
          <span className="break-words min-w-0">{formState.institution || 'Select your institution'}</span>
        </div>
        <button
          type="button"
          onClick={onChangeInstitution}
          className="dash-hero-change mt-1 py-2.5 -my-1 min-h-[44px] text-white font-semibold underline underline-offset-4 decoration-white/70 hover:text-[#86EFAC] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#22C55E] focus-visible:ring-offset-2 focus-visible:ring-offset-[#0B172B] rounded-md cursor-pointer"
        >
          Change institution
        </button>
      </div>

      {/* Heading and supporting line: held clear of the picture */}
      <div className="dash-hero-top relative z-10 mt-3 lg:mt-4 pr-0 sm:pr-[170px] lg:pr-[clamp(150px,13vw,230px)]">
        <h1 className="text-4xl sm:text-5xl lg:text-[clamp(2.75rem,3.7vw,4rem)] font-extrabold leading-[1.05] tracking-[-0.035em] text-white">
          Book a <span className="text-[#22C55E]">tutor</span>
        </h1>
        <p className="dash-hero-p mt-3 text-base sm:text-[17px] lg:text-[18px] leading-[1.5] text-[#C7D3E2] max-w-[34ch]">
          Get 1-on-1 help, exam prep and homework support from verified tutors.
        </p>
      </div>

      {/* The booking form sits in its own white container */}
      <form
        onSubmit={handleSubmit}
        className="dash-hero-form relative z-10 mt-6 lg:mt-auto lg:pt-6 w-full"
      >
        <div className="bg-white rounded-[22px] p-4 sm:p-[18px] space-y-3 shadow-[0_8px_24px_rgba(2,8,23,0.28)]">

          {/* 1. Subject or skill (autocomplete as before) */}
          <div className="relative">
            <label className="dash-field relative flex items-center min-h-[56px] bg-[#F7F9FC] rounded-[14px] px-4 border border-[#E1E7EF] focus-within:border-[#147B32] focus-within:bg-white focus-within:ring-2 focus-within:ring-[#147B32]/25 transition-all cursor-text">
              <Search className="w-5 h-5 text-[#0F172A] shrink-0 mr-3" aria-hidden="true" />
              <span className="sr-only">Subject or skill</span>
              <input
                type="text"
                value={formState.subject}
                onChange={(e) => setFormState(prev => ({ ...prev, subject: e.target.value }))}
                onFocus={() => setShowSubjectSuggestions(true)}
                onBlur={() => setTimeout(() => setShowSubjectSuggestions(false), 200)}
                placeholder="Enter subject or skill (e.g. Math, Python)"
                className="w-full bg-transparent text-[#0F172A] placeholder-[#64748B] text-[15px] sm:text-base lg:text-[17px] font-medium focus:outline-none"
              />
            </label>

            {showSubjectSuggestions && filteredSubjects.length > 0 && (
              <div className="absolute left-0 right-0 mt-1 bg-white rounded-xl shadow-xl border border-slate-200 py-2 z-30 max-h-56 overflow-y-auto">
                <div className="px-3 py-1 text-[11px] font-bold text-slate-500 uppercase tracking-wider">
                  Suggested Subjects & Skills
                </div>
                {filteredSubjects.map((subj, idx) => (
                  <button
                    key={idx}
                    type="button"
                    onMouseDown={() => {
                      setFormState(prev => ({ ...prev, subject: subj }));
                      setShowSubjectSuggestions(false);
                    }}
                    className="w-full text-left px-4 py-2.5 min-h-[44px] text-sm text-[#0F172A] font-medium hover:bg-slate-50 flex items-center justify-between"
                  >
                    <span>{subj}</span>
                    <span className="text-xs text-slate-500 font-normal">Select</span>
                  </button>
                ))}
              </div>
            )}
          </div>

          {/* 2. Grade level: an account setting, so the action still opens the account/learner window (no bypass) */}
          <div className="dash-field flex items-center min-h-[56px] bg-[#F7F9FC] rounded-[14px] px-4 border border-[#E1E7EF]">
            <GraduationCap className="w-5 h-5 text-[#0F172A] shrink-0 mr-3" aria-hidden="true" />
            <span className="flex-1 text-[#0F172A] text-base lg:text-[17px] font-semibold truncate">
              {gradeLevel || 'Grade level not set'}
            </span>
            <button
              type="button"
              onClick={onChangeGradeLevel}
              className="inline-flex items-center gap-1 min-h-[44px] pl-3 text-sm font-bold text-[#147B32] hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#147B32] rounded-md shrink-0 cursor-pointer"
            >
              <span>{gradeLevel ? 'Change' : gradeSetLabel}</span>
              <ChevronDown className="w-4 h-4" aria-hidden="true" />
            </button>
          </div>

          {/* 3. Schedule: same modal and same options as before */}
          <button
            type="button"
            onClick={onOpenScheduleModal}
            className="dash-field w-full flex items-center min-h-[56px] bg-[#F7F9FC] hover:bg-[#EEF2F7] rounded-[14px] px-4 border border-[#E1E7EF] text-left transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#147B32] cursor-pointer"
          >
            <CalendarDays className="w-5 h-5 text-[#0F172A] shrink-0 mr-3" aria-hidden="true" />
            <span className="flex-1 min-w-0 truncate text-[#0F172A] text-base lg:text-[17px] font-semibold">{scheduleText}</span>
            <ChevronDown className="w-5 h-5 text-[#475569] shrink-0 ml-2" aria-hidden="true" />
          </button>

          {/* 4. The one main action */}
          <button
            type="submit"
            className="dash-cta w-full min-h-[60px] lg:min-h-[64px] rounded-[16px] bg-gradient-to-r from-[#147B32] to-[#1FA94B] hover:from-[#116B2B] hover:to-[#198F3F] active:scale-[0.99] disabled:opacity-60 disabled:cursor-not-allowed text-white font-bold text-base sm:text-[20px] shadow-[0_5px_12px_rgba(20,123,50,0.18)] hover:shadow-[0_7px_16px_rgba(20,123,50,0.28)] transition-all flex items-center justify-center gap-2 sm:gap-3 focus-visible:outline-none focus-visible:ring-4 focus-visible:ring-[#22C55E]/40 cursor-pointer px-4"
          >
            <Search className="w-5 h-5 shrink-0" aria-hidden="true" />
            <span>See prices &amp; find a tutor</span>
            <ArrowRight className="w-5 h-5 shrink-0" aria-hidden="true" />
          </button>
        </div>
      </form>
    </div>
  );
}
