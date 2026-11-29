const MAX_AGE_SEC = 15 * 60;

/**
 * True when this access token comes from an emailed code entered in the last 15 minutes. "Reset password" needs no old
 * password, so an ordinary login session must not be enough for it.
 * Only call it with a token the auth server has already accepted: the signature is not checked here.
 */
export function isFreshRecoveryToken(accessToken: string, nowSec = Math.floor(Date.now() / 1000)): boolean {
  try {
    const payload = JSON.parse(Buffer.from(accessToken.split('.')[1], 'base64url').toString('utf8')) as {
      amr?: Array<{ method?: string; timestamp?: number }>;
    };
    return (payload.amr ?? []).some(
      (m) => (m.method === 'otp' || m.method === 'recovery') && typeof m.timestamp === 'number' && nowSec - m.timestamp <= MAX_AGE_SEC,
    );
  } catch {
    return false;
  }
}
