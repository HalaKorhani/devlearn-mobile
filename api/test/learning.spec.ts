import { NestExpressApplication } from '@nestjs/platform-express';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { readEnv } from '../src/config/env';
import { configureApp } from '../src/setup';
import { SupabaseService } from '../src/supabase/supabase.service';
import { ENV } from '../src/supabase/tokens';

type Row = Record<string, any>;

const T1 = '11111111-1111-4111-8111-111111111111';
const L1 = '22222222-2222-4222-8222-222222222221';
const L2 = '22222222-2222-4222-8222-222222222222';
const STUB = '22222222-2222-4222-8222-222222222229';
const TECH = '33333333-3333-4333-8333-333333333333';
const QUIZ = '44444444-4444-4444-8444-444444444444';

/** In-memory tables with the few filters the API uses. Embedded relations are written into the rows. */
class FakeDb {
  failing: string | null = null;
  rpcError: string | null = null;
  rpcCalls: Array<[string, Row]> = [];
  ilikes: string[] = [];
  writes: Array<[string, string]> = [];
  tables: Record<string, Row[]> = {
    profiles: [{ id: 'u1', role: 'learner', first_name: 'Sam', timezone: 'Asia/Beirut' }],
    enrollments: [{
      user_id: 'u1', technology_id: TECH, status: 'active', level: 'junior', progress_pct: 0,
      technology: { id: TECH, name: 'Kotlin', slug: 'kotlin', estimated_weeks: 10, domain: { name: 'Mobile', icon: 'phone' } },
    }],
    topics: [{
      id: T1, technology_id: TECH, level: 'junior', sort_order: 1, name: 'Basics', description: 'Start here', status: 'published',
      lessons: [{ id: L1, title: 'Variables', sort_order: 1, duration_min: 10, status: 'published' }, { id: L2, title: 'Functions', sort_order: 2, duration_min: 12, status: 'published' }],
      quizzes: { id: QUIZ },
    }],
    lessons: [
      { id: L1, topic_id: T1, title: 'Variables', sort_order: 1, duration_min: 10, status: 'published', content_state: 'filled', difficulty: 'beginner', tutor_enabled: true, topic: { name: 'Basics', technology: { name: 'Kotlin' } } },
      { id: L2, topic_id: T1, title: 'Functions', sort_order: 2, duration_min: 12, status: 'published', content_state: 'filled', difficulty: 'beginner' },
      { id: STUB, topic_id: T1, title: 'Planned', sort_order: 3, duration_min: 5, status: 'published', content_state: 'empty' },
    ],
    lesson_blocks: [
      { id: 'b2', lesson_id: L1, type: 'exercise', data: { title: 'Try it' }, sort_order: 1 },
      { id: 'b1', lesson_id: L1, type: 'text', data: { text: 'Hello' }, sort_order: 2 },
    ],
    lesson_progress: [{ user_id: 'u1', lesson_id: L1, status: 'completed' }, { user_id: 'other', lesson_id: L2, status: 'completed' }],
    quizzes: [{ id: QUIZ, topic_id: T1, pass_mark: 70, questions_shown: 10, time_limit_sec: 600 }],
  };

  rpcResults: Record<string, unknown> = {
    get_track_outline: [
      { topic_id: T1, topic_name: 'Basics', topic_slug: 'basics', sort_order: 1, difficulty: 'beginner', lesson_count: 2, lessons_done: 1, quiz_id: QUIZ, quiz_passed: false, level: 'junior' },
      { topic_id: 'x', topic_name: 'Later', topic_slug: 'later', sort_order: 2, difficulty: 'beginner', lesson_count: 3, lessons_done: 0, quiz_id: null, quiz_passed: false, level: 'junior' },
    ],
  };

  from(name: string) {
    let rows = [...(this.tables[name] ?? [])];
    const result = () => (this.failing === name ? { data: null, error: { message: 'boom' } } : { data: rows, error: null });
    const where = (column: string, test: (v: unknown) => boolean) => {
      if (!column.includes('.')) rows = rows.filter((r) => r[column] === undefined || test(r[column]));
      return query;
    };
    const query: any = {
      select: () => query,
      eq: (c: string, v: unknown) => where(c, (x) => x === v),
      neq: (c: string, v: unknown) => where(c, (x) => x !== v),
      in: (c: string, v: unknown[]) => where(c, (x) => v.includes(x)),
      gt: (c: string, v: string) => where(c, (x) => String(x) > v),
      gte: (c: string, v: string) => where(c, (x) => String(x) >= v),
      lte: (c: string, v: string) => where(c, (x) => String(x) <= v),
      not: () => query,
      ilike: (_c: string, v: string) => (this.ilikes.push(v), query),
      order: () => query,
      limit: (n: number) => ((rows = rows.slice(0, n)), query),
      upsert: async () => (this.writes.push(['upsert', name]), { error: null }),
      delete: () => (this.writes.push(['delete', name]), query),
      maybeSingle: async () => ({ ...result(), data: result().data?.[0] ?? null }),
      then: (resolve: (v: unknown) => unknown) => resolve(result()),
    };
    return query;
  }

  async rpc(fn: string, args: Row = {}) {
    this.rpcCalls.push([fn, args]);
    if (this.rpcError) return { data: null, error: { message: this.rpcError } };
    return { data: this.rpcResults[fn] ?? null, error: null };
  }
}

