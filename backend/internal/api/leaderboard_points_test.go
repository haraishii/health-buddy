package api

import (
	"bytes"
	"fmt"
	"log"
	"math"
	"os"
	"strings"
	"sync"
	"testing"
	"time"
)

func f64(v float64) *float64 { return &v }

func earned(dp DailyPoints) map[string]int {
	m := map[string]int{}
	for _, g := range dp.Goals {
		m[g.Key] = g.Earned
	}
	return m
}

func TestDailyPoints(t *testing.T) {
	full := pointsInput{
		ExerciseMinutes: 30, ExerciseTarget: 30, ProteinG: 60, ProteinTarget: 60, Steps: 8000, StepsTarget: 8000,
		WaterMl: 2000, WaterTarget: 2000, SleepScore: f64(100), StressLogged: true,
	}
	double := pointsInput{
		ExerciseMinutes: 600, ExerciseTarget: 30, ProteinG: 200, ProteinTarget: 60, Steps: 200000, StepsTarget: 8000,
		WaterMl: 5000, WaterTarget: 2000, SleepScore: f64(100), StressLogged: true,
	}
	for _, c := range []struct {
		name      string
		in        pointsInput
		wantTotal int
		want      map[string]int
	}{
		{"all targets reached", full, 100,
			map[string]int{"exercise": 25, "protein": 20, "steps": 15, "water": 15, "sleep": 15, "stress": 10}},
		{"more than the target earns nothing extra", double, 100,
			map[string]int{"exercise": 25, "protein": 20, "steps": 15, "water": 15, "sleep": 15, "stress": 10}},
		// 25 x 0.5 = 12.5 and 15 x 0.5 = 7.5 round half away from zero.
		{"proportional", pointsInput{ExerciseMinutes: 15, ExerciseTarget: 30, ProteinG: 30, ProteinTarget: 60,
			Steps: 4000, StepsTarget: 8000, WaterMl: 1000, WaterTarget: 2000, SleepScore: f64(75)}, 13 + 10 + 8 + 8 + 11,
			map[string]int{"exercise": 13, "protein": 10, "steps": 8, "water": 8, "sleep": 11, "stress": 0}},
		{"zero logs", pointsInput{ExerciseTarget: 30, ProteinTarget: 60, StepsTarget: 8000, WaterTarget: 2000}, 0,
			map[string]int{"exercise": 0, "protein": 0, "steps": 0, "water": 0, "sleep": 0, "stress": 0}},
		{"no targets: goal scores 0", pointsInput{ExerciseMinutes: 30, ProteinG: 60, Steps: 8000, WaterMl: 2000}, 0,
			map[string]int{"exercise": 0, "protein": 0, "steps": 0, "water": 0, "sleep": 0, "stress": 0}},
		{"stress check-in is all or nothing", pointsInput{StressLogged: true}, 10, map[string]int{"stress": 10}},
		{"negative amounts score 0", pointsInput{Steps: -5, StepsTarget: 8000, SleepScore: f64(-20)}, 0,
			map[string]int{"steps": 0, "sleep": 0}},
	} {
		t.Run(c.name, func(t *testing.T) {
			got := dailyPoints(c.in, defaultPointsWeights)
			if got.Total != c.wantTotal {
				t.Errorf("total = %d, want %d", got.Total, c.wantTotal)
			}
			e := earned(got)
			for k, v := range c.want {
				if e[k] != v {
					t.Errorf("%s = %d, want %d", k, e[k], v)
				}
			}
		})
	}
}

// Weights in app_defaults that do not add up to 100 are ignored: the defaults are used and one warning is logged.
func TestDailyPointsTotalCappedAt100(t *testing.T) {
	var logs bytes.Buffer
	log.SetOutput(&logs)
	t.Cleanup(func() { log.SetOutput(os.Stderr) })
	badWeightsWarning = sync.Once{}

	d := day(0)
	steps := 8000
	d.ExerciseMinutes, d.ProteinG, d.Steps, d.WaterMl, d.SleepHours, d.StressAvg = 30, 60, &steps, 2000, f64(8), f64(5)
	p := testPeriod(d)
	for key, v := range map[string]float64{"exercise": 40, "protein": 30, "steps": 20, "water": 20, "sleep": 20, "stress": 20} {
		p.settings["leaderboard_weight_"+key] = v // sums to 150
	}

	if w := p.pointsWeights(); w != defaultPointsWeights {
		t.Errorf("weights = %+v, want the defaults %+v", w, defaultPointsWeights)
	}
	got := p.dailyPoints(d)
	if got.Total != 100 {
		t.Errorf("total = %d, want 100", got.Total)
	}
	sum := 0
	for _, g := range got.Goals {
		sum += g.Earned
	}
	if sum != got.Total {
		t.Errorf("breakdown sums to %d, total is %d", sum, got.Total)
	}
	if e := earned(got); e["exercise"] != 25 || e["stress"] != 10 {
		t.Errorf("breakdown must use the default weights, got %v", e)
	}
	if n := strings.Count(logs.String(), "leaderboard_weight_* add up to 150"); n != 1 {
		t.Errorf("want exactly one warning, got %d in %q", n, logs.String())
	}
}

