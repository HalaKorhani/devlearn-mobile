import { BadRequestException, ConflictException, ForbiddenException, HttpException, Injectable, ServiceUnavailableException, UnauthorizedException } from '@nestjs/common';
import { AuthError, Session } from '@supabase/supabase-js';
import { SupabaseService } from '../supabase/supabase.service';
import { ChangePasswordDto, LoginDto, RegisterDto, VerifyDto } from './auth.dto';
import { ADMIN_ACCOUNT_MESSAGE, ADMIN_ROLES, AuthUser } from './auth.types';
import { isFreshRecoveryToken } from './recovery';

export interface SessionDto {
  accessToken: string;
  refreshToken: string;
  /** Unix time in seconds. */
  expiresAt: number;
}

export interface AccountDto {
  id: string;
  email: string;
  firstName: string;
  lastName: string;
  avatarUrl: string | null;
  role: string;
  onboardingDone: boolean;
}

const EXISTS_MESSAGE =
  'An account with this email already exists. Log in instead, or use “Forgot password” if you can’t remember it.';

@Injectable()
export class AuthService {
  constructor(private readonly supabase: SupabaseService) {}

  async register(dto: RegisterDto): Promise<{ needsCode: boolean; session: SessionDto | null }> {
    const { data, error } = await this.supabase.anon().auth.signUp({
      email: dto.email,
      password: dto.password,
      options: { data: { first_name: dto.firstName, last_name: dto.lastName } },
    });
    if (error) throw toHttp(error);
    // For an already registered email Supabase answers success but returns a user without identities.
    if (data.user && (data.user.identities?.length ?? 0) === 0) throw new ConflictException(EXISTS_MESSAGE);
    return { needsCode: !data.session, session: data.session ? toSession(data.session) : null };
  }

  async verify(dto: VerifyDto) {
    const { data, error } = await this.supabase.anon().auth.verifyOtp({ email: dto.email, token: dto.code, type: dto.type });
    if (error || !data.session) throw toHttp(error);
    return this.signedIn(data.session);
  }

  async resend(email: string, type: 'signup' | 'recovery'): Promise<void> {
    if (type === 'recovery') return this.forgotPassword(email);
    const { error } = await this.supabase.anon().auth.resend({ type: 'signup', email });
    if (error) throw toHttp(error);
  }

  async login(dto: LoginDto) {
    const { data, error } = await this.supabase.anon().auth.signInWithPassword({ email: dto.email, password: dto.password });
    if (error) throw toHttp(error);
    return this.signedIn(data.session);
  }

  async refresh(refreshToken: string) {
    const { data, error } = await this.supabase.anon().auth.refreshSession({ refresh_token: refreshToken });
    if (error || !data.session) {
      // only a refused token is a 401: the app logs out on 401, so an outage must not look like one
      if (error && (error.status === undefined || error.status >= 500 || error.status === 429)) {
        throw new ServiceUnavailableException('Could not refresh your session. Please try again.');
      }
      throw new UnauthorizedException('Your session has ended. Please log in again.');
    }
    return this.signedIn(data.session);
  }

  async logout(user: AuthUser, scope: 'local' | 'others'): Promise<void> {
    await this.supabase.authRequest(`/logout?scope=${scope}`, user.accessToken, 'POST');
  }

  async forgotPassword(email: string): Promise<void> {
    const { error } = await this.supabase.anon().auth.resetPasswordForEmail(email);
    if (error) throw toHttp(error);
  }

  async resetPassword(user: AuthUser, password: string): Promise<void> {
    if (!isFreshRecoveryToken(user.accessToken)) {
      throw new ForbiddenException('Your reset code has expired. Ask for a new one.');
    }
    await this.supabase.authRequest('/user', user.accessToken, 'PUT', { password });
    // as on the website: after a reset every session ends and the learner logs in with the new password
    await this.supabase.authRequest('/logout?scope=global', user.accessToken, 'POST').catch(() => undefined);
  }

  /** Returns a new session for this device; every other device is signed out. */
  async changePassword(user: AuthUser, dto: ChangePasswordDto): Promise<{ session: SessionDto }> {
    if (dto.newPassword === dto.currentPassword) {
      throw new BadRequestException('Choose a password different from the current one.');
    }
    // The current password is checked first, so a stolen open session alone cannot change the password.
    const check = await this.supabase.anon().auth.signInWithPassword({ email: user.email, password: dto.currentPassword });
    if (check.error || !check.data.session) {
      if (check.error?.code === 'invalid_credentials') throw new BadRequestException('Your current password is not correct.');
      throw new ServiceUnavailableException('Could not check your current password. Please try again.');
    }
    const fresh = check.data.session;
    await this.supabase.authRequest('/user', fresh.access_token, 'PUT', { password: dto.newPassword });
    await this.supabase.authRequest('/logout?scope=others', fresh.access_token, 'POST');
    return { session: toSession(fresh) };
  }

  async account(userId: string, accessToken: string): Promise<AccountDto> {
    const client = this.supabase.asUser(accessToken);
    const [profile, prefs] = await Promise.all([
      client.from('profiles').select('id, email, first_name, last_name, avatar_url, role').eq('id', userId).maybeSingle(),
      client.from('learning_prefs').select('onboarding_done').eq('user_id', userId).maybeSingle(),
    ]);
    if (profile.error || !profile.data || prefs.error) {
      throw new ServiceUnavailableException('Could not load your account. Please try again.');
    }
    return {
      id: profile.data.id,
      email: profile.data.email,
      firstName: profile.data.first_name ?? '',
      lastName: profile.data.last_name ?? '',
      avatarUrl: profile.data.avatar_url ?? null,
      role: profile.data.role,
      onboardingDone: prefs.data?.onboarding_done ?? false,
    };
  }

  /** The session and account to hand to the app. Admin sessions are ended at once. */
  private async signedIn(session: Session): Promise<{ session: SessionDto; user: AccountDto }> {
    const user = await this.account(session.user.id, session.access_token);
    if (ADMIN_ROLES.includes(user.role)) {
      await this.supabase.authRequest('/logout?scope=local', session.access_token, 'POST').catch(() => undefined);
      throw new ForbiddenException(ADMIN_ACCOUNT_MESSAGE);
    }
    return { session: toSession(session), user };
  }
}

function toSession(s: Session): SessionDto {
  return {
    accessToken: s.access_token,
    refreshToken: s.refresh_token,
    expiresAt: s.expires_at ?? Math.floor(Date.now() / 1000) + s.expires_in,
  };
}

/** Supabase's auth messages are written for end users (the website shows them as they are). */
function toHttp(error: AuthError | null): HttpException {
  const status = error?.status;
  if (!error || status === undefined || status >= 500) {
    return new ServiceUnavailableException('The login service is not responding. Please try again.');
  }
  return new HttpException(error.message, status);
}
