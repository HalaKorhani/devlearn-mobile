import { Controller, Delete, Get, HttpCode, Module, Param, ParseUUIDPipe, Post, Put, ServiceUnavailableException } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { AuthUser, CurrentUser } from '../auth/auth.types';
import { LearnerService } from '../learning/learner.service';
import { SupabaseService } from '../supabase/supabase.service';
import { upNextFromSteps } from '../web/learnerMap';
import { Enrollment } from '../web/types';

/** The greeting line of the website's Home page. */
export function homeMessage(active: Enrollment): string {
  if (!active.nextLessonId) {
    return active.lessonCount > 0 && active.lessonsDone >= active.lessonCount
      ? `You finished every lesson in ${active.technologyName}. Well done.`
      : `No lessons are published in ${active.technologyName} yet. Check back soon.`;
  }
  return active.lessonsDone === 0
    ? `Start ${active.technologyName} with "${active.nextLessonTitle}".`
    : `${active.lessonsDone} of ${active.lessonCount} lessons done in ${active.technologyName}. Keep going.`;
}

@ApiTags('home')
@ApiBearerAuth()
@Controller()
export class HomeController {
  constructor(
    private readonly learner: LearnerService,
    private readonly supabase: SupabaseService,
  ) {}

  @Get('home') @ApiOperation({ summary: 'Everything on the Home screen' })
  async home(@CurrentUser() user: AuthUser) {
    const profile = await this.learner.profile(user);
    const [tracks, streak, tip, articles, interview] = await Promise.all([
      this.learner.tracks(user),
      this.learner.streak(user, profile.timezone),
      this.learner.dailyTip(user),
      this.learner.articles(user),
      this.learner.nextInterview(user),
    ]);
    const [active] = tracks;
    return {
      firstName: profile.firstName,
      message: active ? homeMessage(active.enrollment) : null,
      tracks: tracks.map((t) => t.enrollment),
      upNext: active ? upNextFromSteps(active.steps) : [],
      streak,
      readiness: await this.learner.readiness(user, tracks),
      tip,
      articles,
      interview,
    };
  }

  /** Like the website, the app records at most the hour it was used, for the admin's activity report. */
  @Post('visits') @HttpCode(200) @ApiOperation({ summary: 'Note that the app is in use this hour' })
  async visit(@CurrentUser() user: AuthUser) {
    const { error } = await this.supabase.asUser(user.accessToken).rpc('record_visit', { p_source: 'app' });
    if (error) throw new ServiceUnavailableException('Could not record the visit.');
    return null;
  }

  @Put('tips/:id/save') @ApiOperation({ summary: 'Keep a "Did you know" tip' })
  async saveTip(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    const { error } = await this.supabase.asUser(user.accessToken)
      .from('concept_saves').upsert({ user_id: user.id, concept_id: id }, { onConflict: 'user_id,concept_id' });
    if (error) throw new ServiceUnavailableException('Could not save the tip. Please try again.');
    return null;
  }

  @Delete('tips/:id/save') @ApiOperation({ summary: 'Remove a saved tip' })
  async unsaveTip(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    const { error } = await this.supabase.asUser(user.accessToken)
      .from('concept_saves').delete().eq('user_id', user.id).eq('concept_id', id);
    if (error) throw new ServiceUnavailableException('Could not remove the tip. Please try again.');
    return null;
  }
}

@Module({ controllers: [HomeController], providers: [LearnerService] })
export class HomeModule {}
