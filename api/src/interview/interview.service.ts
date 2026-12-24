import { BadRequestException, HttpException, Injectable, NotFoundException, ServiceUnavailableException } from '@nestjs/common';
import { SupabaseClient } from '@supabase/supabase-js';
import { AuthUser } from '../auth/auth.types';
import { must } from '../common/db';
import { SupabaseService } from '../supabase/supabase.service';
import {
  countdown, formatLong, formatWhen, isPast, KIND_TEXT, OUTCOME_TEXT, practisedKeys, QUESTION_KIND_TEXT, readiness,
  SCORE_BAND_TEXT, scoreBand, sessionState, STYLE_TEXT, toAnswer, toFeedback, toPlan, toPlanSummaries, toQuestion,
  toRequirements, toSession, typesLabel,
} from '../web/interview/planMap';
import { analyseDelivery } from '../web/interview/delivery';
import { formatMinutes, isTimeZone, localDate, localTime, previewPlan, RULES, usableHours, zonedToUtc } from '../web/interview/schedulePreview';
import { Availability, DAYS, InterviewPlan, PlanQuestion, PlanSession } from '../web/interview/types';
import { INTERVIEWER_LINES, InterviewerLine, isNoAnswer, isRepeatRequest } from '../web/interview/voiceInterview';

type Row = Record<string, unknown>;

const PLAN_COLUMNS = 'id, job_title, company, interview_at, timezone, interview_type, interview_types, availability, link_lessons, requirements, style, status, outcome, outcome_note, created_at';
const SESSION_COLUMNS = 'id, plan_id, seq, starts_at, minutes, kind, focus, lesson_ids, question_count, questions_ready, status, completed_at, key_points';
const QUESTION_COLUMNS = 'id, session_id, seq, kind, difficulty, prompt, code_snippet, requirement_key, most_likely, why, outline, star, mistakes, follow_ups, answer_sec';
const ANSWER_COLUMNS = 'id, question_id, mode, transcript, duration_sec, self_rating, ai_score, content_feedback, delivery_feedback, created_at';

export interface When {
  date: string;
  time: string;
  timezone: string;
}

/** The free hours, keeping only known days and complete ranges. */
export function cleanHours(input: unknown): Availability {
  const source = (input && typeof input === 'object' ? input : {}) as Record<string, unknown>;
  const out: Availability = {};
  for (const day of DAYS) {
    const list = Array.isArray(source[day]) ? (source[day] as unknown[]).slice(0, 6) : [];
    const hours = list
      .map((h) => ({ from: String((h as Row)?.from ?? ''), to: String((h as Row)?.to ?? '') }))
      .filter(usableHours);
    if (hours.length) out[day] = hours;
  }
  return out;
}

/** The instant of the interview, checked the way the website's form checks it. */
export function interviewInstant(when: When, now = new Date()): Date {
  if (!isTimeZone(when.timezone)) throw new BadRequestException('Unknown time zone.');
  const at = zonedToUtc(when.date, when.time, when.timezone);
  if (Number.isNaN(at.getTime())) throw new BadRequestException('Pick the date and time of your interview.');
  if (at.getTime() < now.getTime() + 3_600_000) throw new BadRequestException('The interview must be at least an hour from now.');
  if (at.getTime() > now.getTime() + RULES.maxDaysAhead * 86_400_000) throw new BadRequestException(`Pick a date within the next ${RULES.maxDaysAhead} days.`);
  return at;
}

/**
 * Interview prep. The AI work (reading the job post, writing questions, scoring answers) and the free plan limit live in
 * the interview-prep Edge Function; answers and progress go through checked database functions. How a plan is shown is
 * the website's own code.
 */
@Injectable()
export class InterviewService {
  constructor(private readonly supabase: SupabaseService) {}

  private db(user: AuthUser): SupabaseClient {
    return this.supabase.asUser(user.accessToken);
  }

  // ── reading ────────────────────────────────────────────────────────────────

