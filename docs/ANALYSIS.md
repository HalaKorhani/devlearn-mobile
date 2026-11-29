# DevLearn Mobile: Step 1 analysis

Status: **waiting for your approval. No app or API code has been written yet.**

Based on the website's latest `main`, the Supabase repo, and read-only queries on the live project (`pzdvwfvyuxwdmmlufcdt`), 2026-11-29.

Goal: the same learner website, on Android and iOS. The admin console is not part of the app.

---

## 0. Decisions needed before any code

| # | Question | My recommendation |
|---|---|---|
| 1 | Your brief says the API uses the **service role key** for everything. That would break the website's logic (see below). | Call Supabase **as the logged-in user** |
| 2 | An older app exists in `H:\flutter_projects\devlearn_user`. | Leave it alone; build new in `devlearn_mobile` |
| 3 | Languages: the website is English only. | English only (Arabic later) |
| 4 | Where will the API be hosted? | Render (Docker); local while developing |

### Why the service role key is a problem here

The website's rules live inside the database: `complete_lesson`, `start_quiz_attempt`, `answer_quiz_question`, `enroll_in_technology`, `save_cv`, `complete_onboarding` and about 30 more functions identify the learner with `auth.uid()`. The AI features (Edge Functions) also need the learner's own token. With the service role key there is no user, so `auth.uid()` is empty and these calls fail. The only way around it would be to rewrite all that logic in Node, which would then drift from the website.

**Proposal:** for each request, the API creates a Supabase client with the **anon key + the learner's access token**.

- Same functions, same rules and same results as the website.
- Row Level Security (on for all 83 tables) stays as a second safety net behind the API's own checks.
- The app still holds no Supabase key and never talks to Supabase.
- The service role key is **not needed** for version 1, so it does not have to be on the server at all.
- Change to the brief: "one shared Supabase client" becomes "one factory that makes a client per request".

### The older app

`devlearn_user` ("DevPath") talks to Supabase directly, uses Provider, and points to a **different Supabase project** (`gmfdlknvtsirlfysseol`), so its data layer does not match the website. It also has uncommitted changes. I will not touch it. I can borrow screen ideas (onboarding, CV PDF) if you like.

---

## 1. What the website does

| Area | Features |
|---|---|
| Accounts | Sign up with a 6-digit email code, log in, forgot password with a code, admin accounts refused |
| Onboarding | Pick technologies, level, goals, sessions per day |
| Home | Continue learning, other tracks, streak, up next, readiness score, today's "Did you know" tip, latest articles, next interview |
| Tracks | Domains and technologies, Junior / Mid / Senior level, topic outline with progress and locks |
| Lessons | Blocks: heading, text, code, callout, steps, exercise, real-life scenario; FAQs; mark complete |
| AI tutor | Questions about the lesson, with a usage limit |
| Quizzes | Timed attempts, answer one by one, result, review, rankings |
| CV builder | Create, edit, duplicate, delete, default CV, templates, ATS score, import from PDF, tailor to a job with AI, history, print to PDF |
| Interview prep | Job post to plan, sessions, questions, typed answers, AI score and self-rating, top questions, outcome |
| Profile | Stats, skills, badges, weekly minutes |
| Settings | Account and avatar, learning plan, rankings visibility, notifications, push, password, sign out other devices, delete account |
| Roadmaps | **"Coming soon"** only (live database has 0 roadmaps) |
| Public | Landing page, terms, privacy, cookies |

## 2. Supabase as it is

