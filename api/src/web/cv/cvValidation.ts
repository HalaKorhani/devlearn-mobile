// Copied from the website (src/features/cv/lib/cvValidation.ts at 1a96696). Keep the two in step.
import type { Cv } from "../types";
import { parsePeriod, parseYears } from "./cvPeriod";

/** Field errors keyed like `name`, `exp:<id>:period`, `edu:<id>:degree`. Empty object = valid. */
export type CvErrors = Record<string, string>;

const filled = (...values: Array<string | undefined>) => values.some((v) => !!v?.trim());

/**
 * Blocks a save when something would be lost or stored wrong. The database ignores rows without a
 * title / degree / name, so a half-filled row must be flagged here instead of vanishing silently.
 */
export function validateCv(cv: Cv): CvErrors {
  const errors: CvErrors = {};

  if (!cv.name.trim()) errors.name = "Give your CV a name";
  else if (cv.name.length > 100) errors.name = "Keep the name under 100 characters";
  if (cv.summary.length > 1500) errors.summary = "Keep the summary under 1500 characters";
  if (cv.person.email.trim() && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(cv.person.email.trim())) errors.email = "Enter a valid email address";
  if (cv.person.phone.trim() && !/^[+\d\s().-]{5,30}$/.test(cv.person.phone.trim())) errors.phone = "Enter a valid phone number";

  for (const e of cv.experiences) {
    const hasContent = filled(e.company, e.location, e.period, ...e.bullets);
    if (!e.title.trim() && hasContent) errors[`exp:${e.id}:title`] = "Add a job title";
    const period = parsePeriod(e.period);
    if (period.error) errors[`exp:${e.id}:period`] = period.error;
  }

  for (const e of cv.educations) {
    if (!e.degree.trim() && filled(e.school, e.period, e.gpa)) errors[`edu:${e.id}:degree`] = "Add the degree";
    const years = parseYears(e.period);
    if (years.error) errors[`edu:${e.id}:period`] = years.error;
  }

  for (const p of cv.projects) {
    if (!p.name.trim() && (filled(p.description) || p.tech.length > 0)) errors[`proj:${p.id}:name`] = "Add the project name";
  }

  return errors;
}
