// Copied from the website (src/services/learnerMap.ts at 1a96696). Keep the two in step: same rules, same numbers.
import type { Article, Badge, DailyConcept, Enrollment, LearningPrefs, NotificationChannel, NotificationSetting, Profile, ProfileStats, Readiness, Seniority, SkillGroup, Streak, UpNextItem } from "./types";

/**
 * Turns each learner's own database rows into what the screens show. Pure functions, no database and no clock of their
 * own, so every rule here (streaks, weeks, skill groups, progress) is covered by unit tests. The queries live in supabase.ts.
 */

// ── dates ───────────────────────────────────────────────────────────────────────────────

/** Today as YYYY-MM-DD in the learner's time zone (the "day" of daily_activity is a plain date). */
export function todayIn(timezone: string, now = new Date()): string {
  try {
    return new Intl.DateTimeFormat("en-CA", { timeZone: timezone, year: "numeric", month: "2-digit", day: "2-digit" }).format(now);
  } catch {
    return now.toISOString().slice(0, 10);
  }
}

const atNoon = (day: string) => new Date(`${day}T12:00:00Z`);
const isoDay = (d: Date) => d.toISOString().slice(0, 10);

/** The seven dates of the week that contains `today`, Monday first. */
export function weekDates(today: string): string[] {
  const d = atNoon(today);
  const sinceMonday = (d.getUTCDay() + 6) % 7;
  return Array.from({ length: 7 }, (_, i) => {
    const x = new Date(d);
    x.setUTCDate(d.getUTCDate() - sinceMonday + i);
    return isoDay(x);
  });
}

export const daysBetween = (from: string, to: string) => Math.round((atNoon(to).getTime() - atNoon(from).getTime()) / 86_400_000);

// ── identity ─────────────────────────────────────────────────────────────────────────────

export interface ProfileRow { id: string; first_name: string | null; last_name: string | null; email: string; avatar_url: string | null; timezone: string; language: string; gender?: string | null; country?: string | null; }
export interface AuthUserLike { id: string; email?: string | null; user_metadata?: { first_name?: string; last_name?: string } | null; }

/** The profile row wins; the sign-up details on the auth user fill any gap, so a name is never blank. */
export function toProfile(row: ProfileRow | null, user: AuthUserLike): Profile {
  const meta = user.user_metadata ?? {};
  return {
    id: user.id,
    firstName: row?.first_name?.trim() || meta.first_name?.trim() || "",
    lastName: row?.last_name?.trim() || meta.last_name?.trim() || "",
    email: row?.email || user.email || "",
    avatarUrl: row?.avatar_url || undefined,
    timezone: row?.timezone || "Asia/Beirut",
    language: row?.language || "en",
    gender: row?.gender || undefined,
    country: row?.country || undefined,
  };
}

export interface NotificationTemplateRow { key: string; name: string; channels: string[] | null; send_time: string | null; enabled: boolean; }
export interface NotificationPrefRow { template_key: string; enabled: boolean; }
const CHANNELS: NotificationChannel[] = ["push", "email", "in_app"];

/**
 * The messages a learner can switch on or off. A template the admin switched off is not offered. A learner who never
 * chose has no row, which counts as on (that is how notification_prefs works).
 */
export function toNotificationSettings(templates: NotificationTemplateRow[], prefs: NotificationPrefRow[]): NotificationSetting[] {
  const chosen = new Map(prefs.map((p) => [p.template_key, p.enabled]));
  return templates
    .filter((t) => t.enabled)
    .map((t) => ({
      key: t.key,
      name: t.name,
      channels: CHANNELS.filter((c) => (t.channels ?? []).includes(c)),
      sendTime: t.send_time ? t.send_time.slice(0, 5) : undefined,
      enabled: chosen.get(t.key) ?? true,
    }));
}

export interface PrefsRow { user_id: string; level: Seniority; goals: string[] | null; sessions_per_day: number; reminder_time: string; onboarding_done: boolean; }

