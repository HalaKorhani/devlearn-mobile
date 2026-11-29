import { Body, Controller, Get, Patch } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { AuthUser, CurrentUser } from '../auth/auth.types';
import { reply } from '../common/response.interceptor';
import { UpdateProfileDto } from './profile.dto';
import { ProfileService } from './profile.service';

/** Always the caller's own profile: there is no id in the path, so nobody can ask for someone else's. */
@ApiTags('profile')
@ApiBearerAuth()
@Controller('profile')
export class ProfileController {
  constructor(private readonly profiles: ProfileService) {}

  @Get() @ApiOperation({ summary: 'My profile and learning preferences' })
  get(@CurrentUser() user: AuthUser) {
    return this.profiles.get(user);
  }

  @Patch() @ApiOperation({ summary: 'Change my profile' })
  async update(@CurrentUser() user: AuthUser, @Body() dto: UpdateProfileDto) {
    return reply(await this.profiles.update(user, dto), 'Profile saved.');
  }
}
