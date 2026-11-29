# DevLearn mobile API (NestJS)

## Setup

```powershell
cd H:\flutter_projects\devlearn_mobile\api
```

```powershell
npm install
```

```powershell
Copy-Item .env.example .env
```

Open `.env` and paste the **anon (public)** key into `SUPABASE_ANON_KEY` (Supabase dashboard > Project settings > API
keys; it is also `NEXT_PUBLIC_SUPABASE_ANON_KEY` in the website's `.env.local`). The API refuses to start with a service
role or secret key.

## Run, test, build

```powershell
npm run start:dev
```

- Health: http://localhost:4000/api/v1/health
- Swagger: http://localhost:4000/api/docs

```powershell
npm test
```

```powershell
npm run build
```

## Environment variables

| Name | Required | Meaning |
|---|---|---|
| `SUPABASE_URL` | yes | The website's project URL |
| `SUPABASE_ANON_KEY` | yes | Anon (public) key |
| `PORT` | no | Default 4000 |
| `CORS_ORIGINS` | no | Browser origins allowed, comma separated |
| `TRUST_PROXY` | no | `1` behind one reverse proxy |
| `SWAGGER_ENABLED` | no | `false` hides `/api/docs` |

No `SUPABASE_JWT_SECRET` is needed: tokens are checked by Supabase itself.

## Endpoints

Every answer is `{ success, data, message, errors }`. Every route needs `Authorization: Bearer <access token>` except the
ones marked public.

| Endpoint | Public |
|---|---|
| `POST /auth/register`, `verify`, `resend`, `login`, `refresh`, `forgot-password` | yes |
| `POST /auth/reset-password` (needs the session from a recovery code), `change-password`, `logout` | no |
| `GET /auth/me` | no |
| `GET`, `PATCH /profile`; `POST /profile/avatar` (JPG, PNG, WebP, 2 MB) | no |
| `GET /health` | yes |
| `POST /devices/register`, `DELETE /devices`; `GET`, `PUT /settings/notifications` | no |
| `GET /onboarding/catalog`, `preview`; `POST /onboarding` | no |
| `GET /home`; `POST /visits`; `PUT`, `DELETE /tips/:id/save` | no |
| `GET /domains`, `/technologies` (`page`, `limit`, `domainId`, `search`), `/technologies/:slug`, `/search` | no |
| `POST /enrollments`; `GET /topics/:id`, `/lessons/:id`; `POST /lessons/:id/complete` | no |
| `GET /quizzes/:id`, `review`, `leaderboard`; `POST /quizzes/:id/attempts`, `/attempts/:id/answers`, `finish` | no |
| `GET`, `POST /lessons/:id/tutor`; `PUT /tutor/messages/:id/rating` | no |
| `GET`, `POST /cvs`; `GET`, `PUT`, `DELETE /cvs/:id`; `PATCH .../name`; `POST .../template`, `duplicate`, `default` | no |
| `POST /cvs/import` (PDF, 5 MB); `POST /cvs/:id/tailor/analyse`, `review`, `ai`, `apply` | no |
| `GET /cv-templates`, `/cv-tailorings` | no |
| `GET`, `POST /interview/plans`; `GET`, `PUT`, `DELETE /interview/plans/:id`; `PUT .../outcome`; `GET .../top-questions` | no |
| `POST /interview/preview`; `GET /interview/sessions/:id`; `POST .../prepare`, `finish` | no |
| `POST /interview/questions/:id/answers`; `POST /interview/answers/:id/score`; `PUT .../rating` | no |

Rate limits per IP: 10 a minute on the sensitive auth routes, 120 a minute elsewhere.

## Deploy (Render)

1. Put the project in a Git repository and create a **Web Service** with root directory `api`, runtime **Docker**.
2. Set `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `TRUST_PROXY=1`, `SWAGGER_ENABLED=false`.
3. Health check path: `/api/v1/health`.
4. Build the app with `--dart-define=API_BASE_URL=https://<your-service>.onrender.com/api/v1`.

Before real users: Supabase limits sign-ins, codes and token refreshes **per IP address**, and every app request now
comes from the API's one address. Check the limits under Supabase > Authentication > Rate limits.