func TestDailyPointsMaxPerGoal(t *testing.T) {
	got := dailyPoints(pointsInput{}, defaultPointsWeights)
	want := map[string]int{"exercise": 25, "protein": 20, "steps": 15, "water": 15, "sleep": 15, "stress": 10}
	sum := 0
	for _, g := range got.Goals {
		if g.Max != want[g.Key] {
			t.Errorf("%s max = %d, want %d", g.Key, g.Max, want[g.Key])
		}
		sum += g.Max
	}
	if len(got.Goals) != 6 || sum != 100 {
		t.Errorf("want 6 goals worth 100 points, got %d goals worth %d", len(got.Goals), sum)
	}
}

// The period wrapper: targets from the profile, the sleep rule from scoreDay, defaults without a profile.
func TestPeriodDailyPoints(t *testing.T) {
	hours := func(h float64) DayStats {
		d := day(0)
		d.SleepHours = &h
		return d
	}
	// testPeriod's sleep range is 7-9 h. scoreDay: -25 per hour below, -15 per hour above, scaled to 15.
	for _, c := range []struct {
		name  string
		d     DayStats
		sleep int
	}{
		{"inside the range", hours(8), 15},
		{"on the lower edge", hours(7), 15},
		{"1 h below", hours(6), 11},  // 75 -> 11.25
		{"3 h below", hours(4), 4},   // 25 -> 3.75
		{"1 h above", hours(10), 13}, // 85 -> 12.75
		{"far below", hours(0), 0},
		{"not logged", day(0), 0},
	} {
		t.Run("sleep "+c.name, func(t *testing.T) {
			if got := earned(testPeriod(c.d).dailyPoints(c.d))["sleep"]; got != c.sleep {
				t.Errorf("sleep = %d, want %d", got, c.sleep)
			}
		})
	}

	t.Run("high stress rating still scores", func(t *testing.T) {
		d := day(0)
		d.StressAvg = f64(10)
		if got := earned(testPeriod(d).dailyPoints(d))["stress"]; got != 10 {
			t.Errorf("stress = %d, want 10", got)
		}
	})

	t.Run("empty profile: exercise, steps and stress still score", func(t *testing.T) {
		d := day(0)
		steps := 8000
		d.ExerciseMinutes, d.Steps, d.ProteinG, d.WaterMl, d.SleepHours, d.StressAvg = 30, &steps, 60, 2000, f64(8), f64(3)
		p := testPeriod(d)
		p.targets = nil // birth date or sex missing
		got := p.dailyPoints(d)
		want := map[string]int{"exercise": 25, "steps": 15, "stress": 10, "protein": 0, "water": 0, "sleep": 0}
		for k, v := range want {
			if earned(got)[k] != v {
				t.Errorf("%s = %d, want %d", k, earned(got)[k], v)
			}
		}
		if got.Total != 50 {
			t.Errorf("total = %d, want 50", got.Total)
		}
	})

	t.Run("steps target: own target, then app default, then 8000", func(t *testing.T) {
		p := testPeriod(day(0))
		p.targets = nil
		if got := p.stepsTarget(); got != 8000 {
			t.Errorf("no setting: %v, want 8000", got)
		}
		p.settings["steps_target"] = 6000
		if got := p.stepsTarget(); got != 6000 {
			t.Errorf("app default: %v, want 6000", got)
		}
		own := 10000
		p.user.StepsTarget = &own
		if got := p.stepsTarget(); got != 10000 {
			t.Errorf("own target: %v, want 10000", got)
		}
	})

	t.Run("weights and exercise target come from app_defaults", func(t *testing.T) {
		d := day(0)
		d.ExerciseMinutes = 20
		p := testPeriod(d)
		if w := p.pointsWeights(); w != defaultPointsWeights {
			t.Errorf("defaults: got %+v, want %+v", w, defaultPointsWeights)
		}
		p.settings["leaderboard_weight_exercise"] = 40
		p.settings["leaderboard_weight_protein"] = 5 // the six weights still add up to 100
		p.settings["exercise_minutes_target"] = 20
		if got := earned(p.dailyPoints(d))["exercise"]; got != 40 {
			t.Errorf("exercise = %d, want 40", got)
		}
	})
}

