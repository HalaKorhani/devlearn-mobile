import { BadRequestException, ConflictException, HttpException, Injectable, NotFoundException, ServiceUnavailableException } from '@nestjs/common';
import { SupabaseClient } from '@supabase/supabase-js';
import { AuthUser } from '../auth/auth.types';
import { must, one } from '../common/db';
import { SupabaseService } from '../supabase/supabase.service';
import { AtsRule, scoreCv } from '../web/cv/atsScore';
import { cvNameFromFile, importToSaveData, ImportedCv } from '../web/cv/cvImport';
import { CvRows, cvToSaveData, earnedIndex, rowsToCv } from '../web/cv/cvMapping';
import { validateCv } from '../web/cv/cvValidation';
import { gapSkills, scoreJobMatch } from '../web/cv/jobMatch';
import { HistoryRow, toHistoryItem } from '../web/cv/tailorHistory';
import { analysePost, analyseRequirements, buildKeywords, SkillRow } from '../web/cv/tailorKeywords';
import { aiResultMessage } from '../web/cv/tailorMessages';
import { analyseTailoring, applyChanges, changesToRows, claimSkill, openGaps, TailorChange } from '../web/cv/tailorSuggestions';
import { timeAgo } from '../web/format';
import { Cv } from '../web/types';
import { parseChanges, parseCv, sectionCompletion } from './cv.input';
import { PdfReader } from './pdf-reader';

const NOT_FOUND = 'This CV was not found.';
const CONFLICT = 'This CV was changed in another tab or device. Reload to get the latest version.';

export interface JobPost {
  jobTitle: string;
  company: string;
  jobPost: string;
}

interface Loaded {
  cv: Cv;
  updatedAt: string;
  template: string;
  earned: CvRows['earned'];
  rules: AtsRule[];
}

/**
 * The CV builder. Saving, copying and deleting go through the database functions the website uses (which check
 * ownership); scoring, validation and job matching are the website's own code.
 */
@Injectable()
export class CvService {
  constructor(
    private readonly supabase: SupabaseService,
    private readonly pdf: PdfReader,
  ) {}

  private db(user: AuthUser): SupabaseClient {
    return this.supabase.asUser(user.accessToken);
  }

  async list(user: AuthUser) {
    const db = this.db(user);
    const [cvs, tailored] = await Promise.all([
      db.from('cvs').select('id, name, target_role, is_default, ats_score, updated_at, template:cv_templates(name)').eq('user_id', user.id).order('is_default', { ascending: false }).order('updated_at', { ascending: false }),
      db.from('cv_tailorings').select('result_cv_id, company').not('result_cv_id', 'is', null),
    ]);
    const company = new Map(must<Array<{ result_cv_id: string; company: string | null }>>('tailorings', tailored, []).map((r) => [r.result_cv_id, r.company]));
    return must<Array<Record<string, unknown>>>('cvs', cvs, []).map((c) => ({
      id: String(c.id),
      name: String(c.name),
      targetRole: (c.target_role as string | null) ?? '',
      template: one(c.template as { name: string } | null)?.name ?? 'Clean',
      atsScore: (c.ats_score as number | null) ?? null,
      updated: timeAgo(String(c.updated_at)),
      isDefault: Boolean(c.is_default),
      tailoredFor: company.get(String(c.id)) ?? null,
    }));
  }

  async templates(user: AuthUser) {
    return must<Array<{ slug: string; name: string }>>('templates', await this.db(user).from('cv_templates').select('slug, name').eq('status', 'published').order('is_default', { ascending: false }).order('name'), []);
  }

