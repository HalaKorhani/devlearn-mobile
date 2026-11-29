import { Global, Module } from '@nestjs/common';
import { readEnv } from '../config/env';
import { SupabaseService } from './supabase.service';
import { ENV } from './tokens';

@Global()
@Module({
  providers: [{ provide: ENV, useFactory: () => readEnv() }, SupabaseService],
  exports: [ENV, SupabaseService],
})
export class SupabaseModule {}
