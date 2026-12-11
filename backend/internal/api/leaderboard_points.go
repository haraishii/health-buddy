package api

import (
	"hash/fnv"
	"log"
	"math"
	"sort"
	"sync"
	"time"
)

// --- Daily Leaderboard points (PRD "Daily Leaderboard", section 2) ---
// Players earn Daily Points (0-100) by reaching their own targets for the day. Doing more than a target
// earns nothing extra, so the board never rewards eating less or exercising beyond the target.
// The core functions are pure (no database) so they can be unit tested; period only supplies the inputs.

// pointsWeights are the maximum Daily Points per goal.
type pointsWeights struct {
	Exercise, Protein, Steps, Water, Sleep, Stress int
}

// defaultPointsWeights are the PRD's provisional weights (DUMMY until the team approves them).
// app_defaults leaderboard_weight_* overrides them; the same numbers are in seeds/0004_leaderboard_dummy.sql.
var defaultPointsWeights = pointsWeights{Exercise: 25, Protein: 20, Steps: 15, Water: 15, Sleep: 15, Stress: 10}

// pointsInput is one user's day: what they did and the targets it is measured against.
// A target of 0 means unknown (e.g. no birth date or sex yet); that goal then scores 0.
type pointsInput struct {
	ExerciseMinutes, ExerciseTarget float64
	ProteinG, ProteinTarget         float64
	Steps, StepsTarget              float64
	WaterMl, WaterTarget            float64
	// SleepScore is the Health Score's sleep sub-score (0-100) from scoreDay, so the two never disagree.
	// nil when no sleep was logged or there is no recommended range.
	SleepScore   *float64
	StressLogged bool // any rating counts, so a high-stress day is never punished
}

// GoalPoints is one goal's share of the Daily Points.
type GoalPoints struct {
	Key    string `json:"key"` // exercise, protein, steps, water, sleep, stress
	Earned int    `json:"earned"`
	Max    int    `json:"max"`
}

type DailyPoints struct {
	Total int          `json:"total"`
	Goals []GoalPoints `json:"goals"`
}

// dailyPoints scores one day: each goal earns max x min(actual / target, 1), rounded to a whole number.
func dailyPoints(in pointsInput, w pointsWeights) DailyPoints {
	proportional := func(actual, target float64, max int) int {
		if target <= 0 || max <= 0 {
			return 0
		}
		return int(math.Round(float64(max) * math.Min(math.Max(actual, 0)/target, 1)))
	}
	sleep := 0
	if in.SleepScore != nil && w.Sleep > 0 {
		sleep = int(math.Round(float64(w.Sleep) * math.Max(0, math.Min(*in.SleepScore, 100)) / 100))
	}
	stress := 0
	if in.StressLogged {
		stress = max(w.Stress, 0)
	}

	goals := []GoalPoints{
		{"exercise", proportional(in.ExerciseMinutes, in.ExerciseTarget, w.Exercise), w.Exercise},
		{"protein", proportional(in.ProteinG, in.ProteinTarget, w.Protein), w.Protein},
		{"steps", proportional(in.Steps, in.StepsTarget, w.Steps), w.Steps},
		{"water", proportional(in.WaterMl, in.WaterTarget, w.Water), w.Water},
		{"sleep", sleep, w.Sleep},
		{"stress", stress, w.Stress},
	}
	out := DailyPoints{Goals: goals}
	for _, g := range goals {
		out.Total += g.Earned
	}
	// The board is 0-100 even when app_defaults weights add up to more; the breakdown keeps the real values.
	out.Total = max(0, min(out.Total, 100))
	return out
}

func (w pointsWeights) sum() int {
	return w.Exercise + w.Protein + w.Steps + w.Water + w.Sleep + w.Stress
}

// badWeightsWarning makes sure a wrong set of weights is logged once per process, not once per player.
var badWeightsWarning sync.Once

// pointsWeights reads leaderboard_weight_* from app_defaults, with the PRD numbers as defaults for missing keys.
// Daily Points are out of 100, so a set that does not add up to exactly 100 is ignored and the defaults are used.
func (p *period) pointsWeights() pointsWeights {
	d := defaultPointsWeights
	get := func(key string, def int) int {
		return int(math.Round(math.Max(0, p.setting("leaderboard_weight_"+key, float64(def)))))
	}
	w := pointsWeights{
		Exercise: get("exercise", d.Exercise),
		Protein:  get("protein", d.Protein),
		Steps:    get("steps", d.Steps),
		Water:    get("water", d.Water),
		Sleep:    get("sleep", d.Sleep),
		Stress:   get("stress", d.Stress),
	}
	if w.sum() != 100 {
		badWeightsWarning.Do(func() {
			log.Printf("warning: app_defaults leaderboard_weight_* add up to %d, not 100; using the defaults "+
				"25/20/15/15/15/10", w.sum())
		})
		return d
	}
	return w
}

