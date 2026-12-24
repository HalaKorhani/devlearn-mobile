// Copied from the website (src/features/interviewPrep/lib/delivery.ts at 6d27d91). Keep the two in step.
/**
 * Delivery signals of a spoken answer: how it sounded, measured, not guessed. Pace (words per minute), filler words,
 * hedging ("I think maybe"), and long silences measured from the microphone level while recording. These are signals
 * about the delivery, never a judgement of the learner's feelings: the feedback talks about the answer, not the person.
 * Stored with the answer (interview_plan_answers.delivery_feedback, snake_case keys) and read back by planMap.toDelivery.
 */

/** Silence of at least this long, between two stretches of speech, counts as a long pause. */
export const LONG_PAUSE_MS = 3000;
/** Microphone level (0-1, root mean square) under which a frame counts as silence. */
export const SILENCE_LEVEL = 0.02;
/** Pace that is easy to follow in an interview. */
export const PACE = { slow: 110, fast: 170 } as const;

const FILLERS = [/\b(?:um+|uh+m?|erm?|ah+|hmm+)\b/gi, /\byou know\b/gi, /,\s*like\b|(?:^|[.;!?]\s*)like,/gi];
const HEDGES = [/\bi think\b/gi, /\bi guess\b/gi, /\bmaybe\b/gi, /\bprobably\b/gi, /\bperhaps\b/gi, /\bsort of\b/gi, /\bkind of\b/gi, /\bi(?:'m| am) not (?:sure|certain)\b/gi, /\bi suppose\b/gi];

const count = (text: string, patterns: RegExp[]) => patterns.reduce((n, p) => n + (text.match(p)?.length ?? 0), 0);

export const wordCount = (text: string) => (text.match(/[\p{L}\p{N}][\p{L}\p{N}'’-]*/gu) ?? []).length;
export const countFillers = (text: string) => count(text, FILLERS);
export const countHedges = (text: string) => count(text, HEDGES);

/** Words per minute over the whole recording; null when too short to say. */
export function paceWpm(words: number, durationSec: number): number | null {
  if (durationSec < 5 || words < 5) return null;
  return Math.round(words / (durationSec / 60));
}

/**
 * Long pauses from the microphone levels sampled while recording (one value per `frameMs`). Silence before the first and
 * after the last word is not a pause: only gaps between speech count.
 */
export function countLongPauses(levels: number[], frameMs: number, threshold = SILENCE_LEVEL, minMs = LONG_PAUSE_MS): number {
  const first = levels.findIndex((l) => l >= threshold);
  if (first < 0) return 0;
  let last = levels.length - 1;
  while (last > first && levels[last] < threshold) last--;
  let pauses = 0, run = 0;
  for (let i = first; i <= last; i++) {
    if (levels[i] < threshold) run++;
    else { if (run * frameMs >= minMs) pauses++; run = 0; }
  }
  return pauses;
}

export interface DeliveryInput { transcript: string; durationSec: number; levels: number[]; frameMs: number; }
/** Stored as is with the answer (snake_case, like the other jsonb feedback). */
export interface DeliveryRecord {
  summary: string; pace_wpm?: number; filler_words: number; hedges: number; long_pauses: number; words: number; tips: string[];
}

export function analyseDelivery({ transcript, durationSec, levels, frameMs }: DeliveryInput): DeliveryRecord {
  const words = wordCount(transcript);
  const pace = paceWpm(words, durationSec);
  const fillers = countFillers(transcript);
  const hedges = countHedges(transcript);
  const pauses = countLongPauses(levels, frameMs);
  const per100 = (n: number) => (words ? (n / words) * 100 : 0);

  const tips: string[] = [];
  const good: string[] = [];
  if (pace !== null && pace > PACE.fast) tips.push(`You spoke fast (${pace} words a minute). Slow down a little and pause after each main point.`);
  else if (pace !== null && pace < PACE.slow) tips.push(`Your pace was slow (${pace} words a minute). Decide your main point before you start, then say it straight away.`);
  else if (pace !== null) good.push("a clear pace");
  if (per100(fillers) >= 3) tips.push(`${fillers} filler words (um, uh, like). When you need time, a short silent pause sounds better.`);
  else good.push("few filler words");
  if (hedges >= 2 && per100(hedges) >= 1.5) tips.push(`You hedged ${hedges} times ("I think", "maybe"). Say what you know plainly; keep "I think" for real opinions.`);
  else if (words >= 20) good.push("direct wording");
  if (pauses >= 2) tips.push(`${pauses} long silences. Before answering, take a moment to plan: point, example, result.`);

  const summary = tips.length === 0
    ? `Good delivery: ${good.join(", ")}.`
    : good.length ? `Good: ${good.join(", ")}. ${tips.length === 1 ? "One thing" : `${tips.length} things`} to work on below.` : `${tips.length === 1 ? "One thing" : `${tips.length} things`} to work on below.`;
  return { summary, ...(pace !== null ? { pace_wpm: pace } : {}), filler_words: fillers, hedges, long_pauses: pauses, words, tips };
}
