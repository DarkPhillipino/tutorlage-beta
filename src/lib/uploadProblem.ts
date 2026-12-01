import { getErrorMessage } from './errors';

// What a tutor reads when a document could not be saved. Our own refusals are shown as written; the storage or database service's technical wording
// ("row-level security policy", "duplicate key", a lost connection) is never shown.
const TECHNICAL = /row-level security|violates |duplicate key|permission denied|failed to fetch|networkerror|load failed|jwt|schema cache|syntax error/i;

export function uploadProblem(e: unknown, fallback: string): string {
  const message = getErrorMessage(e, fallback);
  return TECHNICAL.test(message) ? `${fallback} If it keeps happening, write to support@tutorlage.com.` : message;
}
