// Where an in-person lesson of a monthly plan is (PM line 111, 29 Nov 2026). The database answers only the people of that lesson, and only while it is
// still to be held. A database without monthly plans, or a failed question, shows the screens as before.
interface DbResult { data: unknown; error: { message?: string; code?: string } | null }
export interface InPersonClient { rpc(fn: string, args?: Record<string, unknown>): PromiseLike<DbResult> }

export async function fetchInPersonLessons(client: InPersonClient, sessionIds: string[]): Promise<Map<string, string>> {
  const none = new Map<string, string>();
  if (sessionIds.length === 0) return none;
  try {
    const { data, error } = await client.rpc('my_in_person_lessons', { p_sessions: sessionIds.slice(0, 200) });
    if (error || !Array.isArray(data)) return none;
    return new Map((data as { session_id?: unknown; place?: unknown }[])
      .filter((r) => typeof r.session_id === 'string')
      .map((r) => [r.session_id as string, typeof r.place === 'string' ? r.place : '']));
  } catch {
    return none;
  }
}

export const IN_PERSON_COPY = {
  line: (place: string) => (place ? `In person: ${place}` : 'In person. Open the plan for the place.'),
  noCall: 'There is no video call for this lesson.',
} as const;