export function toPrefs(row: PrefsRow | null): LearningPrefs | null {
  if (!row) return null;
  const sessions = Math.min(4, Math.max(1, Math.round(row.sessions_per_day))) as 1 | 2 | 3 | 4;
  return { userId: row.user_id, level: row.level, goals: row.goals ?? [], sessionsPerDay: sessions, reminderTime: row.reminder_time.slice(0, 5), onboardingDone: row.onboarding_done };
}

// ── streak and activity ───────────────────────────────────────────────────────────────────

export interface StreakRow { current_days: number; longest_days: number; last_activity_date: string | null; }

/**
 * `current_days` is only true while the learner studied today or yesterday; a longer gap means the streak is broken,
 * even if the nightly job has not reset the stored number yet.
 */
export function toStreak(row: StreakRow | null, activeDays: Iterable<string>, today: string): Streak {
  const active = new Set(activeDays);
  const alive = !!row?.last_activity_date && daysBetween(row.last_activity_date, today) <= 1;
  const current = alive ? row!.current_days : 0;
  return { currentDays: current, longestDays: Math.max(row?.longest_days ?? 0, current), weekDone: weekDates(today).map((d) => active.has(d)) };
}

export interface ActivityRow { day: string; minutes: number; lessons_completed?: number; sessions?: number; }

/** Minutes studied on each day of this week, Monday first. */
export function toWeeklyMinutes(rows: ActivityRow[], today: string): number[] {
  const byDay = new Map<string, number>();
  for (const r of rows) byDay.set(r.day, (byDay.get(r.day) ?? 0) + r.minutes);
  return weekDates(today).map((d) => byDay.get(d) ?? 0);
}

/** Days with any study activity, for the streak's week strip. */
export const activeDaysOf = (rows: ActivityRow[]) => rows.filter((r) => r.minutes > 0 || (r.lessons_completed ?? 0) > 0 || (r.sessions ?? 0) > 0).map((r) => r.day);

// ── skills, badges and the numbers on the profile ──────────────────────────────────────────

export interface UserSkillRow { level: "new" | "growing" | "strong"; skill: { name: string; cv_label: string | null } | null; }

/** Only the levels the learner actually has, strongest first. */
export function toSkillGroups(rows: UserSkillRow[]): SkillGroup[] {
  return (["strong", "growing", "new"] as const)
    .map((level) => ({ level, skills: rows.filter((r) => r.level === level && r.skill).map((r) => r.skill!.cv_label || r.skill!.name).sort((a, b) => a.localeCompare(b)) }))
    .filter((g) => g.skills.length > 0);
}

export interface BadgeRow { id: string; name: string; description: string | null; }

/** Every badge that exists, earned ones first, so the learner sees what is still to win. */
export function toBadges(all: BadgeRow[], earnedIds: Iterable<string>): Badge[] {
  const earned = new Set(earnedIds);
  return all
    .map((b) => ({ id: b.id, name: b.name, meta: b.description ?? "", earned: earned.has(b.id) }))
    .sort((a, b) => Number(b.earned) - Number(a.earned) || a.name.localeCompare(b.name));
}

export interface StatsInput { lessonsCompleted: number; scores: number[]; streakDays: number; }

export function toStats({ lessonsCompleted, scores, streakDays }: StatsInput): ProfileStats {
  const avg = scores.length ? Math.round(scores.reduce((a, b) => a + b, 0) / scores.length) : 0;
  return { lessons: lessonsCompleted, quizzes: scores.length, avgScore: avg, streak: streakDays };
}

/**
 * Overall readiness is the plain average of its parts, so it never shows a number the parts do not explain. Interview
 * readiness is left out (null) until the learner has a scored interview, rather than counting as 0.
 */
export function toReadiness(parts: { skills: number; cv: number; interview: number | null }): Readiness {
  const clamp = (n: number) => Math.min(100, Math.max(0, Math.round(n)));
  const skills = clamp(parts.skills), cv = clamp(parts.cv), interview = parts.interview === null ? null : clamp(parts.interview);
  const counted = interview === null ? [skills, cv] : [skills, cv, interview];
  return { skills, cv, interview, overall: Math.round(counted.reduce((a, b) => a + b, 0) / counted.length) };
}

