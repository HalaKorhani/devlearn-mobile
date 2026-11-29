import { ArgumentsHost, Catch, ExceptionFilter, HttpException, HttpStatus, Logger } from '@nestjs/common';
import { ThrottlerException } from '@nestjs/throttler';
import { Response } from 'express';

/** Turns every error into the same envelope. Unexpected errors are logged and never described to the caller. */
@Catch()
export class AllExceptionsFilter implements ExceptionFilter {
  private readonly logger = new Logger('Errors');

  catch(exception: unknown, host: ArgumentsHost): void {
    const res = host.switchToHttp().getResponse<Response>();
    let status = HttpStatus.INTERNAL_SERVER_ERROR;
    let message = 'Something went wrong. Please try again.';
    let errors: string[] | null = null;

    if (exception instanceof HttpException) {
      status = exception.getStatus();
      const body = exception.getResponse();
      const detail = typeof body === 'string' ? body : (body as { message?: string | string[] }).message;
      if (Array.isArray(detail)) {
        errors = detail;
        message = detail[0] ?? message;
      } else if (detail) {
        message = detail;
      }
      // only our own rate limit: another 429 (the tutor's question limit) explains itself
      if (exception instanceof ThrottlerException) message = 'Too many attempts. Please wait a minute and try again.';
    } else {
      this.logger.error(exception instanceof Error ? (exception.stack ?? exception.message) : String(exception));
    }

    res.status(status).json({ success: false, data: null, message, errors: errors ?? [message] });
  }
}
