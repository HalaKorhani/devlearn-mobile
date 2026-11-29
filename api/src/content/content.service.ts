import { BadRequestException, Injectable, NotFoundException, ServiceUnavailableException } from '@nestjs/common';
import { SupabaseClient } from '@supabase/supabase-js';
import { AuthUser } from '../auth/auth.types';
import { must, one } from '../common/db';
import { SupabaseService } from '../supabase/supabase.service';
import {
  BlockRow, DomainRow, isTopicDone, LessonListRow, lessonMinutes, oneLevel, OutlineRow, QuizRow, TechnologyRow, toBlocks,
  toDomains, toLessonSummaries, toQuizSummary, toTechnology, toTopicSummaries,
} from '../web/contentMap';
import { loadTrackPreviews } from '../web/trackPreview';
import { ProgressStatus } from '../web/types';
import { TechnologiesDto } from './content.dto';

const TECH_COLUMNS = 'id, domain_id, name, slug, subtitle, description, level_from, level_to, estimated_weeks, tags';
const LEVELS = ['junior', 'mid', 'senior'] as const;

/** The text the website shows when enroll_in_technology refuses. */
export function enrollErrorMessage(message: string): string {
  if (message.includes('track_not_available')) return 'This track has no lessons yet. Pick another level or check back soon.';
  if (message.includes('not_found')) return 'This technology is not available right now.';
  return 'We could not change your track. Please try again.';
}

/** Tracks, topics and lessons: published content only, which row level security enforces for a learner. */
@Injectable()
export class ContentService {
  constructor(private readonly supabase: SupabaseService) {}

  private db(user: AuthUser): SupabaseClient {
    return this.supabase.asUser(user.accessToken);
  }

  private async allTechnologies(db: SupabaseClient) {
    const [techs, stats] = await Promise.all([
      db.from('technologies').select(`${TECH_COLUMNS}, domain:domains!inner(visible)`).eq('status', 'published').eq('domain.visible', true).order('sort_order'),
      db.from('v_technology_stats').select('technology_id, lesson_count'),
    ]);
    const lessons = new Map(must<Array<{ technology_id: string; lesson_count: number }>>('lesson counts', stats, []).map((r) => [r.technology_id, Number(r.lesson_count)]));
    return must<TechnologyRow[]>('technologies', techs, []).map((t) => toTechnology(t, lessons.get(t.id) ?? 0));
  }

  async domains(user: AuthUser) {
    const db = this.db(user);
    const [rows, technologies] = await Promise.all([
      db.from('domains').select('id, name, slug, icon, description').eq('visible', true).order('sort_order'),
      this.allTechnologies(db),
    ]);
    const items = toDomains(must<DomainRow[]>('domains', rows, []), technologies);
    return { items, page: 1, limit: items.length, total: items.length };
  }

  /** The catalogue is a few dozen rows, so filtering and paging happen here, after the same read as the website. */
  async technologies(user: AuthUser, q: TechnologiesDto) {
    const term = q.search?.toLowerCase();
    const all = (await this.allTechnologies(this.db(user))).filter(
      (t) =>
        (!q.domainId || t.domainId === q.domainId) &&
        (!term || [t.name, t.subtitle, ...t.tags].some((v) => v.toLowerCase().includes(term))),
    );
    return { items: all.slice((q.page - 1) * q.limit, q.page * q.limit), page: q.page, limit: q.limit, total: all.length };
  }

  /** One technology: its outline for the learner's level, and the three level tracks. */
  async technology(user: AuthUser, slug: string) {
    const db = this.db(user);
    const tech = must<TechnologyRow | null>('technology', await db.from('technologies').select(TECH_COLUMNS).eq('slug', slug).eq('status', 'published').maybeSingle(), null);
    if (!tech) throw new NotFoundException('This technology is not available.');
    const [outline, previews, enrollment] = await Promise.all([
      db.rpc('get_track_outline', { p_technology_slug: slug }),
      loadTrackPreviews(db, [tech.id]).catch(() => {
        throw new ServiceUnavailableException('Could not load this. Please try again.');
      }),
      db.from('enrollments').select('level').eq('user_id', user.id).eq('technology_id', tech.id).maybeSingle(),
    ]);
    const topics = toTopicSummaries(oneLevel(must<OutlineRow[]>('outline', outline, [])));
    const level = must<{ level: string | null } | null>('enrollment', enrollment, null)?.level ?? null;
    return {
      technology: toTechnology(tech, topics.reduce((n, t) => n + t.lessonCount, 0), topics),
      enrolledLevel: level === 'mid' || level === 'senior' ? level : level ? 'junior' : null,
      levels: LEVELS.map((l) => ({ level: l, ...(previews[0]?.tracks[l] ?? { description: null, estimatedWeeks: null, publishedTopics: 0 }) })),
    };
  }

  async enroll(user: AuthUser, technologyId: string, level: string) {
    const { error } = await this.db(user).rpc('enroll_in_technology', { p_technology_id: technologyId, p_level: level });
    if (error) throw new BadRequestException(enrollErrorMessage(error.message));
  }

