import { BadRequestException, Body, Controller, Delete, Get, HttpCode, Module, NotFoundException, Post, Put, ServiceUnavailableException } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiProperty, ApiTags } from '@nestjs/swagger';
import { IsBoolean, IsIn, IsString, Matches, MaxLength } from 'class-validator';
import { AuthUser, CurrentUser } from '../auth/auth.types';
import { must } from '../common/db';
import { reply } from '../common/response.interceptor';
import { SupabaseService } from '../supabase/supabase.service';
import { NotificationPrefRow, NotificationTemplateRow, toNotificationSettings } from '../web/learnerMap';

class TokenDto {
  @ApiProperty({ description: 'Firebase registration token' })
  @IsString() @Matches(/^[A-Za-z0-9_:.-]{40,4096}$/, { message: 'Invalid push token' })
  token: string;
}

class DeviceDto extends TokenDto {
  @ApiProperty({ enum: ['android', 'ios'] }) @IsIn(['android', 'ios'])
  platform: string;
}

class PreferenceDto {
  @ApiProperty() @IsString() @MaxLength(80)
  key: string;

  @ApiProperty() @IsBoolean()
  enabled: boolean;
}

/**
 * Push notifications. Phones are stored in the website's push_tokens table through its own functions, and the website's
 * scheduled push-send function sends to them; nothing is sent from here.
 */
@ApiTags('notifications')
@ApiBearerAuth()
@Controller()
export class NotificationsController {
  constructor(private readonly supabase: SupabaseService) {}

  @Post('devices/register') @HttpCode(200) @ApiOperation({ summary: 'Send notifications to this phone' })
  async register(@CurrentUser() user: AuthUser, @Body() dto: DeviceDto) {
    const { error } = await this.supabase.asUser(user.accessToken).rpc('register_push_token', { p_token: dto.token, p_platform: dto.platform, p_user_agent: 'DevLearn app' });
    if (error) throw new ServiceUnavailableException('Could not turn on notifications. Please try again.');
    return null;
  }

  @Delete('devices') @ApiOperation({ summary: 'Stop sending to this phone' })
  async remove(@CurrentUser() user: AuthUser, @Body() dto: TokenDto) {
    const { error } = await this.supabase.asUser(user.accessToken).rpc('remove_push_device', { p_endpoint: dto.token });
    if (error) throw new ServiceUnavailableException('Could not turn off notifications. Please try again.');
    return null;
  }

  @Get('settings/notifications') @ApiOperation({ summary: 'The messages I can switch on or off' })
  async settings(@CurrentUser() user: AuthUser) {
    const db = this.supabase.asUser(user.accessToken);
    const [templates, prefs] = await Promise.all([
      db.from('notification_templates').select('key, name, channels, send_time, enabled').eq('enabled', true).order('name'),
      db.from('notification_prefs').select('template_key, enabled').eq('user_id', user.id),
    ]);
    return toNotificationSettings(must<NotificationTemplateRow[]>('templates', templates, []), must<NotificationPrefRow[]>('preferences', prefs, []));
  }

  @Put('settings/notifications') @ApiOperation({ summary: 'Switch one message on or off' })
  async save(@CurrentUser() user: AuthUser, @Body() dto: PreferenceDto) {
    const db = this.supabase.asUser(user.accessToken);
    const known = must<Array<{ key: string }>>('templates', await db.from('notification_templates').select('key').eq('key', dto.key).eq('enabled', true), []);
    if (!known.length) throw new NotFoundException('This notification is not available.');
    const { error } = await db.from('notification_prefs').upsert({ user_id: user.id, template_key: dto.key, enabled: dto.enabled }, { onConflict: 'user_id,template_key' });
    if (error) throw new BadRequestException('Could not save your choice. Please try again.');
    return reply(null, 'Saved.');
  }
}

@Module({ controllers: [NotificationsController] })
export class NotificationsModule {}
