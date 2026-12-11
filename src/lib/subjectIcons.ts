// The Lucide picture for a subject, by its name: the public tutor page's subject tiles (TutorProfile.tsx) and the tutor advertisement (tutorAdvertDraw.ts) use this
// one list, so a subject has the same picture on both. A subject not listed here gets the graduation cap. Moved here from TutorProfile.tsx on 11 Dec 2026, unchanged.
import { BookOpen, Calculator, FlaskConical, Globe, GraduationCap, Leaf, MessageCircle, Users, type LucideIcon } from 'lucide-react';

const ICONS: [RegExp, LucideIcon][] = [
  [/first additional|second additional/i, MessageCircle],
  [/home language/i, BookOpen],
  [/geograph/i, Globe],
  [/life science|biolog/i, Leaf],
  [/math|accounting/i, Calculator],
  [/natural science|physical science/i, FlaskConical],
  [/social science|history/i, Users],
];
export const subjectIcon = (subject: string): LucideIcon => ICONS.find(([re]) => re.test(subject))?.[1] ?? GraduationCap;
