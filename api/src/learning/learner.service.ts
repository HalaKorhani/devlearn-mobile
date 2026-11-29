import { Injectable } from '@nestjs/common';
import { SupabaseClient } from '@supabase/supabase-js';
import { AuthUser } from '../auth/auth.types';
import { must, one } from '../common/db';
import { SupabaseService } from '../supabase/supabase.service';
import {
  ActivityRow, activeDaysOf, ArticleRow, ConceptRow, EnrollmentRow, interviewReadiness, latestRatings, percentOf, StreakRow,
  toArticles, todayIn, toDailyConcept, toEnrollment, topicSkillsPct, toReadiness, toStreak, TrackStep, trackSteps, TrackTopicRow, weekDates,
} from '../web/learnerMap';
import { Enrollment } from '../web/types';

export interface Track {
  enrollment: Enrollment;
  steps: TrackStep[];
}

/**
 * The learner's own numbers. The queries follow the website's src/services/supabase.ts; the rules are the website's own
 * code (src/web). Every query filters on the caller, and row level security checks it again.
 */
@Injectable()
export class LearnerService {
  constructor(private readonly supabase: SupabaseService) {}

  private db(user: AuthUser): SupabaseClient {
    return this.supabase.asUser(user.accessToken);
  }

  async profile(user: AuthUser): Promise<{ firstName: string; timezone: string }> {
    const row = must<{ first_name: string | null; timezone: string | null } | null>(
      'profile',
      await this.db(user).from('profiles').select('first_name, timezone').eq('id', user.id).maybeSingle(),
      null,
    );
    return { firstName: row?.first_name?.trim() ?? '', timezone: row?.timezone || 'Asia/Beirut' };
  }

  async streak(user: AuthUser, timezone: string) {
    const db = this.db(user);
    const today = todayIn(timezone);
    const week = weekDates(today);
    const [activity, streak] = await Promise.all([
      db.from('daily_activity').select('day, minutes, lessons_completed, sessions').eq('user_id', user.id).gte('day', week[0]).lte('day', week[6]),
      db.from('streaks').select('current_days, longest_days, last_activity_date').eq('user_id', user.id).maybeSingle(),
    ]);
    return toStreak(must<StreakRow | null>('streak', streak, null), activeDaysOf(must<ActivityRow[]>('activity', activity, [])), today);
  }

  /** The learner's tracks, each with its steps in learning order. Tracks that have lessons come first. */
  async tracks(user: AuthUser): Promise<Track[]> {
    const db = this.db(user);
    const rows = must<Array<Record<string, unknown>>>(
      'tracks',
      await db
        .from('enrollments')
        .select('progress_pct, level, technology:technologies(id, name, slug, estimated_weeks, domain:domains(name, icon)), current_lesson:lessons(id, title, topic:topics(name))')
        .eq('user_id', user.id)
        .neq('status', 'paused')
        .order('enrolled_at'),
      [],
    );

    const normalised = rows.map((r) => {
      const tech = one<Record<string, unknown>>(r.technology as Record<string, unknown> | null);
      return {
        level: typeof r.level === 'string' ? r.level : null,
        progress_pct: Number(r.progress_pct ?? 0),
        technology: tech
          ? {
              id: String(tech.id),
              name: String(tech.name),
              slug: String(tech.slug),
              estimated_weeks: (tech.estimated_weeks as number | null) ?? null,
              domain: one<{ name: string; icon: string | null }>(tech.domain as { name: string; icon: string | null } | null),
            }
          : null,
      };
    });
    const techIds = normalised.flatMap((e) => (e.technology ? [e.technology.id] : []));
    if (techIds.length === 0) return [];

    const [topics, done, attempts, passed] = await Promise.all([
      db.from('topics').select('id, technology_id, level, sort_order, name, lessons(id, title, sort_order, duration_min), quizzes(id)').in('technology_id', techIds),
      db.from('lesson_progress').select('lesson_id').eq('user_id', user.id).eq('status', 'completed'),
      db.from('quiz_attempts').select('score_pct, quiz:quizzes(topic:topics(technology_id))').eq('user_id', user.id).not('submitted_at', 'is', null).not('score_pct', 'is', null),
      db.from('topic_progress').select('topic_id').eq('user_id', user.id).eq('quiz_passed', true),
    ]);
    const doneIds = new Set(must<Array<{ lesson_id: string }>>('finished lessons', done, []).map((d) => d.lesson_id));
    const passedTopics = new Set(must<Array<{ topic_id: string }>>('passed quizzes', passed, []).map((p) => p.topic_id));
    const topicRows = must<TrackTopicRow[]>('topics', topics, []);
    const scores = new Map<string, number[]>();
    for (const a of must<Array<{ score_pct: number; quiz: unknown }>>('quiz scores', attempts, [])) {
      const quiz = one(a.quiz as { topic: unknown } | null);
      const techId = one(quiz?.topic as { technology_id: string } | null)?.technology_id;
      if (techId) scores.set(techId, [...(scores.get(techId) ?? []), a.score_pct]);
    }

    return normalised
      .flatMap(({ level, ...e }): Track[] => {
        if (!e.technology) return [];
        const steps = trackSteps(topicRows, e.technology.id, level, doneIds, passedTopics);
        const lessons = steps.filter((s) => s.kind === 'lesson');
        const next = steps.find((s) => !s.done) ?? null;
        const row: EnrollmentRow = { ...e, current_lesson: next ? { id: next.id, title: next.title, topic: { name: next.topic } } : null };
        const item = toEnrollment(row, {
          lessonCount: lessons.length,
          lessonsDone: lessons.filter((l) => l.done).length,
          quizScores: scores.get(e.technology.id) ?? [],
        });
        return item ? [{ enrollment: { ...item, nextKind: next?.kind ?? 'lesson' }, steps }] : [];
      })
      .sort((a, b) => Number(b.enrollment.lessonCount > 0) - Number(a.enrollment.lessonCount > 0));
  }