export const percentOf = (part: number, total: number) => (total > 0 ? Math.round((100 * part) / total) : 0);

/** How each self-rating counts toward interview readiness when an answer has no AI score. */
export const INTERVIEW_RATING_SCORE = { nailed: 100, partly: 60, practice: 25 } as const;
export type InterviewRating = keyof typeof INTERVIEW_RATING_SCORE;

/** One question's latest scored answer: its requirement and its score, 0-100. */
export interface RatedQuestion { requirementKey: string | null; score: number; }

/**
 * What an answer counts for, 0-100: the AI score; else the learner's own rating (answers from before scoring, or when
 * scoring was not available); else nothing (null).
 */
export function answerScore(a: { ai_score?: number | null; self_rating?: string | null }): number | null {
  if (typeof a.ai_score === "number" && Number.isFinite(a.ai_score)) return Math.min(100, Math.max(0, a.ai_score));
  if (a.self_rating && a.self_rating in INTERVIEW_RATING_SCORE) return INTERVIEW_RATING_SCORE[a.self_rating as InterviewRating];
  return null;
}

/**
 * Interview readiness from the learner's interview plan, 0-100:
 *   40%  sessions done
 *   60%  the score of the latest scored answer to each question, scaled by how many of the job's requirements those
 *        answers cover: one great answer on one topic out of five is not "ready".
 */
export function interviewReadiness(sessionsDone: number, sessionsTotal: number, rated: RatedQuestion[], requirementCount: number): number {
  const sessionsPct = sessionsTotal > 0 ? (100 * Math.min(sessionsDone, sessionsTotal)) / sessionsTotal : 0;
  if (!rated.length) return Math.round(0.4 * sessionsPct);
  const avg = rated.reduce((a, r) => a + r.score, 0) / rated.length;
  const covered = new Set(rated.map((r) => r.requirementKey).filter(Boolean)).size;
  const coverage = requirementCount > 0 ? Math.min(1, covered / requirementCount) : 1;
  return Math.round(0.4 * sessionsPct + 0.6 * avg * coverage);
}

export interface AnswerScoreRow { question_id: string; self_rating: string | null; ai_score?: number | null; created_at: string; requirement_key?: string | null; }

/** The latest scored (or self-rated) answer of each question (answers in any order). */
export function latestRatings(answers: AnswerScoreRow[]): RatedQuestion[] {
  const latest = new Map<string, { at: string; r: RatedQuestion }>();
  for (const a of answers) {
    const score = answerScore(a);
    if (score === null) continue;
    const prev = latest.get(a.question_id);
    if (!prev || a.created_at > prev.at) latest.set(a.question_id, { at: a.created_at, r: { requirementKey: a.requirement_key ?? null, score } });
  }
  return [...latest.values()].map((x) => x.r);
}

// ── tracks ─────────────────────────────────────────────────────────────────────────────────

export interface EnrollmentRow {
  progress_pct: number;
  technology: { id: string; name: string; slug: string; estimated_weeks: number | null; domain: { name: string; icon: string | null } | null } | null;
  current_lesson: { id: string; title: string; topic: { name: string } | null } | null;
}

export interface EnrollmentCounts { lessonCount: number; lessonsDone: number; quizScores: number[]; }

export interface TrackTopicRow {
  technology_id: string; level: string | null; sort_order: number; name: string;
  lessons: Array<{ id: string; title: string; sort_order: number; duration_min?: number | null }> | null;
  id?: string;
  /** The topic's quiz: PostgREST returns a one-to-one relation as an object or a one-item array. */
  quizzes?: { id: string } | Array<{ id: string }> | null;
}
export interface TrackLesson { id: string; title: string; topic: string; }

/**
 * The lessons of ONE level track, in learning order (topic order, then lesson order). A technology has a Junior, Mid and
 * Senior track; counting all of them would show a Junior learner "0 of 79". With no level, every level counts.
 */
