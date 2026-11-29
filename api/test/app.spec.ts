import { NestExpressApplication } from '@nestjs/platform-express';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { readEnv } from '../src/config/env';
import { isFreshRecoveryToken } from '../src/auth/recovery';
import { configureApp } from '../src/setup';
import { SupabaseService } from '../src/supabase/supabase.service';
import { ENV } from '../src/supabase/tokens';

/** A stand-in for Supabase: no network, and it records what the API asked it to do. */
class FakeSupabase {
  role = 'learner';
  getUserError: { status: number } | null = null;
  saved: Record<string, unknown> | null = null;
  authCalls: string[] = [];
  tokensUsed: string[] = [];

  profile = {
    id: 'u1', email: 'test@example.com', first_name: 'Test', last_name: 'Learner', avatar_url: 'https://x/a.png',
    timezone: 'Asia/Beirut', language: 'en', gender: null, country: 'LB',
  };

  session = {
    access_token: 'access-1', refresh_token: 'refresh-1', expires_at: 2_000_000_000, expires_in: 3600, user: { id: 'u1' },
  };

  anon() {
    return {
      auth: {
        getUser: async (token: string) =>
          token === 'good' || token.startsWith('h.')
            ? { data: { user: { id: 'u1', email: 'test@example.com' } }, error: null }
            : { data: { user: null }, error: this.getUserError ?? { status: 401 } },
        signInWithPassword: async ({ password }: { password: string }) =>
          password === 'right-password'
            ? { data: { session: this.session }, error: null }
            : { data: { session: null }, error: { status: 400, code: 'invalid_credentials', message: 'Invalid login credentials' } },
        signUp: async ({ email }: { email: string }) => ({
          data: { user: { identities: email === 'taken@example.com' ? [] : [{}] }, session: null },
          error: null,
        }),
        refreshSession: async ({ refresh_token }: { refresh_token: string }) =>
          refresh_token === 'refresh-1'
            ? { data: { session: this.session }, error: null }
            : { data: { session: null }, error: { status: 400, message: 'Invalid Refresh Token' } },
      },
    };
  }

  asUser(token: string) {
    this.tokensUsed.push(token);
    const table = (name: string) => {
      const query = {
        select: () => query,
        eq: () => query,
        maybeSingle: async () =>
          name === 'profiles'
            ? { data: { ...this.profile, role: this.role }, error: null }
            : { data: { onboarding_done: true, level: 'junior', goals: [], sessions_per_day: 1, reminder_time: null }, error: null },
      };
      return query;
    };
    return {
      from: table,
      rpc: async (_fn: string, args: Record<string, unknown>) => {
        this.saved = args;
        return { data: { ...this.profile, first_name: args.p_first_name }, error: null };
      },
    };
  }

  async authRequest(path: string) {
    this.authCalls.push(path);
  }
}

const jwt = (payload: object) => `h.${Buffer.from(JSON.stringify(payload)).toString('base64url')}.s`;