describe('learning endpoints', () => {
  let app: NestExpressApplication;
  let db: FakeDb;
  const env = readEnv({ SUPABASE_URL: 'http://localhost:1', SUPABASE_ANON_KEY: 'test-anon-key' });

  beforeEach(async () => {
    db = new FakeDb();
    const supabase = {
      anon: () => ({ auth: { getUser: async () => ({ data: { user: { id: 'u1', email: 'a@b.co' } }, error: null }) } }),
      asUser: () => db,
    };
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] })
      .overrideProvider(ENV).useValue(env)
      .overrideProvider(SupabaseService).useValue(supabase)
      .compile();
    app = moduleRef.createNestApplication<NestExpressApplication>({ logger: false });
    configureApp(app, env);
    await app.init();
  });

  afterEach(() => app.close());

  const get = (path: string) => request(app.getHttpServer()).get(`/api/v1${path}`).set('Authorization', 'Bearer good');
  const post = (path: string, body: object) => request(app.getHttpServer()).post(`/api/v1${path}`).set('Authorization', 'Bearer good').send(body);

  it('builds Home with the website rules', async () => {
    const { body } = await get('/home').expect(200);
    expect(body.data.message).toBe('1 of 2 lessons done in Kotlin. Keep going.');
    expect(body.data.tracks[0]).toMatchObject({ technologyId: 'kotlin', progressPct: 50, nextLessonId: L2, nextKind: 'lesson' });
    expect(body.data.upNext.map((u: Row) => u.kind)).toEqual(['lesson', 'quiz']);
    expect(body.data.streak.weekDone).toHaveLength(7);
    expect(body.data.readiness.overall).toEqual(expect.any(Number));
  });

  it('greets a learner with no track without failing', async () => {
    db.tables.enrollments = [];
    const { body } = await get('/home').expect(200);
    expect(body.data).toMatchObject({ tracks: [], upNext: [], message: null });
  });

  it('reports a failed read instead of showing empty numbers', async () => {
    db.failing = 'enrollments';
    await get('/home').expect(503);
  });

  it('locks the topics after the current one', async () => {
    db.tables.technologies = [{ id: TECH, slug: 'kotlin', name: 'Kotlin', status: 'published', domain_id: 'd' }];
    const { body } = await get('/technologies/kotlin').expect(200);
    expect(body.data.technology.topics.map((t: Row) => t.status)).toEqual(['current', 'locked']);
    expect(body.data.enrolledLevel).toBe('junior');
    expect(body.data.levels.map((l: Row) => l.level)).toEqual(['junior', 'mid', 'senior']);
  });

  it('serves a lesson with the exercise last, its neighbours and the closed quiz', async () => {
    const { body } = await get(`/lessons/${L1}`).expect(200);
    expect(body.data.lesson.blocks.map((b: Row) => b.type)).toEqual(['text', 'exercise']);
    expect(body.data.lesson.status).toBe('completed');
    expect(body.data.siblings.map((s: Row) => s.status)).toEqual(['completed', 'not_started']); // not the other learner's
    expect(body.data.quiz).toMatchObject({ id: QUIZ, unlocked: false, estimatedMin: 10 });
  });

  it('hides empty lessons and refuses ids that are not ids', async () => {
    await get(`/lessons/${STUB}`).expect(404);
    await get('/lessons/abc').expect(400);
  });

  it('completes a lesson, counting at most two hours', async () => {
    await post(`/lessons/${L2}/complete`, { timeSpentSec: 999999 }).expect(200);
    expect(db.rpcCalls).toContainEqual(['complete_lesson', { p_lesson_id: L2, p_time_spent_sec: 7200 }]);
    await post(`/lessons/${L2}/complete`, { timeSpentSec: -1 }).expect(400);
  });

  it('explains why enrolling failed', async () => {
    db.rpcError = 'track_not_available';
    const { body } = await post('/enrollments', { technologyId: TECH, level: 'mid' }).expect(400);
    expect(body.message).toMatch(/no lessons yet/);
    await post('/enrollments', { technologyId: TECH, level: 'student' }).expect(400);
  });

  it('validates onboarding and saves it through the database function', async () => {
    const ok = { level: 'student', sessionsPerDay: 2, goals: ['first_job'], technologyIds: [TECH] };
    await post('/onboarding', { ...ok, goals: ['world_domination'] }).expect(400);
    await post('/onboarding', { ...ok, technologyIds: [] }).expect(400);
    await post('/onboarding', { ...ok, sessionsPerDay: 9 }).expect(400);
    await post('/onboarding', ok).expect(200);
    expect(db.rpcCalls).toEqual([['complete_onboarding', { p_level: 'student', p_sessions_per_day: 2, p_goals: ['first_job'], p_technology_ids: [TECH] }]]);
  });

  it('treats search wildcards as ordinary letters', async () => {
    await get('/search?q=50%25_x').expect(200);
    expect(db.ilikes[0]).toBe('%50\\%\\_x%');
    await get('/search?q=a').expect(400);
  });

  it('records app visits and saves tips', async () => {
    await post('/visits', {}).expect(200);
    expect(db.rpcCalls).toContainEqual(['record_visit', { p_source: 'app' }]);
    await request(app.getHttpServer()).put(`/api/v1/tips/${TECH}/save`).set('Authorization', 'Bearer good').expect(200);
    expect(db.writes).toEqual([['upsert', 'concept_saves']]);
  });
});
