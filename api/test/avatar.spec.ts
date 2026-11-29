import { NestExpressApplication } from '@nestjs/platform-express';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { readEnv } from '../src/config/env';
import { configureApp } from '../src/setup';
import { SupabaseService } from '../src/supabase/supabase.service';
import { ENV } from '../src/supabase/tokens';

type Row = Record<string, any>;

describe('profile picture', () => {
  let app: NestExpressApplication;
  let uploads: Array<[string, string]>;
  let removed: string[];
  let saveFails: boolean;
  const env = readEnv({ SUPABASE_URL: 'http://localhost:1', SUPABASE_ANON_KEY: 'test-anon-key' });
  const old = 'http://x/storage/v1/object/public/avatars/u1/avatar-1.jpg';
  const png = Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), Buffer.from('data')]);

  const db = () => ({
    from: () => {
      const query: any = {
        select: () => query, eq: () => query,
        maybeSingle: async () => ({ data: { id: 'u1', role: 'learner', first_name: 'Sam', last_name: null, timezone: 'Asia/Beirut', language: 'en', avatar_url: old }, error: null }),
      };
      return query;
    },
    storage: {
      from: () => ({
        upload: async (path: string, _file: Buffer, options: Row) => (uploads.push([path, options.contentType]), { error: null }),
        getPublicUrl: (path: string) => ({ data: { publicUrl: `http://x/storage/v1/object/public/avatars/${path}` } }),
        remove: async (paths: string[]) => (removed.push(...paths), { error: null }),
      }),
    },
    rpc: async (_fn: string, args: Row) =>
      saveFails ? { data: null, error: { message: 'boom' } } : { data: { id: 'u1', first_name: 'Sam', avatar_url: args.p_avatar_url }, error: null },
  });

  beforeEach(async () => {
    uploads = [];
    removed = [];
    saveFails = false;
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

  const upload = (content: Buffer, name: string) =>
    request(app.getHttpServer()).post('/api/v1/profile/avatar').set('Authorization', 'Bearer good').attach('file', content, name);

  it('stores a real image in my own folder and removes the old one', async () => {
    const res = await upload(png, 'me.jpg').expect(200);
    expect(uploads).toHaveLength(1);
    expect(uploads[0][0]).toMatch(/^u1\/avatar-\d+\.png$/); // the type comes from the content, not the name
    expect(uploads[0][1]).toBe('image/png');
    expect(res.body.data.avatarUrl).toContain(uploads[0][0]);
    expect(removed).toEqual(['u1/avatar-1.jpg']);
  });

  it('refuses other files and big files', async () => {
    const fake = await upload(Buffer.from('<script>'), 'photo.png').expect(400);
    expect(fake.body.message).toBe('Use a JPG, PNG or WebP image.');
    await upload(Buffer.concat([png, Buffer.alloc(2 * 1024 * 1024)]), 'big.png').expect(413);
    expect(uploads).toEqual([]);
  });

  it('removes the new upload when the profile cannot be saved', async () => {
    saveFails = true;
    await upload(png, 'me.png').expect(503);
    expect(removed).toEqual([uploads[0][0]]);
  });
});
