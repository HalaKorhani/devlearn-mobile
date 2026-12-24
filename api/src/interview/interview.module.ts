import { BadRequestException, Body, Controller, Delete, Get, HttpCode, Module, Param, ParseUUIDPipe, Post, Put, UploadedFile, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { ApiBearerAuth, ApiConsumes, ApiOperation, ApiProperty, ApiPropertyOptional, ApiTags } from '@nestjs/swagger';
import { Throttle } from '@nestjs/throttler';
import { Transform, Type } from 'class-transformer';
import { ArrayMinSize, ArrayUnique, IsArray, IsBoolean, IsIn, IsInt, IsNotEmpty, IsObject, IsOptional, IsString, IsUUID, Matches, Max, MaxLength, Min, MinLength, ValidateIf } from 'class-validator';
import { AuthUser, CurrentUser } from '../auth/auth.types';
import { reply } from '../common/response.interceptor';
import { INTERVIEWER_LINES, InterviewerLine } from '../web/interview/voiceInterview';
import { InterviewService } from './interview.service';

const trim = ({ value }: { value: unknown }) => (typeof value === 'string' ? value.trim() : value);
/** Each of these is an AI call that costs money. */
const PLAN_AI = { default: { limit: 3, ttl: 60_000 } };
const AI = { default: { limit: 20, ttl: 60_000 } };
const VOICE = { default: { limit: 40, ttl: 60_000 } };

class WhenDto {
  @ApiProperty({ example: '2026-12-15' }) @Matches(/^\d{4}-\d{2}-\d{2}$/, { message: 'Pick the date of your interview.' })
  date: string;

  @ApiProperty({ example: '10:00' }) @Matches(/^([01]\d|2[0-3]):[0-5]\d$/, { message: 'Pick the time of your interview.' })
  time: string;

  @ApiProperty({ example: 'Asia/Beirut' }) @IsString() @MaxLength(64)
  timezone: string;

  @ApiProperty({ description: '{ "mon": [{ "from": "18:00", "to": "20:00" }] }' }) @IsObject()
  availability: Record<string, unknown>;
}

class PreviewDto extends WhenDto {
  @ApiPropertyOptional() @IsOptional() @IsUUID()
  planId?: string;
}

class RebuildDto extends WhenDto {
  @ApiProperty() @IsBoolean()
  linkLessons: boolean;
}

class CreatePlanDto extends RebuildDto {
  @ApiProperty() @Transform(trim) @IsString()
  @MinLength(200, { message: 'Paste the full job post (at least 200 characters).' })
  @MaxLength(8000, { message: 'Keep it under 8,000 characters.' })
  jobPost: string;

  @ApiProperty() @Transform(trim) @IsString() @MaxLength(120)
  jobTitle: string;

  @ApiProperty() @Transform(trim) @IsString() @MaxLength(120)
  company: string;

  @ApiProperty({ enum: ['technical', 'behavioral', 'hr'], isArray: true })
  @IsArray() @ArrayMinSize(1, { message: 'Pick at least one interview type.' }) @ArrayUnique() @IsIn(['technical', 'behavioral', 'hr'], { each: true })
  interviewTypes: string[];
}

class AnswerDto {
  @ApiProperty() @Transform(trim) @IsString() @IsNotEmpty({ message: 'Write an answer first.' }) @MaxLength(8000, { message: 'Keep it under 8,000 characters.' })
  text: string;

  @ApiProperty() @IsInt() @Min(0) @Max(3600)
  durationSec: number;

  @ApiPropertyOptional({ description: 'How a spoken answer sounded, as the transcription returned it. Marks the answer as spoken.' })
  @IsOptional() @IsObject()
  delivery?: Record<string, unknown>;
}

class SpeakDto {
  @ApiPropertyOptional({ description: 'One of my questions, or leave it out and give a phrase' }) @ValidateIf((o: SpeakDto) => o.phrase === undefined) @IsUUID()
  questionId?: string;

  @ApiPropertyOptional({ enum: Object.keys(INTERVIEWER_LINES) }) @IsOptional() @IsIn(Object.keys(INTERVIEWER_LINES))
  phrase?: InterviewerLine;
}

/** Sent as a form, so numbers arrive as text. */
class RecordingDto {
  @ApiProperty() @Type(() => Number) @IsInt() @Min(1) @Max(180, { message: 'Keep each answer under 3 minutes.' })
  durationSec: number;

  @ApiProperty() @IsString() @MaxLength(4000)
  question: string;

  @ApiProperty({ description: 'One character for each 100 ms: 1 when a voice was heard, 0 when silent' }) @Matches(/^[01]{0,2000}$/)
  speech: string;
}

class RatingDto {
  @ApiProperty({ enum: ['nailed', 'partly', 'practice'] }) @IsIn(['nailed', 'partly', 'practice'])
  rating: string;
}

class OutcomeDto {
  @ApiProperty({ nullable: true, enum: ['offer', 'next_round', 'rejected', 'waiting'] })
  @ValidateIf((o: OutcomeDto) => o.outcome !== null) @IsIn(['offer', 'next_round', 'rejected', 'waiting'])
  outcome: string | null;

  @ApiProperty() @Transform(trim) @IsString() @MaxLength(1000)
  note: string;
}

@ApiTags('interview')
@ApiBearerAuth()
@Controller('interview')
export class InterviewController {
  constructor(private readonly interviews: InterviewService) {}

  @Get('plans') @ApiOperation({ summary: 'My interviews' })
  list(@CurrentUser() user: AuthUser) {
    return this.interviews.list(user);
  }

  @Post('preview') @HttpCode(200) @ApiOperation({ summary: 'How many sessions these free hours give' })
  preview(@CurrentUser() user: AuthUser, @Body() dto: PreviewDto) {
    return this.interviews.preview(user, dto, dto.availability, dto.planId);
  }

  @Post('plans') @Throttle(PLAN_AI) @ApiOperation({ summary: 'Make a plan from a job post (takes a minute or two)' })
  create(@CurrentUser() user: AuthUser, @Body() dto: CreatePlanDto) {
    return this.interviews.create(user, dto);
  }

  @Get('plans/:id') @ApiOperation({ summary: 'One plan with its sessions' })
  plan(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    return this.interviews.plan(user, id);
  }

  @Put('plans/:id') @Throttle(PLAN_AI) @ApiOperation({ summary: 'Change the date or free hours' })
  async rebuild(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: RebuildDto) {
    await this.interviews.rebuild(user, id, dto);
    return reply(null, 'Your plan was updated.');
  }

  @Delete('plans/:id') @ApiOperation({ summary: 'Delete a plan' })
  async remove(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    await this.interviews.remove(user, id);
    return reply(null, 'Deleted.');
  }

  @Put('plans/:id/outcome') @ApiOperation({ summary: 'How the interview went' })
  async outcome(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: OutcomeDto) {
    await this.interviews.outcome(user, id, dto.outcome, dto.note);
    return reply(null, 'Saved.');
  }

  @Get('plans/:id/top-questions') @ApiOperation({ summary: 'The most likely questions' })
  top(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    return this.interviews.topQuestions(user, id);
  }

  @Get('sessions/:id') @ApiOperation({ summary: 'One practice session' })
  session(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    return this.interviews.sessionView(user, id);
  }

  @Post('sessions/:id/prepare') @HttpCode(200) @Throttle(AI) @ApiOperation({ summary: 'Write the session’s questions' })
  async prepare(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    await this.interviews.prepare(user, id);
    return null;
  }

  @Post('sessions/:id/finish') @HttpCode(200) @ApiOperation({ summary: 'Mark the session done' })
  async finish(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    await this.interviews.finish(user, id);
    return reply(null, 'Session done.');
  }

  @Post('questions/:id/answers') @ApiOperation({ summary: 'Save an answer' })
  answer(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: AnswerDto) {
    return this.interviews.saveAnswer(user, id, dto.text, dto.durationSec, dto.delivery);
  }

  @Get('voice') @ApiOperation({ summary: 'What I may do by voice, and the seconds left today' })
  voice(@CurrentUser() user: AuthUser) {
    return this.interviews.voiceAccess(user);
  }

  @Post('voice/speak') @HttpCode(200) @Throttle(VOICE) @ApiOperation({ summary: 'The interviewer’s voice for a question or a fixed line' })
  speak(@CurrentUser() user: AuthUser, @Body() dto: SpeakDto) {
    return this.interviews.speak(user, dto.phrase ? { phrase: dto.phrase } : { questionId: dto.questionId! });
  }

  @Post('voice/transcribe') @HttpCode(200) @Throttle(VOICE)
  @UseInterceptors(FileInterceptor('audio', { limits: { fileSize: 10 * 1024 * 1024, files: 1 } }))
  @ApiConsumes('multipart/form-data') @ApiOperation({ summary: 'A recorded answer to text, with how it sounded. The recording is not kept.' })
  transcribe(@CurrentUser() user: AuthUser, @Body() dto: RecordingDto, @UploadedFile() audio?: Express.Multer.File) {
    if (!audio?.size) throw new BadRequestException('No recording was received. Please record your answer again.');
    return this.interviews.transcribe(user, audio.buffer, dto);
  }

  @Post('answers/:id/score') @HttpCode(200) @Throttle(AI) @ApiOperation({ summary: 'AI score and why' })
  score(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    return this.interviews.score(user, id);
  }

  @Put('answers/:id/rating') @ApiOperation({ summary: 'My own rating of an answer' })
  async rate(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: RatingDto) {
    await this.interviews.rate(user, id, dto.rating);
    return null;
  }
}

@Module({ controllers: [InterviewController], providers: [InterviewService] })
export class InterviewModule {}
