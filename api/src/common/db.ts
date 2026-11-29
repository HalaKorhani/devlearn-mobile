import { Logger, ServiceUnavailableException } from '@nestjs/common';

const logger = new Logger('Database');

interface Result {
  data: unknown;
  error: { message: string; code?: string } | null;
}

/**
 * The rows of a read. Unlike the website, which shows an empty section when a read fails, the API says so: a phone
 * showing "0 tracks" during an outage would be worse than a retry button.
 */
export function must<T>(label: string, res: Result, fallback: T): T {
  if (res.error) {
    logger.error(`${label}: ${res.error.message}`);
    throw new ServiceUnavailableException('Could not load this. Please try again.');
  }
  return (res.data as T | null) ?? fallback;
}

/** Supabase returns a to-one embed as an object, but be tolerant of an array. */
export const one = <T>(v: T | T[] | null | undefined): T | null => (Array.isArray(v) ? (v[0] ?? null) : (v ?? null));
