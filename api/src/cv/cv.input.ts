import { BadRequestException } from '@nestjs/common';
import { TailorChange } from '../web/cv/tailorSuggestions';
import { Cv } from '../web/types';

/**
 * The CV and the tailoring suggestions come back from the app as nested JSON. These keep only the fields the website
 * knows, with the right types and sane sizes; the website's own validateCv then checks what they say.
 */
const rec = (v: unknown): Record<string, unknown> => (v && typeof v === 'object' && !Array.isArray(v) ? (v as Record<string, unknown>) : {});
const str = (v: unknown, max = 400): string => (typeof v === 'string' ? v.slice(0, max) : '');
const list = (v: unknown, max = 40): unknown[] => (Array.isArray(v) ? v.slice(0, max) : []);
const strings = (v: unknown, max = 60, length = 600): string[] => list(v, max).map((x) => str(x, length));

export function parseCv(input: unknown, id: string, template: string): Cv {
  const c = rec(input);
  if (!c.person) throw new BadRequestException('The CV is missing.');
  const p = rec(c.person);
  return {
    id,
    name: str(c.name, 200),
    targetRole: str(rec(c.person).jobTitle),
    targetTech: '',
    template,
    atsScore: 0,
    updated: '',
    person: {
      firstName: str(p.firstName, 100),
      lastName: str(p.lastName, 100),
      jobTitle: str(p.jobTitle, 200),
      phone: str(p.phone, 60),
      email: str(p.email, 200),
      location: str(p.location, 200),
      links: str(p.links, 600),
    },
    summary: str(c.summary, 5000),
    experiences: list(c.experiences).map((x, i) => {
      const e = rec(x);
      return { id: str(e.id, 80) || `e-${i}`, title: str(e.title), company: str(e.company), location: str(e.location), period: str(e.period, 60), bullets: strings(e.bullets, 30) };
    }),
    educations: list(c.educations).map((x, i) => {
      const e = rec(x);
      return { id: str(e.id, 80) || `ed-${i}`, degree: str(e.degree), school: str(e.school), period: str(e.period, 60), gpa: str(e.gpa, 20) };
    }),
    projects: list(c.projects).map((x, i) => {
      const e = rec(x);
      return { id: str(e.id, 80) || `p-${i}`, name: str(e.name), description: str(e.description, 2000), tech: strings(e.tech, 30, 80) };
    }),
    skills: strings(c.skills, 100, 80).filter(Boolean),
    suggestedSkills: [],
    languages: strings(c.languages, 20, 80).filter(Boolean),
  };
}

const KINDS = ['add-skills', 'order-skills', 'job-title', 'rewrite-summary', 'rewrite-bullet'];
const STATUSES = ['pending', 'accepted', 'skipped'];

export function parseChanges(input: unknown): TailorChange[] {
  return list(input, 100).map((x, i) => {
    const c = rec(x);
    const kind = str(c.kind, 40);
    const status = str(c.status, 20);
    if (!KINDS.includes(kind) || !STATUSES.includes(status)) throw new BadRequestException('A suggestion could not be read.');
    return {
      id: str(c.id, 120) || `c-${i}`,
      kind: kind as TailorChange['kind'],
      status: status as TailorChange['status'],
      section: str(c.section, 100),
      oldText: str(c.oldText, 2000),
      newText: str(c.newText, 2000),
      ...(Array.isArray(c.skills) ? { skills: strings(c.skills, 100, 80) } : {}),
      ...(typeof c.experienceId === 'string' ? { experienceId: c.experienceId.slice(0, 80) } : {}),
      ...(typeof c.bulletIndex === 'number' ? { bulletIndex: c.bulletIndex } : {}),
    };
  });
}

/** Completion per section, for the check marks (the website's sectionCompletion). */
export function sectionCompletion(cv: Cv): Record<string, boolean> {
  const p = cv.person;
  return {
    personal: !!(p.firstName && p.lastName && p.email && p.jobTitle),
    summary: cv.summary.trim().length > 40,
    experience: cv.experiences.some((e) => e.title && e.company && e.bullets.some((b) => b.trim())),
    education: cv.educations.some((e) => e.degree && e.school),
    projects: cv.projects.some((e) => e.name),
    skills: cv.skills.length >= 5,
    languages: cv.languages.length > 0,
  };
}