  async search(user: AuthUser, q: string) {
    const db = this.db(user);
    const like = `%${q.replace(/[\\%_]/g, (c) => `\\${c}`)}%`;
    const [techs, topics, lessons] = await Promise.all([
      db.from('technologies').select('id, name, slug, subtitle').eq('status', 'published').ilike('name', like).limit(3),
      db.from('topics').select('id, name, level, technology:technologies!inner(name, slug, status)').eq('status', 'published').eq('technology.status', 'published').ilike('name', like).limit(4),
      db.from('lessons').select('id, title, topic:topics!inner(name, status, technology:technologies!inner(name, status))').eq('status', 'published').eq('topic.status', 'published').eq('topic.technology.status', 'published').ilike('title', like).limit(8),
    ]);
    type Named = { name: string; slug?: string; technology?: unknown };
    return [
      ...must<Array<{ id: string; name: string; slug: string; subtitle: string | null }>>('search technologies', techs, [])
        .map((t) => ({ kind: 'technology', id: t.id, title: t.name, subtitle: t.subtitle ?? '', slug: t.slug })),
      ...must<Array<{ id: string; name: string; level: string; technology: unknown }>>('search topics', topics, []).map((t) => {
        const tech = one(t.technology as Named | null);
        return { kind: 'topic', id: t.id, title: t.name, subtitle: tech?.name ?? '', slug: tech?.slug ?? '' };
      }),
      ...must<Array<{ id: string; title: string; topic: unknown }>>('search lessons', lessons, []).map((l) => {
        const topic = one(l.topic as Named | null);
        const tech = one(topic?.technology as Named | null);
        return { kind: 'lesson', id: l.id, title: l.title, subtitle: [tech?.name, topic?.name].filter(Boolean).join(' · '), slug: '' };
      }),
    ];
  }

  /** Published, written lessons of a topic in order, with the learner's progress on each. */
  private async topicLessons(user: AuthUser, db: SupabaseClient, topicId: string) {
    const rows = must<LessonListRow[]>('lessons', await db.from('lessons').select('id, title, sort_order, duration_min').eq('topic_id', topicId).eq('status', 'published').eq('content_state', 'filled').order('sort_order'), []);
    const progress = new Map<string, ProgressStatus>();
    if (rows.length) {
      const done = must<Array<{ lesson_id: string; status: ProgressStatus }>>('lesson progress', await db.from('lesson_progress').select('lesson_id, status').eq('user_id', user.id).in('lesson_id', rows.map((r) => r.id)), []);
      for (const p of done) progress.set(p.lesson_id, p.status);
    }
    return toLessonSummaries(rows, progress);
  }

  private async quizOf(db: SupabaseClient, topicId: string) {
    return must<QuizRow | null>('quiz', await db.from('quizzes').select('id, pass_mark, questions_shown, time_limit_sec').eq('topic_id', topicId).maybeSingle(), null);
  }

  async topic(user: AuthUser, id: string) {
    const db = this.db(user);
    const topic = must<{ id: string; name: string; description: string | null } | null>('topic', await db.from('topics').select('id, name, description').eq('id', id).maybeSingle(), null);
    if (!topic) throw new NotFoundException('This topic is not available.');
    const [lessons, quizRow, progress] = await Promise.all([
      this.topicLessons(user, db, id),
      this.quizOf(db, id),
      db.from('topic_progress').select('quiz_passed').eq('user_id', user.id).eq('topic_id', id).maybeSingle(),
    ]);
    const quizPassed = Boolean(must<{ quiz_passed: boolean } | null>('topic progress', progress, null)?.quiz_passed);
    return {
      id: topic.id,
      name: topic.name,
      description: topic.description ?? '',
      lessons,
      quiz: toQuizSummary(quizRow, id, lessons),
      quizPassed,
      done: isTopicDone({ lesson_count: lessons.length, lessons_done: lessons.filter((l) => l.status === 'completed').length, quiz_id: quizRow?.id ?? null, quiz_passed: quizPassed }),
    };
  }

  /** A lesson with its blocks, plus its neighbours and the topic quiz for the "next" button. */
  async lesson(user: AuthUser, id: string) {
    const db = this.db(user);
    const row = must<Record<string, unknown> | null>('lesson', await db.from('lessons').select('id, topic_id, title, duration_min, difficulty, tutor_enabled, content_state, topic:topics(name, technology:technologies(name))').eq('id', id).maybeSingle(), null);
    // An empty lesson is a planned stub with no content: never show it as a real lesson.
    if (!row || row.content_state !== 'filled') throw new NotFoundException('This lesson is not available.');

    const topicId = String(row.topic_id);
    const [blocks, faqs, siblings, quizRow] = await Promise.all([
      db.from('lesson_blocks').select('id, type, data, sort_order').eq('lesson_id', id).order('sort_order'),
      db.from('lesson_faqs').select('id, question, answer').eq('lesson_id', id).order('sort_order'),
      this.topicLessons(user, db, topicId),
      this.quizOf(db, topicId),
    ]);
    const topic = one(row.topic as { name: string; technology: unknown } | null);
    const lessonBlocks = toBlocks(must<BlockRow[]>('lesson blocks', blocks, []));
    const self = siblings.find((l) => l.id === id);
    const duration = Number(row.duration_min ?? 15);
    return {
      lesson: {
        id,
        title: String(row.title),
        order: self?.order ?? 1,
        durationMin: duration,
        status: self?.status ?? 'not_started',
        topicId,
        topicName: topic?.name ?? '',
        technologyName: one(topic?.technology as { name: string } | null)?.name ?? '',
        difficulty: row.difficulty,
        tutorEnabled: Boolean(row.tutor_enabled),
        ...lessonMinutes(lessonBlocks, duration),
        blocks: lessonBlocks,
        faqs: must<Array<{ id: string; question: string; answer: string }>>('lesson FAQs', faqs, []),
      },
      siblings,
      quiz: toQuizSummary(quizRow, topicId, siblings),
    };
  }

  /** complete_lesson also counts the day's activity and streak, and opens the topic quiz. */
  async complete(user: AuthUser, id: string, timeSpentSec: number) {
    const { error } = await this.db(user).rpc('complete_lesson', { p_lesson_id: id, p_time_spent_sec: Math.min(timeSpentSec, 2 * 60 * 60) });
    if (error) throw new ServiceUnavailableException('Could not save your progress. Check your connection and try again.');
  }
}