  async list(user: AuthUser) {
    const db = this.db(user);
    const plans = must<Row[]>('interview plans', await db.from('interview_plans').select(PLAN_COLUMNS).eq('user_id', user.id).order('interview_at').limit(100), []);
    const ids = plans.map((p) => p.id as string);
    let cards: ReturnType<typeof toPlanSummaries> = [];
    const now = new Date();
    if (ids.length) {
      const [sessions, answers] = await Promise.all([
        db.from('interview_plan_sessions').select(SESSION_COLUMNS).in('plan_id', ids),
        db.from('interview_plan_answers').select('question_id, self_rating, ai_score, created_at, question:interview_plan_questions!inner(plan_id, requirement_key)').in('question.plan_id', ids),
      ]);
      const flat = must<Array<Row & { question: unknown }>>('interview answers', answers, []).map((a) => {
        const q = (Array.isArray(a.question) ? a.question[0] : a.question) as { plan_id: string; requirement_key: string | null } | null;
        return {
          plan_id: q?.plan_id ?? '', question_id: String(a.question_id), self_rating: (a.self_rating as string | null) ?? null,
          ai_score: typeof a.ai_score === 'number' ? a.ai_score : null, created_at: String(a.created_at), requirement_key: q?.requirement_key ?? null,
        };
      });
      cards = toPlanSummaries(plans, must<Row[]>('interview sessions', sessions, []), flat, now);
    }
    const allowance = await db.rpc('interview_plan_allowance', { p_user: user.id });
    const limits = (allowance.data ?? null) as { unlimited?: boolean; limit?: number | null; allowed?: boolean } | null;
    return {
      plans: cards.map((c) => ({
        ...c,
        when: formatWhen(c.interviewAt, c.timezone),
        typesLabel: typesLabel(c.interviewTypes),
        past: isPast(c.interviewAt, now),
        countdown: countdown(c.interviewAt, now),
        outcomeText: c.outcome ? OUTCOME_TEXT[c.outcome] : null,
        nextSession: c.nextSession
          ? { id: c.nextSession.id, when: formatWhen(c.nextSession.startsAt, c.timezone), kind: KIND_TEXT[c.nextSession.kind], focus: c.nextSession.focusNames }
          : null,
      })),
      // unknown is not "used up": the function decides in the end
      canCreate: limits?.allowed !== false,
    };
  }

  private async planRow(user: AuthUser, id: string): Promise<Row> {
    const row = must<Row | null>('interview plan', await this.db(user).from('interview_plans').select(PLAN_COLUMNS).eq('id', id).eq('user_id', user.id).maybeSingle(), null);
    if (!row) throw new NotFoundException('This interview was not found.');
    return row;
  }

  /** Sessions, questions and every try of a plan of the caller. */
  private async load(user: AuthUser, id: string) {
    const row = await this.planRow(user, id);
    const db = this.db(user);
    const [sessions, questions] = await Promise.all([
      db.from('interview_plan_sessions').select(SESSION_COLUMNS).eq('plan_id', id).order('seq'),
      db.from('interview_plan_questions').select(QUESTION_COLUMNS).eq('plan_id', id).order('seq'),
    ]);
    const questionRows = must<Row[]>('questions', questions, []);
    const answers = await this.answers(user, questionRows.map((q) => q.id as string));
    const plan = toPlan(row, must<Row[]>('sessions', sessions, []), questionRows, answers);
    const all = questionRows.map((q) => toQuestion(q, plan.requirements, answers.filter((a) => a.question_id === q.id).map(toAnswer)));
    return { plan, all };
  }

  private async answers(user: AuthUser, questionIds: string[]): Promise<Row[]> {
    if (!questionIds.length) return [];
    return must<Row[]>('answers', await this.db(user).from('interview_plan_answers').select(ANSWER_COLUMNS).in('question_id', questionIds), []);
  }

  private session(s: PlanSession, plan: Pick<InterviewPlan, 'timezone'>, now: Date) {
    return { ...s, when: formatWhen(s.startsAt, plan.timezone), state: sessionState(s, now, plan.timezone), kindText: KIND_TEXT[s.kind] };
  }

