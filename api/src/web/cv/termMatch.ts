// Copied from the website (src/features/cv/lib/termMatch.ts at 1a96696). Keep the two in step.
const escapeRegex = (s: string) => s.replace(/[.*+?^${}()|[\]\\/]/g, "\\$&");

// A dot in front means the term is the tail of a longer name ("js" in Node.js), unless the term itself starts with one (.NET).
const wholeWord = (term: string, caseSensitive: boolean, global: boolean) => {
  const t = term.trim();
  const before = t.startsWith(".") ? "(?<![A-Za-z0-9+#])" : "(?<![A-Za-z0-9+#.])";
  return new RegExp(`${before}${escapeRegex(t)}(?![A-Za-z0-9+#])`, `${caseSensitive ? "" : "i"}${global ? "g" : ""}`);
};

/**
 * Position of `term` in `text` as a whole word, or -1. Names such as C#, Node.js and CI/CD count as one word,
 * and "java" does not match inside "JavaScript".
 */
export function termIndex(text: string, term: string, caseSensitive = false): number {
  if (!term.trim()) return -1;
  return text.search(wholeWord(term, caseSensitive, false));
}

export const containsTerm = (text: string, term: string, caseSensitive = false) => termIndex(text, term, caseSensitive) >= 0;

/** Every whole-word occurrence of `term` in `text`, with where it starts and ends. */
export function termMatches(text: string, term: string, caseSensitive = false): Array<{ start: number; end: number }> {
  if (!term.trim()) return [];
  return [...text.matchAll(wholeWord(term, caseSensitive, true))].map((m) => ({ start: m.index ?? 0, end: (m.index ?? 0) + m[0].length }));
}
