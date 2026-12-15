// The browser side of the tutor's standing screens (recruitment standards, stage 5). Reads go through the database functions of migration 20261223140000 and the
// older stage 3 and 4 functions; every one of them answers nothing while the switch `recruitment_screens_on` is OFF. A refusal from the database comes back as its
// own sentence and is shown as it is. The api is passed to the screens so scripts/dev/standing-screens-test.ts and the practice page can hand in a pretend one.
import { supabase } from './supabaseClient';
import { parseDisputable, parseRequests, parseStanding, parseWarning, type StandingApi } from './standing';

export type { StandingApi } from './standing';


const sentence = (e: { message?: string } | null): Error => new Error(e?.message && e.message.length < 300 ? e.message : 'Something went wrong. Please try again.');

export const realStandingApi: StandingApi = {
  async standing() {
    const { data, error } = await supabase.rpc('tutor_my_standing');
    if (error) return null;
    return parseStanding(data);
  },
  async requests() {
    const { data, error } = await supabase.rpc('tutor_my_requests');
    if (error) return null;
    return parseRequests(data);
  },
  async warning(caseId) {
    const { data, error } = await supabase.rpc('tutor_my_warning', { p_case: caseId });
    if (error) return null;
    return parseWarning(data);
  },
  async disputable() {
    const { data, error } = await supabase.rpc('tutor_my_disputable_ratings');
    if (error) return [];
    return parseDisputable(data);
  },
  async dispute(reviewId, ground, reason) {
    const { error } = await supabase.rpc('tutor_dispute_rating', { p_review: reviewId, p_ground: ground, p_reason: reason });
    if (error) throw sentence(error);
  },
  async reinstate(subjectKey, kind, note) {
    const { error } = await supabase.rpc('tutor_request_reinstatement', { p_subject_key: subjectKey, p_kind: kind, p_note: note });
    if (error) throw sentence(error);
  },
};

