package config

import (
	"path/filepath"
	"reflect"
	"runtime"
	"testing"
)

func TestHUZFEnvironmentVariablesTakePrecedenceOverLegacyAliases(t *testing.T) {
	t.Setenv("HUZF_DB_FOLDER", "new-db")
	t.Setenv("XUI_DB_FOLDER", "old-db")
	t.Setenv("HUZF_LOG_FOLDER", "new-log")
	t.Setenv("XUI_LOG_FOLDER", "old-log")
	t.Setenv("HUZF_BIN_FOLDER", "new-bin")
	t.Setenv("XUI_BIN_FOLDER", "old-bin")
	t.Setenv("HUZF_LOG_LEVEL", "warning")
	t.Setenv("XUI_LOG_LEVEL", "error")
	t.Setenv("HUZF_DEBUG", "false")
	t.Setenv("XUI_DEBUG", "true")

	if got := GetDBFolderPath(); got != "new-db" {
		t.Fatalf("GetDBFolderPath() = %q, want new-db", got)
	}
	if got := GetDBPath(); got != filepath.Join("new-db", "huzf.db") {
		t.Fatalf("GetDBPath() = %q, want new-db/huzf.db", got)
	}
	if got := GetLogFolder(); got != "new-log" {
		t.Fatalf("GetLogFolder() = %q, want new-log", got)
	}
	if got := GetBinFolderPath(); got != "new-bin" {
		t.Fatalf("GetBinFolderPath() = %q, want new-bin", got)
	}
	if got := GetLogLevel(); got != Warning {
		t.Fatalf("GetLogLevel() = %q, want %q", got, Warning)
	}
	if IsDebug() {
		t.Fatal("IsDebug() = true, want false")
	}
}

func TestDefaultPathsAndLegacyDatabaseFolder(t *testing.T) {
	t.Setenv("HUZF_DB_FOLDER", "")
	t.Setenv("XUI_DB_FOLDER", "")
	t.Setenv("HUZF_LOG_FOLDER", "")
	t.Setenv("XUI_LOG_FOLDER", "")
	t.Setenv("HUZF_BIN_FOLDER", "")
	t.Setenv("XUI_BIN_FOLDER", "")

	if got, want := GetBinFolderPath(), filepath.Join(getBaseDir(), "bin"); got != want {
		t.Fatalf("GetBinFolderPath() = %q, want %q", got, want)
	}

	if runtime.GOOS == "windows" {
		if got, want := GetDBFolderPath(), getBaseDir(); got != want {
			t.Fatalf("GetDBFolderPath() = %q, want %q", got, want)
		}
		if got, want := GetLogFolder(), filepath.Join(".", "log"); got != want {
			t.Fatalf("GetLogFolder() = %q, want %q", got, want)
		}
		if got, want := GetLegacyDBFolders(), []string(nil); !reflect.DeepEqual(got, want) {
			t.Fatalf("GetLegacyDBFolders() = %#v, want nil", got)
		}
		return
	}

	if got := GetDBFolderPath(); got != "/etc/huzf" {
		t.Fatalf("GetDBFolderPath() = %q, want /etc/huzf", got)
	}
	if got := GetDBPath(); got != filepath.Join("/etc/huzf", "huzf.db") {
		t.Fatalf("GetDBPath() = %q, want /etc/huzf/huzf.db", got)
	}
	if got := GetLogFolder(); got != "/var/log/huzf" {
		t.Fatalf("GetLogFolder() = %q, want /var/log/huzf", got)
	}
	if got, want := GetLegacyDBFolders(), []string{"/etc/x-ui"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("GetLegacyDBFolders() = %#v, want %#v", got, want)
	}
	t.Setenv("HUZF_DB_FOLDER", "/srv/huzf-data")
	t.Setenv("XUI_DB_FOLDER", "/srv/legacy-data")
	if got, want := GetLegacyDBFolders(), []string{"/srv/legacy-data", "/etc/x-ui"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("GetLegacyDBFolders() with explicit new path = %#v, want %#v", got, want)
	}
	t.Setenv("HUZF_DB_FOLDER", "")
	if got := GetLegacyDBFolders(); len(got) != 0 {
		t.Fatalf("GetLegacyDBFolders() with legacy-only path = %#v, want no external legacy paths", got)
	}
}

func TestLegacyEnvironmentVariablesRemainSupported(t *testing.T) {
	t.Setenv("HUZF_DB_FOLDER", "")
	t.Setenv("XUI_DB_FOLDER", "legacy-db")
	t.Setenv("HUZF_LOG_FOLDER", "")
	t.Setenv("XUI_LOG_FOLDER", "legacy-log")
	t.Setenv("HUZF_BIN_FOLDER", "")
	t.Setenv("XUI_BIN_FOLDER", "legacy-bin")
	t.Setenv("HUZF_LOG_LEVEL", "")
	t.Setenv("XUI_LOG_LEVEL", "notice")
	t.Setenv("HUZF_DEBUG", "")
	t.Setenv("XUI_DEBUG", "false")

	if got := GetDBFolderPath(); got != "legacy-db" {
		t.Fatalf("GetDBFolderPath() = %q, want legacy-db", got)
	}
	if got := GetLogFolder(); got != "legacy-log" {
		t.Fatalf("GetLogFolder() = %q, want legacy-log", got)
	}
	if got := GetBinFolderPath(); got != "legacy-bin" {
		t.Fatalf("GetBinFolderPath() = %q, want legacy-bin", got)
	}
	if got := GetLogLevel(); got != Notice {
		t.Fatalf("GetLogLevel() = %q, want %q", got, Notice)
	}
	t.Setenv("XUI_DEBUG", "true")
	if !IsDebug() {
		t.Fatal("IsDebug() = false, want true from legacy alias")
	}
}
