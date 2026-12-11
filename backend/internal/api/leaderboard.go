package api

import (
	"context"
	"errors"
	"fmt"
	"hash/fnv"
	"log"
	"math"
	"net/http"
	"strconv"
	"strings"
	"time"
	"unicode"
)

// --- GET /api/v1/me/leaderboard (PRD "Daily Leaderboard", section 5) ---
// Points, ranking and sample scores come from leaderboard_points.go. This file loads the inputs and builds the
// response. Others only ever see a display name, an avatar seed, points and the Health Score: never email,
// food, weight, sleep hours or stress levels.

type leaderboardResponse struct {
	Date         string                `json:"date"`
	ResetsAt     time.Time             `json:"resets_at"` // when the ranked day ends: next 00:00 in Asia/Jakarta
	Me           leaderboardMe         `json:"me"`
	Entries      []leaderboardEntry    `json:"entries"` // best first, at most limit rows
	TotalPlayers int                   `json:"total_players"`
	Yesterday    *leaderboardYesterday `json:"yesterday"` // null when not available
}

type leaderboardMe struct {
	Rank        *int         `json:"rank"` // null when the user opted out of the leaderboard
	Points      int          `json:"points"`
	HealthScore *float64     `json:"health_score"`
	Breakdown   []GoalPoints `json:"breakdown"`
}

type leaderboardEntry struct {
	Rank        int      `json:"rank"`
	DisplayName string   `json:"display_name"`
	AvatarSeed  string   `json:"avatar_seed"`
	Points      int      `json:"points"`
	HealthScore *float64 `json:"health_score"`
	IsMe        bool     `json:"is_me"`
	IsSample    bool     `json:"is_sample"`
}

type leaderboardYesterday struct {
	Rank         int `json:"rank"`
	TotalPlayers int `json:"total_players"`
}

// pointsDelta is added to the save responses so the app can show "+N pts".
type pointsDelta struct {
	PointsBefore int `json:"points_before"`
	PointsAfter  int `json:"points_after"`
}

// --- pure board building (unit tested without a database) ---

// lbPlayer is a real user's day.
type lbPlayer struct {
	UserID      int64
	Name        string // users.name; only displayName(Name) is sent
	OnBoard     bool   // opted in and has a profile (birth date and sex), so others see them
	Points      int
	HealthScore *float64
}

// lbSample is a row of leaderboard_sample_players (DUMMY data).
type lbSample struct {
	ID          string  `db:"id"`
	DisplayName string  `db:"display_name"`
	AvatarSeed  string  `db:"avatar_seed"`
	Skill       float64 `db:"skill"`
}

type boardInput struct {
	Date          string // the ranked day, YYYY-MM-DD
	Now           time.Time
	MeID          int64
	MeOptIn       bool
	Players       []lbPlayer // real users, including the caller
	Samples       []lbSample // empty when sample players are switched off
	ByHealthScore bool
	Limit         int // entries to return; 0 = ranks only
}

type boardResult struct {
	Entries []leaderboardEntry
	MeRank  *int // nil when the caller opted out
	Total   int
}

// buildBoard ranks the players the caller sees: everyone on the board, sample players, and the caller when they
// opted in (even with an incomplete profile, so they always see themselves). An opted-out caller is not on the
// board and sees only their own points, so they get no entries and no rank.
func buildBoard(in boardInput) boardResult {
	players := []boardPlayer{}
	names := map[int64]string{}
	for _, p := range in.Players {
		if p.UserID == in.MeID && !in.MeOptIn || p.UserID != in.MeID && !p.OnBoard {
			continue
		}
		players = append(players, boardPlayer{UserID: p.UserID, Points: p.Points, HealthScore: p.HealthScore})
		names[p.UserID] = p.Name
	}
	samples := map[string]lbSample{}
	for _, s := range in.Samples {
		hs := sampleHealthScore(s.Skill, s.ID, in.Date)
		players = append(players, boardPlayer{SampleID: s.ID, Points: sampleScore(s.Skill, s.ID, in.Date, in.Now),
			HealthScore: &hs})
		samples[s.ID] = s
	}

	ranked := rankPlayers(players, in.ByHealthScore)
	out := boardResult{Entries: []leaderboardEntry{}, Total: len(ranked)}
	if !in.MeOptIn {
		return out
	}
	for _, p := range ranked {
		if p.UserID == in.MeID && p.SampleID == "" {
			rank := p.Rank
			out.MeRank = &rank
		}
		if len(out.Entries) >= in.Limit {
			continue
		}
		e := leaderboardEntry{Rank: p.Rank, Points: p.Points, HealthScore: p.HealthScore}
		if p.SampleID != "" {
			s := samples[p.SampleID]
			e.DisplayName, e.AvatarSeed, e.IsSample = s.DisplayName, s.AvatarSeed, true
		} else {
			e.DisplayName, e.AvatarSeed, e.IsMe = displayName(names[p.UserID]), avatarSeed(p.UserID), p.UserID == in.MeID
		}
		out.Entries = append(out.Entries, e)
	}
	return out
}

