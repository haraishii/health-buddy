package api

import (
	"encoding/json"
	"reflect"
	"strings"
	"testing"
	"time"
)

var testSamples = []lbSample{
	{ID: "SP01", DisplayName: "Raka P.", AvatarSeed: "sample-01", Skill: 0.92},
	{ID: "SP19", DisplayName: "Hendra V.", AvatarSeed: "sample-19", Skill: 0.30},
}

// noon on the ranked day in Jakarta, so sample players have part of their day's points.
var testNow = time.Date(2026, 12, 11, 12, 0, 0, 0, leagueZone)

func testBoard(meID int64, optIn bool, samples []lbSample, limit int) boardInput {
	return boardInput{
		Date: "2026-12-11", Now: testNow, MeID: meID, MeOptIn: optIn, Samples: samples, Limit: limit,
		Players: []lbPlayer{
			{UserID: 1, Name: "Annida Putri", OnBoard: true, Points: 80, HealthScore: f64(70)},
			{UserID: 2, Name: "Bima", OnBoard: true, Points: 95, HealthScore: f64(90)},
			{UserID: 3, Name: "Citra Ayu", OnBoard: true, Points: 0, HealthScore: nil},
			{UserID: 4, Name: "Dodi Hidden", OnBoard: false, Points: 100, HealthScore: f64(99)}, // opted out
		},
	}
}

func findEntry(entries []leaderboardEntry, name string) *leaderboardEntry {
	for i := range entries {
		if entries[i].DisplayName == name {
			return &entries[i]
		}
	}
	return nil
}

func TestBuildBoard(t *testing.T) {
	t.Run("happy path with sample players", func(t *testing.T) {
		got := buildBoard(testBoard(1, true, testSamples, 20))
		if got.Total != 5 || len(got.Entries) != 5 {
			t.Fatalf("want 5 players (3 real + 2 samples), got total %d, %d entries", got.Total, len(got.Entries))
		}
		for i, e := range got.Entries {
			if e.Rank != i+1 {
				t.Errorf("entry %d has rank %d", i, e.Rank)
			}
			if i > 0 && e.Points > got.Entries[i-1].Points {
				t.Errorf("entries not sorted by points: %+v", got.Entries)
			}
		}
		me := findEntry(got.Entries, "Annida P.")
		if me == nil || !me.IsMe || me.IsSample || got.MeRank == nil || *got.MeRank != me.Rank {
			t.Errorf("caller row wrong: %+v, rank %v", me, got.MeRank)
		}
		if bima := findEntry(got.Entries, "Bima"); bima == nil || bima.Rank != 1 || bima.IsMe {
			t.Errorf("Bima (95 pts) should be first and not me: %+v", bima)
		}
		for _, s := range testSamples {
			e := findEntry(got.Entries, s.DisplayName)
			if e == nil || !e.IsSample || e.IsMe || e.AvatarSeed != s.AvatarSeed || e.HealthScore == nil {
				t.Errorf("sample %s: %+v", s.ID, e)
			}
		}
	})

	t.Run("opted-out user is hidden from others", func(t *testing.T) {
		got := buildBoard(testBoard(1, true, nil, 20))
		if findEntry(got.Entries, "Dodi H.") != nil || got.Total != 3 {
			t.Errorf("opted-out user visible: total %d, %+v", got.Total, got.Entries)
		}
	})

	t.Run("opted-out caller sees only their own points", func(t *testing.T) {
		got := buildBoard(testBoard(4, false, testSamples, 20))
		if got.MeRank != nil || len(got.Entries) != 0 {
			t.Errorf("opted-out caller: rank %v, entries %+v", got.MeRank, got.Entries)
		}
		if got.Total != 5 {
			t.Errorf("total = %d, want 5 (the board without the caller)", got.Total)
		}
	})

	t.Run("sample players switched off", func(t *testing.T) {
		got := buildBoard(testBoard(1, true, nil, 20))
		for _, e := range got.Entries {
			if e.IsSample {
				t.Errorf("sample player present: %+v", e)
			}
		}
	})

	t.Run("caller with an empty profile still sees themselves", func(t *testing.T) {
		in := testBoard(5, true, testSamples, 20)
		in.Players = append(in.Players, lbPlayer{UserID: 5, Name: "Eka", OnBoard: false, Points: 10})
		got := buildBoard(in)
		if e := findEntry(got.Entries, "Eka"); e == nil || !e.IsMe || got.MeRank == nil {
			t.Errorf("caller without profile missing: %+v", got.Entries)
		}
		// Seen by someone else, the same user is not on the board.
		other := buildBoard(testBoard(1, true, testSamples, 20))
		if findEntry(other.Entries, "Eka") != nil {
			t.Error("user without a profile shown to others")
		}
	})

	t.Run("0 points is still ranked, and me is returned outside the limit", func(t *testing.T) {
		got := buildBoard(testBoard(3, true, testSamples, 2))
		if len(got.Entries) != 2 {
			t.Fatalf("limit 2: got %d entries", len(got.Entries))
		}
		if got.MeRank == nil || *got.MeRank != got.Total {
			t.Errorf("0 points: rank %v, want last (%d)", got.MeRank, got.Total)
		}
		if findEntry(got.Entries, "Citra A.") != nil {
			t.Error("caller outside the limit must not be in entries")
		}
	})

	t.Run("limit 0 gives ranks only", func(t *testing.T) {
		got := buildBoard(testBoard(1, true, testSamples, 0))
		if len(got.Entries) != 0 || got.MeRank == nil || got.Total != 5 {
			t.Errorf("got %+v", got)
		}
	})

	t.Run("rank by Health Score", func(t *testing.T) {
		in := testBoard(1, true, nil, 20)
		in.Players[0].HealthScore = f64(99) // Annida: 80 pts, best Health Score
		in.ByHealthScore = true
		if got := buildBoard(in); got.MeRank == nil || *got.MeRank != 1 {
			t.Errorf("by Health Score Annida should be first, got rank %v", got.MeRank)
		}
	})
}