  async readiness(user: AuthUser, tracks: Track[]) {
    const db = this.db(user);
    const slugs = tracks.map((t) => t.enrollment.technologyId);
    const [cvs, plans, techs, earned] = await Promise.all([
      db.from('cvs').select('ats_score').eq('user_id', user.id).not('ats_score', 'is', null).order('ats_score', { ascending: false }).limit(1),
      db.from('interview_plans').select('id, interview_at, requirements').eq('user_id', user.id).gt('interview_at', new Date(Date.now() - 3 * 86_400_000).toISOString()).order('interview_at').limit(10),
      slugs.length ? db.from('technologies').select('id').in('slug', slugs) : Promise.resolve({ data: [], error: null }),
      db.from('user_skills').select('skill_id').eq('user_id', user.id),
    ]);
    const cv = must<Array<{ ats_score: number }>>('best CV score', cvs, [])[0]?.ats_score ?? 0;

    type PlanRow = { id: string; interview_at: string; requirements: unknown };
    const planRows = must<PlanRow[]>('interview plans', plans, []);
    const now = new Date().toISOString();
    const plan = planRows.find((p) => p.interview_at > now) ?? planRows[planRows.length - 1];
    let interview: number | null = null;
    if (plan) {
      const [sessions, answers] = await Promise.all([
        db.from('interview_plan_sessions').select('status').eq('plan_id', plan.id),
        db.from('interview_plan_answers').select('question_id, self_rating, ai_score, created_at, question:interview_plan_questions!inner(plan_id, requirement_key)').eq('question.plan_id', plan.id),
      ]);
      const statuses = must<Array<{ status: string }>>('interview sessions', sessions, []);
      const rated = must<Array<{ question_id: string; self_rating: string | null; ai_score: number | null; created_at: string; question: unknown }>>('interview answers', answers, [])
        .map((a) => ({ ...a, requirement_key: one(a.question as { requirement_key: string | null } | null)?.requirement_key ?? null }));
      const requirements = Array.isArray(plan.requirements) ? plan.requirements.length : 0;
      interview = interviewReadiness(statuses.filter((s) => s.status === 'done').length, statuses.length, latestRatings(rated), requirements);
    }

    // Skills: how many skills of the learner's tracks they earned; tracks without skills count topic quizzes passed.
    const techIds = must<Array<{ id: string }>>('track ids', techs, []).map((t) => t.id);
    let skills = 0;
    if (techIds.length) {
      const inTracks = must<Array<{ id: string }>>('track skills', await db.from('skills').select('id, topic:topics!inner(technology_id)').in('topic.technology_id', techIds), []);
      const mine = new Set(must<Array<{ skill_id: string }>>('earned skills', earned, []).map((e) => e.skill_id));
      skills = inTracks.length > 0
        ? percentOf(inTracks.filter((s) => mine.has(s.id)).length, inTracks.length)
        : topicSkillsPct(tracks.map((t) => t.steps));
    }
    return toReadiness({ skills, cv, interview });
  }

  async dailyTip(user: AuthUser) {
    return toDailyConcept(must<ConceptRow | null>('daily tip', await this.db(user).rpc('my_daily_tip'), null));
  }

  async articles(user: AuthUser) {
    const rows = must<Array<Record<string, unknown>>>(
      'articles',
      await this.db(user).from('articles').select('id, title, read_time_min, category:article_categories(name)').eq('status', 'published').order('published_at', { ascending: false }).limit(3),
      [],
    );
    return toArticles(rows.map((r): ArticleRow => ({
      id: String(r.id),
      title: String(r.title),
      read_time_min: (r.read_time_min as number | null) ?? null,
      category: one(r.category as { name: string } | null),
    })));
  }

  async nextInterview(user: AuthUser) {
    const rows = must<Array<{ id: string; job_title: string | null; company: string | null; interview_at: string }>>(
      'next interview',
      await this.db(user).from('interview_plans').select('id, job_title, company, interview_at').eq('user_id', user.id).gt('interview_at', new Date().toISOString()).order('interview_at').limit(1),
      [],
    );
    const p = rows[0];
    return p ? { id: p.id, jobTitle: p.job_title ?? '', company: p.company ?? '', interviewAt: p.interview_at } : null;
  }
}
