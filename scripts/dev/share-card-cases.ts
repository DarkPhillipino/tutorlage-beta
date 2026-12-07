// Sample tutors for the share card checks (scripts/dev/share-card-test.ts and tests/browser/share-card.spec.ts). First names and subject lists only.
const sub = (subject: string, minGrade: string, maxGrade: string) => ({ subject, minGrade, maxGrade });
const g = (n: number | string) => `Grade ${n}`;

// a seven-subject tutor's list, as a live page returned it on 24 Nov 2026
const odi = [
  sub('English First Additional Language', g(4), g(12)),
  sub('English Home Language', g(4), g(12)),
  sub('Geography', g(10), g(12)),
  sub('Life Sciences', g(10), g(12)),
  sub('Mathematics', g(4), g(8)),
  sub('Natural Sciences and Technology', g(4), g(9)),
  sub('Social Sciences', g(4), g(9)),
];
const amira = [sub('English Home Language', g(1), g(12)), sub('Geography', g(8), g(12))];
const one = [sub('Mathematics', g(10), g(12))];
const eight = [
  sub('English Home Language', g('R'), g(12)),
  sub('English First Additional Language', g('R'), g(12)),
  sub('Natural Sciences and Technology', g(4), g(9)),
  sub('Social Sciences', g(4), g(9)),
  sub('Mathematical Literacy', g(10), g(12)),
  sub('Economic and Management Sciences', g(7), g(9)),
  sub('Computer Applications Technology', g(10), g(11)),
  sub('Mathematics', g(4), g(8)),
  sub('Life Skills', g('R'), g(3)),
  sub('Technology', g(7), g(8)),
];
const longNames = [
  sub('isiXhosa First Additional Language', g(4), g(12)),
  sub('Computer Applications Technology', g(4), g(12)),
  sub('Economic and Management Sciences', g(4), g(12)),
  sub('Engineering Graphics and Design', g(4), g(12)),
  sub('Afrikaans Second Additional Language', g(8), g(12)),
  sub('Agricultural Management Practices', g(10), g(12)),
  sub('Statistics', g(12), 'Adult / Professional Development'),
];
const longName = 'Nontsikelelo-Oluwaseun';

export const CARD_CASES = {
  longName,
  subjects: { odi, amira, one, eight, longNames },
  launch: [
    { id: '1-range', firstName: 'lineo', code: 'LINEO', subjects: one },
    { id: '2-ranges', firstName: 'amira', code: 'AMIRA', subjects: amira },
    { id: '4-ranges', firstName: 'odirile', code: 'ODI', subjects: odi },
    { id: '8-ranges', firstName: 'thandi', code: 'THANDI', subjects: eight },
    { id: 'long-names', firstName: longName, code: 'NONTSIKELELO', subjects: longNames },
    { id: '10-ranges-long-name', firstName: longName, code: 'NONTSIKELELO', subjects: [...eight, ...longNames.slice(4)] },
  ],
};
