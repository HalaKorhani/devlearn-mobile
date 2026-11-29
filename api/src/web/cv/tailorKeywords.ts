// Copied from the website (src/features/cv/lib/tailorKeywords.ts at 1a96696). Keep the two in step.
import { containsTerm, termMatches } from "./termMatch";
import type { Requirement } from "./jobMatch";
import { isNegatedAt, tokenize } from "./tailorNegation";
import { priorityAt } from "./tailorPriority";

/**
 * Finds which known skills a job post asks for. No AI: the vocabulary is the `skills` table, so the keywords
 * are the same names the learner sees on their CV and earns through quizzes.
 */

export interface SkillRow { name: string; cv_label: string | null; }

export interface Keyword {
  /** What is shown and what is added to the CV. */
  label: string;
  /** Every spelling that counts as a mention in the post. */
  terms: string[];
  /** Names that are also ordinary words (Go, Swift, Spring) only count when written with a capital. */
  caseSensitive: boolean;
}

/** Extra spellings, keyed by lower-case label. */
const ALIASES: Record<string, string[]> = {
  "node.js": ["nodejs", "node js"],
  "ci/cd": ["ci cd", "cicd", "continuous integration", "continuous delivery"],
  "rest": ["rest api", "rest apis", "restful"],
  "unit testing": ["unit tests", "unit test"],
  "javascript": ["js"],
  "typescript": ["ts"],
  "postgresql": ["postgres"],
  "kubernetes": ["k8s"],
};

const AMBIGUOUS = new Set(["go", "swift", "spring", "express", "rust"]);

export function buildKeywords(rows: SkillRow[]): Keyword[] {
  const seen = new Map<string, Keyword>();
  for (const row of rows) {
    const label = (row.cv_label || row.name).trim();
    const key = label.toLowerCase();
    // One-letter names (C, R) are too ambiguous to find in prose.
    if (label.length < 2 || seen.has(key)) continue;
    const terms = [...new Set([row.name, row.cv_label ?? "", ...(ALIASES[key] ?? [])].map((t) => t.trim()).filter((t) => t.length >= 2))];
    seen.set(key, { label, terms, caseSensitive: AMBIGUOUS.has(key) });
  }
  return [...seen.values()];
}

export interface PostKeywords {
  /** Skills the post asks for, in the order they first appear. */
  keywords: string[];
  /** Skills the post only mentions to say they are not needed ("Java is not required"). */
  excluded: string[];
}

interface Scanned { keyword: Keyword; positive: Array<{ start: number; end: number }>; negated: boolean; first: number; }

/** One mention per place: "REST" inside "REST APIs" is the same mention, so only the longest match is kept. */
function dedupe(matches: Array<{ start: number; end: number }>) {
  const kept: Array<{ start: number; end: number }> = [];
  for (const m of [...matches].sort((a, b) => a.start - b.start || b.end - a.end)) {
    if (kept.length === 0 || m.start >= kept[kept.length - 1].end) kept.push(m);
  }
  return kept;
}

/** Every skill the post mentions, with the mentions that are not negated ("Java is not required" is negated). */
function scan(text: string, keywords: Keyword[]): Scanned[] {
  const known = new Set(keywords.flatMap((k) => k.terms.flatMap(tokenize)));
  const found: Scanned[] = [];
  for (const keyword of keywords) {
    const mentions = dedupe(keyword.terms.flatMap((t) => termMatches(text, t, keyword.caseSensitive)));
    if (mentions.length === 0) continue;
    const positive = mentions.filter((m) => !isNegatedAt(text, m.start, m.end, known));
    found.push({ keyword, positive, negated: positive.length === 0, first: Math.min(...(positive.length ? positive : mentions).map((m) => m.start)) });
  }
  return found;
}

const normalise = (post: string) => post.replace(/[’‘]/g, "'");

/** A skill counts when at least one of its mentions is not negated; if every mention is negated it is excluded. */
export function analysePost(post: string, keywords: Keyword[]): PostKeywords {
  const scanned = scan(normalise(post), keywords);
  const byPosition = (list: Scanned[]) => [...list].sort((a, b) => a.first - b.first).map((s) => s.keyword.label);
  return { keywords: byPosition(scanned.filter((s) => !s.negated)), excluded: byPosition(scanned.filter((s) => s.negated)) };
}

