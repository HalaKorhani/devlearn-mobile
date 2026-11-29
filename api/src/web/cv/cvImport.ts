// Copied from the website (src/features/cv/lib/cvImport.ts at 1a96696). Keep the two in step.
import { parsePeriod, parseYears } from "./cvPeriod";

/**
 * Importing a CV: the text is read from the learner's PDF in the browser, the cv-import backend function turns it into
 * these fields (and drops anything not in the text), and the result becomes a normal CV the learner then reviews in
 * the editor. This file holds the pure parts: line joining and the mapping to what the save_cv database function stores.
 */

/** What the cv-import function answers with (same shape as its ImportedCv). */
export interface ImportedCv {
  firstName: string; lastName: string; email: string; jobTitle: string; phone: string; location: string; links: string; summary: string;
  experiences: Array<{ title: string; company: string; location: string; period: string; bullets: string[] }>;
  educations: Array<{ degree: string; school: string; period: string; gpa: string }>;
  projects: Array<{ name: string; description: string; tech: string[] }>;
  skills: string[];
  languages: string[];
}

/** One piece of PDF text: where it starts, and how wide it is when the PDF says so. */
export interface TextItem { text: string; x: number; y: number; width?: number; }

/** Pieces closer than this (in PDF units) belong to the same word: PDFs often split "Nov 2025" into "Nov 2" and "025". */
const WORD_GAP = 0.8;

/**
 * PDF text comes as loose pieces with positions. Pieces on the same line (the same height, give or take a point) are
 * joined left to right, and lines run top to bottom, so a heading and its dates stay on one line.
 */
export function itemsToLines(items: TextItem[]): string[] {
  const rows: Array<{ y: number; parts: TextItem[] }> = [];
  for (const it of [...items].filter((i) => i.text.trim() !== "").sort((a, b) => b.y - a.y)) {
    const row = rows.find((r) => Math.abs(r.y - it.y) <= 2.5);
    if (row) row.parts.push(it);
    else rows.push({ y: it.y, parts: [it] });
  }
  return rows.map((r) => {
    const parts = r.parts.sort((a, b) => a.x - b.x);
    let line = "";
    parts.forEach((p, i) => {
      const prev = parts[i - 1];
      const touching = !!prev && prev.width !== undefined && p.x - (prev.x + prev.width) < WORD_GAP && !/\s$/.test(prev.text) && !/^\s/.test(p.text);
      line += (i === 0 || touching ? "" : " ") + p.text;
    });
    return line.replace(/\s+/g, " ").trim();
  }).filter(Boolean);
}

/** A name for the new CV from the file name: "Hala_CV (2).pdf" -> "Hala CV". */
export function cvNameFromFile(fileName: string): string {
  const base = fileName.replace(/\.[^.]+$/, "").replace(/\(\d+\)/g, "").replace(/[_-]+/g, " ").replace(/\s+/g, " ").trim();
  return base ? base.slice(0, 80) : "Imported CV";
}

export interface ImportSave {
  data: Record<string, unknown>;
  /** Experience or education entries whose dates could not be read, so the learner is asked to check them. */
  unreadDates: number;
}

/** The imported CV -> the JSON that the save_cv database function expects. Skills start as self-assessed. */
export function importToSaveData(imp: ImportedCv): ImportSave {
  let unreadDates = 0;
  const data = {
    first_name: imp.firstName,
    last_name: imp.lastName,
    email: imp.email,
    target_role: imp.jobTitle,
    summary: imp.summary,
    phone: imp.phone,
    location: imp.location,
    links: { text: imp.links },
    languages: imp.languages,
    experiences: imp.experiences.map((e) => {
      const p = parsePeriod(e.period);
      if (e.period.trim() && p.error) unreadDates++;
      return { title: e.title, company: e.company, location: e.location, start_date: p.error ? null : p.start, end_date: p.error ? null : p.end, bullets: e.bullets };
    }),
    educations: imp.educations.map((e) => {
      const y = parseYears(e.period);
      if (e.period.trim() && y.error) unreadDates++;
      return { degree: e.degree, school: e.school, start_year: y.error ? null : y.startYear, end_year: y.error ? null : y.endYear, gpa: e.gpa };
    }),
    projects: imp.projects.map((p) => ({ name: p.name, description: p.description, tech: p.tech })),
    skills: imp.skills.map((label) => ({ label, skill_id: null, source: "self_assessed" })),
  };
  return { data, unreadDates };
}
