// Copied from the website (src/features/cv/lib/tailorSuggestions.ts at 1a96696). Keep the two in step.
import type { Cv, TailoringSuggestion } from "../types";
import { splitKeywords } from "./atsScore";
import { foundLabels, gapSkills, scoreJobMatch, type Requirement } from "./jobMatch";
import { containsTerm } from "./termMatch";

/**
 * Edits suggested for a job post, using only what is true about the learner: skills they earned in DevLearn
 * and reordering what is already on the CV. Nothing is invented; keywords the learner cannot back up are
 * reported as gaps, never added. The optional AI step adds rewrites of existing sentences, checked on the server.
 */

export interface TailorChange extends TailoringSuggestion {
  kind: "add-skills" | "order-skills" | "job-title" | "rewrite-summary" | "rewrite-bullet";
  /** add-skills: the skills to append. order-skills: the post's keywords, whose skills move to the front. */
  skills?: string[];
  /** rewrite-bullet: which bullet of which experience (oldText is that bullet as it is now). */
  experienceId?: string;
  bulletIndex?: number;
}

export interface TailorAnalysis {
  /** Skills the post asks for. */
  keywords: string[];
  found: string[];
  missing: string[];
  /** Missing keywords the learner has not earned, so they cannot be added honestly. */
  gaps: string[];
  changes: TailorChange[];
}

const same = (a: string, b: string) => a.trim().toLowerCase() === b.trim().toLowerCase();
const list = (skills: string[]) => (skills.length ? skills.join(", ") : "(none)");

/**
 * A skill the learner says they have, although it is not on the CV (and was not necessarily earned in a quiz).
 * Their own word is enough: experience from work, school or personal projects counts. The tool never adds a skill
 * on its own, it only records what the learner confirmed, and it starts accepted because they just chose it.
 */
export function claimSkill(cv: Cv, skill: string): TailorChange {
  return {
    id: `claim-${skill.trim().toLowerCase()}`, kind: "add-skills", section: "Skills", status: "accepted", skills: [skill],
    oldText: list(cv.skills), newText: list([...cv.skills, skill]),
  };
}

/** Keywords still missing after the edits so far that no suggestion (earned or confirmed) is already covering. */
export function openGaps(missing: string[], changes: TailorChange[]): string[] {
  return missing.filter((k) => !changes.some((c) => c.kind === "add-skills" && c.status !== "skipped" && (c.skills ?? []).some((s) => same(s, k))));
}

/** The skills the learner has accepted adding, which the AI may then use in its rewrites. */
export const confirmedSkills = (changes: TailorChange[]): string[] =>
  [...new Set(changes.filter((c) => c.kind === "add-skills" && c.status === "accepted").flatMap((c) => c.skills ?? []))];

/**
 * `keywords` are the post's skills as plain labels. `requirements` (optional) is the same list with must-have / nice-to-have
 * and "X or Y" alternatives, and makes found/missing read every spelling of a skill; without it, labels are matched as written.
 */
export function analyseTailoring(cv: Cv, post: { jobTitle: string; keywords: string[]; requirements?: Requirement[] }): TailorAnalysis {
  const match = post.requirements ? scoreJobMatch(cv, post.requirements) : null;
  const { found, missing } = match ? { found: foundLabels(match), missing: gapSkills(match.items) } : splitKeywords(cv, post.keywords);
  const earnedMissing = missing.filter((k) => cv.suggestedSkills.some((s) => same(s, k)));
  const gaps = missing.filter((k) => !earnedMissing.includes(k));
  const changes: TailorChange[] = [];

  if (earnedMissing.length > 0) {
    changes.push({
      id: "add-skills", kind: "add-skills", section: "Skills", status: "pending", skills: earnedMissing,
      oldText: list(cv.skills), newText: list([...cv.skills, ...earnedMissing]),
    });
  }

  const wanted = cv.skills.filter((s) => post.keywords.some((k) => same(k, s)));
  const reordered = [...wanted, ...cv.skills.filter((s) => !wanted.includes(s))];
  if (wanted.length > 0 && reordered.some((s, i) => s !== cv.skills[i])) {
    changes.push({
      id: "order-skills", kind: "order-skills", section: "Skills order", status: "pending", skills: post.keywords,
      oldText: list(cv.skills), newText: list(reordered),
    });
  }

  const title = post.jobTitle.trim();
  if (title && !same(title, cv.person.jobTitle)) {
    // Words the job asks for that the CV's current title already has (for example "Android") stay in the new title,
    // so the suggestion never lowers the match by dropping a keyword.
    const kept = post.keywords.filter((k) => containsTerm(cv.person.jobTitle, k) && !containsTerm(title, k));
    changes.push({
      id: "job-title", kind: "job-title", section: "Job title", status: "pending",
      oldText: cv.person.jobTitle || "(none)", newText: kept.length > 0 ? `${title} (${kept.join(", ")})` : title,
    });
  }

  return { keywords: post.keywords, found, missing, gaps, changes };
}

/** The CV with every accepted change applied. The original object is not modified. */
export function applyChanges(cv: Cv, changes: TailorChange[]): Cv {
  let skills = [...cv.skills];
  let { jobTitle } = cv.person;
  const accepted = changes.filter((c) => c.status === "accepted");

  for (const c of accepted.filter((c) => c.kind === "add-skills")) skills = [...skills, ...(c.skills ?? []).filter((s) => !skills.some((x) => same(x, s)))];
  for (const c of accepted.filter((c) => c.kind === "order-skills")) {
    const front = skills.filter((s) => (c.skills ?? []).some((w) => same(w, s)));
    skills = [...front, ...skills.filter((s) => !front.includes(s))];
  }
  for (const c of accepted.filter((c) => c.kind === "job-title")) jobTitle = c.newText;

  // A rewrite only applies while the sentence is still the one it was written for.
  let summary = cv.summary;
  for (const c of accepted.filter((c) => c.kind === "rewrite-summary")) if (summary.trim() === c.oldText.trim()) summary = c.newText;
  let experiences = cv.experiences;
  for (const c of accepted.filter((c) => c.kind === "rewrite-bullet")) {
    experiences = experiences.map((e) => e.id !== c.experienceId ? e : {
      ...e, bullets: e.bullets.map((b, i) => (i === c.bulletIndex && b.trim() === c.oldText.trim() ? c.newText : b)),
    });
  }

  return {
    ...cv, skills, summary, experiences, targetRole: jobTitle, person: { ...cv.person, jobTitle },
    suggestedSkills: cv.suggestedSkills.filter((s) => !skills.some((x) => same(x, s))),
  };
}

/** The changes in the shape the apply_tailoring database function stores them. */
export const changesToRows = (changes: TailorChange[]) =>
  changes.map((c) => ({ section: c.section, old_text: c.oldText, new_text: c.newText, status: c.status }));
