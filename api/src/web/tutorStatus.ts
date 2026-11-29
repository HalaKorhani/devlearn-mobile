// Copied from the website (src/features/lesson/lib/tutorStatus.ts at 1a96696). Keep the two in step.
/** What tutor_status() returns (Supabase repo 20261215000000_ai_tutor.sql). remaining null = unlimited. */
export interface TutorStatus {
  plan: string;
  period: "day" | "once";
  daily_limit: number;
  daily_used: number;
  trial_limit: number;
  trial_used: number;
  remaining: number | null;
  can_ask: boolean;
}

/** The line above the question box: how many questions are left. */
export function tutorAllowance(s: TutorStatus | null): string {
  if (!s) return "";
  if (s.remaining === null) return "Unlimited questions";
  if (s.period === "day") return `${s.remaining} of ${s.daily_limit} question${s.daily_limit === 1 ? "" : "s"} left today`;
  if (s.remaining === 0) return "No free questions left";
  return s.remaining === 1 ? "1 free question" : `${s.remaining} free questions`;
}

/** Shown instead of the box when no question is left: why, and what to do. */
export function tutorOutOfQuestions(s: TutorStatus | null): string | null {
  if (!s || s.can_ask) return null;
  return s.period === "day"
    ? "You've used today's tutor questions. They come back tomorrow."
    : "You've used your free tutor question. Upgrade to Pro to ask up to 6 questions a day.";
}
