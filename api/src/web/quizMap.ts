// Copied from the website (src/features/quiz/lib/quizMap.ts at 1a96696). Keep the two in step.
import type { QuizAnswer, QuizQuestion, QuizResult } from "./types";

/**
 * Pure mapping for the quiz flow. The database functions (start_quiz_attempt, answer_quiz_question, finish_quiz_attempt,
 * quiz_attempt_review) return JSON; these turn it into the app's types and never trust its shape.
 */

/** An attempt as the quiz screen runs it: the questions picked for it, in order, with any answers already given. */
export interface QuizAttempt { id: string; startedAtMs: number; timeLimitSec: number | null; passMark: number; questions: QuizQuestion[]; }
export interface QuizFinish { scorePct: number; passed: boolean; correct: number; total: number; }

const rec = (v: unknown): Record<string, unknown> => (v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {});
const arr = (v: unknown): unknown[] => (Array.isArray(v) ? v : []);
const str = (v: unknown): string => (typeof v === "string" ? v : "");
const num = (v: unknown, fallback = 0): number => (typeof v === "number" && Number.isFinite(v) ? v : typeof v === "string" && v.trim() !== "" && Number.isFinite(Number(v)) ? Number(v) : fallback);

const EXPLANATION_FALLBACK = "Read the lesson this question comes from to see why.";

export function toQuizAnswer(raw: unknown): QuizAnswer | null {
  const r = rec(raw);
  const optionId = str(r.option_id), correctOptionId = str(r.correct_option_id);
  if (!optionId || !correctOptionId) return null;
  return { optionId, isCorrect: r.is_correct === true, correctOptionId, explanation: str(r.explanation).trim() || EXPLANATION_FALLBACK };
}

export function toQuizAttempt(raw: unknown): QuizAttempt | null {
  const r = rec(raw);
  const id = str(r.attempt_id);
  if (!id) return null;
  const questions = arr(r.questions).map((q, i): QuizQuestion | null => {
    const x = rec(q);
    const qid = str(x.id), prompt = str(x.prompt);
    const options = arr(x.options).map((o) => ({ id: str(rec(o).id), text: str(rec(o).text) })).filter((o) => o.id && o.text);
    if (!qid || !prompt || options.length < 2) return null;
    const answer = x.answer ? toQuizAnswer(x.answer) : null;
    return { id: qid, order: i + 1, prompt, ...(str(x.code_snippet).trim() ? { codeSnippet: str(x.code_snippet) } : {}), options, ...(answer ? { answer } : {}) };
  }).filter((q): q is QuizQuestion => q !== null);
  const started = Date.parse(str(r.started_at));
  const limit = num(r.time_limit_sec, 0);
  return { id, startedAtMs: Number.isNaN(started) ? Date.now() : started, timeLimitSec: limit > 0 ? limit : null, passMark: num(r.pass_mark, 70), questions };
}

export function toQuizFinish(raw: unknown): QuizFinish | null {
  const r = rec(raw);
  if (r.score_pct === undefined || r.score_pct === null) return null;
  return { scorePct: num(r.score_pct), passed: r.passed === true, correct: num(r.correct), total: num(r.total) };
}

/** The latest finished attempt, for the result page. Null when the learner has not finished this quiz yet. */
export function toQuizResult(raw: unknown, quizId: string, trackSlug?: string): QuizResult | null {
  if (!raw) return null;
  const r = rec(raw);
  if (!str(r.attempt_id)) return null;
  const review = arr(r.review).map((x) => {
    const v = rec(x);
    return {
      questionId: str(v.question_id), prompt: str(v.prompt), correct: v.is_correct === true,
      ...(str(v.chosen) ? { chosen: str(v.chosen) } : {}),
      ...(str(v.answer) ? { answer: str(v.answer) } : {}),
      ...(str(v.explanation) ? { explanation: str(v.explanation) } : {}),
    };
  }).filter((x) => x.questionId && x.prompt);
  const total = Math.max(num(r.total, review.length), 0);
  const correct = Math.min(num(r.correct), total);
  return {
    quizId, scorePct: num(r.score_pct), passed: r.passed === true, correct, wrong: total - correct, durationSec: num(r.duration_sec),
    skillsUnlocked: arr(r.skills).map(str).filter(Boolean), review, passMark: num(r.pass_mark, 70), ...(trackSlug ? { trackSlug } : {}),
  };
}

/** Where to open an attempt: the first question without an answer, or the last one when all are answered. */
export function firstOpenIndex(questions: QuizQuestion[]): number {
  const i = questions.findIndex((q) => !q.answer);
  return i === -1 ? Math.max(questions.length - 1, 0) : i;
}

/** Seconds left on a timed attempt (never below 0); null when the quiz has no limit. */
export function secondsLeft(attempt: Pick<QuizAttempt, "startedAtMs" | "timeLimitSec">, nowMs: number): number | null {
  if (!attempt.timeLimitSec) return null;
  return Math.max(0, Math.ceil(attempt.timeLimitSec - (nowMs - attempt.startedAtMs) / 1000));
}

/** A message a learner can act on, from the database error text. */
export function quizErrorMessage(message: string | undefined): string {
  const m = (message ?? "").toLowerCase();
  if (m.includes("not authenticated")) return "Your session has ended. Sign in again to take the quiz.";
  if (m.includes("quiz not found")) return "This quiz is not available.";
  if (m.includes("no questions")) return "This quiz has no questions yet. Check back soon.";
  if (m.includes("no attempts left")) return "You have used all the attempts for this quiz.";
  if (m.includes("time is up")) return "Time is up for this attempt.";
  if (m.includes("already finished")) return "This attempt is already finished.";
  return "Something went wrong. Check your connection and try again.";
}
