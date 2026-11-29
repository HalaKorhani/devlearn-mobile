import { BadRequestException, Body, Controller, ForbiddenException, Get, HttpCode, Injectable, Module, NotFoundException, Param, ParseUUIDPipe, Post, Query } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiProperty, ApiPropertyOptional, ApiTags } from '@nestjs/swagger';
import { Type } from 'class-transformer';
import { IsInt, IsOptional, IsUUID, Max, Min } from 'class-validator';
import { AuthUser, CurrentUser } from '../auth/auth.types';
import { must, one } from '../common/db';
import { SupabaseService } from '../supabase/supabase.service';
import { Leaderboard } from '../web/leaderboard';
import { QuizAttempt, quizErrorMessage, secondsLeft, toQuizAnswer, toQuizAttempt, toQuizFinish, toQuizResult } from '../web/quizMap';

class AnswerDto {
  @ApiProperty() @IsUUID()
  questionId: string;

  @ApiProperty() @IsUUID()
  optionId: string;
}

class LeaderboardDto {
  @ApiPropertyOptional({ default: 10 }) @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(50)
  limit: number = 10;
}

/**
 * Topic quizzes. Picking questions, grading, attempt limits, the time limit and ownership of an attempt are all decided by
 * the database functions, which run as the caller.
 */
@Injectable()
export class QuizService {
  constructor(private readonly supabase: SupabaseService) {}

  /** The quiz's details and whether the learner has opened it by finishing every lesson of the topic. */
  async quiz(user: AuthUser, id: string) {
    const db = this.supabase.asUser(user.accessToken);
    const row = must<{ id: string; topic_id: string; pass_mark: number; questions_shown: number; time_limit_sec: number | null; topic: unknown } | null>(
      'quiz',
      await db.from('quizzes').select('id, topic_id, pass_mark, questions_shown, time_limit_sec, topic:topics(name, technology:technologies(slug))').eq('id', id).maybeSingle(),
      null,
    );
    if (!row) throw new NotFoundException('This quiz is not available.');
    const lessons = must<Array<{ id: string }>>('lessons', await db.from('lessons').select('id').eq('topic_id', row.topic_id).eq('status', 'published').eq('content_state', 'filled'), []);
    const [done, attempts] = await Promise.all([
      lessons.length
        ? db.from('lesson_progress').select('lesson_id').eq('user_id', user.id).eq('status', 'completed').in('lesson_id', lessons.map((l) => l.id))
        : Promise.resolve({ data: [], error: null }),
      db.from('quiz_attempts').select('score_pct').eq('user_id', user.id).eq('quiz_id', id).not('submitted_at', 'is', null).not('score_pct', 'is', null),
    ]);
    const scores = must<Array<{ score_pct: number }>>('scores', attempts, []).map((a) => Number(a.score_pct));
    const topic = one(row.topic as { name: string; technology: unknown } | null);
    return {
      id: row.id,
      title: topic?.name ? `Topic quiz · ${topic.name}` : 'Topic quiz',
      trackSlug: one(topic?.technology as { slug: string } | null)?.slug ?? null,
      questionCount: row.questions_shown,
      passMark: row.pass_mark,
      timeLimitSec: row.time_limit_sec ?? 0,
      unlocked: lessons.length > 0 && must<Array<{ lesson_id: string }>>('progress', done, []).length >= lessons.length,
      bestScore: scores.length ? Math.max(...scores) : null,
    };
  }

  /** Starts an attempt, or resumes the open one with the answers already given. */
  async start(user: AuthUser, quizId: string) {
    // the same lock as the website's quiz page, enforced here because the app cannot be trusted to keep it
    if (!(await this.quiz(user, quizId)).unlocked) {
      throw new ForbiddenException('Finish every lesson in this topic first, then the quiz opens.');
    }
    const attempt = await this.call(user, 'start_quiz_attempt', { p_quiz_id: quizId }, toQuizAttempt);
    return this.withClock(attempt);
  }

  /** The time left is worked out here, so a phone with a wrong clock cannot shorten or stretch the quiz. */
  private withClock(attempt: QuizAttempt) {
    return { ...attempt, secondsLeft: secondsLeft(attempt, Date.now()) };
  }

  answer(user: AuthUser, attemptId: string, dto: AnswerDto) {
    return this.call(user, 'answer_quiz_question', { p_attempt_id: attemptId, p_question_id: dto.questionId, p_option_id: dto.optionId }, toQuizAnswer);
  }

  finish(user: AuthUser, attemptId: string) {
    return this.call(user, 'finish_quiz_attempt', { p_attempt_id: attemptId }, toQuizFinish);
  }

  async review(user: AuthUser, quizId: string) {
    const quiz = await this.quiz(user, quizId);
    const { data, error } = await this.supabase.asUser(user.accessToken).rpc('quiz_attempt_review', { p_quiz_id: quizId });
    if (error) throw new BadRequestException(quizErrorMessage(error.message));
    const result = toQuizResult(data, quizId, quiz.trackSlug ?? undefined);
    if (!result) throw new NotFoundException('You have not finished this quiz yet.');
    return { ...result, title: quiz.title };
  }

  async leaderboard(user: AuthUser, quizId: string, limit: number) {
    const { data, error } = await this.supabase.asUser(user.accessToken).rpc('quiz_leaderboard', { p_quiz_id: quizId, p_limit: limit });
    if (error) throw new BadRequestException(quizErrorMessage(error.message));
    return data as Leaderboard;
  }

  private async call<T>(user: AuthUser, fn: string, args: Record<string, unknown>, map: (raw: unknown) => T | null): Promise<T> {
    const { data, error } = await this.supabase.asUser(user.accessToken).rpc(fn, args);
    if (error) throw new BadRequestException(quizErrorMessage(error.message));
    const value = map(data);
    if (value === null) throw new BadRequestException(quizErrorMessage(undefined));
    return value;
  }
}

@ApiTags('quizzes')
@ApiBearerAuth()
@Controller()
export class QuizController {
  constructor(private readonly quizzes: QuizService) {}

  @Get('quizzes/:id') @ApiOperation({ summary: 'A topic quiz and my best score' })
  quiz(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    return this.quizzes.quiz(user, id);
  }

  @Post('quizzes/:id/attempts') @HttpCode(200) @ApiOperation({ summary: 'Start or resume an attempt' })
  start(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    return this.quizzes.start(user, id);
  }

  @Post('attempts/:id/answers') @HttpCode(200) @ApiOperation({ summary: 'Check one answer' })
  answer(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: AnswerDto) {
    return this.quizzes.answer(user, id, dto);
  }

  @Post('attempts/:id/finish') @HttpCode(200) @ApiOperation({ summary: 'Finish and score an attempt' })
  finish(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    return this.quizzes.finish(user, id);
  }

  @Get('quizzes/:id/review') @ApiOperation({ summary: 'My latest finished attempt, explained' })
  review(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    return this.quizzes.review(user, id);
  }

  @Get('quizzes/:id/leaderboard') @ApiOperation({ summary: 'Top learners on this quiz and my place' })
  leaderboard(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Query() query: LeaderboardDto) {
    return this.quizzes.leaderboard(user, id, query.limit);
  }
}

@Module({ controllers: [QuizController], providers: [QuizService] })
export class QuizModule {}
