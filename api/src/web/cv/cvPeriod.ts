// Copied from the website (src/features/cv/lib/cvPeriod.ts at 1a96696). Keep the two in step.
/**
 * Date ranges typed by the user ("Jun – Sep 2025", "2021 – 2025", "Jan 2024 – Present") <-> the
 * start/end columns the database stores. Pure functions, no dependencies, so they are easy to test.
 * Dates are plain "YYYY-MM-01" strings: no Date objects, so no time-zone drift.
 */

const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
const PRESENT = /^(present|now|current|ongoing)$/i;
const HINT = 'Use "Jun 2025 – Sep 2025" or "Jun 2025 – Present"';

interface Point { year?: number; month?: number }     // month is 0-11
type Parsed = Point | "present" | null;

function parsePoint(raw: string): Parsed {
  const t = raw.trim();
  if (!t) return null;
  if (PRESENT.test(t)) return "present";
  const named = t.match(/^([A-Za-z]{3,9})\.?\s*(\d{4})?$/);            // Jun | Jun 2025 | June 2025
  if (named) {
    const idx = MONTHS.findIndex((m) => named[1].toLowerCase().startsWith(m.toLowerCase()));
    return idx < 0 ? null : { month: idx, year: named[2] ? Number(named[2]) : undefined };
  }
  const numeric = t.match(/^(\d{1,2})[/.](\d{4})$/);                    // 06/2025
  if (numeric && Number(numeric[1]) >= 1 && Number(numeric[1]) <= 12) return { month: Number(numeric[1]) - 1, year: Number(numeric[2]) };
  const year = t.match(/^(\d{4})$/);                                    // 2025
  return year ? { year: Number(year[1]) } : null;
}

function splitRange(text: string): string[] {
  const dashed = text.split(/\s*[–—]\s*|\s+to\s+/i);
  return dashed.length > 1 ? dashed : text.split(/\s*-\s*/);
}

const iso = (year: number, month: number) => `${year}-${String(month + 1).padStart(2, "0")}-01`;

export interface PeriodResult { start: string | null; end: string | null; error?: string }

/** "Jun – Sep 2025" -> { start: "2025-06-01", end: "2025-09-01" }. An empty text is valid (no dates). End "Present" = null. */
export function parsePeriod(text: string): PeriodResult {
  const value = text.trim();
  if (!value) return { start: null, end: null };

  const parts = splitRange(value);
  if (parts.length !== 2) return { start: null, end: null, error: HINT };

  const start = parsePoint(parts[0]);
  const end = parsePoint(parts[1]);
  if (!start || start === "present" || !end) return { start: null, end: null, error: HINT };

  const endYear = end === "present" ? undefined : end.year;
  let startYear = start.year;
  if (startYear === undefined && endYear !== undefined) {
    // "Jun – Sep 2025": the start borrows the year; "Nov – Feb 2026": it starts the year before.
    const startMonth = start.month ?? 0;
    const endMonth = end === "present" ? 11 : end.month ?? 11;
    startYear = startMonth > endMonth ? endYear - 1 : endYear;
  }
  if (startYear === undefined) return { start: null, end: null, error: "Add the year, e.g. Jun 2025" };

  const startDate = iso(startYear, start.month ?? 0);
  if (end === "present") return { start: startDate, end: null };
  if (end.year === undefined) return { start: null, end: null, error: "Add the year, e.g. Sep 2025" };

  const endDate = iso(end.year, end.month ?? 11);                       // a bare year ends in December
  if (endDate < startDate) return { start: null, end: null, error: "The end date is before the start date" };
  return { start: startDate, end: endDate };
}

const monthName = (isoDate: string) => MONTHS[Number(isoDate.slice(5, 7)) - 1];
const yearOf = (isoDate: string) => isoDate.slice(0, 4);

/** { start: "2025-06-01", end: "2025-09-01" } -> "Jun – Sep 2025". No end date = "Present". */
export function formatPeriod(start: string | null, end: string | null): string {
  if (!start && !end) return "";
  if (!start) return `${monthName(end!)} ${yearOf(end!)}`;
  if (!end) return `${monthName(start)} ${yearOf(start)} – Present`;
  if (yearOf(start) === yearOf(end) && start !== end) return `${monthName(start)} – ${monthName(end)} ${yearOf(end)}`;
  return `${monthName(start)} ${yearOf(start)} – ${monthName(end)} ${yearOf(end)}`;
}

export interface YearsResult { startYear: number | null; endYear: number | null; error?: string }
const YEARS_HINT = 'Use "2021 – 2025" or "2021 – Present"';

/** Education uses whole years: "2021 – 2025" -> { startYear: 2021, endYear: 2025 }. "Present" = null. */
export function parseYears(text: string): YearsResult {
  const value = text.trim();
  if (!value) return { startYear: null, endYear: null };
  const parts = splitRange(value);
  if (parts.length !== 2) return { startYear: null, endYear: null, error: YEARS_HINT };
  const start = parts[0].trim().match(/^(\d{4})$/);
  const endPart = parts[1].trim();
  const end = PRESENT.test(endPart) ? "present" : endPart.match(/^(\d{4})$/);
  if (!start || !end) return { startYear: null, endYear: null, error: YEARS_HINT };
  const startYear = Number(start[1]);
  const endYear = end === "present" ? null : Number(end[1]);
  if (endYear !== null && endYear < startYear) return { startYear: null, endYear: null, error: "The end year is before the start year" };
  return { startYear, endYear };
}

export function formatYears(startYear: number | null, endYear: number | null): string {
  if (startYear === null && endYear === null) return "";
  if (startYear === null) return String(endYear);
  return `${startYear} – ${endYear ?? "Present"}`;
}
