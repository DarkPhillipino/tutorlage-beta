// Sample public pages for the tutor advertisement checks (scripts/dev/tutor-advert-test.ts and tests/browser/tutor-advert.spec.ts): the CEO's six kinds of tutor
// (V2 brief, 11 Dec 2026, section 21) and Amira. Odirile's and Amira's are their live public pages as public_tutor_page returned them on 11 Dec 2026, without
// the photo; the rest are made up. Public page data only: first names, subjects, grades, level. The price is in the answer and must never reach the picture.
import type { PublicPageSubject, PublicTutorPage } from '../../src/lib/publicTutorPage';

const sub = (subject: string, minGrade: string, maxGrade: string): PublicPageSubject => ({ subject, minGrade, maxGrade });
const g = (n: number | string) => `Grade ${n}`;
const ENROLLED = 'Student teacher enrolled in a B.Ed or PGCE (proof of enrolment)';

const page = (p: Partial<PublicTutorPage> & Pick<PublicTutorPage, 'code' | 'firstName' | 'subjects'>): PublicTutorPage => ({
  levelId: '2C',
  levelName: 'Established',
  price: 280,
  currency: 'ZAR',
  tierLine: null,
  basis: { kind: 'credential', label: ENROLLED },
  discount: null,
  hours: null,
  takingRequests: true,
  booksOnConfirm: false,
  plans: false,
  photo: null,
  ...p,
});

export const ADVERT_CASES = {
  odirile: page({
    code: 'ODI',
    firstName: 'Odirile',
    subjects: [
      sub('English First Additional Language', g(4), g(12)),
      sub('English Home Language', g(4), g(12)),
      sub('Geography', g(10), g(12)),
      sub('Life Sciences', g(10), g(12)),
      sub('Mathematics', g(4), g(8)),
      sub('Natural Sciences and Technology', g(4), g(9)),
      sub('Social Sciences', g(4), g(9)),
    ],
    hours: 'Monday to Friday, 4pm to 8pm; Saturday and Sunday, 9am to 8pm',
  }),
  amira: page({
    code: 'AMIRA',
    firstName: 'Amira',
    subjects: [sub('English Home Language', g(1), g(12)), sub('Geography', g(8), g(12))],
  }),
  oneSubject: page({ code: 'LERATO', firstName: 'lerato', subjects: [sub('Mathematics', g(10), g(12))], levelId: '1A', levelName: 'Starter', basis: { kind: 'record', lines: ['Matric results on record'] } }),
  sixGroups: page({
    code: 'Thandi7',
    firstName: 'Thandi',
    subjects: [
      sub('English Home Language', g('R'), g(12)),
      sub('Mathematics', g(4), g(9)),
      sub('Physical Sciences', g(10), g(12)),
      sub('Accounting', g(11), g(12)),
      sub('Life Skills', g('R'), g(3)),
      sub('Technology', g(7), g(8)),
    ],
  }),
  twentySubjects: page({
    code: 'SIPHO20',
    firstName: 'Sipho',
    levelId: '3A',
    levelName: 'Qualified',
    subjects: [
      sub('English Home Language', g(4), g(12)),
      sub('English First Additional Language', g(4), g(12)),
      sub('Afrikaans First Additional Language', g(4), g(12)),
      sub('isiZulu Home Language', g(4), g(12)),
      sub('Mathematics', g(8), g(12)),
      sub('Mathematical Literacy', g(10), g(12)),
      sub('Physical Sciences', g(10), g(12)),
      sub('Life Sciences', g(10), g(12)),
      sub('Geography', g(10), g(12)),
      sub('History', g(10), g(12)),
      sub('Accounting', g(10), g(12)),
      sub('Business Studies', g(10), g(12)),
      sub('Economics', g(10), g(12)),
      sub('Natural Sciences', g(7), g(9)),
      sub('Social Sciences', g(7), g(9)),
      sub('Economic and Management Sciences', g(7), g(9)),
      sub('Technology', g(7), g(9)),
      sub('Natural Sciences and Technology', g(4), g(6)),
      sub('Life Skills', g('R'), g(3)),
      sub('Computer Applications Technology', g(10), g(11)),
    ],
  }),
  longEverything: page({
    code: 'NONTSIKELELO',
    firstName: 'Nontsikelelo-Oluwaseun',
    subjects: [
      sub('isiXhosa First Additional Language', g(4), g(12)),
      sub('Computer Applications Technology', g(10), g(12)),
      sub('Economic and Management Sciences', g(7), g(9)),
      sub('Engineering Graphics and Design', g(10), g(12)),
      sub('Afrikaans Second Additional Language', g(8), g(12)),
      sub('Agricultural Management Practices', g(10), g(12)),
    ],
  }),
  noClassification: page({
    code: 'Kea9',
    firstName: 'keabetswe',
    levelId: '',
    levelName: '',
    basis: null,
    subjects: [sub('Statistics', g(12), 'Adult / Professional Development'), sub('Mathematics', g(10), g(12)), sub('Academic Writing', 'University', 'Adult / Professional Development')],
  }),
} satisfies Record<string, PublicTutorPage>;

// The six the CEO asked for, in the order of the brief, for the pictures.
export const ADVERT_SHOT_CASES = ['odirile', 'oneSubject', 'sixGroups', 'twentySubjects', 'longEverything', 'noClassification', 'amira'] as const;
