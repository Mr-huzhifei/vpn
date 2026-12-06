package database

import (
	"os"
	"path/filepath"
	"testing"

	"gorm.io/driver/sqlite"
	"gorm.io/gorm"
	"gorm.io/gorm/logger"
)

func createMigrationFixture(t *testing.T, path, value string) {
	t.Helper()
	database, err := gorm.Open(sqlite.Open(path), &gorm.Config{Logger: logger.Discard})
	if err != nil {
		t.Fatalf("open fixture %s: %v", path, err)
	}
	if err := database.Exec("CREATE TABLE source_marker (value TEXT NOT NULL)").Error; err != nil {
		t.Fatalf("create fixture table: %v", err)
	}
	if err := database.Exec("INSERT INTO source_marker (value) VALUES (?)", value).Error; err != nil {
		t.Fatalf("insert fixture marker: %v", err)
	}
	sqlDB, err := database.DB()
	if err != nil {
		t.Fatalf("get fixture SQL DB: %v", err)
	}
	if err := sqlDB.Close(); err != nil {
		t.Fatalf("close fixture: %v", err)
	}
}

func TestLegacyDBCandidatesPreferFormerDefaultDatabase(t *testing.T) {
	defaultFolder := filepath.Join(string(filepath.Separator), "etc", "huzf")
	legacyFolder := filepath.Join(string(filepath.Separator), "etc", "x-ui")
	got := legacyDBCandidates(filepath.Join(defaultFolder, "huzf.db"), legacyFolder)
	want := []string{
		filepath.Join(legacyFolder, "huzf.db"),
		filepath.Join(legacyFolder, "x-ui.db"),
		filepath.Join(defaultFolder, "x-ui.db"),
	}
	if len(got) != len(want) {
		t.Fatalf("legacyDBCandidates() = %#v, want %#v", got, want)
	}
	for index := range want {
		if got[index] != want[index] {
			t.Fatalf("legacyDBCandidates()[%d] = %q, want %q (all: %#v)", index, got[index], want[index], got)
		}
	}
}

func TestMigrateLegacyDBPrefersFormerActiveDBOverStaleSibling(t *testing.T) {
	root := t.TempDir()
	newFolder := filepath.Join(root, "etc", "huzf")
	oldFolder := filepath.Join(root, "etc", "x-ui")
	if err := ensureTestDir(newFolder); err != nil {
		t.Fatal(err)
	}
	if err := ensureTestDir(oldFolder); err != nil {
		t.Fatal(err)
	}

	staleSibling := filepath.Join(newFolder, "x-ui.db")
	formerActive := filepath.Join(oldFolder, "huzf.db")
	newPath := filepath.Join(newFolder, "huzf.db")
	createMigrationFixture(t, staleSibling, "stale sibling")
	createMigrationFixture(t, formerActive, "former active")

	if err := migrateLegacyDBFromPaths(newPath, oldFolder); err != nil {
		t.Fatalf("migrate legacy database: %v", err)
	}

	migrated, err := gorm.Open(sqlite.Open(newPath), &gorm.Config{Logger: logger.Discard})
	if err != nil {
		t.Fatalf("open migrated database: %v", err)
	}
	var value string
	if err := migrated.Raw("SELECT value FROM source_marker LIMIT 1").Scan(&value).Error; err != nil {
		t.Fatalf("read migrated marker: %v", err)
	}
	if value != "former active" {
		t.Fatalf("migrated marker = %q, want former active", value)
	}
	sqlDB, err := migrated.DB()
	if err != nil {
		t.Fatalf("get migrated SQL DB: %v", err)
	}
	if err := sqlDB.Close(); err != nil {
		t.Fatalf("close migrated database: %v", err)
	}
}

func TestLegacyDBCandidatesPreferConfiguredOldFolder(t *testing.T) {
	root := t.TempDir()
	newFolder := filepath.Join(root, "new-db")
	oldFolder := filepath.Join(root, "old-db")
	if err := ensureTestDir(newFolder); err != nil {
		t.Fatal(err)
	}
	if err := ensureTestDir(oldFolder); err != nil {
		t.Fatal(err)
	}

	staleSibling := filepath.Join(newFolder, "x-ui.db")
	configuredLegacy := filepath.Join(oldFolder, "huzf.db")
	newPath := filepath.Join(newFolder, "huzf.db")
	createMigrationFixture(t, staleSibling, "stale sibling")
	createMigrationFixture(t, configuredLegacy, "configured legacy")

	if err := migrateLegacyDBFromPaths(newPath, oldFolder); err != nil {
		t.Fatalf("migrate configured legacy database: %v", err)
	}

	migrated, err := gorm.Open(sqlite.Open(newPath), &gorm.Config{Logger: logger.Discard})
	if err != nil {
		t.Fatalf("open migrated database: %v", err)
	}
	var value string
	if err := migrated.Raw("SELECT value FROM source_marker LIMIT 1").Scan(&value).Error; err != nil {
		t.Fatalf("read migrated marker: %v", err)
	}
	if value != "configured legacy" {
		t.Fatalf("migrated marker = %q, want configured legacy", value)
	}
	sqlDB, err := migrated.DB()
	if err != nil {
		t.Fatalf("get migrated SQL DB: %v", err)
	}
	if err := sqlDB.Close(); err != nil {
		t.Fatalf("close migrated database: %v", err)
	}
}

func ensureTestDir(path string) error {
	return os.MkdirAll(path, 0o755)
}
