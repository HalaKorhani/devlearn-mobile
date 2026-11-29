// Copied from the website (src/features/cv/lib/atsScore.ts at 1a96696). Keep the two in step.
import type { Cv } from "../types";
import { containsTerm } from "./termMatch";

/**
 * ATS score: how well an applicant-tracking parser is likely to read a CV.
 * Deterministic, no AI: every rule in the ats_rules table is turned into a 0-1 ratio and the score is
 * the weighted average. A rule that does not apply is skipped and the rest are rescaled to 100
 * (the keyword rule needs a job post, so a plain CV gets a "general" score and a tailored CV a "match" score).
 * Rules are recognised by name, as seeded in the database; unknown rules are ignored.
 */

export interface AtsRule { name: string; weight: number; config: Record<string, unknown>; }

export interface AtsCheckResult {
  rule: string;
  weight: number;
  /** 0..1, or null when the rule does not apply to this CV. */
  ratio: number | null;
  /** What was found, and what to improve. */
  note: string;
}

export interface AtsResult { score: number; kind: "general" | "match"; checks: AtsCheckResult[]; }

export interface AtsOptions {
  /** Template name or slug ("Clean", "sidebar"...). */
  template?: string;
  /** Keywords of a job post. Without them the keyword rule is skipped. */
  keywords?: string[];
}

type Evaluation = { ratio: number | null; note: string };

const words = (text: string) => text.trim().split(/\s+/).filter(Boolean).length;
const filled = (text: string | undefined) => !!text && text.trim().length > 0;
const num = (v: unknown, fallback: number) => (typeof v === "number" && Number.isFinite(v) ? v : fallback);
const clamp01 = (n: number) => Math.min(1, Math.max(0, n));

const VERBS = new Set(`achieved administered analyzed architected automated bought broke built captured chaired coached collaborated configured contributed coordinated created cut debugged decreased delivered deployed designed developed directed documented drafted drove earned educated enabled engineered enhanced established evaluated executed expanded facilitated fixed founded generated grew guided handled helped identified implemented improved increased initiated integrated introduced investigated launched led maintained managed measured mentored merged migrated modernized monitored negotiated optimized organized oversaw owned partnered planned prepared presented prioritized produced programmed proposed prototyped published raised ran rebuilt reduced refactored released replaced reported researched resolved restructured reviewed revised rewrote scaled scheduled secured served shipped simplified solved sourced spearheaded standardized streamlined strengthened supported surpassed taught tested trained transformed translated tripled upgraded used validated verified won wrote`.split(/\s+/));

const startsWithVerb = (bullet: string) => {
  const first = bullet.trim().replace(/^[^A-Za-z]+/, "").split(/\s+/)[0]?.toLowerCase().replace(/[^a-z]/g, "") ?? "";
  return VERBS.has(first) || (first.length > 3 && first.endsWith("ed"));
};

const cvText = (cv: Cv) => [
  cv.summary, cv.person.jobTitle,
  ...cv.experiences.flatMap((e) => [e.title, e.company, ...e.bullets]),
  ...cv.educations.flatMap((e) => [e.degree, e.school]),
  ...cv.projects.flatMap((p) => [p.name, p.description, ...p.tech]),
  ...cv.skills,
].join("\n");

/** Which of the job post's keywords the CV already contains, and which it lacks. */
export function splitKeywords(cv: Cv, keywords: string[]): { found: string[]; missing: string[] } {
  const text = cvText(cv);
  const clean = keywords.map((k) => k.trim()).filter(Boolean);
  return { found: clean.filter((k) => containsTerm(text, k)), missing: clean.filter((k) => !containsTerm(text, k)) };
}

