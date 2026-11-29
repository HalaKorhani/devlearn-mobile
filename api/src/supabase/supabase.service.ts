import { HttpException, Inject, Injectable } from '@nestjs/common';
import { createClient, SupabaseClient } from '@supabase/supabase-js';
import { Env } from '../config/env';
import { ENV } from './tokens';

const NO_SESSION = { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } };

/**
 * The only place that talks to Supabase. There is no shared logged-in client: each request gets its own, carrying the
 * caller's access token, so database functions see auth.uid() and Row Level Security applies exactly as on the website.
 */
@Injectable()
export class SupabaseService {
  constructor(@Inject(ENV) private readonly env: Env) {}

  /** For calls made before anyone is logged in (sign up, log in, refresh...). Never reused between requests. */
  anon(): SupabaseClient {
    return createClient(this.env.supabaseUrl, this.env.supabaseAnonKey, NO_SESSION);
  }

  /** A client that acts as the owner of `accessToken`. */
  asUser(accessToken: string): SupabaseClient {
    return createClient(this.env.supabaseUrl, this.env.supabaseAnonKey, {
      ...NO_SESSION,
      global: { headers: { Authorization: `Bearer ${accessToken}` } },
    });
  }

  /**
   * Auth server calls that act on a token. supabase-js only offers these for a client that stores a session, which a
   * server must not do.
   */
  async authRequest(path: string, accessToken: string, method: 'POST' | 'PUT', body?: unknown): Promise<void> {
    const res = await fetch(`${this.env.supabaseUrl}/auth/v1${path}`, {
      method,
      headers: {
        apikey: this.env.supabaseAnonKey,
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: body === undefined ? undefined : JSON.stringify(body),
      signal: AbortSignal.timeout(15_000),
    });
    if (!res.ok) {
      const info = (await res.json().catch(() => ({}))) as { msg?: string; message?: string };
      throw new HttpException(info.msg ?? info.message ?? 'The request was refused.', res.status);
    }
  }
}
