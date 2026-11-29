// Is Module 7 offered to the person asking? (CEO, 29 Nov 2026: the module is not finished and was meant for tutors, not teachers; PM lines 119 and 120.
// Database: module7_offered, off until the CEO says the module is complete and never for a qualified teacher.) Anything but a clear yes is a no, so an
// older database, a lost connection or a refusal shows nothing of the module.
export interface Module7Client {
  rpc(fn: string): PromiseLike<{ data: unknown; error: unknown }>;
}

export async function fetchModule7Offered(db: Module7Client): Promise<boolean> {
  try {
    const { data, error } = await db.rpc('module7_offered');
    return !error && data === true;
  } catch {
    return false;
  }
}
