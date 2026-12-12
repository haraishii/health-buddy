# Health Buddy API

Go + PostgreSQL backend for the Health Buddy app. It serves the reference data from the
Data Requirements Brief (Packages 1-7), user accounts (sign up / sign in), and the user's daily logs.

> **All seed data is DUMMY.** Every reference row has `source = 'DUMMY ...'`. The numbers only make
> the screens look plausible; they are not verified against TKPI, AKG, the Compendium or real labels.
> Replace them with the team's package files before release.

## Run it

To run it on Render with Supabase (no local Go or Postgres needed), follow
[DEPLOY_RENDER.md](DEPLOY_RENDER.md) (Bahasa Indonesia, step by step).

**Option A: Docker** (no local Go or Postgres needed)

```bash
cd backend
docker compose up --build          # API on http://localhost:8080, Postgres on localhost:5432
docker compose run --rm api -reset -seed -no-serve   # start over from the SQL files
```

**Option B: local Go 1.22+ and your own Postgres 14+**

```bash
cd backend
cp .env.example .env               # edit DATABASE_URL if needed
set -a; . ./.env; set +a
go run ./cmd/api -seed             # migrate + load dummy data (once), then serve
go run ./cmd/api -reset -seed      # drop everything and reload
go test ./...
```

| Flag | Effect |
|---|---|
| `-migrate` | Apply pending files in `db/migrations/` |
| `-seed` | Also apply pending files in `db/seeds/` (dummy data, dev only) |
| `-reset` | Drop all tables first (dev only) |
| `-no-serve` | Exit after migrating/seeding |
| env `SEED_DUMMY_DATA=true` | Same as `-seed`, for hosts without a shell (Render) |

Each SQL file runs once and is recorded in `schema_migrations` / `seed_runs`. To change the schema,
add a new file (`0003_...sql`); never edit a file that has already been applied.

### AI Coach model (Ollama)

`POST /api/v1/me/coach/ask` sends free questions to an Ollama chat model when one is configured, with the
user's last 7 days, the rule-based facts and reviewed tips as context. Restricted topics still get the
reviewed safe answer and never reach the model. If the model fails or is slower than `OLLAMA_TIMEOUT`, the
rule-based answer is returned instead. AI answers carry `"model"` in the reply payload.

| Env | Default | |
|---|---|---|
| `OLLAMA_API_KEY` | empty (AI off) | Key from ollama.com/settings/keys. Server only, never in the app. |
| `OLLAMA_MODEL` | `gpt-oss:120b` | Any model from `https://ollama.com/api/tags` |
| `OLLAMA_TIMEOUT` | `12s` | Keep it under the app's 20 s request timeout |
| `OLLAMA_VISION_MODEL` | `gemma4:31b` | Scan Meal photos (`POST /me/meals/photo`); the only vision model in the free plan |
| `OLLAMA_VISION_TIMEOUT` | `30s` | Photo analysis limit; the app waits 90 s for this request (slow uploads included) |
| `PHOTO_DAILY_LIMIT` | `0` (none) | Photo analyses per user per day (UTC); over it the API answers 429 |
| `OLLAMA_BASE_URL` | `https://ollama.com` | `http://localhost:11434` uses a local `ollama serve` without a key (model e.g. `gpt-oss:120b-cloud`) |

Check a key with `bash scripts/check_ollama.sh` (reads `backend/.env`).

### Using Supabase as the database

1. Create a project in a region close to your users and server (e.g. Singapore for Indonesia).
2. Dashboard → **Connect** → copy a pooler connection string into `DATABASE_URL` (see `.env.example`):
   - **Session pooler, port 5432**: for an API that stays running (your laptop, a VPS, Fly.io, Render, Railway).
   - **Transaction pooler, port 6543**: for serverless hosts; add `default_query_exec_mode=simple_protocol`.
   - Avoid the "Direct connection" (`db.<ref>.supabase.co`): it is IPv6-only, which most home networks and hosts cannot reach.
3. Run `go run ./cmd/api -seed -no-serve` once to create the tables, then start the API normally.

The API connects as the `postgres` user and owns the tables. Migration `0003_enable_rls.sql` turns on
Row Level Security with no policies, so Supabase's public REST API (anon key) cannot read anything,
including `users.password_hash`. **Every new table must also get `ENABLE ROW LEVEL SECURITY`.**
Do not give the app the Supabase keys; the app only talks to this API.

`-reset` drops only this app's tables, but it still deletes all their data: never run it on the production project.

The test logs cover the 14 days ending on the day you seed. Run `-reset -seed` again later to move them to the current date.

## Test accounts

Password for all three: `password123`

| Email | Scenario (brief, "Test data") |
|---|---|
| `annida@example.com` | Student: sleep ~1.5 h lower in week 2, protein below target, high stress on 3 days |
| `bima@example.com` | Active: exercise 5-6 days/week, regular meals, lower stress on exercise days |
| `citra@example.com` | Inactive: low steps, frequent fried snacks, water below target |

