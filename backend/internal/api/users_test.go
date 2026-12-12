package api

import (
	"encoding/json"
	"fmt"
	"reflect"
	"strings"
	"testing"
	"time"
)

// fakeRow is one database row for scanUser, in the order of userColumns.
type fakeRow []any

func (r fakeRow) Scan(dest ...any) error {
	if len(dest) != len(r) {
		return fmt.Errorf("%d columns, %d destinations", len(r), len(dest))
	}
	for i, v := range r {
		if v != nil {
			reflect.ValueOf(dest[i]).Elem().Set(reflect.ValueOf(v))
		}
	}
	return nil
}

func TestScanUserLeaderboardOptIn(t *testing.T) {
	// The last column must be the opt-in, as in the fake rows below.
	if !strings.HasSuffix(strings.TrimSpace(userColumns), "leaderboard_opt_in") {
		t.Fatalf("userColumns does not end with leaderboard_opt_in: %s", userColumns)
	}
	for _, optIn := range []bool{true, false} {
		u, err := scanUser(fakeRow{int64(1), "a@example.com", "A", "Student", nil, nil, nil, nil, "general", nil,
			time.Now(), true, true, "22:30", false, "en", optIn})
		if err != nil {
			t.Fatal(err)
		}
		out, err := json.Marshal(u)
		if err != nil {
			t.Fatal(err)
		}
		if want := fmt.Sprintf(`"leaderboard_opt_in":%v`, optIn); !strings.Contains(string(out), want) {
			t.Errorf("response has no %s: %s", want, out)
		}
	}
}

// The update keeps a column when its value is nil (COALESCE), so "not sent" must stay different from false.
func TestUpdateMeInputLeaderboardOptIn(t *testing.T) {
	yes, no := true, false
	for _, c := range []struct {
		body string
		want *bool
	}{
		{`{"leaderboard_opt_in": true}`, &yes},
		{`{"leaderboard_opt_in": false}`, &no},
		{`{"name": "A"}`, nil},
		{`{"leaderboard_opt_in": null}`, nil},
	} {
		var in updateMeInput
		if err := json.Unmarshal([]byte(c.body), &in); err != nil {
			t.Fatalf("%s: %v", c.body, err)
		}
		if !reflect.DeepEqual(in.LeaderboardOptIn, c.want) {
			t.Errorf("%s: got %v, want %v", c.body, in.LeaderboardOptIn, c.want)
		}
	}
	var in updateMeInput
	if err := json.Unmarshal([]byte(`{"leaderboard_opt_in": "no"}`), &in); err == nil {
		t.Error("a value that is not true or false should be rejected")
	}
}
