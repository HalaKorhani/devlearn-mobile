import { ApiPropertyOptional } from '@nestjs/swagger';
import { Transform } from 'class-transformer';
import { IsBoolean, IsIn, IsNotEmpty, IsString, Matches, MaxLength, ValidateIf } from 'class-validator';

const trim = ({ value }: { value: unknown }) => (typeof value === 'string' ? value.trim() : value);
/** Optional means "may be left out"; an explicit null is still checked (and refused). */
const sent = (key: string) => ValidateIf((o: Record<string, unknown>) => o[key] !== undefined);

export const GENDERS = ['female', 'male', 'other', 'prefer_not_to_say'];
export const LANGUAGES = ['en', 'ar', 'fr'];

/** Only the fields that are sent change. An empty gender or country clears it. */
export class UpdateProfileDto {
  @ApiPropertyOptional()
  @sent('firstName') @Transform(trim) @IsString() @IsNotEmpty({ message: 'Enter your first name' })
  @MaxLength(60, { message: 'Keep it under 60 characters' })
  firstName?: string;

  @ApiPropertyOptional()
  @sent('lastName') @Transform(trim) @IsString() @MaxLength(60, { message: 'Keep it under 60 characters' })
  lastName?: string;

  @ApiPropertyOptional({ example: 'Asia/Beirut' })
  @sent('timezone') @IsString() @MaxLength(64)
  timezone?: string;

  @ApiPropertyOptional({ enum: LANGUAGES })
  @sent('language') @IsIn(LANGUAGES)
  language?: string;

  @ApiPropertyOptional({ enum: [...GENDERS, ''] })
  @sent('gender') @IsIn([...GENDERS, ''])
  gender?: string;

  @ApiPropertyOptional({ description: 'Show me in quiz rankings' })
  @sent('showInRankings') @IsBoolean()
  showInRankings?: boolean;

  @ApiPropertyOptional({ example: 'LB' })
  @sent('country') @Matches(/^([A-Z]{2})?$/, { message: 'Country must be a two-letter code' })
  country?: string;
}
