# DevLearn mobile

The DevLearn website as an Android and iOS app.

```
Flutter app (app/)  ->  NestJS API (api/)  ->  the website's Supabase project
```

The app holds no Supabase key and never talks to Supabase. The API acts as the logged-in learner (anon key + the learner's
token), so the database's own rules apply exactly as on the website. No database changes. See `docs/ANALYSIS.md`.

## What works (Phases 1 to 3, except putting it online)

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
- App icon and splash screen, Terms / Privacy / Cookie pages (the website's text, copied into `app/assets/legal/`)
- Profile photo upload
- Offline: the last Home, tracks, lessons, profile, CV list and interview plans stay readable, with a banner

- Voice interview (Pro and Ultra) with a report, and answering one question out loud. Follows the website's `interview_voice` flag, plan limits and daily voice minutes

The API reuses the website's calculation code (`api/src/web/`); copy it again when the website changes.


Not done: hosting the API, tablet-specific layouts, release signing, store publishing, iOS build.

## Run it

1. API: follow `api/README.md` (you need the anon key).
2. App: follow `app/README.md`.
