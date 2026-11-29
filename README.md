# DevLearn mobile

The DevLearn website as an Android and iOS app.

```
Flutter app (app/)  ->  NestJS API (api/)  ->  the website's Supabase project
```

The app holds no Supabase key and never talks to Supabase. The API acts as the logged-in learner (anon key + the learner's
token), so the database's own rules apply exactly as on the website. No database changes. See `docs/ANALYSIS.md`.

## Phase 1: what works

- Create account with an emailed code, log in, stay logged in, log out
- Forgot password with an emailed code
- Profile: view, edit, change password, sign out other devices
- Admin accounts are refused, as on the website
- Light and dark theme with the website's colors and fonts

## Next

| Phase | Contents |
|---|---|
| 2a | Onboarding, Home, Tracks, Lessons |
| 2b | Quizzes and rankings, AI tutor |
| 2c | CV builder |
| 2d | Interview prep |
| 3 | Avatar and CV uploads, push notifications, offline, tablets, deployment |

Still missing inside Phase 1 scope: the Terms and Privacy checkbox does not link to the pages yet.

## Run it

1. API: follow `api/README.md` (you need the anon key).
2. App: follow `app/README.md`.
