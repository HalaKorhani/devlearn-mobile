// Copied from the website (src/features/interviewPrep/lib/schedulePreview.ts at 1a96696). Keep the two in step.
/**
 * The live "You have 14 h in 9 sessions" line of the plan form. The plan itself is made on the server
 * (supabase/functions/_shared/interviewPlan.ts); these are the same rules so the preview matches what the server builds.
 */
import type { Availability, Day, Hours } from "./types";

const WEEK: Day[] = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"];
export const RULES = { minSessionMin: 20, maxSessionMin: 120, bufferBeforeMin: 120, maxSessions: 30, maxDaysAhead: 90 } as const;
const TIME = /^([01]\d|2[0-3]):([0-5]\d)$/;
export const isTime = (t: string) => TIME.test(t);
const toMin = (t: string) => { const m = TIME.exec(t)!; return Number(m[1]) * 60 + Number(m[2]); };

function parts(instant: Date, tz: string) {
  const f = new Intl.DateTimeFormat("en-US", { timeZone: tz, hourCycle: "h23", year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", second: "2-digit" });
  const p: Record<string, number> = {};
  for (const x of f.formatToParts(instant)) if (x.type !== "literal") p[x.type] = Number(x.value);
  return p as { year: number; month: number; day: number; hour: number; minute: number; second: number };
}
const offsetMs = (instant: Date, tz: string) => {
  const p = parts(instant, tz);
  return Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second) - Math.floor(instant.getTime() / 1000) * 1000;
};
/** The instant of a wall-clock date and time in a time zone. */
export function zonedToUtc(date: string, time: string, tz: string): Date {
  const [y, m, d] = date.split("-").map(Number);
  const [h, mi] = time.split(":").map(Number);
  const guess = Date.UTC(y, m - 1, d, h, mi);
  const first = guess - offsetMs(new Date(guess), tz);
  return new Date(guess - offsetMs(new Date(first), tz));
}
export function localDate(instant: Date, tz: string): string {
  const p = parts(instant, tz);
  return `${p.year}-${String(p.month).padStart(2, "0")}-${String(p.day).padStart(2, "0")}`;
}
export function localTime(instant: Date, tz: string): string {
  const p = parts(instant, tz);
  return `${String(p.hour).padStart(2, "0")}:${String(p.minute).padStart(2, "0")}`;
}
const addDays = (date: string, n: number) => { const [y, m, d] = date.split("-").map(Number); return new Date(Date.UTC(y, m - 1, d + n)).toISOString().slice(0, 10); };
const weekday = (date: string): Day => { const [y, m, d] = date.split("-").map(Number); return WEEK[new Date(Date.UTC(y, m - 1, d)).getUTCDay()]; };
export function isTimeZone(tz: string): boolean { try { new Intl.DateTimeFormat("en-US", { timeZone: tz }); return true; } catch { return false; } }

/** Only complete, non-empty ranges count. */
export function usableHours(h: Hours): boolean { return isTime(h.from) && isTime(h.to) && h.from !== h.to; }

/** The free stretches between now and the interview, the way the server plans them (see the file comment). */
export type Busy = Array<{ start: Date; minutes: number }>;
/** `busy`: time already taken by sessions finished early, as on the server. */
export function freeSlots(availability: Availability, tz: string, now: Date, interviewAt: Date, busy: Busy = []): Array<{ start: Date; minutes: number }> {
  const cutoff = interviewAt.getTime() - RULES.bufferBeforeMin * 60_000;
  const startFloor = Math.ceil(now.getTime() / 300_000) * 300_000;
  const last = localDate(interviewAt, tz);
  const slots: Array<{ start: Date; minutes: number }> = [];
  for (let date = addDays(localDate(now, tz), -1), i = 0; date <= last && i < RULES.maxDaysAhead + 2; date = addDays(date, 1), i++) {
    for (const h of (availability[weekday(date)] ?? []).filter(usableHours)) {
      const overnight = toMin(h.to) <= toMin(h.from);
      const start = Math.max(zonedToUtc(date, h.from, tz).getTime(), startFloor);
      const end = Math.min(zonedToUtc(overnight ? addDays(date, 1) : date, h.to, tz).getTime(), cutoff);
      const minutes = Math.floor((end - start) / 300_000) * 5;
      if (minutes < RULES.minSessionMin) continue;
      const pieces = Math.ceil(minutes / RULES.maxSessionMin);
      const each = Math.floor(minutes / pieces / 5) * 5;
      for (let k = 0; k < pieces; k++) slots.push({ start: new Date(start + k * each * 60_000), minutes: each });
    }
  }
  slots.sort((a, b) => a.start.getTime() - b.start.getTime());
  const clean: typeof slots = [];
  for (const s of slots) {
    const prev = clean[clean.length - 1];
    if (prev && prev.start.getTime() + prev.minutes * 60_000 > s.start.getTime()) continue;
    if (busy.some((b) => s.start.getTime() < b.start.getTime() + b.minutes * 60_000 && b.start.getTime() < s.start.getTime() + s.minutes * 60_000)) continue;
    clean.push(s);
  }
  if (clean.length <= RULES.maxSessions) return clean;
  const step = (clean.length - 1) / (RULES.maxSessions - 1);
  return Array.from({ length: RULES.maxSessions }, (_, i) => clean[Math.round(i * step)]);
}

export interface Preview { sessions: number; minutes: number; hoursLeft: number; }
export function previewPlan(availability: Availability, tz: string, now: Date, interviewAt: Date, busy: Busy = []): Preview {
  const slots = freeSlots(availability, tz, now, interviewAt, busy);
  return { sessions: slots.length, minutes: slots.reduce((a, s) => a + s.minutes, 0), hoursLeft: (interviewAt.getTime() - now.getTime()) / 3_600_000 };
}

/** "14 h" / "45 min" / "2 h 30 min". */
export function formatMinutes(min: number): string {
  const h = Math.floor(min / 60), m = min % 60;
  return h && m ? `${h} h ${m} min` : h ? `${h} h` : `${m} min`;
}