export function trackLessons(topics: TrackTopicRow[], technologyId: string, level: string | null): TrackLesson[] {
  return topics
    .filter((t) => t.technology_id === technologyId && (!level || t.level === level))
    .sort((a, b) => a.sort_order - b.sort_order)
    .flatMap((t) => [...(t.lessons ?? [])].sort((a, b) => a.sort_order - b.sort_order).map((l) => ({ id: l.id, title: l.title, topic: t.name })));
}

/** Where to continue: the first lesson of the track the learner has not finished (a new enrollment has no current lesson yet). */
export function firstOpenLesson(lessons: TrackLesson[], done: ReadonlySet<string>): TrackLesson | null {
  return lessons.find((l) => !done.has(l.id)) ?? null;
}

/** One step of a level track: a lesson, or the quiz that closes a topic. */
export interface TrackStep { kind: "lesson" | "quiz"; id: string; title: string; topic: string; durationMin: number | null; done: boolean; }

/**
 * The learner's path through ONE level track, in learning order: each topic's lessons, then its quiz. A lesson is done
 * when completed, a quiz when passed. This is the same order the track page locks topics in (the next topic opens once
 * the quiz before it is passed), so "Continue" and "Up next" never point past a quiz the learner still has to pass.
 */
export function trackSteps(topics: TrackTopicRow[], technologyId: string, level: string | null, doneLessons: ReadonlySet<string>, passedTopics: ReadonlySet<string>): TrackStep[] {
  return topics
    .filter((t) => t.technology_id === technologyId && (!level || t.level === level))
    .sort((a, b) => a.sort_order - b.sort_order)
    .flatMap((t) => {
      const lessons = [...(t.lessons ?? [])].sort((a, b) => a.sort_order - b.sort_order).map<TrackStep>((l) => ({
        kind: "lesson", id: l.id, title: l.title, topic: t.name, durationMin: l.duration_min ?? null, done: doneLessons.has(l.id),
      }));
      const quiz = Array.isArray(t.quizzes) ? t.quizzes[0] : t.quizzes;
      // a topic with no lessons has nothing to quiz on yet
      return quiz && lessons.length > 0
        ? [...lessons, { kind: "quiz" as const, id: quiz.id, title: `Topic quiz · ${t.name}`, topic: t.name, durationMin: null, done: Boolean(t.id && passedTopics.has(t.id)) }]
        : lessons;
    });
}

/** The next few steps: the first open one is current; anything after a quiz that is not passed yet is shown locked. */
export function upNextFromSteps(steps: TrackStep[], limit = 3): UpNextItem[] {
  const open = steps.filter((s) => !s.done).slice(0, limit);
  const gate = open.findIndex((s) => s.kind === "quiz");
  return open.map((s, i) => ({
    id: s.id,
    title: s.title,
    subtitle: s.kind === "quiz" ? "Pass it to open the next topic" : [s.topic, s.durationMin ? `${s.durationMin} min` : ""].filter(Boolean).join(" · "),
    kind: gate !== -1 && i > gate ? "locked" as const : s.kind,
    current: i === 0,
  }));
}

/**
 * Skills read from the learner's topics, for tracks whose topics have no skills attached (the AI-written ones): a topic
 * whose quiz is passed is "strong" at a best score of 85% or more and "growing" below it; a topic with a lesson done but
 * its quiz not passed yet is "growing" too. Topics not started are left out.
 */
export function topicSkillGroups(tracks: TrackStep[][], bestByQuiz: ReadonlyMap<string, number>): SkillGroup[] {
  const strong: string[] = [], growing: string[] = [];
  for (const steps of tracks) {
    const topics = [...new Set(steps.map((s) => s.topic))];
    for (const topic of topics) {
      const mine = steps.filter((s) => s.topic === topic);
      const quiz = mine.find((s) => s.kind === "quiz");
      if (quiz?.done) ((bestByQuiz.get(quiz.id) ?? 0) >= 85 ? strong : growing).push(topic);
      else if (mine.some((s) => s.kind === "lesson" && s.done)) growing.push(topic);
    }
  }
  return [{ level: "strong" as const, skills: strong }, { level: "growing" as const, skills: growing }].filter((g) => g.skills.length > 0);
}