New accounts can be created with `POST /api/v1/auth/signup`.

## API

All bodies are JSON. Endpoints under `/me` need `Authorization: Bearer <token>` from sign up / sign in.
Dates are `YYYY-MM-DD`; the app should always send its own local date (`date`, `from`, `to`), since
an omitted date means "today" in the server's time zone.

| Method & path | Purpose | Screen |
|---|---|---|
| `POST /api/v1/auth/signup` | `{email, password, name}` → token + user | |
| `POST /api/v1/auth/signin` | `{email, password}` → token + user | |
| `GET /api/v1/me`, `PATCH /api/v1/me` | Profile; PATCH any of `name, status, birth_date, sex, height_cm, weight_kg, life_stage, steps_target` | Profile |
| `GET /api/v1/me/targets` | Daily goals from Package 5 by age, sex, life stage | Profile, Food, Home |
| `PATCH /api/v1/me` (settings) | also `reminder_daily, reminder_bedtime, bedtime_time (HH:MM), weekly_summary, language (en/id), leaderboard_opt_in (true/false), clear_steps_target`. A field that is not sent stays as it is | Profile > Settings |
| `GET /api/v1/me/summary?date=` | Day totals, goal progress, Health Score, stress and activity level, tip | Home, Food, Profile, AI Coach |
| `GET /api/v1/me/analytics?from=&to=` | Per-day series and Health Score, balance, averages, % of targets, trends, AI Insights sentences, recommendation | Analytics, Food |
| `GET /api/v1/me/leaderboard?date=&limit=20` | Daily Leaderboard: own rank, Daily Points with a per-goal breakdown, top `limit` rows (1-100), yesterday's rank; see [Daily Leaderboard](#daily-leaderboard) | Home, Leaderboard |
| `POST /api/v1/me/coach/ask` | `{question_id}` or `{text}` → structured answer from the user's data; restricted topics get the safe answer | AI Coach |
| `GET /api/v1/me/coach/history` | Saved questions and answers, oldest first | AI Coach |
| `GET/POST /api/v1/me/meals`, `DELETE .../{id}` | POST one of `food_id`, `barcode` or `custom{...}`, plus `meal_time`, `servings` | Food, Scan Meal |
| `GET/POST /api/v1/me/exercises`, `DELETE .../{id}` | `{activity_id, minutes}`; kcal = MET × weight × hours | Log Exercise |
| `GET/POST /api/v1/me/stress` | `{level 1-10, factor_ids[]}`; response includes Low/Medium/High | Stress Check |
| `POST /api/v1/me/water` | `{amount_ml}` (default 250) → day total | Home |
| `PUT /api/v1/me/sleep/{date}` | `{hours}`; date = morning the night ended | Home |
| `PUT /api/v1/me/steps/{date}` | `{steps}` from Health Connect / HealthKit | Home |
| `GET /api/v1/foods?q=&category=&limit=&offset=&sort=popular` | Search Package 1 (name, English name, aliases) with labels; `sort=popular` = most logged | Scan Meal (Search) |
| `GET /api/v1/foods/{id}` | One food with labels | |
| `GET /api/v1/products/{barcode}` | Package 2 lookup | Scan Meal (Barcode) |
| `GET /api/v1/activities?group=` | Package 3 with derived intensity | Log Exercise |
| `GET /api/v1/stress/questionnaire` | Package 4 questions, score bands, stress factors | Stress Check |
| `GET /api/v1/coach/content` | Package 7: tips, quick questions, restricted topics, reminders, insight templates | AI Coach, Home |
| `GET /healthz` | Database check | |

The save endpoints (`POST /me/meals`, `POST /me/meals/batch`, `POST /me/exercises`, `POST /me/stress`,
`POST /me/water`, `PUT /me/sleep/{date}`, `PUT /me/steps/{date}`) also return an optional
`"leaderboard": {"points_before": 57, "points_after": 60}`: the user's Daily Points for that day before and
after the save. It sits next to the existing fields (the JSON stays flat) and is left out when it could not be
computed, so clients must treat it as optional. Saving the same photo batch again gives equal values.

### Daily Leaderboard

`GET /api/v1/me/leaderboard` ranks the day's players by Daily Points (0-100), earned by reaching the user's
own targets; more than the target earns nothing extra. Ties go to the higher Health Score, then real users
before sample players, then id.

| Goal | Points | Rule |
|---|---|---|
| Exercise | 25 | minutes / `exercise_minutes_target` (30), capped at 100% |
| Protein | 20 | protein / the user's target, capped |
| Steps | 15 | steps / the user's steps target (default 8,000), capped |
| Water | 15 | water / the user's target, capped |
| Sleep | 15 | the Health Score sleep part, scaled to 15 |
| Stress check-in | 10 | any stress log that day; the rating does not matter |