  async plan(user: AuthUser, id: string) {
    const { plan, all } = await this.load(user, id);
    const now = new Date();
    const practised = practisedKeys(all);
    const at = new Date(plan.interviewAt);
    return {
      id: plan.id,
      jobTitle: plan.jobTitle,
      company: plan.company,
      typesLabel: typesLabel(plan.interviewTypes),
      when: formatLong(plan.interviewAt, plan.timezone),
      past: isPast(plan.interviewAt, now),
      countdown: countdown(plan.interviewAt, now),
      style: STYLE_TEXT[plan.style],
      readiness: readiness(plan, all),
      outcome: plan.outcome,
      outcomeNote: plan.outcomeNote,
      requirements: plan.requirements.map((r) => ({ key: r.key, name: r.name, summary: r.summary, mustHave: r.priority === 'must', practised: practised.has(r.key) })),
      sessions: plan.sessions.map((s) => this.session(s, plan, now)),
      topQuestionCount: plan.topQuestions.length,
      // what the edit form starts from
      edit: { date: localDate(at, plan.timezone), time: localTime(at, plan.timezone), timezone: plan.timezone, availability: plan.availability, linkLessons: plan.linkLessons },
    };
  }

  private question(q: PlanQuestion) {
    const answers = q.answers.map((a) => ({ ...a, band: a.aiScore === null ? null : SCORE_BAND_TEXT[scoreBand(a.aiScore)] }));
    return { ...q, kindText: QUESTION_KIND_TEXT[q.kind], answers };
  }

  async topQuestions(user: AuthUser, planId: string) {
    const { plan } = await this.load(user, planId);
    return { planId: plan.id, title: 'Most likely questions', questions: plan.topQuestions.map((q) => this.question(q)) };
  }

  private async sessionRow(user: AuthUser, id: string) {
    const row = must<Row | null>('session', await this.db(user).from('interview_plan_sessions').select(SESSION_COLUMNS).eq('id', id).maybeSingle(), null);
    if (!row) throw new NotFoundException('This session was not found.');
    // the session belongs to whoever owns its plan
    const plan = await this.planRow(user, String(row.plan_id));
    return { row, plan };
  }

  async sessionView(user: AuthUser, id: string) {
    const { row, plan: planRow } = await this.sessionRow(user, id);
    const db = this.db(user);
    const requirements = toRequirements(planRow.requirements);
    const lessonIds = (row.lesson_ids as string[] | null) ?? [];
    const [questions, lessons] = await Promise.all([
      db.from('interview_plan_questions').select(QUESTION_COLUMNS).eq('session_id', id).order('seq'),
      lessonIds.length ? db.from('lessons').select('id, title, duration_min').in('id', lessonIds) : Promise.resolve({ data: [], error: null }),
    ]);
    const questionRows = must<Row[]>('questions', questions, []);
    const answers = await this.answers(user, questionRows.map((q) => q.id as string));
    const plan = toPlan(planRow, [], [], []);
    const order = new Map(lessonIds.map((l, i) => [l, i]));
    return {
      planId: plan.id,
      session: this.session(toSession(row, requirements), plan, new Date()),
      questions: questionRows.map((q) => this.question(toQuestion(q, requirements, answers.filter((a) => a.question_id === q.id).map(toAnswer)))),
      lessons: must<Row[]>('lessons', lessons, [])
        .map((l) => ({ id: String(l.id), title: String(l.title), durationMin: Number(l.duration_min) || 0 }))
        .sort((a, b) => (order.get(a.id) ?? 0) - (order.get(b.id) ?? 0)),
    };
  }

  // ── planning ───────────────────────────────────────────────────────────────

