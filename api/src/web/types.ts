// Copied from the website (src/types/index.ts at 1a96696). Keep the two in step: same rules, same numbers.
/** Domain types mirrored from the Supabase schema (0001_init.sql). Keep names aligned with table columns. */
export type Seniority = "student" | "junior" | "mid" | "senior";
export type ContentStatus = "draft" | "review" | "published" | "archived";
export type Difficulty = "beginner" | "intermediate" | "advanced";
export type ProgressStatus = "not_started" | "in_progress" | "completed";
export type BlockType = "text" | "heading" | "code" | "callout" | "steps" | "scenario" | "exercise" | "image" | "video";

export interface Profile { id: string; firstName: string; lastName: string; email: string; avatarUrl?: string; timezone: string; language: string; gender?: string; country?: string; }
export type NotificationChannel = "email" | "push" | "in_app";
/** One message the learner can switch on or off: a notification template with the learner's own choice applied. */
export interface NotificationSetting { key: string; name: string; channels: NotificationChannel[]; sendTime?: string; enabled: boolean; }
export interface LearningPrefs { userId: string; level: Seniority; goals: string[]; sessionsPerDay: 1 | 2 | 3 | 4; reminderTime: string; onboardingDone: boolean; }

export interface Domain { id: string; name: string; slug: string; icon: string; description: string; technologyCount: number; }
export interface Technology { id: string; domainId: string; name: string; slug: string; subtitle: string; description: string; levelFrom: Seniority; levelTo: Seniority; estimatedWeeks: number; lessonCount: number; topics: TopicSummary[]; tags: string[]; recommended?: boolean; }
/** A technology's level tracks. "student" is not a track: students share the Junior track. */
export type TrackLevel = "junior" | "mid" | "senior";
export interface TrackLevelInfo { level: TrackLevel; description: string | null; estimatedWeeks: number | null; publishedTopics: number; }
/** The three tracks of one technology, and the one the learner is enrolled on (null when not enrolled). */
export interface TechnologyTracks { tracks: TrackLevelInfo[]; enrolledLevel: TrackLevel | null; }
export interface TopicSummary { id: string; name: string; slug: string; order: number; lessonCount: number; status: "done" | "current" | "locked"; /** Lessons the learner finished in this topic, when known. */ lessonsDone?: number; }
export interface Topic extends TopicSummary { description: string; difficulty: Difficulty; lessons: LessonSummary[]; quiz: QuizSummary | null; }
export interface LessonSummary { id: string; title: string; order: number; durationMin: number; status: ProgressStatus | "locked"; flagged?: boolean; }
export interface LessonBlock { id: string; type: BlockType; data: Record<string, unknown>; }
export interface LessonFaq { id: string; question: string; answer: string; }
export interface Lesson extends LessonSummary { topicId: string; topicName: string; technologyName: string; difficulty: Difficulty; readingMin: number; exerciseMin: number; blocks: LessonBlock[]; faqs: LessonFaq[]; tutorEnabled: boolean; }

export interface QuizSummary { id: string; topicId: string; questionCount: number; passMark: number; estimatedMin: number; unlocked: boolean; }
export interface QuizOption { id: string; text: string; }
/** The server's verdict on one answer: it is only sent once the learner commits to an option. */
export interface QuizAnswer { optionId: string; isCorrect: boolean; correctOptionId: string; explanation: string; }
export interface QuizQuestion { id: string; order: number; prompt: string; codeSnippet?: string; options: QuizOption[]; answer?: QuizAnswer; }
/** A quiz's details. `questions` is empty for real quizzes: the quiz screen asks the server for an attempt's questions. `timeLimitSec` 0 means no limit. */
export interface Quiz extends QuizSummary { title: string; timeLimitSec: number; questions: QuizQuestion[]; trackSlug?: string; }
export interface QuizResult { quizId: string; scorePct: number; passed: boolean; correct: number; wrong: number; durationSec: number; skillsUnlocked: string[]; review: Array<{ questionId: string; prompt: string; correct: boolean; chosen?: string; answer?: string; explanation?: string }>; passMark?: number; trackSlug?: string; }

export interface Enrollment { technologyId: string; technologyName: string; domainName: string; icon: string; progressPct: number; lessonsDone: number; lessonCount: number; currentTopic: string; nextLessonId: string; nextLessonTitle: string; quizAvg: number; estFinish: string;
  /** What nextLessonId points at: the next lesson, or the topic quiz the learner has to pass before the next topic. */
  nextKind?: "lesson" | "quiz"; }
export interface Streak { currentDays: number; longestDays: number; weekDone: boolean[]; }
export interface UpNextItem { id: string; title: string; subtitle: string; kind: "lesson" | "quiz" | "locked"; current?: boolean; }

export interface RoadmapNodeSummary { id: string; title: string; side: "left" | "right"; status: ProgressStatus; optional?: boolean; }
export interface RoadmapStage { id: string; title: string; subtitle: string; status: ProgressStatus | "locked"; milestoneAfter?: string; nodes: RoadmapNodeSummary[]; }
export interface RoadmapNodeDetail { id: string; title: string; description: string; status: ProgressStatus; checklist: Array<{ id: string; text: string; done: boolean }>; lessons: Array<{ id: string; title: string; meta: string; status: ProgressStatus | "locked" }>; resources: Array<{ title: string; meta: string; url: string; kind: "docs" | "video" | "article" }>; }
export interface Roadmap { id: string; slug: string; name: string; description: string; domain: string; stageCount: number; nodeCount: number; donePct?: number; stages: RoadmapStage[]; }

export interface TutorMessage { id: string; role: "user" | "assistant"; content: string; code?: string; time: string; helpful?: boolean; }
/** Today's "Did you know" tip for this learner. code: optional snippet; technology: null for a general tip; lesson: "Learn more". */
export interface DailyConcept { id: string; day: number; category: string; title: string; body: string; code?: string; technology?: string; lesson?: { id: string; title: string }; saved?: boolean; }
export interface Article { id: string; title: string; category: string; readMin: number; author: string; tone: "plum" | "magenta" | "violet"; }

export interface CvSummary { id: string; name: string; targetRole: string; targetTech: string; template: string; atsScore: number | null; updated: string; isDefault?: boolean; tailoredFor?: string; }
export interface Cv extends Omit<CvSummary, "atsScore"> { atsScore: number; person: { firstName: string; lastName: string; jobTitle: string; phone: string; email: string; location: string; links: string }; summary: string; experiences: Array<{ id: string; title: string; company: string; location: string; period: string; bullets: string[] }>; educations: Array<{ id: string; degree: string; school: string; period: string; gpa?: string }>; projects: Array<{ id: string; name: string; description: string; tech: string[] }>; skills: string[]; suggestedSkills: string[]; languages: string[]; }
export interface TailoringSuggestion { id: string; section: string; oldText: string; newText: string; status: "pending" | "accepted" | "skipped"; }
export interface Tailoring { jobTitle: string; company: string; jobPost: string; matchBefore: number; matchAfter: number; keywordsFound: string[]; keywordsMissing: string[]; suggestions: TailoringSuggestion[]; }


export interface ProfileStats { lessons: number; quizzes: number; avgScore: number; streak: number; }
export interface SkillGroup { level: "strong" | "growing" | "new"; skills: string[]; }
export interface Badge { id: string; name: string; meta: string; earned: boolean; }
/** Job readiness. `interview` is null while the learner has no scored interview practice (it is left out of overall). */
export interface Readiness { overall: number; skills: number; cv: number; interview: number | null; }
