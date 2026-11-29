// Copied from the website (src/lib/format.ts at 1a96696).
export const formatMinutes = (min: number) => (min < 60 ? `${min} min` : `${Math.floor(min / 60)}h ${min % 60}m`);
export const formatPercent = (v: number) => `${Math.round(v)}%`;
export const formatDate = (iso: string) => new Date(iso).toLocaleDateString("en-GB", { day: "numeric", month: "short", year: "numeric" });
export const timeAgo = (iso: string, now = Date.now()) => {
  const sec = Math.max(0, Math.round((now - new Date(iso).getTime()) / 1000));
  if (sec < 60) return "just now";
  const min = Math.floor(sec / 60);
  if (min < 60) return `${min} min ago`;
  const hours = Math.floor(min / 60);
  if (hours < 24) return `${hours} h ago`;
  const days = Math.floor(hours / 24);
  return days < 30 ? `${days} day${days === 1 ? "" : "s"} ago` : formatDate(iso);
};
export const initials = (first: string, last?: string) => `${first[0] ?? ""}${last?.[0] ?? ""}`.toUpperCase();