func TestRankPlayers(t *testing.T) {
	hs := f64
	players := []boardPlayer{
		{UserID: 7, Points: 60, HealthScore: hs(70)},
		{SampleID: "SP02", Points: 60, HealthScore: hs(70)},
		{UserID: 3, Points: 60, HealthScore: hs(70)},
		{UserID: 5, Points: 60, HealthScore: hs(80)},
		{UserID: 9, Points: 90, HealthScore: nil},
		{SampleID: "SP01", Points: 60, HealthScore: hs(70)},
		{UserID: 4, Points: 0, HealthScore: nil},
		{UserID: 2, Points: 60, HealthScore: nil},
	}
	key := func(p boardPlayer) any {
		if p.SampleID != "" {
			return p.SampleID
		}
		return p.UserID
	}

	got := rankPlayers(players, false)
	// Points, then Health Score (none is lowest), then real before sample, then id.
	want := []any{int64(9), int64(5), int64(3), int64(7), "SP01", "SP02", int64(2), int64(4)}
	for i, p := range got {
		if key(p) != want[i] || p.Rank != i+1 {
			t.Errorf("rank %d: got %v (rank %d), want %v", i+1, key(p), p.Rank, want[i])
		}
	}
	if players[0].Rank != 0 {
		t.Error("rankPlayers must not change its input")
	}

	byHS := rankPlayers(players, true)
	wantHS := []any{int64(5), int64(3), int64(7), "SP01", "SP02", int64(9), int64(2), int64(4)}
	for i, p := range byHS {
		if key(p) != wantHS[i] {
			t.Errorf("by Health Score, rank %d: got %v, want %v", i+1, key(p), wantHS[i])
		}
	}

	if got := rankPlayers(nil, false); len(got) != 0 {
		t.Errorf("empty board: got %v", got)
	}
}

func TestSampleScore(t *testing.T) {
	at := func(date string, hour int) time.Time {
		d, _ := time.ParseInLocation(dateLayout, date, leagueZone)
		return d.Add(time.Duration(hour)*time.Hour + 17*time.Minute)
	}
	const date = "2026-12-11"

	t.Run("deterministic for the same date and hour", func(t *testing.T) {
		a := sampleScore(0.8, "SP01", date, at(date, 15))
		// Same hour, different minute and a different time zone for the caller.
		b := sampleScore(0.8, "SP01", date, at(date, 15).Add(30*time.Minute).In(time.UTC))
		if a != b {
			t.Errorf("same hour gave %d and %d", a, b)
		}
	})

	t.Run("always between 0 and 100", func(t *testing.T) {
		for _, skill := range []float64{-1, 0, 0.3, 0.92, 1, 2} {
			for h := 0; h < 24; h++ {
				for _, id := range []string{"SP01", "SP07", "SP19"} {
					if s := sampleScore(skill, id, date, at(date, h)); s < 0 || s > 100 {
						t.Fatalf("skill %v, %s, %02d:00: %d out of range", skill, id, h, s)
					}
				}
			}
		}
		if s := sampleScore(0, "SP01", date, at("2026-12-12", 12)); s != 0 {
			t.Errorf("skill 0 must score 0, got %d", s)
		}
	})

	t.Run("grows during the day", func(t *testing.T) {
		morning, noon, evening := sampleScore(0.9, "SP01", date, at(date, 7)),
			sampleScore(0.9, "SP01", date, at(date, 13)), sampleScore(0.9, "SP01", date, at(date, 21))
		if !(morning < noon && noon < evening) {
			t.Errorf("want morning < noon < evening, got %d, %d, %d", morning, noon, evening)
		}
		if morning > 15 {
			t.Errorf("morning should be near 0, got %d", morning)
		}
		if night := sampleScore(0.9, "SP01", date, at(date, 23)); night != evening {
			t.Errorf("after 21:00 the score stays at its daily value: %d vs %d", night, evening)
		}
		if ended := sampleScore(0.9, "SP01", date, at("2026-12-12", 3)); ended != evening {
			t.Errorf("a finished day keeps its evening score: %d vs %d", ended, evening)
		}
	})

	t.Run("differs between days and players", func(t *testing.T) {
		seen := map[float64]bool{}
		for _, d := range []string{"2026-12-09", "2026-12-10", "2026-12-11"} {
			for _, id := range []string{"SP01", "SP02"} {
				f := sampleDayFactor(d, id)
				if f < 0.6 || f > 1 {
					t.Errorf("day factor %v out of 0.6-1", f)
				}
				seen[f] = true
			}
		}
		if len(seen) < 6 {
			t.Errorf("day factors repeat: %v", seen)
		}
	})

	// Sequential ids (SP01, SP02, ...) and consecutive dates must not give nearly the same factor,
	// otherwise the sample board is only the skill order every day.
	t.Run("day factors are spread out", func(t *testing.T) {
		spread := func(values []float64) float64 {
			lo, hi := values[0], values[0]
			for _, v := range values {
				lo, hi = math.Min(lo, v), math.Max(hi, v)
			}
			return hi - lo
		}
		var players, days []float64
		for i := 1; i <= 19; i++ {
			players = append(players, sampleDayFactor(date, fmt.Sprintf("SP%02d", i)))
		}
		start, _ := time.Parse(dateLayout, date)
		for i := 0; i < 14; i++ {
			days = append(days, sampleDayFactor(start.AddDate(0, 0, i).Format(dateLayout), "SP01"))
		}
		if s := spread(players); s < 0.2 {
			t.Errorf("19 players on one day span only %.3f of the 0.4 range", s)
		}
		if s := spread(days); s < 0.2 {
			t.Errorf("one player over 14 days spans only %.3f of the 0.4 range", s)
		}
	})
}