  /** A CV of the caller with all its sections. */
  private async load(user: AuthUser, id: string): Promise<Loaded> {
    const db = this.db(user);
    const row = must<Record<string, unknown> | null>(
      'cv',
      await db.from('cvs').select('id, name, first_name, last_name, email, target_role, is_default, ats_score, updated_at, summary, phone, location, links, languages, template:cv_templates(name, slug), technology:technologies(name)').eq('id', id).eq('user_id', user.id).maybeSingle(),
      null,
    );
    // checked before the sections are read: they are only ever fetched for a CV the caller owns
    if (!row) throw new NotFoundException(NOT_FOUND);
    const [experiences, educations, projects, skills, profile, earned, rules] = await Promise.all([
      db.from('cv_experiences').select('id, title, company, location, start_date, end_date, bullets').eq('cv_id', id).order('sort_order'),
      db.from('cv_educations').select('id, degree, school, start_year, end_year, gpa').eq('cv_id', id).order('created_at'),
      db.from('cv_projects').select('id, name, description, tech').eq('cv_id', id).order('created_at'),
      db.from('cv_skills').select('label').eq('cv_id', id).order('sort_order'),
      db.from('profiles').select('first_name, last_name, email').eq('id', user.id).maybeSingle(),
      db.from('user_skills').select('skill_id, skills(name, cv_label)').eq('user_id', user.id),
      db.from('ats_rules').select('name, weight, config').eq('enabled', true),
    ]);
    const earnedRows: CvRows['earned'] = must<Array<{ skill_id: string; skills: unknown }>>('earned skills', earned, []).flatMap((r) => {
      const skill = one(r.skills as { name: string; cv_label: string | null } | null);
      return skill ? [{ skillId: r.skill_id, label: skill.cv_label ?? skill.name }] : [];
    });
    const template = one(row.template as { name: string; slug: string } | null);
    const cv = rowsToCv({
      cv: { ...row, template, technology: one(row.technology as { name: string } | null) } as unknown as CvRows['cv'],
      profile: must('profile', profile, { first_name: '', last_name: '', email: user.email }),
      experiences: must('experiences', experiences, []),
      educations: must('educations', educations, []),
      projects: must('projects', projects, []),
      skills: must('skills', skills, []),
      earned: earnedRows,
    });
    return {
      cv,
      updatedAt: String(row.updated_at),
      template: template?.slug ?? 'clean',
      earned: earnedRows,
      rules: must<Array<{ name: string; weight: number; config: unknown }>>('ATS rules', rules, []).map((r) => ({ name: r.name, weight: Number(r.weight), config: (r.config ?? {}) as Record<string, unknown> })),
    };
  }

  private describe(cv: Cv, rules: AtsRule[]) {
    return { ats: scoreCv(cv, rules, { template: cv.template }), completion: sectionCompletion(cv) };
  }

  async get(user: AuthUser, id: string) {
    const { cv, updatedAt, template, rules } = await this.load(user, id);
    return { cv, updatedAt, template, ...this.describe(cv, rules) };
  }

  /** Saves the whole CV, unless it is invalid or someone else saved it since the app last read it. */
  async save(user: AuthUser, id: string, input: unknown, knownUpdatedAt: string) {
    const current = await this.load(user, id);
    if (current.updatedAt !== knownUpdatedAt) throw new ConflictException(CONFLICT);
    const cv = parseCv(input, id, current.cv.template);
    const errors = validateCv(cv);
    if (Object.keys(errors).length) throw new BadRequestException(Object.values(errors));
    const description = this.describe(cv, current.rules);
    const saved = await this.rpc<{ updated_at: string }>(user, 'save_cv', { p_cv_id: id, p_data: cvToSaveData(cv, earnedIndex(current.earned), description.ats.score) });
    return { updatedAt: saved.updated_at, ...description };
  }

  /** The template changes the ATS score (columns read worse than one column), so both are saved together. */
  async setTemplate(user: AuthUser, id: string, slug: string) {
    const current = await this.load(user, id);
    const name = (await this.templates(user)).find((t) => t.slug === slug)?.name;
    if (!name) throw new BadRequestException('This template is not available.');
    const score = scoreCv({ ...current.cv, template: name }, current.rules, { template: name }).score;
    await this.rpc(user, 'save_cv', { p_cv_id: id, p_data: { template_slug: slug, ats_score: score } });
  }

  create(user: AuthUser, name: string, targetRole?: string, template?: string) {
    return this.rpc<{ id: string }>(user, 'create_cv', { p_name: name, p_target_role: targetRole || null, p_template_slug: template || null }).then((r) => ({ id: r.id }));
  }

