import { createParamDecorator, ExecutionContext, SetMetadata } from '@nestjs/common';

/** The logged-in learner, attached to the request by AuthGuard. */
export interface AuthUser {
  id: string;
  email: string;
  role: string;
  accessToken: string;
}

export const IS_PUBLIC = 'isPublic';
/** Every route needs a valid access token unless it is marked with this. */
export const Public = () => SetMetadata(IS_PUBLIC, true);

export const CurrentUser = createParamDecorator(
  (_data: unknown, ctx: ExecutionContext): AuthUser => ctx.switchToHttp().getRequest().user,
);

/** Roles that belong to the admin console and may not use the learner app (same rule as the website). */
export const ADMIN_ROLES = ['admin', 'super_admin'];
export const ADMIN_ACCOUNT_MESSAGE = 'Admin accounts cannot log in here. Please use the admin console.';
