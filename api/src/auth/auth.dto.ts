import { ApiProperty } from '@nestjs/swagger';
import { Transform } from 'class-transformer';
import { IsEmail, IsIn, IsNotEmpty, IsString, Matches, MaxLength, MinLength } from 'class-validator';

export const PASSWORD_MIN = 8;
const trim = ({ value }: { value: unknown }) => (typeof value === 'string' ? value.trim() : value);

export class EmailDto {
  @ApiProperty({ example: 'you@example.com' })
  @Transform(trim)
  @IsEmail({}, { message: 'Enter a valid email address' })
  email: string;
}

export class LoginDto extends EmailDto {
  @ApiProperty()
  @IsString()
  @IsNotEmpty({ message: 'Enter your password' })
  @MaxLength(72)
  password: string;
}

export class RegisterDto extends EmailDto {
  @ApiProperty({ minLength: PASSWORD_MIN })
  @IsString()
  @MinLength(PASSWORD_MIN, { message: `Password must be at least ${PASSWORD_MIN} characters.` })
  @MaxLength(72)
  password: string;

  @ApiProperty()
  @Transform(trim)
  @IsString()
  @IsNotEmpty({ message: 'Enter your first name' })
  @MaxLength(60, { message: 'Keep it under 60 characters' })
  firstName: string;

  @ApiProperty({ required: false })
  @Transform(trim)
  @IsString()
  @MaxLength(60, { message: 'Keep it under 60 characters' })
  lastName: string = '';
}

export class CodeTypeDto extends EmailDto {
  @ApiProperty({ enum: ['signup', 'recovery'] })
  @IsIn(['signup', 'recovery'])
  type: 'signup' | 'recovery';
}

export class VerifyDto extends CodeTypeDto {
  @ApiProperty({ example: '123456' })
  @Matches(/^\d{6,10}$/, { message: 'Enter the code from your email' })
  code: string;
}

export class RefreshDto {
  @ApiProperty()
  @IsString()
  @IsNotEmpty()
  @MaxLength(2048)
  refreshToken: string;
}

export class LogoutDto {
  @ApiProperty({ enum: ['local', 'others'], description: 'local: this device. others: every other device.' })
  @IsIn(['local', 'others'])
  scope: 'local' | 'others' = 'local';
}

export class ResetPasswordDto {
  @ApiProperty({ minLength: PASSWORD_MIN })
  @IsString()
  @MinLength(PASSWORD_MIN, { message: `Use at least ${PASSWORD_MIN} characters` })
  @MaxLength(72)
  password: string;
}

export class ChangePasswordDto {
  @ApiProperty()
  @IsString()
  @IsNotEmpty({ message: 'Enter your current password' })
  @MaxLength(72)
  currentPassword: string;

  @ApiProperty({ minLength: PASSWORD_MIN })
  @IsString()
  @MinLength(PASSWORD_MIN, { message: `Use at least ${PASSWORD_MIN} characters` })
  @MaxLength(72)
  newPassword: string;
}
