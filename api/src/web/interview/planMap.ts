// Copied from the website (src/features/interviewPrep/lib/planMap.ts at 1a96696). Keep the two in step.
/** Pure mapping and rules for the interview plan screens (tested in planMap.test.ts). */
import { answerScore, interviewReadiness, latestRatings, type AnswerScoreRow } from "../learnerMap";
import { localDate } from "./schedulePreview";
import {
  INTERVIEW_TYPES, type AnswerFeedback, type Availability, type DeliveryFeedback, type InterviewPlan, type InterviewTypeName, type Outcome, type PlanAnswer,
  type PlanQuestion, type PlanSession, type PlanSummary, type Requirement, type SessionState,
} from "./types";

type Row = Record<string, unknown>;
const str = (v: unknown, d = "") => (typeof v === "string" ? v : d);
const strs = (v: unknown) => (Array.isArray(v) ? v.filter((x): x is string => typeof x === "string") : []);

/** The rounds of a plan; older plans store one interview_type: technical | behavioral | both. */
export function typesOf(raw: unknown, legacy?: unknown): InterviewTypeName[] {
  const list = Array.isArray(raw) ? raw : [];
  const clean = INTERVIEW_TYPES.filter((t) => list.includes(t));
  if (clean.length) return clean;
  return legacy === "technical" ? ["technical"] : legacy === "behavioral" ? ["behavioral"] : ["technical", "behavioral"];
}

const OUTCOMES: Outcome[] = ["offer", "next_round", "rejected", "waiting"];
const toOutcome = (v: unknown): Outcome | null => (OUTCOMES.includes(v as Outcome) ? (v as Outcome) : null);

export function toRequirements(raw: unknown): Requirement[] {
  return (Array.isArray(raw) ? raw : []).map((r: Row) => ({
    key: str(r.key), name: str(r.name), summary: str(r.summary), priority: r.priority === "nice" ? "nice" as const : "must" as const,
    kind: r.kind === "behavioral" ? "behavioral" as const : r.kind === "hr" ? "hr" as const : "technical" as const, minutes: Number(r.minutes) || 0, topicIds: strs(r.topic_ids),
  })).filter((r) => r.key);
}

function toDelivery(raw: unknown): DeliveryFeedback | null {
  if (!raw || typeof raw !== "object" || Object.keys(raw).length === 0) return null;
  const r = raw as Row;
  const num = (v: unknown) => (typeof v === "number" && Number.isFinite(v) ? v : undefined);
  return { summary: typeof r.summary === "string" ? r.summary : undefined, paceWpm: num(r.pace_wpm), fillerWords: num(r.filler_words), longPauses: num(r.long_pauses), hedges: num(r.hedges), words: num(r.words),
    confidence: num(r.confidence), tone: typeof r.tone === "string" ? r.tone : undefined, tips: strs(r.tips) };
}

/** The AI feedback stored with an answer ({} until it is scored). */
export function toFeedback(raw: unknown): AnswerFeedback | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as Row;
  if (typeof r.verdict !== "string" || !r.verdict) return null;
  return { verdict: r.verdict, strengths: strs(r.strengths), missing: strs(r.missing), tip: typeof r.tip === "string" ? r.tip : "" };
}

export function toAnswer(r: Row): PlanAnswer {
  const rating = r.self_rating === "nailed" || r.self_rating === "partly" || r.self_rating === "practice" ? r.self_rating : null;
  return { id: str(r.id), mode: r.mode === "spoken" ? "spoken" : "typed", transcript: str(r.transcript), durationSec: typeof r.duration_sec === "number" ? r.duration_sec : null,
    selfRating: rating, createdAt: str(r.created_at), delivery: toDelivery(r.delivery_feedback),
    aiScore: typeof r.ai_score === "number" ? r.ai_score : null, feedback: toFeedback(r.content_feedback) };
}

/** Good (70+), partly (40-69) or weak: the colour and the word next to a score. */
export const scoreBand = (score: number): "good" | "partly" | "weak" => (score >= 70 ? "good" : score >= 40 ? "partly" : "weak");
export const SCORE_BAND_TEXT = { good: "Strong answer", partly: "Partly there", weak: "Needs work" } as const;

export function toQuestion(r: Row, requirements: Requirement[], answers: PlanAnswer[]): PlanQuestion {
  const star = r.star && typeof r.star === "object" ? r.star as Row : null;
  const key = typeof r.requirement_key === "string" ? r.requirement_key : null;
  return {
    id: str(r.id), sessionId: typeof r.session_id === "string" ? r.session_id : null, seq: Number(r.seq) || 0,
    kind: (str(r.kind, "concept") as PlanQuestion["kind"]), difficulty: (str(r.difficulty, "medium") as PlanQuestion["difficulty"]),
    prompt: str(r.prompt), codeSnippet: typeof r.code_snippet === "string" && r.code_snippet ? r.code_snippet : undefined,
    requirementKey: key, requirementName: requirements.find((q) => q.key === key)?.name, mostLikely: r.most_likely === true,
    why: str(r.why), outline: strs(r.outline),
    star: star ? { situation: str(star.situation), task: str(star.task), action: str(star.action), result: str(star.result) } : undefined,
    mistakes: strs(r.mistakes), followUps: strs(r.follow_ups), answerSec: Number(r.answer_sec) || 120,
    answers: [...answers].sort((a, b) => b.createdAt.localeCompare(a.createdAt)),
  };
}