// stepsTarget works without a complete profile: the user's own target, else app_defaults steps_target.
func (p *period) stepsTarget() float64 {
	if p.targets != nil && p.targets.StepsTarget > 0 {
		return float64(p.targets.StepsTarget)
	}
	if p.user.StepsTarget != nil && *p.user.StepsTarget > 0 {
		return float64(*p.user.StepsTarget)
	}
	return p.setting("steps_target", 8000)
}

// pointsInput collects a day's totals and targets. Protein, water and sleep need the profile's targets;
// exercise (the global minutes target), steps and the stress check-in score without them.
func (p *period) pointsInput(d DayStats) pointsInput {
	in := pointsInput{
		ExerciseMinutes: float64(d.ExerciseMinutes),
		ExerciseTarget:  p.setting("exercise_minutes_target", 30),
		ProteinG:        d.ProteinG,
		StepsTarget:     p.stepsTarget(),
		WaterMl:         d.WaterMl,
		SleepScore:      p.scoreDay(d).Sleep,
		StressLogged:    d.StressAvg != nil,
	}
	if d.Steps != nil {
		in.Steps = float64(*d.Steps)
	}
	if t := p.targets; t != nil {
		in.ProteinTarget, in.WaterTarget = t.ProteinG, t.WaterMl
	}
	return in
}

// dailyPoints scores one of the period's days for the period's user.
func (p *period) dailyPoints(d DayStats) DailyPoints {
	return dailyPoints(p.pointsInput(d), p.pointsWeights())
}

// --- ranking ---

// boardPlayer is one row of the board before ranking: a real user (UserID) or a sample player (SampleID).
type boardPlayer struct {
	UserID      int64  // 0 for sample players
	SampleID    string // "" for real users
	Points      int
	HealthScore *float64 // that day's Health Score; nil when the day has no score
	Rank        int      // set by rankPlayers
}

// rankPlayers returns the players sorted best first with ranks 1..n. Daily Points decide, then the Health Score
// (none counts as lowest); byHealthScore swaps the two. The time points were reached is not stored, so remaining
// ties go to real users before sample players, then by user id or sample id, which keeps the order stable.
func rankPlayers(players []boardPlayer, byHealthScore bool) []boardPlayer {
	out := append([]boardPlayer(nil), players...)
	hs := func(p boardPlayer) float64 {
		if p.HealthScore == nil {
			return -1
		}
		return *p.HealthScore
	}
	sort.SliceStable(out, func(i, j int) bool {
		a, b := out[i], out[j]
		first, second := [2]float64{float64(a.Points), hs(a)}, [2]float64{float64(b.Points), hs(b)}
		if byHealthScore {
			first, second = [2]float64{hs(a), float64(a.Points)}, [2]float64{hs(b), float64(b.Points)}
		}
		for k := range first {
			if first[k] != second[k] {
				return first[k] > second[k]
			}
		}
		if (a.SampleID == "") != (b.SampleID == "") {
			return a.SampleID == ""
		}
		if a.UserID != b.UserID {
			return a.UserID < b.UserID
		}
		return a.SampleID < b.SampleID
	})
	for i := range out {
		out[i].Rank = i + 1
	}
	return out
}

// --- sample players ---

// leagueZone is the league time zone, Asia/Jakarta (UTC+7, no daylight saving). A fixed zone does not need
// the tz database in the container.
var leagueZone = time.FixedZone("WIB", 7*60*60)

// sampleScore is a DUMMY sample player's Daily Points on date (YYYY-MM-DD) as seen at now:
// round(100 x skill x day factor x time-of-day factor). It depends only on the inputs and the hour in the
// league time zone, so every user sees the same board, and it grows during the day.
func sampleScore(skill float64, playerID, date string, now time.Time) int {
	skill = math.Max(0, math.Min(skill, 1))
	v := math.Round(100 * skill * sampleDayFactor(date, playerID) * timeOfDayFactor(date, now))
	return int(math.Max(0, math.Min(v, 100)))
}

// sampleDayFactor varies a sample player's form from day to day: 0.6-1.0 from a hash of (date, player id).
func sampleDayFactor(date, playerID string) float64 {
	h := fnv.New64a()
	h.Write([]byte(date + "|" + playerID))
	// FNV alone barely changes when only the last character differs (SP01, SP02, ...), which would give every
	// player almost the same factor; the splitmix64 finalizer spreads the bits before scaling to 0-1.
	x := h.Sum64()
	x ^= x >> 30
	x *= 0xbf58476d1ce4e5b9
	x ^= x >> 27
	x *= 0x94d049bb133111eb
	x ^= x >> 31
	return 0.6 + 0.4*float64(x>>11)/(1<<53)
}

// timeOfDayFactor rises from 0.05 at 06:00 to 1 at 21:00 in the league time zone, by whole hours.
// A day that has ended counts as 1, a day that has not started as 0.05.
func timeOfDayFactor(date string, now time.Time) float64 {
	const start, end, floor = 6, 21, 0.05
	local := now.In(leagueZone)
	today := local.Format(dateLayout)
	switch {
	case date < today:
		return 1
	case date > today:
		return floor
	}
	f := float64(local.Hour()-start) / (end - start)
	return math.Max(floor, math.Min(f, 1))
}
