import { Body, Controller, Get, HttpCode, Post } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { Throttle } from '@nestjs/throttler';
import { reply } from '../common/response.interceptor';
import { ChangePasswordDto, CodeTypeDto, EmailDto, LoginDto, LogoutDto, RefreshDto, RegisterDto, ResetPasswordDto, VerifyDto } from './auth.dto';
import { AuthService } from './auth.service';
import { AuthUser, CurrentUser, Public } from './auth.types';

/** Guessing passwords and codes, or sending emails, gets a much lower limit than the rest of the API. */
const STRICT = { default: { limit: 10, ttl: 60_000 } };

@ApiTags('auth')
@Controller('auth')
export class AuthController {
  constructor(private readonly auth: AuthService) {}

  @Public() @Throttle(STRICT) @Post('register') @ApiOperation({ summary: 'Create an account; a code is emailed' })
  register(@Body() dto: RegisterDto) {
    return this.auth.register(dto);
  }

  @Public() @Throttle(STRICT) @Post('verify') @HttpCode(200) @ApiOperation({ summary: 'Check an emailed code and start a session' })
  verify(@Body() dto: VerifyDto) {
    return this.auth.verify(dto);
  }

  @Public() @Throttle(STRICT) @Post('resend') @HttpCode(200) @ApiOperation({ summary: 'Send the code again' })
  async resend(@Body() dto: CodeTypeDto) {
    await this.auth.resend(dto.email, dto.type);
    return reply(null, 'We sent a new code.');
  }

  @Public() @Throttle(STRICT) @Post('login') @HttpCode(200) @ApiOperation({ summary: 'Log in with email and password' })
  login(@Body() dto: LoginDto) {
    return this.auth.login(dto);
  }

  @Public() @Post('refresh') @HttpCode(200) @ApiOperation({ summary: 'Exchange a refresh token for a new session' })
  refresh(@Body() dto: RefreshDto) {
    return this.auth.refresh(dto.refreshToken);
  }

  @Public() @Throttle(STRICT) @Post('forgot-password') @HttpCode(200) @ApiOperation({ summary: 'Email a password reset code' })
  async forgot(@Body() dto: EmailDto) {
    await this.auth.forgotPassword(dto.email);
    return reply(null, 'If that email has an account, we sent it a code.');
  }

  @ApiBearerAuth() @Throttle(STRICT) @Post('reset-password') @HttpCode(200)
  @ApiOperation({ summary: 'Set a new password with the session from a recovery code' })
  async reset(@CurrentUser() user: AuthUser, @Body() dto: ResetPasswordDto) {
    await this.auth.resetPassword(user, dto.password);
    return reply(null, 'Password updated. Log in with your new password.');
  }

  @ApiBearerAuth() @Throttle(STRICT) @Post('change-password') @HttpCode(200) @ApiOperation({ summary: 'Change password while logged in' })
  async change(@CurrentUser() user: AuthUser, @Body() dto: ChangePasswordDto) {
    return reply(await this.auth.changePassword(user, dto), 'Password updated. Your other devices were signed out.');
  }

  @ApiBearerAuth() @Post('logout') @HttpCode(200) @ApiOperation({ summary: 'End this session, or the other ones' })
  async logout(@CurrentUser() user: AuthUser, @Body() dto: LogoutDto) {
    await this.auth.logout(user, dto.scope);
    return reply(null, dto.scope === 'others' ? 'Your other devices were signed out.' : 'Logged out.');
  }

  @ApiBearerAuth() @Get('me') @ApiOperation({ summary: 'Who am I' })
  me(@CurrentUser() user: AuthUser) {
    return this.auth.account(user.id, user.accessToken);
  }
}