export function toSession(r: Row, requirements: Requirement[]): PlanSession {
  const focus = strs(r.focus);
  const name = (k: string) => requirements.find((q) => q.key === k)?.name ?? k;
  return {
    id: str(r.id), seq: Number(r.seq) || 0, startsAt: str(r.starts_at), minutes: Number(r.minutes) || 0,
    kind: (str(r.kind, "learn") as PlanSession["kind"]), focus, focusNames: focus.map(name), lessonIds: strs(r.lesson_ids),
    questionCount: Number(r.question_count) || 0, questionsReady: r.questions_ready === true, status: r.status === "done" ? "done" : "upcoming",
    completedAt: typeof r.completed_at === "string" ? r.completed_at : null,
    keyPoints: (Array.isArray(r.key_points) ? r.key_points : []).map((k: Row) => ({ requirementKey: str(k.requirement_key), name: name(str(k.requirement_key)), points: strs(k.points) })),
  };
}

export function toPlan(r: Row, sessions: Row[], questions: Row[], answers: Row[]): InterviewPlan {
  const requirements = toRequirements(r.requirements);
  const byQuestion = new Map<string, PlanAnswer[]>();
  for (const a of answers) { const id = str(a.question_id); byQuestion.set(id, [...(byQuestion.get(id) ?? []), toAnswer(a)]); }
  return {
    id: str(r.id), jobTitle: str(r.job_title), company: typeof r.company === "string" && r.company ? r.company : null, interviewAt: str(r.interview_at),
    timezone: str(r.timezone, "Asia/Beirut"), interviewTypes: typesOf(r.interview_types, r.interview_type),
    outcome: toOutcome(r.outcome), outcomeNote: typeof r.outcome_note === "string" && r.outcome_note ? r.outcome_note : null,
    availability: (r.availability && typeof r.availability === "object" ? r.availability : {}) as Availability, linkLessons: r.link_lessons !== false,
    style: (str(r.style, "balanced") as InterviewPlan["style"]), status: r.status === "completed" ? "completed" : "active", createdAt: str(r.created_at),
    requirements,
    sessions: sessions.map((s) => toSession(s, requirements)).sort((a, b) => a.seq - b.seq),
    topQuestions: questions.filter((q) => q.session_id === null || q.session_id === undefined)
      .map((q) => toQuestion(q, requirements, byQuestion.get(str(q.id)) ?? [])).sort((a, b) => a.seq - b.seq),
  };
}

// ---- time ----------------------------------------------------------------------------------------------------------------
export function sessionState(s: Pick<PlanSession, "startsAt" | "minutes" | "status">, now: Date, tz: string): SessionState {
  if (s.status === "done") return "done";
  const start = new Date(s.startsAt).getTime(), end = start + s.minutes * 60_000;
  if (now.getTime() >= start && now.getTime() < end) return "now";
  if (now.getTime() >= end) return "missed";
  return localDate(new Date(start), tz) === localDate(now, tz) ? "today" : "upcoming";
}

/** The session to do next: one happening now or later, never a missed one. */
export function nextSession(sessions: PlanSession[], now: Date, tz: string): PlanSession | null {
  return sessions.find((s) => ["now", "today", "upcoming"].includes(sessionState(s, now, tz))) ?? null;
}

export interface Countdown { past: boolean; days: number; hours: number; minutes: number; seconds: number; }
export function countdown(target: string, now: Date): Countdown {
  const ms = new Date(target).getTime() - now.getTime();
  const left = Math.max(0, Math.floor(ms / 1000));
  return { past: ms <= 0, days: Math.floor(left / 86400), hours: Math.floor((left % 86400) / 3600), minutes: Math.floor((left % 3600) / 60), seconds: left % 60 };
}