func TestBoardFlags(t *testing.T) {
	if byHS, samples := boardFlags(map[string]float64{}); byHS || !samples {
		t.Errorf("defaults: byHealthScore %v, samples %v; want false, true", byHS, samples)
	}
	if byHS, samples := boardFlags(map[string]float64{
		"leaderboard_rank_by_health_score": 1, "leaderboard_sample_players_enabled": 0}); !byHS || samples {
		t.Errorf("flags set: byHealthScore %v, samples %v; want true, false", byHS, samples)
	}
}

func TestDisplayName(t *testing.T) {
	for _, c := range []struct{ in, want string }{
		{"Annida", "Annida"},
		{"Annida Putri Sari", "Annida S."},
		{"  bima   santoso ", "bima S."},
		{"", "Player"},
		{"   ", "Player"},
		{"annida@example.com", "Player"},
		{"Çelik ödül", "Çelik Ö."},
		{"Abcdefghijklmnopqrstuvwxyz Z", "Abcdefghijklmnopqrst Z."},
	} {
		if got := displayName(c.in); got != c.want {
			t.Errorf("displayName(%q) = %q, want %q", c.in, got, c.want)
		}
	}
}

func TestAvatarSeedHidesUserID(t *testing.T) {
	a, b := avatarSeed(1), avatarSeed(2)
	if a == b || a != avatarSeed(1) || a == "1" || a == "u1" {
		t.Errorf("avatar seeds must be stable, distinct and not the raw id: %q, %q", a, b)
	}
}

func TestResetsAt(t *testing.T) {
	day, _ := time.Parse(dateLayout, "2026-12-31")
	got := resetsAt(day)
	if want := "2027-01-01T00:00:00+07:00"; got.Format(time.RFC3339) != want {
		t.Errorf("resetsAt = %s, want %s", got.Format(time.RFC3339), want)
	}
}

// The leaderboard response must never carry private data: no email, food, weight, sleep hours or stress level.
func TestLeaderboardResponseHasNoPrivateFields(t *testing.T) {
	forbidden := []string{"email", "food", "meal", "weight", "sleep", "hours", "stress", "level", "protein", "water",
		"steps", "calories", "birth", "sex", "user_id"}
	var walk func(t reflect.Type, path string)
	walk = func(typ reflect.Type, path string) {
		for typ.Kind() == reflect.Pointer || typ.Kind() == reflect.Slice {
			typ = typ.Elem()
		}
		if typ.Kind() != reflect.Struct || typ == reflect.TypeOf(time.Time{}) {
			return
		}
		for i := 0; i < typ.NumField(); i++ {
			f := typ.Field(i)
			name := strings.Split(f.Tag.Get("json"), ",")[0]
			if name == "-" {
				continue
			}
			for _, bad := range forbidden {
				if strings.Contains(strings.ToLower(name+" "+f.Name), bad) {
					t.Errorf("%s.%s (json %q) looks like private data", path, f.Name, name)
				}
			}
			walk(f.Type, path+"."+f.Name)
		}
	}
	walk(reflect.TypeOf(leaderboardResponse{}), "leaderboardResponse")
}

// The save responses keep the log's fields at the top level and add "leaderboard" only when it is known.
func TestSaveResponsesStayFlat(t *testing.T) {
	keys := func(v any) map[string]any {
		b, err := json.Marshal(v)
		if err != nil {
			t.Fatal(err)
		}
		m := map[string]any{}
		json.Unmarshal(b, &m)
		return m
	}
	delta := &pointsDelta{PointsBefore: 40, PointsAfter: 55}
	for name, c := range map[string]struct {
		with, without any
		field         string
	}{
		"meal":     {mealResponse{MealLog: MealLog{ID: 7, Name: "Nasi goreng"}, Leaderboard: delta}, mealResponse{MealLog: MealLog{ID: 7}}, "name"},
		"exercise": {exerciseResponse{ExerciseLog: ExerciseLog{ID: 7, Minutes: 30}, Leaderboard: delta}, exerciseResponse{ExerciseLog: ExerciseLog{ID: 7}}, "minutes"},
		"stress":   {stressResponse{StressLog: StressLog{ID: 7, Level: 4}, Leaderboard: delta}, stressResponse{StressLog: StressLog{ID: 7}}, "level"},
		"water":    {withPoints(map[string]any{"total_ml": 500}, delta), withPoints(map[string]any{"total_ml": 500}, nil), "total_ml"},
	} {
		with, without := keys(c.with), keys(c.without)
		lb, ok := with["leaderboard"].(map[string]any)
		if !ok || lb["points_before"] != 40.0 || lb["points_after"] != 55.0 {
			t.Errorf("%s: leaderboard = %v", name, with["leaderboard"])
		}
		if _, ok := with[c.field]; !ok || with["id"] == nil && name != "water" {
			t.Errorf("%s: log fields must stay at the top level, got %v", name, with)
		}
		if _, ok := without["leaderboard"]; ok {
			t.Errorf("%s: leaderboard must be left out when unknown, got %v", name, without)
		}
	}
}
