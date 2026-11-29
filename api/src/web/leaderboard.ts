// Copied from the website (src/features/quiz/lib/leaderboard.ts at 1a96696). Keep the two in step.
/** What quiz_leaderboard() returns (Supabase repo 20261219000000_quiz_ranking.sql). */
export interface LeaderRow { rank: number; name: string; avatar_url: string | null; score_pct: number; duration_sec: number | null; me: boolean }
export interface Leaderboard { total: number; top: LeaderRow[]; me: { rank: number; score_pct: number; duration_sec: number | null; hidden: boolean } | null }

/** "4:05" for 245 seconds; "—" when unknown. */
export function formatQuizTime(sec: number | null | undefined): string {
  if (sec === null || sec === undefined || !Number.isFinite(sec) || sec < 0) return "—";
  const m = Math.floor(sec / 60), s = Math.round(sec % 60);
  return `${m}:${String(s).padStart(2, "0")}`;
}

/** The line above the list: the learner's own place. */
export function rankHeadline(b: Leaderboard | null): string {
  if (!b) return "";
  if (!b.me) return b.total === 0 ? "No one has finished this quiz yet." : `${b.total} learner${b.total === 1 ? " has" : "s have"} finished this quiz.`;
  if (b.total === 1) return "You're the first to finish this quiz.";
  return `You're #${b.me.rank} of ${b.total} on this quiz.`;
}
