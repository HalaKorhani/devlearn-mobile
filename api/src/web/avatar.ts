// Copied from the website (src/features/settings/lib/avatar.ts). Keep the two in step.
export const AVATAR_BUCKET = "avatars";
export const AVATAR_MAX_BYTES = 2 * 1024 * 1024;
export const AVATAR_TYPES: Record<string, string> = { "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp" };

/** Why a chosen file cannot be used as a profile picture, or "" when it can. */
export function avatarProblem(file: { type: string; size: number }): string {
  if (!(file.type in AVATAR_TYPES)) return "Use a JPG, PNG or WebP image.";
  if (file.size > AVATAR_MAX_BYTES) return "The image must be 2 MB or smaller.";
  return "";
}

/** Where a new picture is stored: inside the learner's own folder, with a new name each time so the browser never shows a stale one. */
export const avatarPath = (userId: string, type: string, now = Date.now()): string => `${userId}/avatar-${now}.${AVATAR_TYPES[type] ?? "jpg"}`;

/** The storage path of a picture URL we created (`<user id>/<file>`), or null for any other address. */
export function avatarPathFromUrl(url: string | undefined | null, userId: string): string | null {
  if (!url) return null;
  const marker = `/storage/v1/object/public/${AVATAR_BUCKET}/`;
  const at = url.indexOf(marker);
  if (at === -1) return null;
  const path = decodeURIComponent(url.slice(at + marker.length).split("?")[0]);
  return path.startsWith(`${userId}/`) ? path : null;
}
