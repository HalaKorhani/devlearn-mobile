import { CanActivate, ExecutionContext, ForbiddenException, Injectable, ServiceUnavailableException, UnauthorizedException } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { Request } from 'express';
import { SupabaseService } from '../supabase/supabase.service';
import { ADMIN_ACCOUNT_MESSAGE, ADMIN_ROLES, AuthUser, IS_PUBLIC } from './auth.types';

@Injectable()
export class AuthGuard implements CanActivate {
  constructor(
    private readonly supabase: SupabaseService,
    private readonly reflector: Reflector,
  ) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    if (this.reflector.getAllAndOverride<boolean>(IS_PUBLIC, [context.getHandler(), context.getClass()])) return true;

    const req = context.switchToHttp().getRequest<Request & { user?: AuthUser }>();
    const [scheme, token] = (req.headers.authorization ?? '').split(' ');
    if (scheme !== 'Bearer' || !token) throw new UnauthorizedException('Please log in.');

    // The auth server checks the signature, the expiry and that the session still exists.
    const { data, error } = await this.supabase.anon().auth.getUser(token);
    if (error || !data.user) {
      // an outage is not the caller's fault: a 401 here would make the app throw away a good session
      if (error && (error.status === undefined || error.status >= 500 || error.status === 429)) {
        throw new ServiceUnavailableException('Could not check your login. Please try again.');
      }
      throw new UnauthorizedException('Your session has ended. Please log in again.');
    }

    const profile = await this.supabase.asUser(token).from('profiles').select('role').eq('id', data.user.id).maybeSingle();
    // Fail closed: without the role we cannot tell a learner from an admin.
    if (profile.error || !profile.data) throw new ServiceUnavailableException('Could not check your account. Please try again.');
    if (ADMIN_ROLES.includes(profile.data.role)) throw new ForbiddenException(ADMIN_ACCOUNT_MESSAGE);

    req.user = { id: data.user.id, email: data.user.email ?? '', role: profile.data.role, accessToken: token };
    return true;
  }
}