  /** "You have 14 h in 9 sessions", with the same rules the server plans by. */
  async preview(user: AuthUser, when: When, availability: unknown, planId?: string) {
    const at = interviewInstant(when);
    const hours = cleanHours(availability);
    let busy: Array<{ start: Date; minutes: number }> = [];
    if (planId) {
      await this.planRow(user, planId);
      // sessions finished early keep their slot: no new session is planned there
      const done = must<Row[]>('sessions', await this.db(user).from('interview_plan_sessions').select('starts_at, minutes').eq('plan_id', planId).eq('status', 'done'), []);
      busy = done.map((s) => ({ start: new Date(String(s.starts_at)), minutes: Number(s.minutes) }));
    }
    const p = previewPlan(hours, when.timezone, new Date(), at, busy);
    return { sessions: p.sessions, time: formatMinutes(p.minutes), lessThanADay: p.hoursLeft < 24 };
  }

  private usable(availability: unknown): Availability {
    const hours = cleanHours(availability);
    if (!Object.keys(hours).length) throw new BadRequestException('Add at least one time you are free.');
    return hours;
  }

  async create(user: AuthUser, input: When & { jobPost: string; jobTitle: string; company: string; interviewTypes: string[]; availability: unknown; linkLessons: boolean }) {
    const data = await this.invoke<{ plan_id: string }>(user, {
      action: 'create',
      job_post: input.jobPost,
      job_title: input.jobTitle,
      company: input.company,
      interview_at: interviewInstant(input).toISOString(),
      timezone: input.timezone,
      interview_types: input.interviewTypes,
      availability: this.usable(input.availability),
      link_lessons: input.linkLessons,
    });
    return { planId: data.plan_id };
  }

  async rebuild(user: AuthUser, id: string, input: When & { availability: unknown; linkLessons: boolean }) {
    await this.planRow(user, id);
    await this.invoke(user, {
      action: 'rebuild',
      plan_id: id,
      interview_at: interviewInstant(input).toISOString(),
      timezone: input.timezone,
      availability: this.usable(input.availability),
      link_lessons: input.linkLessons,
    });
  }

  // ── practising ─────────────────────────────────────────────────────────────

  /** Writes this session's questions the first time it is opened. */
  async prepare(user: AuthUser, sessionId: string) {
    await this.sessionRow(user, sessionId);
    await this.invoke(user, { action: 'questions', session_id: sessionId });
  }

  /** An answer with `delivery` was spoken. */
  async saveAnswer(user: AuthUser, questionId: string, text: string, durationSec: number, delivery?: Row) {
    const data = await this.rpc<{ id: string }>(user, 'save_interview_answer', { p_question_id: questionId, p_transcript: text, p_duration_sec: durationSec, p_mode: delivery ? 'spoken' : 'typed', ...(delivery ? { p_delivery: delivery } : {}) }, {
      bad_answer: 'Write an answer first (up to 8,000 characters).',
      not_found: 'This question is no longer in your plan.',
      voice_not_available: 'Spoken answers are not available yet.',
    });
    return { id: data.id };
  }

  async score(user: AuthUser, answerId: string) {
    const data = await this.invoke<{ score?: unknown; feedback?: unknown }>(user, { action: 'score', answer_id: answerId });
    if (typeof data.score !== 'number') throw new ServiceUnavailableException('This answer could not be scored.');
    return { score: data.score, band: SCORE_BAND_TEXT[scoreBand(data.score)], feedback: toFeedback(data.feedback) };
  }

  async rate(user: AuthUser, answerId: string, rating: string) {
    await this.rpc(user, 'rate_interview_answer', { p_answer_id: answerId, p_rating: rating }, { not_found: 'This answer is no longer in your plan.' });
  }

  async finish(user: AuthUser, sessionId: string) {
    await this.rpc(user, 'finish_interview_session', { p_session_id: sessionId }, { not_found: 'This session cannot be finished yet.' });
  }

  async remove(user: AuthUser, id: string) {
    await this.rpc(user, 'delete_interview_plan', { p_plan_id: id }, { not_found: 'This plan was already deleted.' });
  }

