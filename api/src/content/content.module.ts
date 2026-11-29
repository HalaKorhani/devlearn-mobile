import { Body, Controller, Get, HttpCode, Module, Param, ParseUUIDPipe, Post, Query } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { AuthUser, CurrentUser } from '../auth/auth.types';
import { reply } from '../common/response.interceptor';
import { CompleteLessonDto, EnrollDto, SearchDto, TechnologiesDto } from './content.dto';
import { ContentService } from './content.service';

@ApiTags('learning')
@ApiBearerAuth()
@Controller()
export class ContentController {
  constructor(private readonly content: ContentService) {}

  @Get('domains') @ApiOperation({ summary: 'Domains with their technology counts' })
  domains(@CurrentUser() user: AuthUser) {
    return this.content.domains(user);
  }

  @Get('technologies') @ApiOperation({ summary: 'Published technologies, filtered and paged' })
  technologies(@CurrentUser() user: AuthUser, @Query() query: TechnologiesDto) {
    return this.content.technologies(user, query);
  }

  @Get('technologies/:slug') @ApiOperation({ summary: 'A technology: outline for my level and the level tracks' })
  technology(@CurrentUser() user: AuthUser, @Param('slug') slug: string) {
    return this.content.technology(user, slug);
  }

  @Post('enrollments') @HttpCode(200) @ApiOperation({ summary: 'Enroll, or switch level (progress is kept)' })
  async enroll(@CurrentUser() user: AuthUser, @Body() dto: EnrollDto) {
    await this.content.enroll(user, dto.technologyId, dto.level);
    return reply(null, 'Your track is set.');
  }

  @Get('search') @ApiOperation({ summary: 'Search technologies, topics and lessons' })
  search(@CurrentUser() user: AuthUser, @Query() query: SearchDto) {
    return this.content.search(user, query.q);
  }

  @Get('topics/:id') @ApiOperation({ summary: 'A topic with its lessons and quiz' })
  topic(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    return this.content.topic(user, id);
  }

  @Get('lessons/:id') @ApiOperation({ summary: 'A lesson to read' })
  lesson(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    return this.content.lesson(user, id);
  }

  @Post('lessons/:id/complete') @HttpCode(200) @ApiOperation({ summary: 'Mark a lesson complete' })
  async complete(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: CompleteLessonDto) {
    await this.content.complete(user, id, dto.timeSpentSec);
    return reply(null, 'Lesson completed.');
  }
}

@Module({ controllers: [ContentController], providers: [ContentService] })
export class ContentModule {}