- **83 tables, Row Level Security on all of them.** No new tables or columns are needed.
- **Storage:** `avatars` (public, 2 MB, PNG/JPEG/WebP), `lesson-media` (public, 10 MB), `article-covers` (public, 4 MB), `cv-exports` (private, 5 MB).
- **Main learner tables:** `profiles` (role column), `learning_prefs`, `enrollments`, `domains`, `technologies`, `topics`, `lessons`, `lesson_blocks`, `lesson_faqs`, `lesson_progress`, `topic_progress`, `quizzes`, `quiz_questions`, `quiz_options`, `quiz_attempts`, `quiz_answers`, `streaks`, `daily_activity`, `skills`, `user_skills`, `badges`, `user_badges`, `cvs`, `cv_*`, `ats_rules`, `interview_plan*`, `tutor_conversations`, `tutor_messages`, `notification_templates`, `notification_prefs`, `push_tokens`, `articles`, `feature_flags`.
- **Functions the app will reuse:** listed per endpoint below. Quiz grading happens in the database, so correct answers are not sent before answering.
- **Edge Functions:** `tutor-ask`, `cv-import`, `cv-tailor`, `interview-prep`, `delete-account` (used by the app); `push-send`, `interview-reminders` (scheduled every 15 minutes, nothing to change).
- **Feature flags:** `did_you_know` and `roadmaps` on; `interview_voice`, `arabic_content`, `live_coding`, `public_profiles` off. (`roadmaps` is on, yet the page still says "coming soon".)
- **Realtime:** not used. No WebSockets needed.

## 3. Website pages to mobile screens

Bottom bar: **Home · Tracks · Career · Profile**.

| Website | Mobile |
|---|---|
| `/` landing | One short welcome screen with Log in / Sign up |
| `/login`, `/signup`, `/signup/verify` | Log in, Sign up, Enter code |
| `/forgot-password` (+ verify, reset) | Forgot password, Enter code, New password |
| `/onboarding/track`, `/level` | Two-step onboarding |
| `/home` | Home tab |
| `/tracks`, `/tracks/[slug]` | Tracks tab, Track detail (level switcher) |
| `/lessons/[id]` | Lesson reader |
| `/lessons/[id]/tutor` + side dock | Full-screen tutor chat |
| `/quizzes/[id]`, `/result` | Quiz runner, Result with review and rankings |
| `/cv`, `/cv/history` | Career tab: CVs; tailoring history |
| `/cv/[id]/edit` | Section list, one screen per section |
| `/cv/[id]/preview` | PDF preview with Share / Save |
| `/cv/[id]/tailor` | Job post, then suggestions |
| `/interview`, `/new`, `/[planId]`, `/edit`, `/top`, `/session/[id]` | Career tab: Interview home, New plan, Plan, Edit plan, Top questions, Session |
| `/profile` | Profile tab |
| `/settings` | Settings (from Profile), one screen per website tab |
| `/roadmaps` | "Coming soon" row, same as the website |
| `/terms`, `/privacy`, `/cookies` | Links in Settings |
| Top-bar search | Search on the Tracks tab |

## 4. API endpoints (`/api/v1`)

Every response: `{ success, data, message, errors }`. Lists take `page`, `limit` and return `total`.
**Auth** "User" = valid access token **and** role is not `admin` / `super_admin` (same as the website). "No" = public, strictly rate limited.

### Auth

| Method and path | Auth | Body | Returns | Supabase |
|---|---|---|---|---|
| POST `/auth/register` | No | email, password, firstName, lastName | needsCode | `signUp` |
| POST `/auth/verify` | No | email, code, type (signup, recovery) | session | `verifyOtp` |
| POST `/auth/resend` | No | email, type | ok | `resend`, `resetPasswordForEmail` |
| POST `/auth/login` | No | email, password | session, user | `signInWithPassword`; reads `profiles` |
| POST `/auth/refresh` | No | refreshToken | session | `refreshSession` |
| POST `/auth/logout` | User | scope (local, others) | ok | `signOut` |
| POST `/auth/forgot-password` | No | email | ok | `resetPasswordForEmail` |
| POST `/auth/reset-password` | Recovery session | password | ok | `updateUser` |
| POST `/auth/change-password` | User | currentPassword, newPassword | ok | `signInWithPassword`, `updateUser` |
| GET `/auth/me` | User | | user, role, onboardingDone | `profiles`, `learning_prefs` |

No Google or Apple sign-in: the website has none.

### Profile, settings, devices

