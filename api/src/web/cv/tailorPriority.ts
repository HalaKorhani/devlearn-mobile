// Copied from the website (src/features/cv/lib/tailorPriority.ts at 1a96696). Keep the two in step.
import type { Priority } from "./jobMatch";

/**
 * Decides whether a skill named in a job post is a must-have or only a nice-to-have, from the post's own words. No AI.
 *   - a clause that says so ("Firebase experience is a plus", "preferred", "bonus", "an advantage")
 *   - or a list that sits under a heading such as "Nice to have:" or "Bonus points" until the next heading
 * Everything else is a must-have, which is the safe reading: a skill the post may need is never quietly downgraded.
 */

const PREFERRED_CUE = /\b(?:nice[- ]to[- ]haves?|good to have|a plus|big plus|bonus(?: points?)?|preferred|desirable|advantages?|advantageous|beneficial|optional|ideally|an asset)\b/i;
const PREFERRED_HEADER = /^(?:nice[- ]to[- ]haves?|good to have|preferred(?: qualifications| skills| experience)?|bonus(?: points?)?|plus(?:es)?|desirable(?: skills)?|extras?)\b/i;

const stripLine = (raw: string) => raw.replace(/^[\s\-•*#>]+/, "").replace(/[*_`]/g, "").trim();
/** A heading is short, or ends with a colon ("Requirements:", "What we offer:"). */
const isHeading = (clean: string) => clean.length > 0 && (clean.endsWith(":") || clean.length <= 32);

/** The part of a line that holds `rel`, cut at ; . but and however, so one clause's "is a plus" does not spill onto its neighbour. */
function clauseAt(line: string, rel: number): string {
  let start = 0, end = line.length;
  for (const m of line.matchAll(/;|\.(?=\s)|\bbut\b|\bhowever\b/gi)) {
    const at = m.index ?? 0;
    if (at < rel) start = at + m[0].length; else { end = at; break; }
  }
  return line.slice(start, end);
}

export function priorityAt(text: string, index: number): Priority {
  let offset = 0;
  let section: Priority = "required";
  for (const line of text.split("\n")) {
    const end = offset + line.length;
    const clean = stripLine(line);
    const heading = isHeading(clean);
    const opensPreferred = heading && PREFERRED_HEADER.test(clean);
    if (index >= offset && index <= end) {
      if (opensPreferred || section === "preferred") return "preferred";
      return PREFERRED_CUE.test(clauseAt(line, index - offset)) ? "preferred" : "required";
    }
    if (opensPreferred) section = "preferred";
    else if (heading && clean.endsWith(":")) section = "required";     // any other heading ends the nice-to-have list
    offset = end + 1;
  }
  return "required";
}
