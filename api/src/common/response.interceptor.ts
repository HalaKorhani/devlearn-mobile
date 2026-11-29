import { CallHandler, ExecutionContext, Injectable, NestInterceptor } from '@nestjs/common';
import { map, Observable } from 'rxjs';

export interface ApiResponse<T> {
  success: boolean;
  data: T | null;
  message: string | null;
  errors: string[] | null;
}

export class Reply<T> {
  constructor(readonly data: T, readonly message: string | null) {}
}

/** A handler returns this to add a message to its answer. */
export const reply = <T>(data: T, message: string | null = null) => new Reply(data, message);

/** Wraps every successful answer. */
@Injectable()
export class ResponseInterceptor implements NestInterceptor {
  intercept(_context: ExecutionContext, next: CallHandler): Observable<ApiResponse<unknown>> {
    return next.handle().pipe(
      map((value) => {
        const wrapped = value instanceof Reply ? value : new Reply(value ?? null, null);
        return { success: true, data: wrapped.data, message: wrapped.message, errors: null };
      }),
    );
  }
}