| Method and path | Body | Returns | Supabase |
|---|---|---|---|
| GET `/profile` | | profile, prefs | `profiles`, `learning_prefs` |
| PATCH `/profile` | firstName, lastName, timezone, language, gender, country | profile | `save_profile` |
| POST `/profile/avatar` | image file | avatarUrl | bucket `avatars`, `save_profile` |
| GET `/profile/stats` | | stats, skills, badges, weekly minutes | `lesson_progress`, `quiz_attempts`, `user_skills`, `badges`, `user_badges`, `daily_activity`, `streaks` |
| GET, PUT `/settings/learning` | level, sessionsPerDay, goals, reminderTime | prefs | `save_learning_prefs` |
| PUT `/settings/rankings` | showInRankings | ok | `profiles` |
| GET, PUT `/settings/notifications` | key, enabled | list | `notification_templates`, `notification_prefs` |
| POST `/devices/register` | token, platform | ok | `register_push_token` (existing table `push_tokens`) |
| DELETE `/devices` | token | ok | `remove_push_device` |
| DELETE `/account` | confirm, password | ok | function `delete-account` |

### Onboarding, home, learning

All need User.

| Method and path | Body or query | Returns | Supabase |
|---|---|---|---|
| GET `/onboarding/catalog` | | domains, technologies, topics | content tables |
| POST `/onboarding` | level, sessionsPerDay, goals, technologyIds | ok | `complete_onboarding` |
| GET `/home` | | tracks, streak, up next, readiness, tip, articles, next interview | many reads, `my_daily_tip` |
| POST `/visits` | source | ok | `record_visit` |
| GET `/domains` | page | domains | `domains` |
| GET `/technologies` | domainId, search, page | technologies | `technologies`, `v_technology_stats` |
| GET `/technologies/:slug` | | detail, levels, my level | `technologies`, `enrollments` |
| GET `/technologies/:slug/outline` | level | topics with progress | `get_track_outline` |
| POST `/enrollments` | technologyId, level | enrollment | `enroll_in_technology` |
| GET `/search` | q, page | technologies, topics, lessons | content tables |
| GET `/topics/:id` | | topic, lessons, quiz | `topics`, `lessons`, `quizzes`, progress |
| GET `/lessons/:id` | | lesson, blocks, FAQs | `lessons`, `lesson_blocks`, `lesson_faqs` |
| POST `/lessons/:id/complete` | timeSpentSec | ok | `complete_lesson` |
| GET `/tutor/status` | | questions left | `tutor_status` |
| GET `/lessons/:id/tutor` | page | messages | `tutor_conversations`, `tutor_messages` |
| POST `/lessons/:id/tutor` | question | answer | function `tutor-ask` |

### Quizzes

| Method and path | Body | Returns | Supabase |
|---|---|---|---|
| GET `/quizzes/:id` | | settings, my best | `quizzes`, `quiz_attempts` |
| POST `/quizzes/:id/attempts` | | attempt, questions | `start_quiz_attempt` |
| POST `/attempts/:id/answers` | questionId, optionId | correct, explanation | `answer_quiz_question` |
| POST `/attempts/:id/finish` | | score, passed | `finish_quiz_attempt` |
| GET `/quizzes/:id/review` | | review | `quiz_attempt_review` |
| GET `/quizzes/:id/leaderboard` | limit | rankings | `quiz_leaderboard` |

### CV

| Method and path | Body | Returns | Supabase |
|---|---|---|---|
| GET `/cvs` | page | list | `cvs` |
| GET `/cv-templates` | | templates, ATS rules | `cv_templates`, `ats_rules` |
| POST `/cvs` | name, targetRole, template | cv | `create_cv` |
| GET `/cvs/:id` | | full cv | `cvs`, `cv_*` |
| PUT `/cvs/:id` | cv data | cv | `save_cv` |
| DELETE `/cvs/:id` | | ok | `delete_cv` |
| POST `/cvs/:id/duplicate`, `/default` | | cv | `duplicate_cv`, `set_default_cv` |
| POST `/cvs/import` | PDF file (multipart) | fields | API reads the text, then function `cv-import` |
| GET `/ai-trial/cv-tailor` | | trial left | `ai_trial_status` |
| POST `/cvs/:id/tailor` | jobPost, jobTitle, company | suggestions | function `cv-tailor` |
| POST `/cvs/:id/tailor/apply` | chosen changes | cv | `apply_tailoring` |
| GET `/cv-tailorings` | cvId, page | history | `cv_tailorings` |