  async rename(user: AuthUser, id: string, name: string) {
    await this.rpc(user, 'save_cv', { p_cv_id: id, p_data: { name } });
  }

  async call(user: AuthUser, fn: 'duplicate_cv' | 'set_default_cv' | 'delete_cv', id: string) {
    await this.rpc(user, fn, { p_cv_id: id });
  }

  /** Reads the PDF, lets the cv-import function sort it into fields, and makes a new CV from them. */
  async import(user: AuthUser, file: Buffer, fileName: string) {
    const text = await this.pdf.read(file);
    const data = await this.invoke<{ cv?: ImportedCv; dropped?: number }>(user, 'cv-import', { text }, 'Import could not be reached. You can still create the CV by typing it in.');
    if (!data?.cv) throw new ServiceUnavailableException('The import answer could not be read. Please try again.');
    const { id } = await this.create(user, cvNameFromFile(fileName), data.cv.jobTitle);
    const { data: fields, unreadDates } = importToSaveData(data.cv);
    try {
      await this.rpc(user, 'save_cv', { p_cv_id: id, p_data: fields });
    } catch (e) {
      // do not leave an empty CV behind
      await this.rpc(user, 'delete_cv', { p_cv_id: id }).catch(() => undefined);
      throw e;
    }
    return { id, unreadDates, dropped: data.dropped ?? 0 };
  }

  // ── tailoring ──────────────────────────────────────────────────────────────

  async trial(user: AuthUser) {
    const { data, error } = await this.db(user).rpc('ai_trial_status', { p_feature: 'cv_tailoring' });
    // unknown is not "used": the cv-tailor function decides in the end
    return error ? null : data;
  }

  private async vocabulary(user: AuthUser) {
    const rows = must<SkillRow[]>('skills', await this.db(user).from('skills').select('name, cv_label').order('name'), []);
    return buildKeywords(rows);
  }

  private async match(user: AuthUser, id: string, post: JobPost) {
    const [loaded, vocabulary] = await Promise.all([this.load(user, id), this.vocabulary(user)]);
    const { keywords, excluded } = analysePost(post.jobPost, vocabulary);
    const { requirements } = analyseRequirements(post.jobPost, vocabulary);
    return { loaded, keywords, excluded, requirements };
  }

  /** What the post asks for, how well the CV covers it, and the suggestions that need no AI. */
  async analyse(user: AuthUser, id: string, post: JobPost) {
    const { loaded, keywords, excluded, requirements } = await this.match(user, id, post);
    if (!keywords.length) {
      throw new BadRequestException(
        excluded.length
          ? `The only skills this post names are ones it says are not needed (${excluded.join(', ')}). Paste the full requirements, including the list of technologies.`
          : 'We could not find any skills we know in this post. Paste the full requirements, including the list of technologies.',
      );
    }
    const { cv } = loaded;
    const result = analyseTailoring(cv, { jobTitle: post.jobTitle, keywords, requirements });
    const before = scoreJobMatch(cv, requirements);
    return {
      keywords: result.keywords,
      excluded,
      changes: result.changes,
      before: before.percent,
      after: before.percent,
      gaps: openGaps(gapSkills(before.items), result.changes),
      // the AI rewords sentences already on the CV, so an empty one gives it nothing to work on
      canRewrite: cv.summary.trim() !== '' || cv.experiences.some((e) => e.bullets.some((b) => b.trim() !== '')),
      trial: await this.trial(user),
    };
  }

  /** The match with the accepted suggestions applied. `claim` adds a skill the learner says they have. */
  async review(user: AuthUser, id: string, post: JobPost, input: unknown, claim?: string) {
    const { loaded, requirements } = await this.match(user, id, post);
    let changes = parseChanges(input);
    if (claim) {
      const change = claimSkill(loaded.cv, claim);
      changes = changes.some((c) => c.id === change.id)
        ? changes.map((c) => (c.id === change.id ? { ...c, status: 'accepted' as const } : c))
        : [...changes, change];
    }
    const after = scoreJobMatch(applyChanges(loaded.cv, changes), requirements);
    return { changes, before: scoreJobMatch(loaded.cv, requirements).percent, after: after.percent, gaps: openGaps(gapSkills(after.items), changes) };
  }