export interface PostRequirements {
  /** What the post asks for, in the order it first appears. Alternatives ("Riverpod or Provider") are one requirement. */
  requirements: Requirement[];
  /** Skills the post only mentions to say they are not needed. */
  excluded: string[];
}

/** Words that join alternatives ("Riverpod or Provider", "Riverpod, Provider or Bloc"). A plain comma list is "and", not "or". */
const JOINER = /^(?:\s*,\s*|\s+or\s+|\s*,\s*or\s+)$/i;

/**
 * The skills the post asks for as requirements: each marked must-have or nice-to-have (from the post's own words), and
 * "X or Y" treated as one requirement that either skill satisfies. A skill that is also asked for on its own stays separate.
 */
export function analyseRequirements(post: string, keywords: Keyword[]): PostRequirements {
  const text = normalise(post);
  const scanned = scan(text, keywords);
  const wanted = scanned.filter((s) => !s.negated);

  const single = (s: Scanned): Requirement => ({
    label: s.keyword.label, terms: s.keyword.terms, caseSensitive: s.keyword.caseSensitive,
    priority: s.positive.some((m) => priorityAt(text, m.start) === "required") ? "required" : "preferred",
  });

  // Chains of neighbouring mentions joined by "," / "or" / ", or"; a chain that contains an "or" lists alternatives.
  const mentions = wanted.flatMap((s) => s.positive.map((m) => ({ label: s.keyword.label, ...m }))).sort((a, b) => a.start - b.start);
  const chains: Array<{ labels: string[]; hasOr: boolean; count: Map<string, number> }> = [];
  let current: (typeof chains)[number] | null = null;
  let previous: (typeof mentions)[number] | null = null;
  for (const m of mentions) {
    const gap = previous ? text.slice(previous.end, m.start) : "";
    if (current && previous && JOINER.test(gap)) {
      current.hasOr ||= /\bor\b/i.test(gap);
    } else {
      current = { labels: [], hasOr: false, count: new Map() };
      chains.push(current);
    }
    if (!current.labels.includes(m.label)) current.labels.push(m.label);
    current.count.set(m.label, (current.count.get(m.label) ?? 0) + 1);
    previous = m;
  }

  // A skill joins a group only if every one of its mentions is inside an "or" chain.
  const inOrChains = new Map<string, number>();
  for (const c of chains.filter((c) => c.hasOr && c.labels.length > 1)) for (const [label, n] of c.count) inOrChains.set(label, (inOrChains.get(label) ?? 0) + n);
  const groups: string[][] = [];
  for (const c of chains.filter((c) => c.hasOr && c.labels.length > 1)) {
    const members = c.labels.filter((l) => inOrChains.get(l) === wanted.find((s) => s.keyword.label === l)?.positive.length);
    if (members.length < 2) continue;
    const overlapping = groups.filter((g) => g.some((l) => members.includes(l)));
    const merged = [...new Set([...overlapping.flat(), ...members])];
    for (const g of overlapping) groups.splice(groups.indexOf(g), 1);
    groups.push(merged);
  }

  const grouped = new Set(groups.flat());
  const entries: Array<{ at: number; requirement: Requirement }> = wanted.filter((s) => !grouped.has(s.keyword.label)).map((s) => ({ at: s.first, requirement: single(s) }));
  for (const labels of groups) {
    const members = labels.map((l) => wanted.find((s) => s.keyword.label === l)!).sort((a, b) => a.first - b.first);
    const reqs = members.map(single);
    entries.push({
      at: members[0].first,
      requirement: {
        label: reqs.map((r) => r.label).join(" or "), terms: [], caseSensitive: false,
        priority: reqs.some((r) => r.priority === "required") ? "required" : "preferred", members: reqs,
      },
    });
  }
  return {
    requirements: entries.sort((a, b) => a.at - b.at).map((e) => e.requirement),
    excluded: scanned.filter((s) => s.negated).sort((a, b) => a.first - b.first).map((s) => s.keyword.label),
  };
}

/** Labels of the skills the post asks for (negated ones left out), in the order they first appear. */
export const extractKeywords = (post: string, keywords: Keyword[]): string[] => analysePost(post, keywords).keywords;

export const mentions = (post: string, keyword: Keyword) => keyword.terms.some((t) => containsTerm(post, t, keyword.caseSensitive));
