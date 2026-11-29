import { BadRequestException, Body, Controller, Get, HttpCode, Module, Post, Query, ServiceUnavailableException } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiProperty, ApiTags } from '@nestjs/swagger';
import { Transform } from 'class-transformer';
import { ArrayMaxSize, ArrayMinSize, ArrayUnique, IsArray, IsIn, IsInt, IsUUID, Max, Min } from 'class-validator';
import { AuthUser, CurrentUser } from '../auth/auth.types';
import { must } from '../common/db';
import { reply } from '../common/response.interceptor';
import { enrollErrorMessage } from '../content/content.service';
import { SupabaseService } from '../supabase/supabase.service';
import { DomainRow } from '../web/contentMap';
import { loadTrackPreviews } from '../web/trackPreview';
import { lessonsPerLevel } from '../web/trackSize';

/** The ids stored in learning_prefs.goals (the website's src/config/goals.ts). */
export const GOAL_IDS = ['first_job', 'switch', 'interview', 'side_project', 'freelance', 'promotion'];

class PreviewDto {
  @ApiProperty({ description: 'Comma separated' })
  @Transform(({ value }) => (typeof value === 'string' ? value.split(',').filter(Boolean) : value))
  @IsArray() @ArrayMinSize(1) @ArrayMaxSize(20) @IsUUID(undefined, { each: true })
  technologyIds: string[];
}

class OnboardingDto {
  @ApiProperty({ enum: ['student', 'junior', 'mid', 'senior'] })
  @IsIn(['student', 'junior', 'mid', 'senior'], { message: 'Pick your level' })
  level: string;

  @ApiProperty({ minimum: 1, maximum: 4 }) @IsInt() @Min(1) @Max(4)
  sessionsPerDay: number;

  @ApiProperty({ enum: GOAL_IDS, isArray: true }) @IsArray() @ArrayUnique() @IsIn(GOAL_IDS, { each: true })
  goals: string[];

  @ApiProperty({ type: [String] })
  @IsArray() @ArrayMinSize(1, { message: 'Pick at least one technology' }) @ArrayMaxSize(20) @ArrayUnique() @IsUUID(undefined, { each: true })
  technologyIds: string[];
}

@ApiTags('onboarding')
@ApiBearerAuth()
@Controller('onboarding')
export class OnboardingController {
  constructor(private readonly supabase: SupabaseService) {}

  /** As the website's picker: technologies with their published lessons per level, and the domains that have any. */
  @Get('catalog') @ApiOperation({ summary: 'What a new learner can choose from' })
  async catalog(@CurrentUser() user: AuthUser) {
    const db = this.supabase.asUser(user.accessToken);
    const [domains, techs, topics] = await Promise.all([
      db.from('domains').select('id, name, slug, icon, description').eq('visible', true).order('sort_order'),
      db.from('technologies').select('id, domain_id, name, slug, subtitle').eq('status', 'published').order('sort_order'),
      db.from('topics').select('technology_id, level, lessons(status)').eq('status', 'published'),
    ]);
    const perTech = new Map<string, Array<{ level: string; lessons: number }>>();
    for (const t of must<Array<{ technology_id: string; level: string; lessons: Array<{ status: string }> | null }>>('catalog topics', topics, [])) {
      const lessons = (t.lessons ?? []).filter((l) => l.status === 'published').length;
      perTech.set(t.technology_id, [...(perTech.get(t.technology_id) ?? []), { level: t.level, lessons }]);
    }
    const technologies = must<Array<{ id: string; domain_id: string; name: string; slug: string; subtitle: string | null }>>('catalog technologies', techs, [])
      .map((t) => ({ id: t.id, domainId: t.domain_id, name: t.name, slug: t.slug, subtitle: t.subtitle ?? '', levelLessons: lessonsPerLevel(perTech.get(t.id) ?? []) }));
    return {
      domains: must<DomainRow[]>('catalog domains', domains, [])
        .map((d) => ({ id: d.id, name: d.name }))
        .filter((d) => technologies.some((t) => t.domainId === d.id)),
      technologies,
    };
  }

  @Get('preview') @ApiOperation({ summary: 'The level tracks of the chosen technologies' })
  async preview(@CurrentUser() user: AuthUser, @Query() query: PreviewDto) {
    try {
      return await loadTrackPreviews(this.supabase.asUser(user.accessToken), query.technologyIds);
    } catch {
      throw new ServiceUnavailableException('Could not load this. Please try again.');
    }
  }

  @Post() @HttpCode(200) @ApiOperation({ summary: 'Save level, pace, goals and starting tracks' })
  async complete(@CurrentUser() user: AuthUser, @Body() dto: OnboardingDto) {
    const { error } = await this.supabase.asUser(user.accessToken).rpc('complete_onboarding', {
      p_level: dto.level,
      p_sessions_per_day: dto.sessionsPerDay,
      p_goals: dto.goals,
      p_technology_ids: dto.technologyIds,
    });
    if (error) {
      const message = error.message.includes('track_not_available') ? enrollErrorMessage(error.message) : 'We could not save your choices. Please try again.';
      throw new BadRequestException(message);
    }
    return reply(null, 'You are all set.');
  }
}

@Module({ controllers: [OnboardingController] })
export class OnboardingModule {}
