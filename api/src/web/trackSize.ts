// Copied from the website (src/features/onboarding/lib/trackSize.ts at 1a96696). Keep the two in step: same rules, same numbers.
/** The size line of a track in the onboarding picker. Each level is its own track, so the total over all levels says nothing useful. */

const ORDER = ["junior", "mid", "senior"] as const;

/** Published lessons per level, in Junior, Mid, Senior order, leaving out levels that have none. */
export function lessonsPerLevel(rows: Array<{ level: string; lessons: number }>): number[] {
  const by = new Map<string, number>();
  for (const r of rows) {
    const level = r.level === "student" ? "junior" : r.level;
    by.set(level, (by.get(level) ?? 0) + r.lessons);
  }
  return ORDER.map((l) => by.get(l) ?? 0).filter((n) => n > 0);
}

/** "41 lessons" for one level, "3 levels · 38–41 lessons each" for several; null when the track has no lessons yet. */
export function trackSizeLabel(levelLessons: number[]): string | null {
  if (levelLessons.length === 0) return null;
  const min = Math.min(...levelLessons), max = Math.max(...levelLessons);
  const plural = (n: number) => `${n} lesson${n === 1 ? "" : "s"}`;
  if (levelLessons.length === 1) return plural(min);
  return `${levelLessons.length} levels · ${min === max ? plural(min) : `${min}–${max} lessons`} each`;
}