const fmt = (iso: string, tz: string, o: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat("en-GB", { timeZone: tz, ...o }).format(new Date(iso));
/** "Tue 19 Nov · 19:00" */
export const formatWhen = (iso: string, tz: string) => `${fmt(iso, tz, { weekday: "short", day: "numeric", month: "short" })} · ${fmt(iso, tz, { hour: "2-digit", minute: "2-digit", hourCycle: "h23" })}`;
/** "Friday 22 November 2026 at 14:00" */
export const formatLong = (iso: string, tz: string) => `${fmt(iso, tz, { weekday: "long", day: "numeric", month: "long", year: "numeric" })} at ${fmt(iso, tz, { hour: "2-digit", minute: "2-digit", hourCycle: "h23" })}`;

// ---- progress --------------------------------------------------------------------------------------------------------------
/**
 * Interview readiness, 0-100 (the rule is shared with Home and Profile: interviewReadiness in services/learnerMap).
 * The latest scored try of each question counts (tries are newest first): its AI score, else the learner's own rating.
 */
export function readiness(plan: Pick<InterviewPlan, "sessions" | "requirements">, questions: PlanQuestion[]): number {
  const rated = questions.flatMap((q) => {
    const score = q.answers.map((a) => answerScore({ ai_score: a.aiScore, self_rating: a.selfRating })).find((x) => x !== null);
    return score === undefined || score === null ? [] : [{ requirementKey: q.requirementKey, score }];
  });
  return interviewReadiness(plan.sessions.filter((x) => x.status === "done").length, plan.sessions.length, rated, plan.requirements.length);
}

/** Requirement keys with at least one answered question. */
export function practisedKeys(questions: PlanQuestion[]): Set<string> {
  return new Set(questions.filter((q) => q.answers.length && q.requirementKey).map((q) => q.requirementKey!));
}

export const STYLE_TEXT: Record<InterviewPlan["style"], { label: string; text: string }> = {
  crash: { label: "Crash plan", text: "Your interview is close: one focused session on the must-know points and the likeliest questions." },
  intensive: { label: "Intensive plan", text: "Time is short, so each session packs several must-have topics with the key points only." },
  balanced: { label: "Balanced plan", text: "One or two topics per session, with time to practise each one." },
  relaxed: { label: "Relaxed plan", text: "You have time: one topic per session, deeper questions, and review sessions in between." },
};
export const KIND_TEXT: Record<PlanSession["kind"], string> = { crash: "Crash session", learn: "Learn and practise", review: "Review", mock: "Mock interview" };
export const QUESTION_KIND_TEXT: Record<PlanQuestion["kind"], string> = { concept: "Concept", practical: "Practical", code: "Code", behavioral: "Behavioral", hr: "HR", role_fit: "Role fit" };
export const TYPE_TEXT: Record<InterviewTypeName, string> = { technical: "Technical", behavioral: "Behavioral", hr: "HR" };
/** "Technical, Behavioral and HR interview" */
export function typesLabel(types: InterviewTypeName[]): string {
  const names = types.map((t) => TYPE_TEXT[t]);
  return `${names.length > 1 ? `${names.slice(0, -1).join(", ")} and ${names[names.length - 1]}` : names[0]} interview`;
}
export const OUTCOME_TEXT: Record<Outcome, string> = { offer: "Got an offer", next_round: "Next round", rejected: "Not this time", waiting: "Waiting to hear" };

/** An interview whose time has come is history: shown under "Past interviews". */
export const isPast = (interviewAt: string, now: Date) => new Date(interviewAt).getTime() <= now.getTime();

/**
 * The cards of "My interviews": per plan, its sessions done, readiness and next session. Upcoming first (soonest first),
 * then past ones (most recent first). Pure, so it is tested.
 */
export function toPlanSummaries(plans: Row[], sessions: Row[], answers: Array<AnswerScoreRow & { plan_id: string }>, now: Date): PlanSummary[] {
  const out = plans.map((p) => {
    const requirements = toRequirements(p.requirements);
    const mine = sessions.filter((x) => x.plan_id === p.id).map((x) => toSession(x, requirements)).sort((a, b) => a.seq - b.seq);
    const tz = str(p.timezone, "Asia/Beirut");
    const next = nextSession(mine, now, tz);
    const rated = latestRatings(answers.filter((a) => a.plan_id === p.id));
    return {
      id: str(p.id), jobTitle: str(p.job_title), company: typeof p.company === "string" && p.company ? p.company : null, interviewAt: str(p.interview_at), timezone: tz,
      interviewTypes: typesOf(p.interview_types, p.interview_type), style: (str(p.style, "balanced") as PlanSummary["style"]),
      outcome: toOutcome(p.outcome), outcomeNote: typeof p.outcome_note === "string" && p.outcome_note ? p.outcome_note : null,
      sessionsDone: mine.filter((x) => x.status === "done").length, sessionsTotal: mine.length,
      readiness: interviewReadiness(mine.filter((x) => x.status === "done").length, mine.length, rated, requirements.length),
      nextSession: next ? { id: next.id, startsAt: next.startsAt, kind: next.kind, focusNames: next.focusNames } : null,
    };
  });
  const upcoming = out.filter((x) => !isPast(x.interviewAt, now)).sort((a, b) => a.interviewAt.localeCompare(b.interviewAt));
  const past = out.filter((x) => isPast(x.interviewAt, now)).sort((a, b) => b.interviewAt.localeCompare(a.interviewAt));
  return [...upcoming, ...past];
}

/** "1:05" */
export const clock = (sec: number) => `${Math.floor(sec / 60)}:${String(Math.max(0, sec) % 60).padStart(2, "0")}`;
