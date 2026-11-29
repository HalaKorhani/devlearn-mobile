import 'reflect-metadata';
import { NestFactory } from '@nestjs/core';
import { NestExpressApplication } from '@nestjs/platform-express';
import { existsSync } from 'node:fs';
import { AppModule } from './app.module';
import { configureApp } from './setup';
import { ENV } from './supabase/tokens';

async function bootstrap() {
  if (existsSync('.env')) process.loadEnvFile('.env'); // hosts set real environment variables instead
  const app = await NestFactory.create<NestExpressApplication>(AppModule);
  const env = app.get(ENV);
  configureApp(app, env);
  await app.listen(env.port, '0.0.0.0');
}

bootstrap().catch((error: Error) => {
  console.error(error.message);
  process.exit(1);
});
