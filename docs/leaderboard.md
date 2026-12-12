# Daily Leaderboard

The rules behind the Daily Leaderboard: points, ranking, sample players, privacy and known limitations.
The API contract (endpoint, response fields, settings) is in
[backend/README.md](../backend/README.md#daily-leaderboard).

> The points per goal are provisional and the sample players are **DUMMY** demo data. The team has not approved
> the weights yet.

## Points

A player earns 0-100 Daily Points per day by reaching their own targets.

| Goal | Max points | How they are earned |
|---|---|---|
| Exercise | 25 | Active minutes against `exercise_minutes_target` (30 for everyone) |
| Protein | 20 | Protein against the user's own daily target |
| Steps | 15 | Steps against the user's own target, or `steps_target` (8,000) when they have not set one |
| Water | 15 | Water against the user's own daily target |
| Sleep | 15 | The sleep sub-score of the Health Score (0-100), scaled to 15 |
| Stress check-in | 10 | One check-in earns all 10, whatever the rating |

- **Proportional and capped.** Exercise, protein, steps and water earn `max × min(actual / target, 1)`, rounded to a
  whole number. Going over a target earns nothing extra.
- **Sleep** uses the Health Score's own sub-score, so the two never disagree: 100 inside the recommended range for the
  user's age, 25 less per hour below it and 15 less per hour above it.
- **Incomplete profile.** Protein, water and sleep need a birth date and sex to have a target, and earn 0 without them.
  Exercise, steps and the stress check-in still earn points.
- **Weights** can be changed in `app_defaults`. If the six do not add up to exactly 100, the API ignores them, uses the
  defaults in the table above and logs one warning.

## Ranking

Players are ordered by:

1. Daily Points, highest first
2. Health Score of that day, highest first (no score counts as lowest)
3. Real users before sample players
4. User id or sample player id, so the order is stable

With `leaderboard_rank_by_health_score = 1`, steps 1 and 2 swap places.

## The day and the reset

- The ranked day is the **phone's local date**, sent as `date`, like on the other endpoints.
- The countdown on the Leaderboard screen runs to **00:00 Asia/Jakarta** after that date. On a phone set to another time
  zone, the date therefore changes at a different moment than the countdown shows.

## Sample players

The 19 sample players fill the board while there are few real users. They are DUMMY data from migration
`0007_leaderboard.sql`, and every user sees the same scores for them.

```
points = round(100 × skill × day factor × time-of-day factor)
```

| Part | Value |
|---|---|
| Skill | Fixed per player, 0.30-0.92 |
| Day factor | 0.6-1.0, from a hash of the date and the player id, so a player has better and worse days |
| Time-of-day factor | 0.05 until 06:59, then rises every whole hour to 1 at 21:00, in Asia/Jakarta. Past days use 1, future days 0.05 |

Their Health Score is `round(40 + 50 × skill × day factor)` and stays the same all day.
`leaderboard_sample_players_enabled = 0` removes them from the board.

## Privacy

**What other players see:** a display name, an avatar seed, Daily Points and Today's Health Score.

- The display name is the first name and last initial ("Annida Putri Sari" becomes "Annida S."). A name that contains
  "@" is shown as "Player".
- The avatar seed is a hash of the user id, so the response does not contain the id itself. It is not a secret.

**What is never sent about other players:** email, food, weight, sleep hours and stress levels. The points per goal are
only sent to the user they belong to.

**Who is on the board:** users who are opted in (the default) and have a birth date and sex in their profile. A user who
is opted in but has an incomplete profile sees their own row; others do not.

**Opting out** (Profile > "Show me on the leaderboard"):

- The user disappears from everyone else's board and player count, for yesterday too.
- They still see their own points and breakdown, but no rank, no list and no result for yesterday.
- They can opt in again at any time. Logs and points are not affected.

**Sample players are labelled.** They carry `is_sample: true` in the API and a "Sample" tag in the app, with the note
"Sample players are demo data, not real people."

## Known limitations

- Sample scores rise during the day, so a real user's rank can drop in the evening without any change in their points.
- "Yesterday" is recomputed on every request, not stored. It can change when older days are edited or when players opt in
  or out.
- The whole board is computed on every request. That is fine below about 100 users; beyond that it needs caching or
  stored results.
- The first request after the Render server has been asleep can be slow. Home and its leaderboard bar wait 20 seconds,
  pause for 5 and try once more, so an error can take up to about 45 seconds to appear.
- Only the route to the Leaderboard screen (`fadeSlideRoute`) respects "reduce motion". The other screens still use
  `slideRoute`, which ignores it.

## Fixes made along the way

- **Crash when closing the steps or sleep sheet** (`_dependents.isEmpty`). This bug was older than the leaderboard: the
  text controller was disposed while the sheet was still closing. The sheet now owns its controller (#14).
- **Sample day factor.** The first version of the hash gave all sample players almost the same factor on a given day. An
  extra mixing step now spreads them over the full 0.6-1.0 range (#11).
