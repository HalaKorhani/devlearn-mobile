// Copied from the website (src/features/cv/lib/tailorMessages.ts at 1a96696). Keep the two in step.
/**
 * What the AI card tells the learner after "Improve with AI". It only states what is true of what survived our checks:
 * the AI's own note may describe rewrites that were dropped, so it is never shown.
 */
export function aiResultMessage(added: number, dropped: number): string {
  const rewrites = (n: number) => (n === 1 ? "rewrite" : "rewrites");
  const be = (n: number) => (n === 1 ? "was" : "were");
  const it = (n: number) => (n === 1 ? "it" : "they");
  if (added > 0) {
    return `${added} ${added === 1 ? "rewrite was" : "rewrites were"} added below.${dropped > 0 ? ` ${dropped} more ${be(dropped)} dropped because ${it(dropped)} added things that are not on your CV.` : ""}`;
  }
  if (dropped > 0) {
    return `The AI suggested ${dropped} ${rewrites(dropped)}, but ${it(dropped)} ${be(dropped)} dropped because ${it(dropped)} added things that are not on your CV. Confirm the skills you have above, or add more detail to your experience, and try again.`;
  }
  return "The AI found nothing worth changing in what your CV says for this post.";
}
