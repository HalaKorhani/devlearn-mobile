import { BadRequestException, Body, Controller, Delete, Get, HttpCode, Module, Param, ParseUUIDPipe, Patch, Post, Put, UploadedFile, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { ApiBearerAuth, ApiBody, ApiConsumes, ApiOperation, ApiProperty, ApiPropertyOptional, ApiTags } from '@nestjs/swagger';
import { Throttle } from '@nestjs/throttler';
import { Transform } from 'class-transformer';
import { IsArray, IsNotEmpty, IsObject, IsOptional, IsString, MaxLength, MinLength } from 'class-validator';
import { AuthUser, CurrentUser } from '../auth/auth.types';
import { reply } from '../common/response.interceptor';
import { CvService } from './cv.service';
import { MAX_PDF_BYTES, PdfReader } from './pdf-reader';

const trim = ({ value }: { value: unknown }) => (typeof value === 'string' ? value.trim() : value);
/** AI calls cost money: a much lower limit than the rest. */
const AI = { default: { limit: 5, ttl: 60_000 } };

class NameDto {
  @ApiProperty() @Transform(trim) @IsString() @IsNotEmpty({ message: 'Give your CV a name' }) @MaxLength(100, { message: 'Keep the name under 100 characters' })
  name: string;
}

class CreateCvDto extends NameDto {
  @ApiPropertyOptional() @IsOptional() @Transform(trim) @IsString() @MaxLength(100)
  targetRole?: string;

  @ApiPropertyOptional({ description: 'Template slug' }) @IsOptional() @IsString() @MaxLength(40)
  template?: string;
}

class SaveCvDto {
  @ApiProperty({ type: Object }) @IsObject()
  cv: Record<string, unknown>;

  @ApiProperty({ description: 'updatedAt as last read' }) @IsString() @IsNotEmpty()
  updatedAt: string;
}

class TemplateDto {
  @ApiProperty() @IsString() @IsNotEmpty() @MaxLength(40)
  template: string;
}

class JobPostDto {
  @ApiProperty() @Transform(trim) @IsString() @MaxLength(150)
  jobTitle: string;

  @ApiProperty() @Transform(trim) @IsString() @MaxLength(150)
  company: string;

  @ApiProperty() @Transform(trim) @IsString() @MinLength(40, { message: 'Paste the job post first' }) @MaxLength(15000)
  jobPost: string;
}

class ReviewDto extends JobPostDto {
  @ApiProperty({ type: [Object] }) @IsArray()
  changes: unknown[];

  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(80)
  claim?: string;
}

class RewriteDto extends JobPostDto {
  @ApiProperty({ type: [String] }) @IsArray() @IsString({ each: true }) @MaxLength(80, { each: true })
  keywords: string[];

  @ApiProperty({ type: [String] }) @IsArray() @IsString({ each: true }) @MaxLength(80, { each: true })
  confirmedSkills: string[];
}

const post = (d: JobPostDto) => ({ jobTitle: d.jobTitle, company: d.company, jobPost: d.jobPost });

@ApiTags('cv')
@ApiBearerAuth()
@Controller()
export class CvController {
  constructor(private readonly cvs: CvService) {}

  @Get('cvs') @ApiOperation({ summary: 'My CVs, default first' })
  list(@CurrentUser() user: AuthUser) {
    return this.cvs.list(user);
  }

  @Get('cv-templates') @ApiOperation({ summary: 'Published templates' })
  templates(@CurrentUser() user: AuthUser) {
    return this.cvs.templates(user);
  }

  @Get('cv-tailorings') @ApiOperation({ summary: 'Earlier job tailorings' })
  history(@CurrentUser() user: AuthUser) {
    return this.cvs.history(user);
  }

  @Post('cvs') @ApiOperation({ summary: 'New CV' })
  create(@CurrentUser() user: AuthUser, @Body() dto: CreateCvDto) {
    return this.cvs.create(user, dto.name, dto.targetRole, dto.template);
  }

  @Post('cvs/import') @HttpCode(200) @Throttle(AI)
  @UseInterceptors(FileInterceptor('file', { limits: { fileSize: MAX_PDF_BYTES, files: 1 } }))
  @ApiConsumes('multipart/form-data')
  @ApiBody({ schema: { type: 'object', properties: { file: { type: 'string', format: 'binary' } } } })
  @ApiOperation({ summary: 'Make a CV from a PDF (5 MB at most)' })
  import(@CurrentUser() user: AuthUser, @UploadedFile() file?: Express.Multer.File) {
    if (!file) throw new BadRequestException('Please choose a PDF file.');
    // the file's own first bytes, not the name or the type the client claims
    if (file.buffer.subarray(0, 5).toString('latin1') !== '%PDF-') throw new BadRequestException('Please choose a PDF file.');
    // multer reads the name as latin1
    return this.cvs.import(user, file.buffer, Buffer.from(file.originalname, 'latin1').toString('utf8'));
  }

  @Get('cvs/:id') @ApiOperation({ summary: 'One CV with its ATS score' })
  get(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    return this.cvs.get(user, id);
  }

  @Put('cvs/:id') @ApiOperation({ summary: 'Save the whole CV' })
  save(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: SaveCvDto) {
    return this.cvs.save(user, id, dto.cv, dto.updatedAt);
  }

  @Patch('cvs/:id/name') @ApiOperation({ summary: 'Rename' })
  async rename(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: NameDto) {
    await this.cvs.rename(user, id, dto.name);
    return reply(null, 'Renamed.');
  }

  @Post('cvs/:id/template') @HttpCode(200) @ApiOperation({ summary: 'Change the template' })
  async template(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: TemplateDto) {
    await this.cvs.setTemplate(user, id, dto.template);
    return null;
  }

  @Post('cvs/:id/duplicate') @HttpCode(200) @ApiOperation({ summary: 'Copy' })
  async duplicate(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    await this.cvs.call(user, 'duplicate_cv', id);
    return reply(null, 'Copied.');
  }

  @Post('cvs/:id/default') @HttpCode(200) @ApiOperation({ summary: 'Make it my default CV' })
  async setDefault(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    await this.cvs.call(user, 'set_default_cv', id);
    return reply(null, 'This is now your default CV.');
  }

  @Delete('cvs/:id') @ApiOperation({ summary: 'Delete' })
  async remove(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    await this.cvs.call(user, 'delete_cv', id);
    return reply(null, 'Deleted.');
  }

  @Post('cvs/:id/tailor/analyse') @HttpCode(200) @ApiOperation({ summary: 'Match the CV against a job post' })
  analyse(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: JobPostDto) {
    return this.cvs.analyse(user, id, post(dto));
  }

  @Post('cvs/:id/tailor/review') @HttpCode(200) @ApiOperation({ summary: 'The match with the accepted suggestions' })
  review(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: ReviewDto) {
    return this.cvs.review(user, id, post(dto), dto.changes, dto.claim);
  }

  @Post('cvs/:id/tailor/ai') @HttpCode(200) @Throttle(AI) @ApiOperation({ summary: 'AI rewrites (free trial or Pro)' })
  rewrite(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: RewriteDto) {
    return this.cvs.rewrite(user, id, post(dto), dto.keywords, dto.confirmedSkills);
  }

  @Post('cvs/:id/tailor/apply') @HttpCode(200) @ApiOperation({ summary: 'Save a tailored copy' })
  apply(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: ReviewDto) {
    return this.cvs.apply(user, id, post(dto), dto.changes);
  }
}

@Module({ controllers: [CvController], providers: [CvService, PdfReader] })
export class CvModule {}
