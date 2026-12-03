package db

import (
	"io/fs"
	"regexp"
	"slices"
	"testing"
)

// Reset drops only appTables, so a table a migration creates but the list misses survives a reset and the
// next migrate stops at "relation already exists".
func TestResetCoversEveryMigrationTable(t *testing.T) {
	createTable := regexp.MustCompile(`(?i)CREATE TABLE (?:IF NOT EXISTS )?(\w+)`)
	names, err := fs.Glob(migrations, "migrations/*.sql")
	if err != nil {
		t.Fatal(err)
	}
	for _, name := range names {
		sql, err := fs.ReadFile(migrations, name)
		if err != nil {
			t.Fatal(err)
		}
		for _, m := range createTable.FindAllStringSubmatch(string(sql), -1) {
			if !slices.Contains(appTables, m[1]) {
				t.Errorf("%s creates table %s, which appTables (used by Reset) does not list", name, m[1])
			}
		}
	}
}
