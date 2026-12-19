// Where tapping a notification in the header goes (the CEO, 16 Oct 2026: it should open the person's sessions, not leave
// them to dig through Manage Account). Almost every notification is about a session or a payment, so the default is the
// "Sessions & history" page. The two that tell a tutor a learner is waiting for THEM belong on the Teach screen, where the
// request list is, and so does "You have an upcoming session" (a tutor's session was booked: 17 Oct 2026), because the Teach
// screen lists the tutor's upcoming sessions with "Start video call". The notice that the Terms and Privacy Policy were updated (CEO, 17 Oct 2026: tell people, do not stop them)
// opens the Terms in a new tab, so nobody loses their place. A tutor's level notices (a level given by an admin or earned, a
// level change, a rate freeze: written by the database when the level really changes, types `tier_promotion`, `tier_demotion`
// and `tier_freeze`) open the Teach screen, where the level is shown (CEO, 19 Oct 2026: tell a tutor when an admin gives them a level).
// Wallet notices (wallets, 2 Nov 2026: a top-up added or not received, a payout requested, paid or not paid, an adjustment: types written by
// the database that start with `wallet_`) open the Wallet page.
// Since 30 Nov 2026 the level, the public page, the photo, the subjects and the hours are on the Teaching page, so their notices open it; requests stay on Teach.
export type NotificationTarget = 'sessions' | 'teach' | 'terms' | 'wallet' | 'teaching' | 'safeguarding' | 'account' | 'stage' | 'academy';

const TEACH_TYPES = new Set([
  'request_for_you',
  'request_for_you_reminder',
  'session_booked',
  // A custom package asked for, cancelled, or a parent's change of the contact choice (monthly plans, 28 Nov 2026): answered under Teach.
  'plan_request',
]);
const TEACHING_TYPES = new Set([
  'tier_promotion', 'tier_demotion', 'tier_freeze', 'public_page_live', 'weekly_post_ready', 'hours_autofilled',
  // subjects approved or not, and an approval made in advance or withdrawn
  'subject_verified', 'subject_rejected', 'subject_preapproved', 'subject_preapproval_withdrawn',
  // safeguarding phase 4: a check recorded, something more needed, or an enquiry sent (the Profile & verification tab holds the checklist)
  'safeguarding',
]);
const TERMS_TYPES = new Set(['terms_updated']);

export function notificationTarget(type: string): NotificationTarget {
  if (TERMS_TYPES.has(type)) return 'terms';
  if (type.startsWith('wallet_') || type === 'tutor_code_fee_short') return 'wallet';   // the second: a family joined a code whose fee needs money added
  if (TEACHING_TYPES.has(type)) return 'teaching';
  // Safeguarding phase 2 (PM lines 187, 198): an officer asked the tutor to check their safeguarding information, so the notice opens the form itself.
  if (type === 'safeguarding_correction') return 'safeguarding';
  // PM line 199: notices about screening consent open the account window, where "Privacy and screening permissions" is.
  if (type === 'safeguarding_consent') return 'account';
  // Academy D28: a notice about the tutor's own teaching stage or their request to have a decision looked at again opens the stage page.
  if (type === 'academy_stage_changed' || type === 'academy_appeal_received' || type === 'academy_appeal_decided') return 'stage';
  // Academy Part B (PM line 222): the reviewer sent the call link for the tutor's live scenario; the practical task is inside the Foundations page.
  if (type === 'academy_live_link') return 'academy';
  return TEACH_TYPES.has(type) ? 'teach' : 'sessions';
}
