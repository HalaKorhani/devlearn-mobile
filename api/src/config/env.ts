/** Reads and checks the environment once, so a wrong setup fails at start-up instead of on the first request. */
export interface Env {
  supabaseUrl: string;
  supabaseAnonKey: string;
  port: number;
  corsOrigins: string[];
  trustProxy: number;
  swagger: boolean;
}

export function readEnv(source: NodeJS.ProcessEnv = process.env): Env {
  const required = (name: string): string => {
    const value = source[name]?.trim();
    if (!value) throw new Error(`Missing environment variable ${name} (see .env.example)`);
    return value;
  };
  const supabaseAnonKey = required('SUPABASE_ANON_KEY');
  assertNotServiceKey(supabaseAnonKey);
  return {
    supabaseUrl: required('SUPABASE_URL').replace(/\/+$/, ''),
    supabaseAnonKey,
    port: Number(source.PORT) || 4000,
    corsOrigins: (source.CORS_ORIGINS ?? '').split(',').map((o) => o.trim()).filter(Boolean),
    trustProxy: Number(source.TRUST_PROXY) || 0,
    swagger: source.SWAGGER_ENABLED !== 'false',
  };
}

/** The service role key would silently switch off every database permission rule, so refuse to start with it. */
function assertNotServiceKey(key: string): void {
  let role: unknown;
  try {
    role = JSON.parse(Buffer.from(key.split('.')[1] ?? '', 'base64url').toString('utf8')).role;
  } catch {
    role = undefined; // the newer "sb_publishable_..." keys are not JWTs
  }
  if (role === 'service_role' || key.startsWith('sb_secret_')) {
    throw new Error('SUPABASE_ANON_KEY holds a service role / secret key. Use the anon (publishable) key.');
  }
}
