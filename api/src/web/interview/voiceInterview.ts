// Copied from the website (src/features/interviewPrep/lib/voiceInterview.ts at 6d27d91). Keep the two in step.
/**
 * The voice interview, pure logic: recognising "can you repeat the question?" in a spoken reply, and the final report
 * (overall score, delivery across all answers, timing, what to work on). The screen is VoiceInterview; the interviewer's
 * voice comes from the interview-speak edge function (these fixed lines are the browser-voice fallback, same words).
 */
import type { AnswerFeedback, DeliveryFeedback, PlanQuestion } from "./types";
import { scoreBand } from "./planMap";

export const INTERVIEWER_LINES = {
  intro: "Hi! Thanks for joining me today. So, here's how this works: I'll ask you a few questions, one at a time. Take a second to think, then just answer out loud, the way you would in a real interview. And if you want me to repeat a question, just ask. Okay... let's get started.",
  next: "Thanks. Okay, here's the next one.",
  next2: "Great, thank you. Let's move on.",
  next3: "Okay, got it. Next question.",
  next4: "Alright, thanks for that. Here's another one.",
  last: "Thank you. Okay, this is the last question.",
  repeat: "Sure, no problem. Here it is again.",
  no_answer: "Hmm, I didn't quite catch that. Take your time, and answer whenever you're ready.",
  outro: "And that's it, we're done! Thanks a lot for your answers. Let's have a look at how it went.",
} as const;
export type InterviewerLine = keyof typeof INTERVIEWER_LINES;

const MOVE_ON = ["next", "next2", "next3", "next4"] as const;
/** A different way to move on each time (never the same twice in a row), like a person would. */
export function moveOnLine(questionIndex: number): InterviewerLine {
  return MOVE_ON[questionIndex % MOVE_ON.length];
}

/** The words the interviewer says for a question (the code itself stays on screen). */
export const spokenQuestion = (q: Pick<PlanQuestion, "prompt" | "codeSnippet">) =>
  `${q.prompt.replace(/`{1,3}/g, "").replace(/\s+/g, " ").trim()}${q.codeSnippet ? " Have a look at the code on your screen." : ""}`;

const REPEAT = /\b(repeat|say (that|it) again|again,? please|come again|one more time|pardon|didn'?t (catch|hear|get|understand) (that|it|the question)|what was the question|can you rephrase)\b/i;

/** A short reply that asks for the question again (not an answer). Long replies are answers, even if they say "repeat". */
export function isRepeatRequest(transcript: string): boolean {
  const t = transcript.trim();
  const words = (t.match(/\S+/g) ?? []).length;
  return words > 0 && words <= 14 && REPEAT.test(t);
}

/** Too little to be an answer ("um", "okay"): the interviewer asks again instead of scoring it. */
export const isNoAnswer = (transcript: string) => (transcript.match(/[\p{L}\p{N}]+/gu) ?? []).length < 3;

export type TurnScore = { state: "busy" } | { state: "done"; score: number; feedback: AnswerFeedback | null } | { state: "failed"; message: string };
export interface Turn {
  question: PlanQuestion;
  transcript: string;
  durationSec: number;
  delivery: DeliveryFeedback | null;
  score: TurnScore;
  /** How many times the learner asked to hear the question again. */
  repeats: number;
  skipped: boolean;
}

export interface Report {
  answered: number;
  skipped: number;
  /** Average of the scored answers, 0-100; null while none is scored. */
  overall: number | null;
  band: ReturnType<typeof scoreBand> | null;
  scoring: number;
  totalSec: number;
  /** Answers much longer or much shorter than the interviewer expects. */
  tooLong: number;
  tooShort: number;
  delivery: { paceWpm: number | null; fillers: number; hedges: number; longPauses: number; words: number };
  strengths: string[];
  improvements: string[];
  repeats: number;
}

const top = (items: string[], n: number) => {
  const count = new Map<string, number>();
  for (const i of items.map((x) => x.trim()).filter(Boolean)) count.set(i, (count.get(i) ?? 0) + 1);
  return Array.from(count.entries()).sort((a, b) => b[1] - a[1]).slice(0, n).map(([k]) => k);
};

export function buildReport(turns: Turn[]): Report {
  const answered = turns.filter((t) => !t.skipped);
  const scored = answered.flatMap((t) => (t.score.state === "done" ? [{ t, score: t.score.score, f: t.score.feedback }] : []));
  const overall = scored.length ? Math.round(scored.reduce((a, x) => a + x.score, 0) / scored.length) : null;
  const words = answered.reduce((a, t) => a + (t.delivery?.words ?? 0), 0);
  const spokenSec = answered.filter((t) => t.delivery?.words).reduce((a, t) => a + t.durationSec, 0);
  const sum = (k: "fillerWords" | "hedges" | "longPauses") => answered.reduce((a, t) => a + (t.delivery?.[k] ?? 0), 0);

  // what to work on: the gaps of the weakest answers first, then the delivery tips that came up most
  const weakestFirst = [...scored].sort((a, b) => a.score - b.score);
  const gaps = weakestFirst.flatMap((x) => [...(x.f?.missing ?? []).slice(0, 1), ...(x.f?.tip ? [x.f.tip] : [])]);
  const deliveryTips = top(answered.flatMap((t) => (t.delivery?.tips ?? []).map((tip) => tip.replace(/\(\d+ words a minute\)|^\d+ /g, "").trim())), 2);
  const improvements = top([...gaps.slice(0, 3), ...deliveryTips], 4);

  return {
    answered: answered.length,
    skipped: turns.length - answered.length,
    overall,
    band: overall === null ? null : scoreBand(overall),
    scoring: answered.filter((t) => t.score.state === "busy").length,
    totalSec: answered.reduce((a, t) => a + t.durationSec, 0),
    tooLong: answered.filter((t) => t.durationSec > t.question.answerSec * 1.5).length,
    tooShort: answered.filter((t) => t.durationSec < t.question.answerSec * 0.3).length,
    delivery: { paceWpm: spokenSec >= 10 && words >= 20 ? Math.round(words / (spokenSec / 60)) : null, fillers: sum("fillerWords"), hedges: sum("hedges"), longPauses: sum("longPauses"), words },
    strengths: top([...scored].sort((a, b) => b.score - a.score).flatMap((x) => (x.f?.strengths ?? []).slice(0, 1)), 3),
    improvements,
    repeats: turns.reduce((a, t) => a + t.repeats, 0),
  };
}
