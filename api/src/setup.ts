import { ValidationPipe, VersioningType } from '@nestjs/common';
import { NestExpressApplication } from '@nestjs/platform-express';
import { DocumentBuilder, SwaggerModule } from '@nestjs/swagger';
import helmet from 'helmet';
import { requestLogger } from './common/request-logger';
import { Env } from './config/env';

/** Everything main.ts and the tests share, so tests run the app the way production does. */
export function configureApp(app: NestExpressApplication, env: Env): void {
  if (env.trustProxy) app.set('trust proxy', env.trustProxy);
  app.use(helmet());
  app.use(requestLogger);
  app.enableCors({ origin: env.corsOrigins.length ? env.corsOrigins : false });
  app.setGlobalPrefix('api');
  app.enableVersioning({ type: VersioningType.URI, defaultVersion: '1' });
  app.useGlobalPipes(new ValidationPipe({ whitelist: true, forbidNonWhitelisted: true, transform: true, stopAtFirstError: true }));

  if (env.swagger) {
    const config = new DocumentBuilder()
      .setTitle('DevLearn mobile API')
      .setDescription('Every response is { success, data, message, errors }.')
      .setVersion('1')
      .addBearerAuth()
      .build();
    SwaggerModule.setup('api/docs', app, () => SwaggerModule.createDocument(app, config));
  }
}
