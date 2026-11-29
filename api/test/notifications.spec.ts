import { NestExpressApplication } from '@nestjs/platform-express';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { readEnv } from '../src/config/env';
import { configureApp } from '../src/setup';
import { SupabaseService } from '../src/supabase/supabase.service';
import { ENV } from '../src/supabase/tokens';

type Row = Record<string, any>;
const TOKEN = `fcm:${'a'.repeat(60)}`;

describe('notifications', () => {
  let app: NestExpressApplication;
  let rpcCalls: Array<[string, Row]>;
  let upserts: Row[];
  const env = readEnv({ SUPABASE_URL: 'http://localhost:1', SUPABASE_ANON_KEY: 'test-anon-key' });
  const tables: Record<string, Row[]> = {
    profiles: [{ role: 'learner' }],
    notification_templates: [{ key: 'daily_tip', name: 'Daily tip', channels: ['push'], send_time: '09:00:00', enabled: true }],
    notification_prefs: [{ user_id: 'u1', template_key: 'daily_tip', enabled: false }],
  };

  const db = () => ({
    from: (name: string) => {
      let rows = tables[name] ?? [];
      const query: any = {
        select: () => query, order: () => query,
        eq: (c: string, v: unknown) => ((rows = rows.filter((r) => r[c] === undefined || r[c] === v)), query),
        maybeSingle: async () => ({ data: rows[0] ?? null, error: null }),
        upsert: async (row: Row) => (upserts.push(row), { error: null }),
        then: (resolve: (v: unknown) => unknown) => resolve({ data: rows, error: null }),
      };
      return query;
    },
    rpc: async (fn: string, args: Row) => (rpcCalls.push([fn, args]), { data: null, error: null }),
  });

  beforeEach(async () => {
    rpcCalls = [];
    upserts = [];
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
    const r = request(app.getHttpServer())[method](`/api/v1${path}`).set('Authorization', 'Bearer good');
    return body ? r.send(body) : r;
  };

  it('registers and removes this phone through the website’s functions', async () => {
    await send('post', '/devices/register', { token: 'short', platform: 'android' }).expect(400);
    await send('post', '/devices/register', { token: TOKEN, platform: 'web' }).expect(400);
    await send('post', '/devices/register', { token: TOKEN, platform: 'android' }).expect(200);
    await send('delete', '/devices', { token: TOKEN }).expect(200);
    expect(rpcCalls).toEqual([
      ['register_push_token', { p_token: TOKEN, p_platform: 'android', p_user_agent: 'DevLearn app' }],
      ['remove_push_device', { p_endpoint: TOKEN }],
    ]);
  });

  it('lists my choices and saves one for me only', async () => {
    const { body } = await send('get', '/settings/notifications').expect(200);
    expect(body.data).toEqual([{ key: 'daily_tip', name: 'Daily tip', channels: ['push'], sendTime: '09:00', enabled: false }]);
    await send('put', '/settings/notifications', { key: 'nope', enabled: true }).expect(404);
    await send('put', '/settings/notifications', { key: 'daily_tip', enabled: true, user_id: 'x' }).expect(400);
    await send('put', '/settings/notifications', { key: 'daily_tip', enabled: true }).expect(200);
    expect(upserts).toEqual([{ user_id: 'u1', template_key: 'daily_tip', enabled: true }]);
  });
});