- Protein, water and sleep need a complete profile (birth date and sex); exercise, steps and stress score
  without one.
- Weights are `app_defaults` keys `leaderboard_weight_*` (provisional, DUMMY). If the six do not add up to 100
  the API uses 25/20/15/15/15/10 and logs one warning. `leaderboard_rank_by_health_score = 1` ranks by Health
  Score instead; `leaderboard_sample_players_enabled = 0` hides the sample players.
- Others are on the board when they opted in (`users.leaderboard_opt_in`, default true, changed with
  `PATCH /api/v1/me`) and have a profile.
  The caller always gets `me`; an opted-out caller gets `me.rank = null`, no entries and no `yesterday`.
- Others only ever see `display_name` (first word of the name plus the last word's initial), an
  `avatar_seed`, points and Health Score: never email, food, weight, sleep hours or stress levels.
- The 19 sample players come from `leaderboard_sample_players` (migration 0007, DUMMY data) and always have
  `is_sample: true`. Their points grow during the day in Asia/Jakarta and are the same for every caller.
- `date` is the app's local date (like the other endpoints); `resets_at` is 00:00 after it in Asia/Jakarta.
  `yesterday` is recomputed on request, so it is null for accounts created on the ranked day.
- The board is computed on request (a few queries per player), which is fine below about 100 users.

Example, shortened (the real `breakdown` has all six goals and `entries` has every row up to `limit`):

```json
{
  "date": "2026-12-11", "resets_at": "2026-12-12T00:00:00+07:00",
  "me": {"rank": 2, "points": 90, "health_score": 78,
         "breakdown": [{"key": "exercise", "earned": 17, "max": 25}, {"key": "protein", "earned": 20, "max": 20}]},
  "entries": [
    {"rank": 1, "display_name": "Bima", "avatar_seed": "ued8abca8", "points": 100, "health_score": 86, "is_me": false, "is_sample": false},
    {"rank": 3, "display_name": "Raka P.", "avatar_seed": "sample-01", "points": 70, "health_score": 77, "is_me": false, "is_sample": true}
  ],
  "total_players": 22, "yesterday": {"rank": 10, "total_players": 22}
}
```

Example:

```bash
TOKEN=$(curl -s localhost:8080/api/v1/auth/signin \
  -d '{"email":"annida@example.com","password":"password123"}' | jq -r .token)
curl -s localhost:8080/api/v1/me/summary -H "Authorization: Bearer $TOKEN"
curl -s localhost:8080/api/v1/me/meals -H "Authorization: Bearer $TOKEN" \
  -d '{"meal_time":"lunch","food_id":"MK007","servings":1}'
```

## Schema compared with the brief

Column names follow the brief so the team's spreadsheets can be imported as-is. Additions:

| Table | Added | Why |
|---|---|---|
| `foods` | `name_en`, `aliases` | English UI; search by "nasgor" etc. |
| `packaged_products` | `product_group`, `serving_unit` | Per-group quota; the brief's `serving_size` has no unit |
| `activities` | `activity_group`, generated `intensity` | Maps the Log Exercise buttons + Light/Moderate/Hard to one MET row |
| `stress_score_bands` | `scale_min`, `scale_max` | Maps the daily 1-10 slider to Low/Medium/High |
| `stress_factors` | new table | The "What's on your mind?" chips |
| `nutrition_targets` | `life_stage`, `values_are_additions` | AKG lists pregnancy/breastfeeding as additions |
| `sleep_recommendations` | split out | Sleep bodies use different age groups than AKG |
| `app_defaults` | new table | Steps target (a developer decision, not in AKG) |
| `food_label_rules` | `nutrient`, `operator`, `basis` | So the app can evaluate the rule; drafts are ignored unless `ALLOW_DRAFT_LABEL_RULES=true` |
| `reminder_texts` | `kind` | Profile has daily, bedtime and weekly-summary switches |
| `insight_templates` | new table (7E) | Sentences for AI Insights with `{placeholders}` |

Migration `0004_app_features.sql` adds what the screens need beyond the brief: `trigger_key` and English
text for tips (so the API can pick a tip), `template_text_en`, `keywords` for restricted topics, the
Profile settings columns on `users`, and `coach_chat_messages` for the AI Coach history.

**Health Score is provisional.** Weights live in `app_defaults` (`health_weight_*`, equal for now) until
experts decide (open question 4 in the brief). Each part is 0-100: nutrition (protein, fibre, calories vs
target), sleep (inside the recommended range), stress (10 = 0 points), exercise (steps vs target and
minutes vs `exercise_minutes_target`). See `internal/api/insights.go`.

The AI Coach is rule-based: answers are built from the user's last 7 days, the tip library and the
sentence templates. There is no free-form AI model yet.
