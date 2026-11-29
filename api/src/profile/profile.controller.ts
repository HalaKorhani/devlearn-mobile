import { BadRequestException, Body, Controller, Get, HttpCode, Patch, Post, UploadedFile, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { AVATAR_MAX_BYTES, avatarProblem } from '../web/avatar';
import { ApiBearerAuth, ApiBody, ApiConsumes, ApiOperation, ApiTags } from '@nestjs/swagger';
import { AuthUser, CurrentUser } from '../auth/auth.types';
import { reply } from '../common/response.interceptor';
import { UpdateProfileDto } from './profile.dto';
import { ProfileService } from './profile.service';

/** The kind of image, from the file's own first bytes (never from the name or the type the client claims). */
export function imageType(b: Buffer): string {
  if (b.length > 3 && b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return 'image/jpeg';
  if (b.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))) return 'image/png';
  if (b.subarray(0, 4).toString('latin1') === 'RIFF' && b.subarray(8, 12).toString('latin1') === 'WEBP') return 'image/webp';
  return '';
}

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

  @Post('avatar') @HttpCode(200)
  @UseInterceptors(FileInterceptor('file', { limits: { fileSize: AVATAR_MAX_BYTES, files: 1 } }))
  @ApiConsumes('multipart/form-data')
  @ApiBody({ schema: { type: 'object', properties: { file: { type: 'string', format: 'binary' } } } })
  @ApiOperation({ summary: 'Change my picture (JPG, PNG or WebP, 2 MB at most)' })
  async avatar(@CurrentUser() user: AuthUser, @UploadedFile() file?: Express.Multer.File) {
    if (!file) throw new BadRequestException('Choose a picture.');
    const type = imageType(file.buffer);
    const problem = avatarProblem({ type, size: file.size });
    if (problem) throw new BadRequestException(problem);
    return reply(await this.profiles.setAvatar(user, file.buffer, type), 'Photo updated.');
  }

  @Patch() @ApiOperation({ summary: 'Change my profile' })
  async update(@CurrentUser() user: AuthUser, @Body() dto: UpdateProfileDto) {
    return reply(await this.profiles.update(user, dto), 'Profile saved.');
  }
}
