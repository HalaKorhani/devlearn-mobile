// Copied from the website (src/features/cv/lib/tailorNegation.ts at 1a96696). Keep the two in step.
/**
 * Decides whether one mention of a skill in a job post is negated ("Java is not required", "no Java experience",
 * "we don't need Java, Go or Rust"). Rule based, no AI: it looks only at the clause the mention is in.
 *   - before the skill: a negating word within the 4 nearest content words
 *   - after the skill: it is directly followed by "is not required / needed / necessary / mandatory"
 * A clause ends at . ; : ! ? a bullet, a line break, or a word such as "but" / "however".
 * Items of a list ("Java, Go or Rust") are skipped when counting words, so one "no" covers the whole list.
 */

const BOUNDARY = /\.(?=\s|$)|[;:!?•\n]|\b(?:but|however|although|while|yet)\b/gi;
const CUES = new Set(["no", "not", "without", "never", "neither", "except", "excluding", "don't", "doesn't", "isn't", "aren't", "won't", "non"]);
const CONNECTORS = new Set(["and", "or", "nor", "plus"]);
const AFTER = /^(?:(?:is|are|was|will be|would be)\s+)?(?:not|no longer|isn't|aren't)\s+(?:be\s+)?(?:required|needed|necessary|mandatory|expected|a requirement)\b/;

export const tokenize = (s: string): string[] =>
  s.toLowerCase().replace(/[’‘]/g, "'").split(/[\s,/&()]+/)
    .map((t) => t.replace(/^[^a-z0-9+#']+|[^a-z0-9+#']+$/g, ""))
    .filter(Boolean);

const lastBoundaryEnd = (s: string) => [...s.matchAll(BOUNDARY)].reduce((end, m) => (m.index ?? 0) + m[0].length, 0);
const firstBoundaryStart = (s: string) => s.search(BOUNDARY) === -1 ? s.length : s.search(BOUNDARY);

/** `known`: words that belong to skill names (so list items and neighbours are not counted as ordinary words). */
export function isNegatedAt(text: string, start: number, end: number, known: Set<string>): boolean {
  const before = text.slice(0, start);
  const words = tokenize(before.slice(lastBoundaryEnd(before)));
  let seen = 0;
  for (let i = words.length - 1; i >= 0 && seen < 4; i--) {
    const w = words[i];
    if (CONNECTORS.has(w) || known.has(w)) continue;
    // "not only X but also Y" is the opposite of a negation.
    if (CUES.has(w) && !(w === "not" && words[i + 1] === "only")) return true;
    seen++;
  }

  const after = text.slice(end);
  const next = tokenize(after.slice(0, firstBoundaryStart(after)));
  while (next.length && (CONNECTORS.has(next[0]) || known.has(next[0]))) next.shift();
  return AFTER.test(next.slice(0, 6).join(" "));
}