  /** Rewrites from the cv-tailor function. The AI key and the free-trial rule live there. */
  async rewrite(user: AuthUser, id: string, post: JobPost, keywords: string[], confirmedSkills: string[]) {
    await this.load(user, id);
    const data = await this.invoke<{ changes?: Array<Omit<TailorChange, 'id' | 'status'>>; notes?: string; rejected?: number; trial?: unknown }>(
      user, 'cv-tailor', { cvId: id, ...post, keywords, confirmedSkills }, 'AI tailoring could not be reached. Your result without AI is still ready.',
    );
    const changes = (data.changes ?? []).map((c, i) => ({ ...c, id: `ai-${i}`, status: 'pending' as const }));
    return { changes, message: aiResultMessage(changes.length, data.rejected ?? 0), trial: data.trial ?? null };
  }

  /** Saves a tailored copy; the original CV is not changed. */
  async apply(user: AuthUser, id: string, post: JobPost, input: unknown) {
    const { loaded, keywords, requirements } = await this.match(user, id, post);
    const changes = parseChanges(input);
    const result = analyseTailoring(loaded.cv, { jobTitle: post.jobTitle, keywords, requirements });
    const tailored = applyChanges(loaded.cv, changes);
    const saved = await this.rpc<{ id: string }>(user, 'apply_tailoring', {
      p_cv_id: id,
      p_job_title: post.jobTitle,
      p_company: post.company,
      p_job_post: post.jobPost,
      p_match_before: scoreJobMatch(loaded.cv, requirements).percent,
      p_match_after: scoreJobMatch(tailored, requirements).percent,
      p_found: result.found,
      p_missing: result.missing,
      p_changes: changesToRows(changes),
      // the stored score is the general ATS score, not the job match
      p_data: cvToSaveData(tailored, earnedIndex(loaded.earned), scoreCv(tailored, loaded.rules, { template: tailored.template }).score),
    });
    return { id: saved.id };
  }

  async history(user: AuthUser) {
    const rows = must<unknown[]>(
      'tailoring history',
      await this.db(user).from('cv_tailorings')
        .select('id, created_at, job_title, company, job_post, match_before, match_after, keywords_found, keywords_missing, cv_id, result_cv_id, source:cvs!cv_id(name), result:cvs!result_cv_id(id, name), cv_tailoring_changes(id, section, old_text, new_text, status)')
        .eq('user_id', user.id).order('created_at', { ascending: false }).limit(100),
      [],
    );
    return (rows as HistoryRow[]).map(toHistoryItem);
  }

  // ── helpers ────────────────────────────────────────────────────────────────

  private async rpc<T>(user: AuthUser, fn: string, args: Record<string, unknown>): Promise<T> {
    const { data, error } = await this.db(user).rpc(fn, args);
    if (error) {
      if (/not.?found/i.test(error.message)) throw new NotFoundException(NOT_FOUND);
      // P0001 = a rule the function raised itself
      throw new BadRequestException(error.code === 'P0001' ? error.message : 'Could not save the CV. Please try again.');
    }
    return data as T;
  }

  private async invoke<T>(user: AuthUser, name: string, body: Record<string, unknown>, fallback: string): Promise<T> {
    const { data, error } = await this.db(user).functions.invoke(name, { body, headers: { Authorization: `Bearer ${user.accessToken}` } });
    if (error) {
      // our functions answer { error, message }: pass their words and status on
      const response = (error as { context?: Response }).context;
      const answer = (await response?.json?.().catch(() => ({}))) as { message?: string } | undefined;
      if (response && answer?.message) throw new HttpException(answer.message, response.status === 401 ? 503 : response.status);
      throw new ServiceUnavailableException(fallback);
    }
    return data as T;
  }
}
