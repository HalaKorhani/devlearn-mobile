import { Body, Controller, Get, HttpCode, HttpException, Module, NotFoundException, Param, ParseUUIDPipe, Post, Put, ServiceUnavailableException } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiProperty, ApiTags } from '@nestjs/swagger';
import { Throttle } from '@nestjs/throttler';
import { Transform } from 'class-transformer';
import { IsBoolean, IsNotEmpty, IsString, MaxLength, ValidateIf } from 'class-validator';
import { AuthUser, CurrentUser } from '../auth/auth.types';
import { must } from '../common/db';
import { SupabaseService } from '../supabase/supabase.service';
import { TutorStatus } from '../web/tutorStatus';

class QuestionDto {
  @ApiProperty()
  @Transform(({ value }) => (typeof value === 'string' ? value.trim() : value))
  @IsString() @IsNotEmpty({ message: 'Write your question first' }) @MaxLength(2000)
  question: string;
}

class RatingDto {
  @ApiProperty({ type: Boolean, nullable: true, description: 'null removes the rating' })
  @ValidateIf((o: RatingDto) => o.helpful !== null) @IsBoolean()
  helpful: boolean | null;
}

interface MessageRow {
  id: string;
  role: string;
  content: string;
  helpful: boolean | null;
  created_at: string;
}

const toMessage = (r: MessageRow) => ({ id: r.id, role: r.role === 'user' ? 'user' : 'assistant', content: r.content, helpful: r.helpful, createdAt: r.created_at });

/**
 * The AI tutor inside a lesson. Answering, the free and daily limits and the AI budget all live in the website's
 * tutor-ask Edge Function, which the API calls as the learner. No AI key is needed here.
 */
@ApiTags('tutor')
@ApiBearerAuth()
@Controller()
export class TutorController {
  constructor(private readonly supabase: SupabaseService) {}

  @Get('lessons/:id/tutor') @ApiOperation({ summary: 'How many questions are left, and this lesson’s conversation' })
  async thread(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) lessonId: string) {
    const db = this.supabase.asUser(user.accessToken);
    const [status, conversation] = await Promise.all([
      db.rpc('tutor_status'),
      db.from('tutor_conversations').select('id').eq('user_id', user.id).eq('lesson_id', lessonId).order('created_at', { ascending: false }).limit(1).maybeSingle(),
    ]);
    const found = must<{ id: string } | null>('conversation', conversation, null);
    const rows = found
      ? must<MessageRow[]>('messages', await db.from('tutor_messages').select('id, role, content, helpful, created_at').eq('conversation_id', found.id).order('created_at').limit(100), [])
      : [];
    return { status: must<TutorStatus | null>('tutor status', status, null), messages: rows.map(toMessage) };
  }

  @Post('lessons/:id/tutor') @HttpCode(200) @Throttle({ default: { limit: 10, ttl: 60_000 } })
  @ApiOperation({ summary: 'Ask the tutor about this lesson' })
  async ask(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) lessonId: string, @Body() dto: QuestionDto) {
    const { data, error } = await this.supabase.asUser(user.accessToken).functions.invoke('tutor-ask', {
      body: { lesson_id: lessonId, question: dto.question },
      headers: { Authorization: `Bearer ${user.accessToken}` },
    });
    if (error) {
      // the function answers { error, message }: pass its words and status on
      const response = (error as { context?: Response }).context;
      const body = (await response?.json?.().catch(() => ({}))) as { message?: string } | undefined;
      if (response && body?.message) throw new HttpException(body.message, response.status === 401 ? 503 : response.status);
      throw new ServiceUnavailableException('The tutor could not answer just now. Please try again.');
    }
    const res = data as { question: MessageRow; answer: MessageRow; status: TutorStatus };
    return { question: toMessage(res.question), answer: toMessage(res.answer), status: res.status };
  }

  @Put('tutor/messages/:id/rating') @ApiOperation({ summary: 'Was this answer helpful?' })
  async rate(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: RatingDto) {
    // row level security lets a learner update only messages of their own conversations
    const { data, error } = await this.supabase.asUser(user.accessToken).from('tutor_messages').update({ helpful: dto.helpful }).eq('id', id).select('id');
    if (error) throw new ServiceUnavailableException('Could not save your rating. Please try again.');
    if (!data?.length) throw new NotFoundException('This message was not found.');
    return null;
  }
}

@Module({ controllers: [TutorController] })
export class TutorModule {}