describe('API', () => {
  let app: NestExpressApplication;
  let fake: FakeSupabase;
  const env = readEnv({ SUPABASE_URL: 'http://localhost:1', SUPABASE_ANON_KEY: 'test-anon-key', SWAGGER_ENABLED: 'true' });

  beforeEach(async () => {
    fake = new FakeSupabase();
    process.env.SUPABASE_URL = env.supabaseUrl;
    process.env.SUPABASE_ANON_KEY = env.supabaseAnonKey;
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] })
      .overrideProvider(ENV).useValue(env)
      .overrideProvider(SupabaseService).useValue(fake)
      .compile();
    app = moduleRef.createNestApplication<NestExpressApplication>({ logger: false });
    configureApp(app, env);
    await app.init();
  });

  afterEach(() => app.close());

  const http = () => request(app.getHttpServer());

  it('refuses a protected route without a token, in the common envelope', async () => {
    const res = await http().get('/api/v1/profile').expect(401);
    expect(res.body).toEqual({ success: false, data: null, message: 'Please log in.', errors: ['Please log in.'] });
  });

  it('refuses a bad token, and reports an auth outage as 503 instead of logging the learner out', async () => {
    await http().get('/api/v1/auth/me').set('Authorization', 'Bearer bad').expect(401);
    fake.getUserError = { status: 502 };
    await http().get('/api/v1/auth/me').set('Authorization', 'Bearer bad').expect(503);
  });

  it('logs in and returns the session and account', async () => {
    const res = await http().post('/api/v1/auth/login').send({ email: ' test@example.com ', password: 'right-password' }).expect(200);
    expect(res.body.data.session).toEqual({ accessToken: 'access-1', refreshToken: 'refresh-1', expiresAt: 2_000_000_000 });
    expect(res.body.data.user).toMatchObject({ email: 'test@example.com', firstName: 'Test', onboardingDone: true });
  });

  it('shows the Supabase message for a wrong password', async () => {
    const res = await http().post('/api/v1/auth/login').send({ email: 'test@example.com', password: 'nope' }).expect(400);
    expect(res.body.message).toBe('Invalid login credentials');
  });

  it('refuses admin accounts at login and on later requests, and ends the new session', async () => {
    fake.role = 'super_admin';
    await http().post('/api/v1/auth/login').send({ email: 'test@example.com', password: 'right-password' }).expect(403);
    expect(fake.authCalls).toEqual(['/logout?scope=local']);
    await http().get('/api/v1/profile').set('Authorization', 'Bearer good').expect(403);
  });

  it('validates the body and refuses unknown fields', async () => {
    const short = await http().post('/api/v1/auth/register').send({ email: 'a@b.co', password: '123', firstName: 'A' }).expect(400);
    expect(short.body.message).toBe('Password must be at least 8 characters.');
    await http().post('/api/v1/auth/login').send({ email: 'a@b.co', password: 'x', role: 'admin' }).expect(400);
  });

  it('says when an email already has an account', async () => {
    await http().post('/api/v1/auth/register').send({ email: 'taken@example.com', password: 'longenough', firstName: 'A' }).expect(409);
    const fresh = await http().post('/api/v1/auth/register').send({ email: 'new@example.com', password: 'longenough', firstName: 'A' }).expect(201);
    expect(fresh.body.data).toEqual({ needsCode: true, session: null });
  });

  it('answers 401 to a dead refresh token', async () => {
    await http().post('/api/v1/auth/refresh').send({ refreshToken: 'old' }).expect(401);
    await http().post('/api/v1/auth/refresh').send({ refreshToken: 'refresh-1' }).expect(200);
  });

  it('limits repeated login attempts', async () => {
    for (let i = 0; i < 10; i++) await http().post('/api/v1/auth/login').send({ email: 'a@b.co', password: 'bad' }).expect(400);
    const res = await http().post('/api/v1/auth/login').send({ email: 'a@b.co', password: 'bad' }).expect(429);
    expect(res.body.message).toMatch(/Too many attempts/);
  });

  it('changes only the profile fields that were sent, as the caller', async () => {
    await http().patch('/api/v1/profile').set('Authorization', 'Bearer good').send({ firstName: 'New' }).expect(200);
    expect(fake.saved).toEqual({
      p_first_name: 'New', p_last_name: 'Learner', p_timezone: 'Asia/Beirut', p_language: 'en',
      p_gender: '', p_country: 'LB', p_avatar_url: 'https://x/a.png',
    });
    expect(new Set(fake.tokensUsed)).toEqual(new Set(['good']));
    await http().patch('/api/v1/profile').set('Authorization', 'Bearer good').send({ firstName: null }).expect(400);
    await http().patch('/api/v1/profile').set('Authorization', 'Bearer good').send({ avatarUrl: 'https://evil' }).expect(400);
  });

  it('resets a password only with a recent emailed-code session', async () => {
    const now = Math.floor(Date.now() / 1000);
    const passwordLogin = jwt({ amr: [{ method: 'password', timestamp: now }] });
    await http().post('/api/v1/auth/reset-password').set('Authorization', `Bearer ${passwordLogin}`).send({ password: 'brand-new-pass' }).expect(403);
    expect(fake.authCalls).toEqual([]);

    const recovery = jwt({ amr: [{ method: 'otp', timestamp: now }] });
    await http().post('/api/v1/auth/reset-password').set('Authorization', `Bearer ${recovery}`).send({ password: 'brand-new-pass' }).expect(200);
    expect(fake.authCalls).toEqual(['/user', '/logout?scope=global']);
    expect(isFreshRecoveryToken(jwt({ amr: [{ method: 'otp', timestamp: now - 3600 }] }))).toBe(false);
  });

  it('checks the current password before changing it', async () => {
    const send = (currentPassword: string) =>
      http().post('/api/v1/auth/change-password').set('Authorization', 'Bearer good').send({ currentPassword, newPassword: 'another-password' });
    await send('wrong').expect(400);
    expect(fake.authCalls).toEqual([]);
    const ok = await send('right-password').expect(200);
    expect(ok.body.data.session.accessToken).toBe('access-1');
    expect(fake.authCalls).toEqual(['/user', '/logout?scope=others']);
  });

  it('serves the API docs', async () => {
    const res = await http().get('/api/docs-json').expect(200);
    expect(Object.keys(res.body.paths)).toEqual(expect.arrayContaining(['/api/v1/auth/login', '/api/v1/profile']));
  });
});

describe('environment', () => {
  it('refuses to start with a service role key', () => {
    const key = jwt({ role: 'service_role' });
    expect(() => readEnv({ SUPABASE_URL: 'http://x', SUPABASE_ANON_KEY: key })).toThrow(/service role/);
    expect(() => readEnv({ SUPABASE_URL: 'http://x', SUPABASE_ANON_KEY: 'sb_secret_abc' })).toThrow(/service role/);
    expect(() => readEnv({ SUPABASE_URL: 'http://x' })).toThrow(/SUPABASE_ANON_KEY/);
  });
});