### Interview prep

| Method and path | Body | Returns | Supabase |
|---|---|---|---|
| GET `/interview/plans` | page | plans, allowance | `interview_plans`, `interview_plan_allowance` |
| POST `/interview/plans` | job post, date, types, availability | plan | function `interview-prep` (create) |
| GET `/interview/plans/:id` | | sessions, progress | `interview_plan*` |
| PUT `/interview/plans/:id` | date, availability, link lessons | plan | `interview-prep` (rebuild) |
| DELETE `/interview/plans/:id` | | ok | `delete_interview_plan` |
| GET `/interview/plans/:id/top-questions` | | questions | `interview_plan_questions` |
| GET `/interview/sessions/:id` | | questions, answers | `interview_plan_*` |
| POST `/interview/sessions/:id/prepare` | | ready | `interview-prep` (questions) |
| POST `/interview/questions/:id/answers` | text, durationSec | answer id | `save_interview_answer` |
| POST `/interview/answers/:id/score` | | score, feedback | `interview-prep` (score) |
| PUT `/interview/answers/:id/rating` | rating | ok | `rate_interview_answer` |
| POST `/interview/sessions/:id/finish` | | sessions left | `finish_interview_session` |
| PUT `/interview/plans/:id/outcome` | outcome, note | ok | `set_interview_outcome` |

**Ownership:** for every `:id` that belongs to a person (CV, attempt, plan, session, answer), the API checks the owner and answers 404 otherwise; the database rules check it again.

## 5. What works differently on a phone

| Website | Problem on mobile | Instead |
|---|---|---|
| CV "print" to PDF | No browser print | Build the PDF on the phone, then share or save. Layout must be matched by hand per template |
| CV import reads the PDF in the browser | Different tools | Upload the file; the API extracts the text |
| Wide CV editor with live preview | Too narrow | One screen per section, separate preview |
| Browser push (`sw.js`) | Web only | Firebase Cloud Messaging; you add the Android and iOS apps in the Firebase console |
| Quiz timer | App can be sent to background | The database time limit decides; the timer resyncs on return |
| Long code blocks | Overflow | Horizontal scroll and a copy button |
| Pro plan | App stores restrict outside payment links | Show the plan and limits only, no purchase link |
| AI requests can take a minute | Phone may sleep | Long timeouts, progress screen, safe retry |
| Offline | Website has none | Cached lessons and home, plus a "no connection" banner; no offline quizzes |
| iOS build | Needs macOS | Android can be built here; the IPA needs a Mac or a cloud builder |

## 6. Look and feel

- Colors: violet `#3D2645`, plum `#832161`, magenta `#DA4167`, ghost `#F0EFF4`, black `#000000`. Dark theme values copied from the website.
- Fonts: Sora (headings), DM Sans (text), JetBrains Mono (code).
- Logo: `public/brand/logo-mark.png` and the website's app icons.

## 7. Plan

Layout:

```
H:\flutter_projects\devlearn_mobile\
  app\    Flutter (Riverpod, Dio, go_router, secure storage)
  api\    NestJS + TypeScript (Swagger at /api/docs)
  docs\   this analysis, deployment notes
```

Tools here: Flutter 3.41.9, Dart 3.11.5, Node 24.

| Phase | Contents |
|---|---|
| 1 | API auth and profile; app theme, routing, sign up, log in, codes, password reset, profile |
| 2a | Onboarding, Home, Tracks, Lessons |
| 2b | Quizzes and rankings, AI tutor |
| 2c | CV builder |
| 2d | Interview prep |
| 3 | Avatar and CV uploads, push notifications, offline, tablets, polish, deployment |

I stop after each phase for your review.

## 8. What I will need from you

- **Phase 1:** the anon (public) key in `api\.env`. You add it yourself, or I copy it from the website's local env file if you say so.
- **Phase 3:** Firebase Android and iOS config files.
- **Deployment:** a Render (or other) account.
- **iOS:** a Mac or a cloud build service, and an Apple developer account to publish.