// displayName turns users.name into what others see: the first word plus the initial of the last word
// ("Annida Putri Sari" -> "Annida S."), or only the first word. A name that looks like an email is never shown.
func displayName(name string) string {
	words := strings.Fields(name)
	if len(words) == 0 || strings.Contains(name, "@") {
		return "Player"
	}
	first := []rune(words[0])
	if len(first) > 20 {
		first = first[:20]
	}
	out := string(first)
	if len(words) > 1 {
		last := []rune(words[len(words)-1])
		out += " " + string(unicode.ToUpper(last[0])) + "."
	}
	return out
}

// avatarSeed gives a real user a stable avatar without sending their database id.
func avatarSeed(userID int64) string {
	h := fnv.New32a()
	fmt.Fprintf(h, "user|%d", userID)
	return fmt.Sprintf("u%08x", h.Sum32())
}

// sampleHealthScore is a DUMMY sample player's Health Score for the day (40-90), stable for the whole day.
func sampleHealthScore(skill float64, playerID, date string) float64 {
	skill = math.Max(0, math.Min(skill, 1))
	return math.Round(40 + 50*skill*sampleDayFactor(date, playerID))
}

// boardFlags reads the app_defaults switches: leaderboard_rank_by_health_score (0 = Daily Points, the default;
// 1 = Health Score only) and leaderboard_sample_players_enabled (1 = on, the default).
func boardFlags(settings map[string]float64) (byHealthScore, samplesOn bool) {
	p := &period{settings: settings}
	return p.setting("leaderboard_rank_by_health_score", 0) == 1, p.setting("leaderboard_sample_players_enabled", 1) == 1
}

// resetsAt is when the ranked day ends: 00:00 after it in the league time zone.
func resetsAt(day time.Time) time.Time {
	y, m, d := day.Date()
	return time.Date(y, m, d+1, 0, 0, 0, 0, leagueZone)
}

// --- loading ---