const EVALUATORS: Record<string, (cv: Cv, rule: AtsRule, opts: AtsOptions) => Evaluation> = {
  "Contact details present": (cv) => {
    const p = cv.person;
    const missing = [!filled(p.email) && "email", !filled(p.phone) && "phone number", !(filled(p.location) || filled(p.links)) && "a location or link"].filter(Boolean) as string[];
    return { ratio: (3 - missing.length) / 3, note: missing.length ? `Add ${missing.join(", ")}` : "Email, phone and location or link are present" };
  },

  "Sections detected": (cv, rule) => {
    const required = Array.isArray(rule.config.required) ? (rule.config.required as unknown[]).filter((x): x is string => typeof x === "string") : ["summary", "experience", "education", "skills"];
    const present: Record<string, boolean> = {
      summary: filled(cv.summary),
      experience: cv.experiences.some((e) => filled(e.title)),
      education: cv.educations.some((e) => filled(e.degree)),
      skills: cv.skills.length > 0,
      projects: cv.projects.some((p) => filled(p.name)),
      languages: cv.languages.length > 0,
    };
    const missing = required.filter((s) => !present[s]);
    return { ratio: required.length ? (required.length - missing.length) / required.length : 1, note: missing.length ? `Fill in: ${missing.join(", ")}` : "All the standard sections are there" };
  },

  "Summary length 40-60 words": (cv, rule) => {
    const min = num(rule.config.min, 40), max = num(rule.config.max, 60), n = words(cv.summary);
    if (n === 0) return { ratio: 0, note: `Add a summary of ${min} to ${max} words` };
    if (n < min) return { ratio: clamp01(n / min), note: `Your summary has ${n} words. Aim for ${min} to ${max}` };
    if (n > max) return { ratio: clamp01(max / n), note: `Your summary has ${n} words. Aim for ${min} to ${max}` };
    return { ratio: 1, note: `${n} words, within ${min} to ${max}` };
  },

  "Bullet starts with a verb": (cv) => {
    const bullets = cv.experiences.filter((e) => filled(e.title)).flatMap((e) => e.bullets).filter(filled);
    if (bullets.length === 0) return { ratio: 0, note: "Add experience bullets that start with an action verb" };
    const good = bullets.filter(startsWithVerb).length;
    return { ratio: good / bullets.length, note: good === bullets.length ? "Every bullet starts with an action verb" : `${bullets.length - good} of ${bullets.length} bullets do not start with an action verb` };
  },

  "Keywords from job post": (cv, _rule, opts) => {
    const keywords = (opts.keywords ?? []).map((k) => k.trim()).filter(Boolean);
    if (keywords.length === 0) return { ratio: null, note: "Counts once you tailor this CV to a job post" };
    const { missing } = splitKeywords(cv, keywords);
    return { ratio: (keywords.length - missing.length) / keywords.length, note: missing.length ? `Missing: ${missing.slice(0, 5).join(", ")}${missing.length > 5 ? "..." : ""}` : "All keywords from the job post are present" };
  },

  "No tables or images": (_cv, _rule, opts) =>
    /sidebar/i.test(opts.template ?? "")
      ? { ratio: 0.5, note: "Two columns are read less reliably by some parsers. Clean and Accent are single column" }
      : { ratio: 1, note: "Single column, text only, standard headings" },

  "File size under 2 MB": () => ({ ratio: 1, note: "The exported PDF is text only, far below 2 MB" }),
};

export function scoreCv(cv: Cv, rules: AtsRule[], opts: AtsOptions = {}): AtsResult {
  const checks: AtsCheckResult[] = rules.flatMap((rule) => {
    const evaluate = EVALUATORS[rule.name];
    if (!evaluate || rule.weight <= 0) return [];
    const { ratio, note } = evaluate(cv, rule, opts);
    return [{ rule: rule.name, weight: rule.weight, ratio, note }];
  });

  const applicable = checks.filter((c) => c.ratio !== null);
  const total = applicable.reduce((sum, c) => sum + c.weight, 0);
  const earned = applicable.reduce((sum, c) => sum + c.weight * (c.ratio ?? 0), 0);
  return { score: total === 0 ? 0 : Math.round((100 * earned) / total), kind: (opts.keywords?.length ?? 0) > 0 ? "match" : "general", checks };
}