/** Skills readiness from the topics: the share of the learner's topic quizzes they have passed, over all their tracks. */
export function topicSkillsPct(tracks: TrackStep[][]): number {
  const quizzes = tracks.flat().filter((s) => s.kind === "quiz");
  return percentOf(quizzes.filter((q) => q.done).length, quizzes.length);
}

/** `technologyId` carries the track's slug, because that is what the track routes are keyed by. */
export function toEnrollment(row: EnrollmentRow, counts: EnrollmentCounts): Enrollment | null {
  const t = row.technology;
  if (!t) return null;
  const weeks = t.estimated_weeks;
  // From the live lesson counts: enrollments.progress_pct is never updated by the database, so it stays at 0.
  const pct = counts.lessonCount > 0 ? Math.min(100, Math.round((100 * counts.lessonsDone) / counts.lessonCount)) : row.progress_pct;
  const left = counts.lessonCount === 0 ? "—" : pct >= 100 ? "done" : weeks ? `in ${Math.max(1, Math.ceil(weeks * (1 - pct / 100)))} wk` : "—";
  return {
    technologyId: t.slug,
    technologyName: t.name,
    domainName: t.domain?.name ?? "",
    icon: t.domain?.icon ?? "",
    progressPct: pct,
    lessonsDone: counts.lessonsDone,
    lessonCount: counts.lessonCount,
    currentTopic: row.current_lesson?.topic?.name ?? "",
    nextLessonId: row.current_lesson?.id ?? "",
    nextLessonTitle: row.current_lesson?.title ?? "",
    quizAvg: counts.quizScores.length ? Math.round(counts.quizScores.reduce((a, b) => a + b, 0) / counts.quizScores.length) : 0,
    estFinish: left,
  };
}

// ── home content ──────────────────────────────────────────────────────────────────────────────

export interface LessonRow { id: string; title: string; duration_min: number; topic: { name: string } | null; }

/** The next lessons the learner has not finished, the first marked as current. */
export function toUpNext(lessons: LessonRow[], doneIds: Iterable<string>, limit = 3): UpNextItem[] {
  const done = new Set(doneIds);
  return lessons.filter((l) => !done.has(l.id)).slice(0, limit).map((l, i) => ({
    id: l.id, title: l.title, subtitle: [l.topic?.name, `${l.duration_min} min`].filter(Boolean).join(" · "), kind: "lesson" as const, current: i === 0,
  }));
}

/** What my_daily_tip() returns (Supabase repo 20261213000000_daily_tips.sql). */
export interface ConceptRow {
  id: string; title: string; body: string; category: string | null; code?: string | null;
  technology?: { id: string; name: string } | null; lesson?: { id: string; title: string } | null; saved?: boolean; day?: number;
}

export const toDailyConcept = (row: ConceptRow | null): DailyConcept | null =>
  row && row.id && row.title ? {
    id: row.id, day: Math.max(1, Number(row.day) || 1), category: row.category ?? "Tip", title: row.title, body: row.body,
    ...(row.code ? { code: row.code } : {}), ...(row.technology?.name ? { technology: row.technology.name } : {}),
    ...(row.lesson?.id ? { lesson: { id: row.lesson.id, title: row.lesson.title } } : {}), saved: row.saved === true,
  } : null;

export interface ArticleRow { id: string; title: string; read_time_min: number | null; category: { name: string } | null; }

const TONES = ["plum", "magenta", "violet"] as const;
export const toArticles = (rows: ArticleRow[]): Article[] =>
  rows.map((r, i) => ({ id: r.id, title: r.title, category: r.category?.name ?? "Article", readMin: r.read_time_min ?? 5, author: "DevLearn", tone: TONES[i % TONES.length] }));
