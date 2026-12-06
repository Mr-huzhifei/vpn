// Package config provides configuration management utilities for the huzf panel,
// including version information, logging levels, database paths, and environment variable handling.
package config

import (
	_ "embed"
	"os"
	"path/filepath"
	"runtime"
	"strings"
)

//go:embed version
var version string

const defaultVersion = "1.0.0"

func runtimeVersion() string {
	if executable, err := os.Executable(); err == nil {
		if data, err := os.ReadFile(filepath.Join(filepath.Dir(executable), "VERSION")); err == nil {
			if value := strings.TrimSpace(string(data)); value != "" {
				return value
			}
		}
	}
	if embedded := strings.TrimSpace(version); embedded != "" {
		return embedded
	}
	return defaultVersion
}

// LogLevel represents the logging level for the application.
type LogLevel string

// Logging level constants
const (
	Debug   LogLevel = "debug"
	Info    LogLevel = "info"
	Notice  LogLevel = "notice"
	Warning LogLevel = "warning"
	Error   LogLevel = "error"
)

// GetVersion returns the version string of the huzf application.
func GetVersion() string {
	return runtimeVersion()
}

// GetName returns the name of the huzf application.
func GetName() string {
	return "huzf"
}

// envWithLegacyFallback returns the new variable when set, otherwise its legacy alias.
func envWithLegacyFallback(name, legacyName string) string {
	if value := os.Getenv(name); value != "" {
		return value
	}
	return os.Getenv(legacyName)
}

// GetLogLevel returns the current logging level based on environment variables or defaults to Info.
func GetLogLevel() LogLevel {
	if IsDebug() {
		return Debug
	}
	logLevel := envWithLegacyFallback("HUZF_LOG_LEVEL", "XUI_LOG_LEVEL")
	if logLevel == "" {
		return Info
	}
	return LogLevel(logLevel)
}

// IsDebug returns true if debug mode is enabled via HUZF_DEBUG or its legacy alias.
func IsDebug() bool {
	return envWithLegacyFallback("HUZF_DEBUG", "XUI_DEBUG") == "true"
}

// GetBinFolderPath returns the configured binary folder, defaulting to a bin
// directory beside the executable (or the working directory for go run).
func GetBinFolderPath() string {
	if binFolderPath := envWithLegacyFallback("HUZF_BIN_FOLDER", "XUI_BIN_FOLDER"); binFolderPath != "" {
		return binFolderPath
	}
	return filepath.Join(getBaseDir(), "bin")
}

func getBaseDir() string {
	exePath, err := os.Executable()
	if err != nil {
		return "."
	}
	exeDir := filepath.Dir(exePath)
	exeDirLower := strings.ToLower(filepath.ToSlash(exeDir))
	if strings.Contains(exeDirLower, "/appdata/local/temp/") || strings.Contains(exeDirLower, "/go-build") {
		wd, err := os.Getwd()
		if err != nil {
			return "."
		}
		return wd
	}
	return exeDir
}

// GetDBFolderPath returns the path to the database folder based on environment variables or platform defaults.
func GetDBFolderPath() string {
	if dbFolderPath := envWithLegacyFallback("HUZF_DB_FOLDER", "XUI_DB_FOLDER"); dbFolderPath != "" {
		return dbFolderPath
	}
	if runtime.GOOS == "windows" {
		return getBaseDir()
	}
	return "/etc/huzf"
}

// GetLegacyDBFolders returns the former Linux database directory when the new
// default is active. It supports migration from installations using /etc/x-ui.
func GetLegacyDBFolders() []string {
	if runtime.GOOS == "windows" {
		return nil
	}
	// XUI_DB_FOLDER by itself is the active legacy configuration, not a
	// migration source. Its sibling x-ui.db is checked in the current folder.
	if os.Getenv("HUZF_DB_FOLDER") == "" && os.Getenv("XUI_DB_FOLDER") != "" {
		return nil
	}

	currentFolder := filepath.Clean(GetDBFolderPath())
	legacyFolders := []string{os.Getenv("XUI_DB_FOLDER"), "/etc/x-ui"}
	result := make([]string, 0, len(legacyFolders))
	seen := make(map[string]struct{})
	for _, folder := range legacyFolders {
		if folder == "" {
			continue
		}
		folder = filepath.Clean(folder)
		if folder == currentFolder {
			continue
		}
		if _, exists := seen[folder]; exists {
			continue
		}
		seen[folder] = struct{}{}
		result = append(result, folder)
	}
	return result
}

// GetDBPath returns the full path to the huzf database file.
func GetDBPath() string {
	return filepath.Join(GetDBFolderPath(), "huzf.db")
}

// GetLogFolder returns the path to the log folder based on environment variables or platform defaults.
func GetLogFolder() string {
	if logFolderPath := envWithLegacyFallback("HUZF_LOG_FOLDER", "XUI_LOG_FOLDER"); logFolderPath != "" {
		return logFolderPath
	}
	if runtime.GOOS == "windows" {
		return filepath.Join(".", "log")
	}
	return "/var/log/huzf"
}