  async outcome(user: AuthUser, id: string, outcome: string | null, note: string) {
    await this.rpc(user, 'set_interview_outcome', { p_plan_id: id, p_outcome: outcome, p_note: note }, { not_found: 'This interview is no longer in your list.' });
  }

  // ── by voice ───────────────────────────────────────────────────────────────

  /** allowed: may answer out loud. interview: may also take the hands-free voice interview (Pro and Ultra). */
  async voiceAccess(user: AuthUser) {
    const { data } = await this.db(user).rpc('interview_voice_access');
    const d = (data ?? {}) as { allowed?: boolean; interview?: boolean; left_sec?: number };
    const allowed = d.allowed === true;
    return { allowed, interview: allowed && d.interview === true, leftSec: Number(d.left_sec) || 0 };
  }

  /**
   * A short-lived link to the interviewer's voice. Without one (url: null) the app reads the words with the phone's own
   * voice, so the interview never stops.
   */
  async speak(user: AuthUser, what: { questionId: string } | { phrase: InterviewerLine }) {
    const text = 'phrase' in what ? INTERVIEWER_LINES[what.phrase] : null;
    const { data, error } = await this.call(user, 'interview-speak', 'phrase' in what ? { phrase: what.phrase } : { question_id: what.questionId });
    const url = (data as { url?: unknown } | null)?.url;
    return { url: !error && typeof url === 'string' ? url : null, text };
  }

  /** The recording goes through this request only; neither this API nor the Edge Function keeps it. */
  async transcribe(user: AuthUser, audio: Buffer, input: { durationSec: number; question: string; speech: string }) {
    const form = new FormData();
    form.append('audio', new File([new Uint8Array(audio)], 'answer.m4a', { type: 'audio/mp4' }));
    form.append('duration_sec', String(input.durationSec));
    form.append('question', input.question.slice(0, 300));
    const data = await this.invoke<{ text?: unknown; left_sec?: unknown }>(user, form, 'interview-transcribe');
    if (typeof data.text !== 'string') throw new ServiceUnavailableException('The recording could not be read. Please try again.');
    const text = data.text;
    return {
      text,
      leftSec: Number(data.left_sec) || 0,
      kind: isRepeatRequest(text) ? 'repeat' : isNoAnswer(text) ? 'nothing' : 'answer',
      delivery: analyseDelivery({ transcript: text, durationSec: input.durationSec, levels: [...input.speech].map(Number), frameMs: 100 }),
    };
  }

  // ── helpers ────────────────────────────────────────────────────────────────

  private async rpc<T>(user: AuthUser, fn: string, args: Row, messages: Record<string, string>): Promise<T> {
    const { data, error } = await this.db(user).rpc(fn, args);
    if (error) {
      const known = Object.keys(messages).find((k) => error.message.includes(k));
      if (known) throw new HttpException(messages[known], known === 'not_found' ? 404 : 400);
      throw new BadRequestException('Something went wrong. Please try again.');
    }
    return data as T;
  }

  private call(user: AuthUser, name: string, body: Row | FormData) {
    return this.db(user).functions.invoke(name, { body, headers: { Authorization: `Bearer ${user.accessToken}` } });
  }

  private async invoke<T>(user: AuthUser, body: Row | FormData, name = 'interview-prep'): Promise<T> {
    const { data, error } = await this.call(user, name, body);
    if (error) {
      // the function answers { error, message }: pass its words and status on (402 = free plan limit)
      const response = (error as { context?: Response }).context;
      const answer = (await response?.json?.().catch(() => ({}))) as { error?: string; message?: string } | undefined;
      // today's voice minutes are a plan limit: 402 like the others, so the app can tell it from "too many requests"
      if (answer?.error === 'daily_limit' && answer.message) throw new HttpException(answer.message, 402);
      if (response && answer?.message) throw new HttpException(answer.message, response.status === 401 ? 503 : response.status);
      throw new ServiceUnavailableException('Something went wrong. Check your connection and try again.');
    }
    return data as T;
  }
}
