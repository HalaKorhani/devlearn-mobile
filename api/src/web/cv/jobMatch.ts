// Copied from the website (src/features/cv/lib/jobMatch.ts at 1a96696). Keep the two in step.
import type { Cv } from "../types";
import { containsTerm } from "./termMatch";

/**
 * Job match: how well a CV covers what ONE job post asks for. It is separate from the ATS score (which says how well a
 * parser reads a CV in general), so that tailoring can actually move it.
 *
 *   - every skill the post asks for is a requirement: a must-have (weight 1) or a nice-to-have (weight 0.5)
 *   - a skill shown in the experience or the projects is "demonstrated" (full credit); one only listed in the skills,
 *     the summary or the job title is "listed" (75% credit); one that is nowhere on the CV is "missing" (no credit)
 *   - match % = sum(weight x credit) / sum(weight)
 *
 * Nothing else goes into the number, so with 12 must-haves one more demonstrated skill is worth about 8 points.
 */

export type Priority = "required" | "preferred";
export type Evidence = "demonstrated" | "listed" | "missing";

/**
 * A skill the post asks for, with every spelling that counts as a mention of it.
 * `members` is set when the post offers alternatives ("Riverpod or Provider"): the requirement is met by any one of them,
 * at the best evidence among them.
 */
export interface Requirement {
  label: string;
  terms: string[];
  caseSensitive: boolean;
  priority: Priority;
  members?: Requirement[];
}

export interface MatchItem extends Requirement { evidence: Evidence; weight: number; credit: number; }

export interface Coverage { found: number; total: number; }

export interface JobMatch {
  /** 0-100. */
  percent: number;
  items: MatchItem[];
  required: Coverage;
  preferred: Coverage;
}

export const WEIGHT: Record<Priority, number> = { required: 1, preferred: 0.5 };
export const CREDIT: Record<Evidence, number> = { demonstrated: 1, listed: 0.75, missing: 0 };

/** A plain requirement from a label alone, for callers that only know the skill's name. */
export const toRequirement = (label: string, priority: Priority = "required"): Requirement => ({ label, terms: [label], caseSensitive: false, priority });

const mentions = (text: string, r: Requirement) => r.terms.some((t) => containsTerm(text, t, r.caseSensitive));

const RANK: Record<Evidence, number> = { missing: 0, listed: 1, demonstrated: 2 };

/** Where a requirement shows up on the CV (for alternatives, the best of them). */
export function evidenceFor(cv: Cv, r: Requirement): Evidence {
  if (r.members?.length) return r.members.map((m) => evidenceFor(cv, m)).reduce((best, e) => (RANK[e] > RANK[best] ? e : best), "missing" as Evidence);
  const demonstrated = [
    ...cv.experiences.flatMap((e) => [e.title, ...e.bullets]),
    ...cv.projects.flatMap((p) => [p.name, p.description, ...p.tech]),
  ].join("\n");
  if (mentions(demonstrated, r)) return "demonstrated";
  const listed = [...cv.skills, cv.summary, cv.person.jobTitle].join("\n");
  return mentions(listed, r) ? "listed" : "missing";
}

export function scoreJobMatch(cv: Cv, requirements: Requirement[]): JobMatch {
  const items: MatchItem[] = requirements.map((r) => {
    const evidence = evidenceFor(cv, r);
    return { ...r, evidence, weight: WEIGHT[r.priority], credit: CREDIT[evidence] };
  });
  const total = items.reduce((sum, i) => sum + i.weight, 0);
  const earned = items.reduce((sum, i) => sum + i.weight * i.credit, 0);
  const coverage = (priority: Priority): Coverage => {
    const group = items.filter((i) => i.priority === priority);
    return { found: group.filter((i) => i.evidence !== "missing").length, total: group.length };
  };
  return { percent: total === 0 ? 0 : Math.round((100 * earned) / total), items, required: coverage("required"), preferred: coverage("preferred") };
}

/** A plain-words reading of the percentage. */
export function matchLevel(percent: number): "Strong" | "Good" | "Partial" | "Low" {
  return percent >= 80 ? "Strong" : percent >= 60 ? "Good" : percent >= 40 ? "Partial" : "Low";
}

/** Labels of the requirements the CV covers (demonstrated or listed), and of those it lacks, in the post's order. */
export const foundLabels = (m: JobMatch) => m.items.filter((i) => i.evidence !== "missing").map((i) => i.label);
export const missingItems = (m: JobMatch, priority?: Priority) => m.items.filter((i) => i.evidence === "missing" && (!priority || i.priority === priority));

/** The single skills a learner could confirm to close the gaps: for "Riverpod or Provider", either one will do. */
export const gapSkills = (items: MatchItem[]): string[] => items.filter((i) => i.evidence === "missing").flatMap((i) => (i.members?.length ? i.members.map((m) => m.label) : [i.label]));
