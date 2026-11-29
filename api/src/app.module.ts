import { Module } from '@nestjs/common';
import { APP_FILTER, APP_GUARD, APP_INTERCEPTOR } from '@nestjs/core';
import { ThrottlerGuard, ThrottlerModule } from '@nestjs/throttler';
import { AuthGuard } from './auth/auth.guard';
import { AuthModule } from './auth/auth.module';
import { ContentModule } from './content/content.module';
import { CvModule } from './cv/cv.module';
import { InterviewModule } from './interview/interview.module';
import { NotificationsModule } from './notifications/notifications.module';
import { AllExceptionsFilter } from './common/http-exception.filter';
import { ResponseInterceptor } from './common/response.interceptor';
import { HealthController } from './health.controller';
import { HomeModule } from './home/home.module';
import { OnboardingModule } from './onboarding/onboarding.module';
import { ProfileModule } from './profile/profile.module';
import { QuizModule } from './quiz/quiz.module';
import { TutorModule } from './tutor/tutor.module';
import { SupabaseModule } from './supabase/supabase.module';

@Module({
  imports: [ThrottlerModule.forRoot([{ ttl: 60_000, limit: 120 }]), SupabaseModule, AuthModule, ProfileModule, OnboardingModule, HomeModule, ContentModule, QuizModule, TutorModule, CvModule, InterviewModule, NotificationsModule],
  controllers: [HealthController],
  providers: [
    // order matters: rate limit first, then the login check
    { provide: APP_GUARD, useClass: ThrottlerGuard },
    { provide: APP_GUARD, useClass: AuthGuard },
    { provide: APP_INTERCEPTOR, useClass: ResponseInterceptor },
    { provide: APP_FILTER, useClass: AllExceptionsFilter },
  ],
})
export class AppModule {}
