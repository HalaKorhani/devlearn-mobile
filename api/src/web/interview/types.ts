// Copied from the website (src/features/interviewPrep/lib/types.ts at 1a96696). Keep the two in step.
/** Interview prep: one plan for one real interview (see supabase migration 20261207000001_interview_prep.sql). */

export const DAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"] as const;
export type Day = (typeof DAYS)[number];
export interface Hours { from: string; to: string; }
export type Availability = Partial<Record<Day, Hours[]>>;

/** The rounds an interview covers: any mix (the learner ticks them). */
export type InterviewTypeName = "technical" | "behavioral" | "hr";
export const INTERVIEW_TYPES: InterviewTypeName[] = ["technical", "behavioral", "hr"];
export type Outcome = "offer" | "next_round" | "rejected" | "waiting";
export type PlanStyle = "crash" | "intensive" | "balanced" | "relaxed";
export type SessionKind = "crash" | "learn" | "review" | "mock";
/** Where a session stands right now (derived from its time and status). */
export type SessionState = "done" | "now" | "today" | "upcoming" | "missed";
export type Rating = "nailed" | "partly" | "practice";
export type QuestionKind = "concept" | "practical" | "code" | "behavioral" | "hr" | "role_fit";
export type AnswerMode = "typed" | "spoken";

export interface Requirement {
  key: string; name: string; summary: string; priority: "must" | "nice"; kind: "technical" | "behavioral" | "hr"; minutes: number; topicIds: string[];
}

/**
 * How the answer sounded. Filled by the voice analysis once spoken answers exist; empty until then. Every field is
 * optional so the panel can show whatever the analysis returns.
 */
export interface DeliveryFeedback {
  summary?: string;
  /** Words per minute. */
  paceWpm?: number;
  fillerWords?: number;
  longPauses?: number;
  /** "I think", "maybe"... in a spoken answer. */
  hedges?: number;
  words?: number;
  /** 0-100. */
  confidence?: number;
  tone?: string;
  tips?: string[];
}

/** The AI's feedback on what was said: why the answer got its score. */
export interface AnswerFeedback {
  verdict: string;
  /** What the answer got right. */
  strengths: string[];
  /** What is missing or wrong: the reasons the score is not higher. */
  missing: string[];
  tip: string;
}

export interface PlanAnswer {
  id: string; mode: AnswerMode; transcript: string; durationSec: number | null; selfRating: Rating | null; createdAt: string;
  /** 0-100, null until scored (and for answers given before scoring existed). */
  aiScore: number | null;
  feedback: AnswerFeedback | null;
  /** Not empty only once the voice analysis has run. */
  delivery: DeliveryFeedback | null;
}

export interface PlanQuestion {
  id: string; sessionId: string | null; seq: number; kind: QuestionKind; difficulty: "easy" | "medium" | "hard";
  prompt: string; codeSnippet?: string; requirementKey: string | null; requirementName?: string; mostLikely: boolean;
  why: string; outline: string[]; star?: { situation: string; task: string; action: string; result: string };
  mistakes: string[]; followUps: string[]; answerSec: number;
  /** Every try, newest first. */
  answers: PlanAnswer[];
}

export interface PlanSession {
  id: string; seq: number; startsAt: string; minutes: number; kind: SessionKind; focus: string[]; focusNames: string[];
  lessonIds: string[]; questionCount: number; questionsReady: boolean; status: "upcoming" | "done"; completedAt: string | null;
  keyPoints: Array<{ requirementKey: string; name: string; points: string[] }>;
}

export interface InterviewPlan {
  id: string; jobTitle: string; company: string | null; interviewAt: string; timezone: string; interviewTypes: InterviewTypeName[];
  outcome: Outcome | null; outcomeNote: string | null;
  availability: Availability; linkLessons: boolean; style: PlanStyle; status: "active" | "completed"; createdAt: string;
  requirements: Requirement[]; sessions: PlanSession[]; topQuestions: PlanQuestion[];
}

export interface LinkedLesson { id: string; title: string; durationMin: number; }

/** One interview on the "My interviews" page. */
export interface PlanSummary {
  id: string; jobTitle: string; company: string | null; interviewAt: string; timezone: string; interviewTypes: InterviewTypeName[];
  style: PlanStyle; outcome: Outcome | null; outcomeNote: string | null;
  sessionsDone: number; sessionsTotal: number; readiness: number; nextSession: { id: string; startsAt: string; kind: SessionKind; focusNames: string[] } | null;
}
