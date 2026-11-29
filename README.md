# DevLearn mobile

The DevLearn website as an Android and iOS app.

```
Flutter app (app/)  ->  NestJS API (api/)  ->  the website's Supabase project
```

The app holds no Supabase key and never talks to Supabase. The API acts as the logged-in learner (anon key + the learner's
token), so the database's own rules apply exactly as on the website. No database changes. See `docs/ANALYSIS.md`.

## What works (Phases 1, 2a to 2d, and notifications)

- Create account with an emailed code, log in, stay logged in, log out
- Forgot password with an emailed code
- Profile: view, edit, change password, sign out other devices
- Admin accounts are refused, as on the website
- Light and dark theme with the website's colors and fonts
- Onboarding, Home, Tracks with search, track levels and topics, lesson reader, mark complete, save a tip
- Topic quizzes with timer and resume, results with review and rankings, hide yourself from rankings
- AI tutor in a lesson, with the website's question limits
- CV builder: create, edit with autosave, templates, ATS score, PDF preview and share, import a PDF, tailor to a job, history
- Interview prep: plan from a job post, sessions, questions, typed answers with AI score, self-rating, outcome
- Push notifications from the website's sender, opening the matching screen; on/off choices under Profile > Notifications

Spoken answers are not in the app (the website's voice feature is switched off).
The API reuses the website's calculation code (`api/src/web/`); copy it again when the website changes.

## Next

| Phase | Contents |
|---|---|
| 3 | Avatar and CV uploads, push notifications, offline, tablets, deployment |

Also still missing: the Terms and Privacy checkbox does not link to the pages yet.

## Run it

1. API: follow `api/README.md` (you need the anon key).
2. App: follow `app/README.md`.
