import { NestExpressApplication } from '@nestjs/platform-express';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { readEnv } from '../src/config/env';
import { PdfReader } from '../src/cv/pdf-reader';
import { configureApp } from '../src/setup';
import { SupabaseService } from '../src/supabase/supabase.service';
import { ENV } from '../src/supabase/tokens';

type Row = Record<string, any>;
const CV = '77777777-7777-4777-8777-777777777777';
const OTHER = '88888888-8888-4888-8888-888888888888';
const POST = 'We need a developer with Flutter and Docker experience to build mobile apps for our team.';

describe('cv builder', () => {
  let app: NestExpressApplication;
  let rpcCalls: Array<[string, Row]>;
  let read: string[];
  let invoked: string[];
  let tables: Record<string, Row[]>;
  const env = readEnv({ SUPABASE_URL: 'http://localhost:1', SUPABASE_ANON_KEY: 'test-anon-key' });

  const db = () => ({
    from: (name: string) => {
      read.push(name);
      let rows = tables[name] ?? [];
      const query: any = {
        select: () => query, order: () => query, limit: () => query, not: () => query,
        eq: (c: string, v: unknown) => ((rows = rows.filter((r) => r[c] === undefined || r[c] === v)), query),
        maybeSingle: async () => ({ data: rows[0] ?? null, error: null }),
        then: (resolve: (v: unknown) => unknown) => resolve({ data: rows, error: null }),
      };
      return query;
    },
    rpc: async (fn: string, args: Row) => {
      rpcCalls.push([fn, args]);
      if (fn === 'ai_trial_status') return { data: { allowed: true, remaining: 1 }, error: null };
      return { data: { id: 'new-cv', updated_at: '2026-02-02' }, error: null };
    },
    functions: {
      invoke: async (name: string) => {
        invoked.push(name);
        if (name === 'cv-import') {
          return { data: { cv: { firstName: 'Sam', lastName: '', email: '', jobTitle: 'Developer', phone: '', location: '', links: '', summary: '', experiences: [{ title: 'Dev', company: 'A', location: '', period: 'whenever', bullets: [] }], educations: [], projects: [], skills: ['Git'], languages: [] }, dropped: 0 }, error: null };
        }
        return { data: { changes: [{ kind: 'rewrite-summary', section: 'Summary', oldText: 'I build apps.', newText: 'I build Flutter apps.' }], rejected: 0, trial: { allowed: false } }, error: null };
      },
    },
  });

  beforeEach(async () => {
    rpcCalls = [];
    read = [];
    invoked = [];
    tables = {
      profiles: [{ id: 'u1', role: 'learner', first_name: 'Sam', last_name: 'L', email: 'a@b.co' }],
      cvs: [{
        id: CV, user_id: 'u1', name: 'My CV', target_role: 'Developer', is_default: true, ats_score: 10, updated_at: '2026-01-01', summary: 'I build apps.',
        first_name: 'Sam', last_name: 'L', email: 'a@b.co', phone: '', location: '', links: { text: '' }, languages: [], template: { name: 'Clean', slug: 'clean' },
      }],
      cv_experiences: [{ id: 'x1', title: 'Dev', company: 'A', location: '', start_date: '2024-01-01', end_date: null, bullets: ['Built things'] }],
      cv_skills: [{ label: 'Flutter' }],
      cv_templates: [{ slug: 'clean', name: 'Clean' }, { slug: 'sidebar', name: 'Sidebar' }],
      skills: [{ name: 'Flutter', cv_label: null }, { name: 'Docker', cv_label: null }],
      ats_rules: [{ name: 'contact_info', weight: 10, config: {} }],
    };
    const supabase = { anon: () => ({ auth: { getUser: async () => ({ data: { user: { id: 'u1', email: 'a@b.co' } }, error: null }) } }), asUser: db };
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] })
      .overrideProvider(ENV).useValue(env)
      .overrideProvider(SupabaseService).useValue(supabase)
      .overrideProvider(PdfReader).useValue({ read: async () => 'CV text' })
      .compile();
    app = moduleRef.createNestApplication<NestExpressApplication>({ logger: false });
    configureApp(app, env);
    await app.init();
  });

  afterEach(() => app.close());

  const send = (method: 'get' | 'post' | 'put' | 'delete', path: string, body?: object) => {
    const r = request(app.getHttpServer())[method](`/api/v1${path}`).set('Authorization', 'Bearer good');
    return body ? r.send(body) : r;
  };
  const load = async () => (await send('get', `/cvs/${CV}`).expect(200)).body.data;

  it('lists CVs and returns one with its score', async () => {
    const list = await send('get', '/cvs').expect(200);
    expect(list.body.data[0]).toMatchObject({ id: CV, isDefault: true, template: 'Clean', atsScore: 10 });
    const data = await load();
    expect(data.cv.experiences[0].title).toBe('Dev');
    expect(data.ats.score).toEqual(expect.any(Number));
    expect(data.completion).toMatchObject({ education: false });
    expect(data.updatedAt).toBe('2026-01-01');
  });

  it("does not read the sections of someone else's CV", async () => {
    await send('get', `/cvs/${OTHER}`).expect(404);
    expect(read).not.toContain('cv_experiences');
  });

  it('saves through save_cv, and refuses stale or invalid edits', async () => {
    const { cv, updatedAt } = await load();
    await send('put', `/cvs/${CV}`, { cv, updatedAt: 'older' }).expect(409);
    const bad = await send('put', `/cvs/${CV}`, { cv: { ...cv, name: ' ' }, updatedAt }).expect(400);
    expect(bad.body.message).toBe('Give your CV a name');
    expect(rpcCalls).toEqual([]);

    const saved = await send('put', `/cvs/${CV}`, { cv: { ...cv, summary: 'New summary', isDefault: true, user_id: 'someone' }, updatedAt }).expect(200);
    expect(saved.body.data.updatedAt).toBe('2026-02-02');
    const [fn, args] = rpcCalls[0];
    expect(fn).toBe('save_cv');
    expect(args.p_data).toMatchObject({ summary: 'New summary', skills: [{ label: 'Flutter', skill_id: null, source: 'self_assessed' }] });
    expect(args.p_data).not.toHaveProperty('user_id');
  });

  it('changes the template only to a published one', async () => {
    await send('post', `/cvs/${CV}/template`, { template: 'nope' }).expect(400);
    await send('post', `/cvs/${CV}/template`, { template: 'sidebar' }).expect(200);
    expect(rpcCalls[0][1].p_data.template_slug).toBe('sidebar');
  });

  it('imports a PDF into a new CV, and refuses other files', async () => {
    const upload = (content: string) => request(app.getHttpServer()).post('/api/v1/cvs/import').set('Authorization', 'Bearer good').attach('file', Buffer.from(content), 'Sam_CV.pdf');
    await upload('not a pdf').expect(400);
    expect(invoked).toEqual([]);
    const res = await upload('%PDF-1.4 x').expect(200);
    expect(res.body.data).toEqual({ id: 'new-cv', unreadDates: 1, dropped: 0 });
    expect(rpcCalls.map((c) => c[0])).toEqual(['create_cv', 'save_cv']);
    expect(rpcCalls[0][1].p_name).toBe('Sam CV');
  });

  it('matches a job post, adds a claimed skill and saves a tailored copy', async () => {
    const post = { jobTitle: 'Mobile developer', company: 'Acme', jobPost: POST };
    const { body } = await send('post', `/cvs/${CV}/tailor/analyse`, post).expect(200);
    expect(body.data.keywords).toEqual(expect.arrayContaining(['Flutter', 'Docker']));
    expect(body.data.gaps).toContain('Docker');
    expect(body.data.before).toBeLessThan(100);

    const reviewed = await send('post', `/cvs/${CV}/tailor/review`, { ...post, changes: body.data.changes, claim: 'Docker' }).expect(200);
    expect(reviewed.body.data.gaps).not.toContain('Docker');
    expect(reviewed.body.data.after).toBeGreaterThan(reviewed.body.data.before);

    const applied = await send('post', `/cvs/${CV}/tailor/apply`, { ...post, changes: reviewed.body.data.changes }).expect(200);
    expect(applied.body.data.id).toBe('new-cv');
    const call = rpcCalls.find((c) => c[0] === 'apply_tailoring')![1];
    expect(call.p_data.skills.map((s: Row) => s.label)).toContain('Docker');
    expect(call.p_match_after).toBeGreaterThan(call.p_match_before);
  });

  it('explains a post with no known skills', async () => {
    const res = await send('post', `/cvs/${CV}/tailor/analyse`, { jobTitle: '', company: '', jobPost: 'We are looking for a friendly person who likes people a lot.' }).expect(400);
    expect(res.body.message).toMatch(/could not find any skills/);
  });

  it('passes AI rewrites on as pending suggestions', async () => {
    const res = await send('post', `/cvs/${CV}/tailor/ai`, { jobTitle: '', company: '', jobPost: POST, keywords: ['Flutter'], confirmedSkills: [] }).expect(200);
    expect(res.body.data.changes[0]).toMatchObject({ id: 'ai-0', status: 'pending' });
    expect(invoked).toEqual(['cv-tailor']);
  });

  it('copies, sets default and deletes through the database functions', async () => {
    await send('post', `/cvs/${CV}/duplicate`).expect(200);
    await send('post', `/cvs/${CV}/default`).expect(200);
    await send('delete', `/cvs/${CV}`).expect(200);
    expect(rpcCalls.map((c) => c[0])).toEqual(['duplicate_cv', 'set_default_cv', 'delete_cv']);
  });
});
