import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { Transform, Type } from 'class-transformer';
import { IsIn, IsInt, IsOptional, IsString, IsUUID, Max, MaxLength, Min, MinLength } from 'class-validator';

const trim = ({ value }: { value: unknown }) => (typeof value === 'string' ? value.trim() : value);

export class PageDto {
  @ApiPropertyOptional({ default: 1 }) @IsOptional() @Type(() => Number) @IsInt() @Min(1)
  page: number = 1;

  @ApiPropertyOptional({ default: 50 }) @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(100)
  limit: number = 50;
}

export class TechnologiesDto extends PageDto {
  @ApiPropertyOptional() @IsOptional() @IsUUID()
  domainId?: string;

  @ApiPropertyOptional() @IsOptional() @Transform(trim) @IsString() @MaxLength(60)
  search?: string;
}

export class SearchDto {
  @ApiProperty() @Transform(trim) @IsString() @MinLength(2, { message: 'Type at least 2 letters' }) @MaxLength(60)
  q: string;
}

export class EnrollDto {
  @ApiProperty() @IsUUID()
  technologyId: string;

  @ApiProperty({ enum: ['junior', 'mid', 'senior'] }) @IsIn(['junior', 'mid', 'senior'])
  level: string;
}

export class CompleteLessonDto {
  @ApiProperty({ description: 'Seconds the lesson was open; at most two hours count' }) @IsInt() @Min(0)
  timeSpentSec: number;
}
