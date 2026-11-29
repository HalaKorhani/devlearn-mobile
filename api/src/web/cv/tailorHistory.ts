// Copied from the website (src/features/cv/lib/tailorHistory.ts at 1a96696). Keep the two in step.
import { formatDate } from "../format";

type Status = "pending" | "accepted" | "skipped";
const one = <T,>(v: T | T[] | null | undefined): T | null => (Array.isArray(v) ? v[0] ?? null : v ?? null);

/** A cv_tailorings row together with the related rows the history screen shows. Supabase may return a to-one embed as an object or an array. */
export interface HistoryRow {
  id: string;
  created_at: string;
  job_title: string | null;
  company: string | null;
  job_post: string;
  match_before: number | null;
  match_after: number | null;
  keywords_found: string[] | null;
  keywords_missing: string[] | null;
  cv_id: string;
  result_cv_id: string | null;
  source: { name: string } | Array<{ name: string }> | null;
  result: { id: string; name: string } | Array<{ id: string; name: string }> | null;
  cv_tailoring_changes: Array<{ id: string; section: string; old_text: string | null; new_text: string; status: Status }> | null;
}

export interface HistoryChange { id: string; section: string; oldText: string; newText: string; status: Status; }

export interface HistoryItem {
  id: string;
  /** The CV that was tailored (it still exists: tailorings are deleted with it). */
  cvId: string;
  sourceName: string;
  /** The tailored copy, or null once the learner deleted it. */
  resultCvId: string | null;
  resultName: string | null;
  jobTitle: string;
  company: string;
  jobPost: string;
  when: string;
  before: number | null;
  after: number | null;
  found: string[];
  missing: string[];
  changes: HistoryChange[];
  accepted: number;
  skipped: number;
  pending: number;
}

/** Accepted edits first, then skipped, then the ones never reviewed; same order within a group. */
const ORDER: Record<Status, number> = { accepted: 0, skipped: 1, pending: 2 };

export function toHistoryItem(row: HistoryRow): HistoryItem {
  const changes: HistoryChange[] = (row.cv_tailoring_changes ?? [])
    .map((c) => ({ id: c.id, section: c.section, oldText: c.old_text ?? "", newText: c.new_text, status: c.status }))
    .sort((a, b) => ORDER[a.status] - ORDER[b.status] || a.section.localeCompare(b.section));
  const result = one(row.result);
  return {
    id: row.id,
    cvId: row.cv_id,
    sourceName: one(row.source)?.name ?? "A CV",
    resultCvId: result?.id ?? null,
    resultName: result?.name ?? null,
    jobTitle: row.job_title?.trim() || "Job post",
    company: row.company?.trim() || "",
    jobPost: row.job_post,
    when: formatDate(row.created_at),
    before: row.match_before,
    after: row.match_after,
    found: row.keywords_found ?? [],
    missing: row.keywords_missing ?? [],
    changes,
    accepted: changes.filter((c) => c.status === "accepted").length,
    skipped: changes.filter((c) => c.status === "skipped").length,
    pending: changes.filter((c) => c.status === "pending").length,
  };
}