// appDefaults reads every app_defaults row (numbers only).
func (s *Server) appDefaults(ctx context.Context) (map[string]float64, error) {
	rows, err := s.db.Query(ctx, `SELECT key, value::float8 FROM app_defaults`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	settings := map[string]float64{}
	for rows.Next() {
		var k string
		var v float64
		if err := rows.Scan(&k, &v); err != nil {
			return nil, err
		}
		settings[k] = v
	}
	return settings, rows.Err()
}

type userDayScore struct {
	Points      DailyPoints
	HealthScore *float64
}

// scoreUserDays gives one user's Daily Points and Health Score for each day from..to, with the same targets
// and formulas as Home.
func (s *Server) scoreUserDays(ctx context.Context, u User, settings map[string]float64, from, to time.Time) (
	[]userDayScore, error) {
	p := &period{user: u, settings: settings}
	if t, err := s.targetsFor(ctx, u); err == nil {
		p.targets = &t
	} else if !errors.Is(err, errProfileIncomplete) && !errors.Is(err, errNoTargets) {
		return nil, err
	}
	days, err := s.dayStats(ctx, u.ID, from, to)
	if err != nil {
		return nil, err
	}
	out := make([]userDayScore, len(days))
	for i, d := range days {
		out[i] = userDayScore{Points: p.dailyPoints(d), HealthScore: p.scoreDay(d).Score}
	}
	return out, nil
}

// getLeaderboard: GET /api/v1/me/leaderboard?date=YYYY-MM-DD&limit=20.
// The board is computed on request; with fewer than 100 users that is cheap enough (a few queries per player).
func (s *Server) getLeaderboard(w http.ResponseWriter, r *http.Request, userID int64) {
	day, err := parseDate(r.URL.Query().Get("date"))
	if err != nil {
		writeError(w, http.StatusBadRequest, "date must be YYYY-MM-DD")
		return
	}
	limit := 20
	if v, err := strconv.Atoi(r.URL.Query().Get("limit")); err == nil && v > 0 && v <= 100 {
		limit = v
	}
	ctx := r.Context()
	settings, err := s.appDefaults(ctx)
	if err != nil {
		serverError(w, err)
		return
	}
	byHealthScore, samplesOn := boardFlags(settings)

	var optIn bool
	err = s.db.QueryRow(ctx, `SELECT leaderboard_opt_in FROM users WHERE id = $1`, userID).Scan(&optIn)
	if isNoRows(err) {
		writeError(w, http.StatusUnauthorized, "user no longer exists")
		return
	}
	if err != nil {
		serverError(w, err)
		return
	}

	// The caller, plus everyone others may see: opted in and with a profile.
	rows, err := s.db.Query(ctx, `SELECT `+userColumns+` FROM users
		WHERE id = $1 OR (leaderboard_opt_in AND birth_date IS NOT NULL AND sex IS NOT NULL) ORDER BY id`, userID)
	if err != nil {
		serverError(w, err)
		return
	}
	var users []User
	for rows.Next() {
		u, err := scanUser(rows)
		if err != nil {
			rows.Close()
			serverError(w, err)
			return
		}
		users = append(users, u)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		serverError(w, err)
		return
	}

	yesterday, now := day.AddDate(0, 0, -1), time.Now()
	today := boardInput{Date: day.Format(dateLayout), Now: now, MeID: userID, MeOptIn: optIn,
		ByHealthScore: byHealthScore, Limit: limit}
	prev := today // yesterday's board: same players, ranks only
	prev.Date, prev.Limit = yesterday.Format(dateLayout), 0
	var me leaderboardMe
	meExistedYesterday := false
	for _, u := range users {
		scores, err := s.scoreUserDays(ctx, u, settings, yesterday, day)
		if err != nil {
			serverError(w, err)
			return
		}
		onBoard := u.ID != userID || u.BirthDate != nil && u.Sex != nil
		for i, in := range []*boardInput{&prev, &today} {
			in.Players = append(in.Players, lbPlayer{UserID: u.ID, Name: u.Name, OnBoard: onBoard,
				Points: scores[i].Points.Total, HealthScore: scores[i].HealthScore})
		}
		if u.ID == userID {
			me = leaderboardMe{Points: scores[1].Points.Total, HealthScore: scores[1].HealthScore,
				Breakdown: scores[1].Points.Goals}
			meExistedYesterday = u.CreatedAt.In(leagueZone).Format(dateLayout) < today.Date
		}
	}

	if samplesOn {
		samples, err := queryAll[lbSample](ctx, s.db,
			`SELECT id, display_name, avatar_seed, skill::float8 AS skill FROM leaderboard_sample_players ORDER BY id`)
		if err != nil {
			serverError(w, err)
			return
		}
		today.Samples, prev.Samples = samples, samples
	}

	board := buildBoard(today)
	me.Rank = board.MeRank
	resp := leaderboardResponse{Date: today.Date, ResetsAt: resetsAt(day), Me: me, Entries: board.Entries,
		TotalPlayers: board.Total}
	if before := buildBoard(prev); before.MeRank != nil && meExistedYesterday {
		resp.Yesterday = &leaderboardYesterday{Rank: *before.MeRank, TotalPlayers: before.Total}
	}
	writeJSON(w, http.StatusOK, resp)
}

// --- points before and after a save ---

// dayPoints is the user's Daily Points total on day. A failure is logged and gives nil: a save never fails
// because of the leaderboard.
func (s *Server) dayPoints(ctx context.Context, userID int64, day time.Time) *int {
	settings, err := s.appDefaults(ctx)
	if err == nil {
		var u User
		if u, err = scanUser(s.db.QueryRow(ctx, `SELECT `+userColumns+` FROM users WHERE id = $1`, userID)); err == nil {
			var scores []userDayScore
			if scores, err = s.scoreUserDays(ctx, u, settings, day, day); err == nil && len(scores) == 1 {
				return &scores[0].Points.Total
			}
		}
	}
	log.Printf("leaderboard points for a save: %v", err)
	return nil
}

// pointsDeltaAfter finishes the before/after pair once the log is written; nil when either side failed.
func (s *Server) pointsDeltaAfter(ctx context.Context, userID int64, day time.Time, before *int) *pointsDelta {
	if before == nil {
		return nil
	}
	after := s.dayPoints(ctx, userID, day)
	if after == nil {
		return nil
	}
	return &pointsDelta{PointsBefore: *before, PointsAfter: *after}
}

// withPoints adds the optional leaderboard field to a map response.
func withPoints(resp map[string]any, d *pointsDelta) map[string]any {
	if d != nil {
		resp["leaderboard"] = d
	}
	return resp
}

// Save responses that were a bare log struct: the struct is embedded so the JSON stays flat.
type mealResponse struct {
	MealLog
	Leaderboard *pointsDelta `json:"leaderboard,omitempty"`
}

type exerciseResponse struct {
	ExerciseLog
	Leaderboard *pointsDelta `json:"leaderboard,omitempty"`
}

type stressResponse struct {
	StressLog
	Leaderboard *pointsDelta `json:"leaderboard,omitempty"`
}
