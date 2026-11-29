// Copied from the website (src/services/contentMap.ts at 1a96696). Keep the two in step: same rules, same numbers.
import type { Difficulty, Domain, LessonBlock, LessonSummary, ProgressStatus, QuizSummary, Seniority, Technology, TopicSummary } from "./types";

/**
 * Pure mapping from Supabase content rows to the shapes the track and lesson screens use.
 * No I/O here, so every rule (what counts as done, what is locked, how long a lesson reads) is unit-tested.
 */

export interface DomainRow { id: string; name: string; slug: string; icon: string | null; description: string | null }
export interface TechnologyRow {
  id: string; domain_id: string; name: string; slug: string; subtitle: string | null; description: string | null;
  level_from: Seniority; level_to: Seniority; estimated_weeks: number | null; tags: string[] | null;
}
/** One row of get_track_outline(slug, level?). */
export interface OutlineRow {
  topic_id: string; topic_name: string; topic_slug: string; sort_order: number; difficulty: Difficulty;
  lesson_count: number; lessons_done: number; quiz_id: string | null; quiz_passed: boolean; level: Seniority;
}
export interface LessonListRow { id: string; title: string; sort_order: number; duration_min: number }
export interface QuizRow { id: string; pass_mark: number; questions_shown: number; time_limit_sec: number | null }
export interface BlockRow { id: string; type: LessonBlock["type"]; data: unknown; sort_order: number }

export function toDomains(rows: DomainRow[], technologies: Pick<Technology, "domainId">[]): Domain[] {
  return rows.map((d) => ({
    id: d.id, name: d.name, slug: d.slug, icon: d.icon ?? "code", description: d.description ?? "",
    technologyCount: technologies.filter((t) => t.domainId === d.id).length,
  }));
}

export function toTechnology(t: TechnologyRow, lessonCount: number, topics: TopicSummary[] = []): Technology {
  return {
    id: t.id, domainId: t.domain_id, name: t.name, slug: t.slug, subtitle: t.subtitle ?? "", description: t.description ?? "",
    levelFrom: t.level_from, levelTo: t.level_to, estimatedWeeks: t.estimated_weeks ?? 0, lessonCount, topics, tags: t.tags ?? [],
  };
}

const LEVEL_ORDER: Seniority[] = ["junior", "mid", "senior"];

/**
 * The outline of ONE level track. get_track_outline returns the learner's own level, but every level for a visitor who is not
 * enrolled; mixing them would number Mid topics after Junior ones. A visitor sees the first level that has content.
 */
export function oneLevel(rows: OutlineRow[]): OutlineRow[] {
  const level = LEVEL_ORDER.find((l) => rows.some((r) => r.level === l));
  return level ? rows.filter((r) => r.level === level) : rows;
}

/** A topic is done when every published lesson is finished and its quiz (if it has one) is passed. */
export function isTopicDone(r: Pick<OutlineRow, "lesson_count" | "lessons_done" | "quiz_id" | "quiz_passed">): boolean {
  return Number(r.lesson_count) > 0 && Number(r.lessons_done) >= Number(r.lesson_count) && (r.quiz_id === null || r.quiz_passed);
}

/**
 * The track outline in learning order: finished topics are "done", the first unfinished one is "current",
 * and the ones after it are "locked" until the learner gets there. Numbering restarts at 1 for the track shown.
 */
export function toTopicSummaries(rows: OutlineRow[]): TopicSummary[] {
  let currentGiven = false;
  return [...rows].sort((a, b) => a.sort_order - b.sort_order).map((r, i) => {
    let status: TopicSummary["status"];
    if (isTopicDone(r)) status = "done";
    else if (!currentGiven) { status = "current"; currentGiven = true; }
    else status = "locked";
    return { id: r.topic_id, name: r.topic_name, slug: r.topic_slug, order: i + 1, lessonCount: Number(r.lesson_count), lessonsDone: Number(r.lessons_done ?? 0), status };
  });
}

export function lessonStatus(progress: ProgressStatus | undefined): ProgressStatus {
  return progress ?? "not_started";
}

export function toLessonSummaries(rows: LessonListRow[], progress: Map<string, ProgressStatus>): LessonSummary[] {
  return [...rows].sort((a, b) => a.sort_order - b.sort_order).map((l, i) => ({
    id: l.id, title: l.title, order: i + 1, durationMin: l.duration_min, status: lessonStatus(progress.get(l.id)),
  }));
}

/** The topic quiz opens once every lesson of the topic is finished. */
export function toQuizSummary(q: QuizRow | null, topicId: string, lessons: LessonSummary[]): QuizSummary | null {
  if (!q) return null;
  const allDone = lessons.length > 0 && lessons.every((l) => l.status === "completed");
  return {
    id: q.id, topicId, questionCount: q.questions_shown, passMark: q.pass_mark,
    estimatedMin: q.time_limit_sec ? Math.max(1, Math.round(q.time_limit_sec / 60)) : q.questions_shown,
    unlocked: allDone,
  };
}

const asRecord = (v: unknown): Record<string, unknown> => (v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {});

/** Blocks in order, with the exercise always last (the house structure says so; this keeps older lessons in line). */
export function toBlocks(rows: BlockRow[]): LessonBlock[] {
  const ordered = [...rows].sort((a, b) => a.sort_order - b.sort_order).map((b) => ({ id: b.id, type: b.type, data: asRecord(b.data) }));
  return [...ordered.filter((b) => b.type !== "exercise"), ...ordered.filter((b) => b.type === "exercise")];
}

/** Reading time from the words a learner reads (about 200 a minute); the rest of the lesson's minutes go to the exercise. */
export function lessonMinutes(blocks: LessonBlock[], durationMin: number): { readingMin: number; exerciseMin: number } {
  const words = blocks.reduce((n, b) => {
    if (b.type === "exercise") return n;
    const text = ["text", "title", "source"].map((k) => (typeof b.data[k] === "string" ? b.data[k] as string : "")).join(" ");
    const steps = Array.isArray(b.data.items) ? (b.data.items as unknown[]).map((it) => { const r = asRecord(it); return `${r.title ?? ""} ${r.text ?? ""}`; }).join(" ") : "";
    return n + `${text} ${steps}`.split(/\s+/).filter(Boolean).length;
  }, 0);
  const readingMin = Math.max(1, Math.round(words / 200));
  const hasExercise = blocks.some((b) => b.type === "exercise");
  return { readingMin, exerciseMin: hasExercise ? Math.max(0, durationMin - readingMin) : 0 };
}
