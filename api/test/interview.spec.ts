import { NestExpressApplication } from '@nestjs/platform-express';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { readEnv } from '../src/config/env';
import { configureApp } from '../src/setup';
import { SupabaseService } from '../src/supabase/supabase.service';
import { ENV } from '../src/supabase/tokens';

type Row = Record<string, any>;
const PLAN = '99999999-9999-4999-8999-999999999999';
const OTHER = '88888888-8888-4888-8888-888888888888';
const SESSION = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const Q1 = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const day = 86_400_000;

describe('interview prep', () => {
  let app: NestExpressApplication;
  let rpcCalls: Array<[string, Row]>;
  let invoked: Row[];
  let refusal: { status: number; message: string; error?: string } | null;
  let transcript: string;
  let tables: Record<string, Row[]>;
  const env = readEnv({ SUPABASE_URL: 'http://localhost:1', SUPABASE_ANON_KEY: 'test-anon-key' });
  const soon = new Date(Date.now() + 10 * day);
  const isoDate = soon.toISOString().slice(0, 10);
  const hours = { mon: [{ from: '18:00', to: '20:00' }], tue: [{ from: '18:00', to: '20:00' }], wed: [{ from: '18:00', to: '20:00' }], thu: [{ from: '18:00', to: '20:00' }], fri: [{ from: '18:00', to: '20:00' }], sat: [{ from: '10:00', to: '12:00' }], sun: [{ from: '10:00', to: '12:00' }], nope: [{ from: '1', to: '2' }] };

  const db = () => ({
    from: (name: string) => {
      let rows = tables[name] ?? [];
      const query: any = {
        select: () => query, order: () => query, limit: () => query,
        eq: (c: string, v: unknown) => ((rows = rows.filter((r) => r[c] === undefined || r[c] === v)), query),
        in: (c: string, v: unknown[]) => ((rows = rows.filter((r) => c.includes('.') || r[c] === undefined || v.includes(r[c]))), query),
        maybeSingle: async () => ({ data: rows[0] ?? null, error: null }),
        then: (resolve: (v: unknown) => unknown) => resolve({ data: rows, error: null }),
      };
      return query;
    },
    rpc: async (fn: string, args: Row) => {
      rpcCalls.push([fn, args]);
      if (fn === 'interview_plan_allowance') return { data: { allowed: false, limit: 1 }, error: null };
      if (fn === 'interview_voice_access') return { data: { allowed: true, interview: false, left_sec: 280 }, error: null };
      if (fn === 'finish_interview_session' && args.p_session_id === OTHER) return { data: null, error: { message: 'not_found' } };
      return { data: { id: 'answer-1' }, error: null };
    },
    functions: {
      invoke: async (name: string, options: { body: Row }) => {
        invoked.push(options.body);
        if (refusal) return { data: null, error: { context: { status: refusal.status, json: async () => ({ error: refusal!.error, message: refusal!.message }) } } };
        if (name === 'interview-transcribe') return { data: { text: transcript, seconds: 12, left_sec: 600 }, error: null };
        if (name === 'interview-speak') return { data: { url: 'https://audio.test/a.mp3' }, error: null };
        if (options.body.action === 'score') return { data: { score: 82, feedback: { verdict: 'Good', strengths: ['clear'], missing: [], tip: 'Add an example' } }, error: null };
        return { data: { plan_id: PLAN }, error: null };
      },
    },
  });

  beforeEach(async () => {
    rpcCalls = [];
    invoked = [];
    refusal = null;
    tables = {
      profiles: [{ id: 'u1', role: 'learner' }],
      interview_plans: [{ id: PLAN, user_id: 'u1', job_title: 'Flutter developer', company: 'Acme', interview_at: soon.toISOString(), timezone: 'Asia/Beirut', interview_types: ['technical'], availability: hours, link_lessons: true, style: 'balanced', status: 'active', requirements: [{ key: 'dart', name: 'Dart', priority: 'must' }] }],
      interview_plan_sessions: [{ id: SESSION, plan_id: PLAN, seq: 1, starts_at: new Date(Date.now() + 2 * day).toISOString(), minutes: 60, kind: 'learn', focus: ['dart'], lesson_ids: [], question_count: 1, questions_ready: true, status: 'upcoming', key_points: [{ requirement_key: 'dart', points: ['Null safety'] }] }],
      interview_plan_questions: [
        { id: Q1, plan_id: PLAN, session_id: SESSION, seq: 1, kind: 'concept', prompt: 'What is a Future?', requirement_key: 'dart', outline: ['async'] },
      ],
      interview_plan_answers: [{ id: 'a1', question_id: Q1, transcript: 'A value later', ai_score: 75, created_at: '2026-01-01' }],
    };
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

  const send = (method: 'get' | 'post' | 'put' | 'delete', path: string, body?: object) => {
    const r = request(app.getHttpServer())[method](`/api/v1/interview${path}`).set('Authorization', 'Bearer good');
    return body ? r.send(body) : r;
  };
  const when = { date: isoDate, time: '10:00', timezone: 'Asia/Beirut', availability: hours };
  const newPlan = { ...when, jobPost: 'x'.repeat(250), jobTitle: 'Dev', company: '', interviewTypes: ['technical'], linkLessons: true };

  it('lists interviews with the website’s labels and the free plan limit', async () => {
    const { body } = await send('get', '/plans').expect(200);
    expect(body.data.canCreate).toBe(false);
    expect(body.data.plans[0]).toMatchObject({ typesLabel: 'Technical interview', past: false, sessionsTotal: 1, nextSession: { focus: ['Dart'] } });
    expect(body.data.plans[0].countdown.days).toBe(9);
  });

  it('returns a plan with session states and practised topics', async () => {
    const { body } = await send('get', `/plans/${PLAN}`).expect(200);
    expect(body.data.sessions[0]).toMatchObject({ state: 'upcoming', kindText: 'Learn and practise' });
    expect(body.data.requirements[0]).toMatchObject({ name: 'Dart', practised: true });
    expect(body.data.edit).toMatchObject({ timezone: 'Asia/Beirut', linkLessons: true });
  });

  it("does not show someone else's plan or session", async () => {
    await send('get', `/plans/${OTHER}`).expect(404);
    tables.interview_plans = [];
    await send('get', `/sessions/${SESSION}`).expect(404);
    await send('post', `/sessions/${SESSION}/prepare`).expect(404);
    expect(invoked).toEqual([]);
  });

  it('previews the sessions with the same rules as the server', async () => {
    const { body } = await send('post', '/preview', when).expect(200);
    expect(body.data.sessions).toBeGreaterThan(3);
    expect(body.data.time).toMatch(/h/);
    await send('post', '/preview', { ...when, date: '2020-01-01' }).expect(400);
  });

  it('creates a plan from a job post, sending only usable hours', async () => {
    await send('post', '/plans', { ...newPlan, jobPost: 'short' }).expect(400);
    await send('post', '/plans', { ...newPlan, availability: { mon: [{ from: '18:00', to: '18:00' }] } }).expect(400);
    expect(invoked).toEqual([]);
    const res = await send('post', '/plans', newPlan).expect(201);
    expect(res.body.data).toEqual({ planId: PLAN });
    expect(invoked[0]).toMatchObject({ action: 'create', interview_types: ['technical'], link_lessons: true });
    expect(invoked[0].availability).not.toHaveProperty('nope');
  });

  it('passes on why a plan could not be made', async () => {
    refusal = { status: 402, message: 'The free plan includes 1 upcoming interview at a time.' };
    const res = await send('post', '/plans', newPlan).expect(402);
    expect(res.body.message).toMatch(/free plan/);
  });

  it('gives a session, saves an answer, scores and rates it', async () => {
    const view = await send('get', `/sessions/${SESSION}`).expect(200);
    expect(view.body.data.session.keyPoints[0].points).toEqual(['Null safety']);
    expect(view.body.data.questions[0]).toMatchObject({ prompt: 'What is a Future?', kindText: 'Concept' });
    expect(view.body.data.questions[0].answers[0]).toMatchObject({ aiScore: 75, band: 'Strong answer' });

    await send('post', `/questions/${Q1}/answers`, { text: '  ', durationSec: 3 }).expect(400);
    await send('post', `/questions/${Q1}/answers`, { text: 'A value that arrives later', durationSec: 30 }).expect(201);
    const scored = await send('post', `/answers/${Q1}/score`).expect(200);
    expect(scored.body.data).toMatchObject({ score: 82, feedback: { tip: 'Add an example' } });
    await send('put', `/answers/${Q1}/rating`, { rating: 'great' }).expect(400);
    await send('put', `/answers/${Q1}/rating`, { rating: 'partly' }).expect(200);
    expect(rpcCalls.map((c) => c[0])).toEqual(['save_interview_answer', 'rate_interview_answer']);
  });

  it('finishes, records the outcome and deletes, with readable refusals', async () => {
    await send('post', `/sessions/${SESSION}/finish`).expect(200);
    const refused = await send('post', `/sessions/${OTHER}/finish`).expect(404);
    expect(refused.body.message).toBe('This session cannot be finished yet.');
    await send('put', `/plans/${PLAN}/outcome`, { outcome: null, note: '' }).expect(200);
    await send('delete', `/plans/${PLAN}`).expect(200);
    expect(rpcCalls.map((c) => c[0])).toEqual(['finish_interview_session', 'finish_interview_session', 'set_interview_outcome', 'delete_interview_plan']);
  });

  const record = (fields: Record<string, string> = {}, audio = Buffer.from('sound')) => {
    const r = request(app.getHttpServer()).post('/api/v1/interview/voice/transcribe').set('Authorization', 'Bearer good');
    for (const [k, v] of Object.entries({ durationSec: '12', question: 'What is a Future?', speech: '1'.repeat(20) + '0'.repeat(35) + '1'.repeat(20), ...fields })) void r.field(k, v);
    return audio.length ? r.attach('audio', audio, 'answer.m4a') : r;
  };

  it('says what the learner may do by voice', async () => {
    const { body } = await send('get', '/voice').expect(200);
    expect(body.data).toEqual({ allowed: true, interview: false, leftSec: 280 });
  });

  it('turns a recording into text with how it sounded, and saves it as spoken', async () => {
    transcript = 'Um, I think a Future is a value that arrives later in your program';
    const { body } = await record().expect(200);
    expect(body.data).toMatchObject({ kind: 'answer', leftSec: 600, delivery: { filler_words: 1, hedges: 1, long_pauses: 1 } });
    const form = invoked[0] as unknown as FormData;
    expect((form.get('audio') as File).type).toBe('audio/mp4');
    expect(form.get('duration_sec')).toBe('12');

    await send('post', `/questions/${Q1}/answers`, { text: body.data.text, durationSec: 12, delivery: body.data.delivery }).expect(201);
    expect(rpcCalls.at(-1)![1]).toMatchObject({ p_mode: 'spoken', p_delivery: { filler_words: 1 } });
  });

  it('tells an answer from a request to repeat and from nothing said', async () => {
    transcript = 'Sorry, can you repeat the question?';
    expect((await record().expect(200)).body.data.kind).toBe('repeat');
    transcript = 'Um.';
    expect((await record().expect(200)).body.data.kind).toBe('nothing');
  });

  it('refuses a missing or too long recording before any AI call, and passes on the daily limit', async () => {
    await record({}, Buffer.alloc(0)).expect(400);
    await record({ durationSec: '181' }).expect(400);
    await record({ speech: 'loud' }).expect(400);
    expect(invoked).toEqual([]);
    refusal = { status: 429, error: 'daily_limit', message: "You have used today's voice minutes." };
    expect((await record().expect(402)).body.message).toMatch(/voice minutes/);
  });

  it('gives the interviewer’s voice, or the words when there is no audio', async () => {
    expect((await send('post', '/voice/speak', { questionId: Q1 }).expect(200)).body.data).toEqual({ url: 'https://audio.test/a.mp3', text: null });
    refusal = { status: 503, message: 'unavailable' };
    const { body } = await send('post', '/voice/speak', { phrase: 'repeat' }).expect(200);
    expect(body.data).toEqual({ url: null, text: 'Sure, no problem. Here it is again.' });
    await send('post', '/voice/speak', { phrase: 'anything I like' }).expect(400);
    await send('post', '/voice/speak', {}).expect(400);
  });
});
