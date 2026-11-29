import { NestExpressApplication } from '@nestjs/platform-express';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { readEnv } from '../src/config/env';
import { configureApp } from '../src/setup';
import { SupabaseService } from '../src/supabase/supabase.service';
import { ENV } from '../src/supabase/tokens';

const QUIZ = '44444444-4444-4444-8444-444444444444';
const ATTEMPT = '55555555-5555-4555-8555-555555555555';
const LESSON = '22222222-2222-4222-8222-222222222221';
const OPTION = '66666666-6666-4666-8666-666666666666';

describe('quizzes and tutor', () => {
  let app: NestExpressApplication;
  let completed: string[];
  let rpcError: string | null;
  let rpcCalls: string[];
  let invoked: unknown;
  let tutorFailure: { status: number; message: string } | null;
  let updated: unknown[];
  const env = readEnv({ SUPABASE_URL: 'http://localhost:1', SUPABASE_ANON_KEY: 'test-anon-key' });

  const message = (id: string, role: string) => ({ id, role, content: `${role} text`, helpful: null, created_at: '2026-01-01T00:00:00Z' });

  const db = () => {
    const from = (name: string) => {
      let rows: unknown[] =
        name === 'profiles' ? [{ role: 'learner' }]
        : name === 'quizzes' ? [{ id: QUIZ, topic_id: 't', pass_mark: 70, questions_shown: 2, time_limit_sec: 600, topic: { name: 'Basics', technology: { slug: 'kotlin' } } }]
        : name === 'lessons' ? [{ id: LESSON }]
        : name === 'lesson_progress' ? completed.map((lesson_id) => ({ lesson_id }))
        : name === 'quiz_attempts' ? [{ score_pct: 50 }, { score_pct: 90 }]
        : [];
      const query: any = {
        select: () => query, eq: () => query, in: () => query, not: () => query, order: () => query, limit: () => query,
        update: (values: unknown) => (updated.push(values), (rows = [{ id: 'm' }]), query),
        maybeSingle: async () => ({ data: rows[0] ?? null, error: null }),
        then: (resolve: (v: unknown) => unknown) => resolve({ data: rows, error: null }),
      };
      return query;
    };
    return {
      from,
      rpc: async (fn: string) => {
        rpcCalls.push(fn);
        if (rpcError) return { data: null, error: { message: rpcError } };
        const results: Record<string, unknown> = {
          start_quiz_attempt: {
            attempt_id: ATTEMPT, started_at: new Date(Date.now() - 100_000).toISOString(), time_limit_sec: 600, pass_mark: 70,
            questions: [{ id: 'q1', prompt: 'Pick one', options: [{ id: 'a', text: 'A' }, { id: 'b', text: 'B' }] }],
          },
          answer_quiz_question: { option_id: OPTION, correct_option_id: OPTION, is_correct: true, explanation: '' },
          finish_quiz_attempt: { score_pct: 80, passed: true, correct: 4, total: 5 },
          quiz_attempt_review: null,
          tutor_status: { plan: 'free', period: 'once', remaining: 1, can_ask: true },
        };
        return { data: results[fn] ?? null, error: null };
      },
      functions: {
        invoke: async (name: string, options: unknown) => {
          invoked = [name, options];
          if (tutorFailure) {
            const context = { status: tutorFailure.status, json: async () => ({ message: tutorFailure!.message }) };
            return { data: null, error: { context } };
          }
          return { data: { question: message('m1', 'user'), answer: message('m2', 'assistant'), status: { remaining: 0, can_ask: false } }, error: null };
        },
      },
    };
  };

  beforeEach(async () => {
    completed = [LESSON];
    rpcError = null;
    rpcCalls = [];
    invoked = null;
    tutorFailure = null;
    updated = [];
    const supabase = { anon: () => ({ auth: { getUser: async () => ({ data: { user: { id: 'u1' } }, error: null }) } }), asUser: db };
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] })
      .overrideProvider(ENV).useValue(env)
      .overrideProvider(SupabaseService).useValue(supabase)
      .compile();
    app = moduleRef.createNestApplication<NestExpressApplication>({ logger: false });
    configureApp(app, env);
    await app.init();
  });

  afterEach(() => app.close());

  const send = (method: 'get' | 'post' | 'put', path: string, body?: object) => {
    const r = request(app.getHttpServer())[method](`/api/v1${path}`).set('Authorization', 'Bearer good');
    return body ? r.send(body) : r;
  };

  it('describes the quiz with my best score', async () => {
    const { body } = await send('get', `/quizzes/${QUIZ}`).expect(200);
    expect(body.data).toMatchObject({ title: 'Topic quiz · Basics', trackSlug: 'kotlin', unlocked: true, bestScore: 90 });
  });

  it('does not start a quiz whose lessons are unfinished', async () => {
    completed = [];
    await send('post', `/quizzes/${QUIZ}/attempts`).expect(403);
    expect(rpcCalls).not.toContain('start_quiz_attempt');
  });

  it('starts an attempt with the time left worked out on the server', async () => {
    const { body } = await send('post', `/quizzes/${QUIZ}/attempts`).expect(200);
    expect(body.data.id).toBe(ATTEMPT);
    expect(body.data.secondsLeft).toBeGreaterThan(495);
    expect(body.data.secondsLeft).toBeLessThanOrEqual(500);
    expect(body.data.questions[0].answer).toBeUndefined(); // nothing is revealed before an answer
  });

  it('checks answers and finishes, with readable database refusals', async () => {
    const answer = await send('post', `/attempts/${ATTEMPT}/answers`, { questionId: LESSON, optionId: OPTION }).expect(200);
    expect(answer.body.data).toMatchObject({ isCorrect: true, explanation: 'Read the lesson this question comes from to see why.' });
    await send('post', `/attempts/${ATTEMPT}/answers`, { questionId: 'x', optionId: OPTION }).expect(400);
    expect((await send('post', `/attempts/${ATTEMPT}/finish`).expect(200)).body.data.scorePct).toBe(80);
    rpcError = 'Time is up';
    const late = await send('post', `/attempts/${ATTEMPT}/finish`).expect(400);
    expect(late.body.message).toBe('Time is up for this attempt.');
  });

  it('says when there is no finished attempt to review', async () => {
    await send('get', `/quizzes/${QUIZ}/review`).expect(404);
  });

  it('asks the tutor through the Edge Function as the learner', async () => {
    const thread = await send('get', `/lessons/${LESSON}/tutor`).expect(200);
    expect(thread.body.data).toMatchObject({ status: { remaining: 1 }, messages: [] });
    const { body } = await send('post', `/lessons/${LESSON}/tutor`, { question: '  Why?  ' }).expect(200);
    expect(body.data.answer.role).toBe('assistant');
    expect(invoked).toEqual(['tutor-ask', { body: { lesson_id: LESSON, question: 'Why?' }, headers: { Authorization: 'Bearer good' } }]);
    await send('post', `/lessons/${LESSON}/tutor`, { question: '   ' }).expect(400);
  });

  it('passes on why the tutor refused', async () => {
    tutorFailure = { status: 429, message: 'You have no tutor questions left.' };
    const res = await send('post', `/lessons/${LESSON}/tutor`, { question: 'Why?' }).expect(429);
    expect(res.body.message).toBe('You have no tutor questions left.');
  });

  it('rates an answer, including removing the rating', async () => {
    await send('put', `/tutor/messages/${LESSON}/rating`, { helpful: null }).expect(200);
    await send('put', `/tutor/messages/${LESSON}/rating`, { helpful: 'yes' }).expect(400);
    expect(updated).toEqual([{ helpful: null }]);
  });
});
