// Copied from the website (src/features/cv/lib/cvMapping.ts at 1a96696). Keep the two in step.
import type { Cv } from "../types";
import { timeAgo } from "../format";
import { formatPeriod, formatYears, parsePeriod, parseYears } from "./cvPeriod";

/** Rows as returned by Supabase (snake_case). Only the columns the editor uses. */
export interface CvRows {
  cv: {
    id: string; name: string; first_name: string | null; last_name: string | null; email: string | null; target_role: string | null; is_default: boolean; ats_score: number | null; updated_at: string;
    summary: string | null; phone: string | null; location: string | null; links: { text?: string } | null; languages: string[] | null;
    template?: { name: string } | null; technology?: { name: string } | null;
  };
  profile: { first_name: string | null; last_name: string | null; email: string };
  experiences: Array<{ id: string; title: string; company: string | null; location: string | null; start_date: string | null; end_date: string | null; bullets: string[] | null }>;
  educations: Array<{ id: string; degree: string; school: string | null; start_year: number | null; end_year: number | null; gpa: string | null }>;
  projects: Array<{ id: string; name: string; description: string | null; tech: string[] | null }>;
  skills: Array<{ label: string }>;
  /** Skills the learner earned in DevLearn quizzes. */
  earned: Array<{ skillId: string; label: string }>;
}

/** Database rows -> the form model the editor sections already use. */
export function rowsToCv({ cv, profile, experiences, educations, projects, skills, earned }: CvRows): Cv {
  const labels = skills.map((s) => s.label);
  return {
    id: cv.id,
    name: cv.name,
    targetRole: cv.target_role ?? "",
    targetTech: cv.technology?.name ?? "",
    template: cv.template?.name ?? "Clean",
    atsScore: cv.ats_score ?? 0,
    updated: timeAgo(cv.updated_at),
    isDefault: cv.is_default,
    person: {
      firstName: cv.first_name ?? profile.first_name ?? "", lastName: cv.last_name ?? profile.last_name ?? "", email: cv.email ?? profile.email,
      jobTitle: cv.target_role ?? "", phone: cv.phone ?? "", location: cv.location ?? "", links: cv.links?.text ?? "",
    },
    summary: cv.summary ?? "",
    experiences: experiences.map((e) => ({
      id: e.id, title: e.title, company: e.company ?? "", location: e.location ?? "",
      period: formatPeriod(e.start_date, e.end_date), bullets: e.bullets?.length ? e.bullets : [""],
    })),
    educations: educations.map((e) => ({
      id: e.id, degree: e.degree, school: e.school ?? "", period: formatYears(e.start_year, e.end_year), gpa: e.gpa ?? undefined,
    })),
    projects: projects.map((p) => ({ id: p.id, name: p.name, description: p.description ?? "", tech: p.tech ?? [] })),
    skills: labels,
    suggestedSkills: earned.map((s) => s.label).filter((l) => !labels.includes(l)),
    languages: cv.languages ?? [],
  };
}

/** label -> skill id for skills earned through quizzes, so they keep their provenance when saved. */
export const earnedIndex = (earned: CvRows["earned"]) => new Map(earned.map((s) => [s.label, s.skillId]));

/** The form model -> the JSON that the save_cv database function expects. Call only on a valid CV. */
export function cvToSaveData(cv: Cv, earned: Map<string, string>, atsScore?: number) {
  const clean = (v: string) => v.trim();
  return {
    ...(atsScore === undefined ? {} : { ats_score: atsScore }),
    name: clean(cv.name),
    first_name: clean(cv.person.firstName),
    last_name: clean(cv.person.lastName),
    email: clean(cv.person.email),
    target_role: clean(cv.person.jobTitle),
    summary: cv.summary,
    phone: clean(cv.person.phone),
    location: clean(cv.person.location),
    links: { text: clean(cv.person.links) },
    languages: cv.languages,
    experiences: cv.experiences.map((e) => {
      const period = parsePeriod(e.period);
      return {
        title: clean(e.title), company: clean(e.company), location: clean(e.location),
        start_date: period.start, end_date: period.end, bullets: e.bullets.map(clean).filter(Boolean),
      };
    }),
    educations: cv.educations.map((e) => {
      const years = parseYears(e.period);
      return { degree: clean(e.degree), school: clean(e.school), start_year: years.startYear, end_year: years.endYear, gpa: clean(e.gpa ?? "") };
    }),
    projects: cv.projects.map((p) => ({ name: clean(p.name), description: clean(p.description), tech: p.tech })),
    skills: cv.skills.map((label) => ({ label, skill_id: earned.get(label) ?? null, source: earned.has(label) ? "quiz" : "self_assessed" })),
  };
}
