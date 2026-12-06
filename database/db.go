// Package database provides database initialization, migration, and management utilities
// for the huzf panel using GORM with SQLite.
package database

import (
	"bytes"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log"
	"os"
	"path/filepath"
	"slices"

	"github.com/mhsanaei/3x-ui/v2/config"
	"github.com/mhsanaei/3x-ui/v2/database/model"
	"github.com/mhsanaei/3x-ui/v2/util/crypto"
	"github.com/mhsanaei/3x-ui/v2/xray"

	"gorm.io/driver/sqlite"
	"gorm.io/gorm"
	"gorm.io/gorm/logger"
)

var db *gorm.DB

const (
	defaultUsername = "huzf"
	defaultPassword = "huzf"
)

func initModels() error {
	models := []any{
		&model.User{},
		&model.Inbound{},
		&model.OutboundTraffics{},
		&model.Setting{},
		&model.InboundClientIps{},
		&xray.ClientTraffic{},
		&model.HistoryOfSeeders{},
		&model.CustomGeoResource{},
	}
	for _, model := range models {
		if err := db.AutoMigrate(model); err != nil {
			log.Printf("Error auto migrating model: %v", err)
			return err
		}
	}
	return nil
}

// legacyDBCandidates returns legacy files in precedence order. Configured
// former database folders are checked before a possibly stale sibling x-ui.db.
func legacyDBCandidates(dbPath string, legacyDBFolders ...string) []string {
	currentDir := filepath.Clean(filepath.Dir(dbPath))
	candidates := make([]string, 0, 1+2*len(legacyDBFolders))
	seen := make(map[string]struct{})
	appendCandidate := func(candidate string) {
		candidate = filepath.Clean(candidate)
		if candidate == filepath.Clean(dbPath) {
			return
		}
		if _, exists := seen[candidate]; exists {
			return
		}
		seen[candidate] = struct{}{}
		candidates = append(candidates, candidate)
	}

	for _, legacyDBFolder := range legacyDBFolders {
		appendCandidate(filepath.Join(legacyDBFolder, "huzf.db"))
		appendCandidate(filepath.Join(legacyDBFolder, "x-ui.db"))
	}
	appendCandidate(filepath.Join(currentDir, "x-ui.db"))
	return candidates
}

func firstExistingDB(candidates []string) (string, error) {
	for _, candidate := range candidates {
		if _, err := os.Stat(candidate); err == nil {
			return candidate, nil
		} else if !errors.Is(err, os.ErrNotExist) {
			return "", err
		}
	}
	return "", nil
}

// migrateLegacyDB copies the best available legacy SQLite database into huzf.db
// without removing its source. VACUUM INTO includes committed WAL content.
func migrateLegacyDB(dbPath string) error {
	return migrateLegacyDBFromPaths(dbPath, config.GetLegacyDBFolders()...)
}

func migrateLegacyDBFromPaths(dbPath string, legacyDBFolders ...string) error {
	if filepath.Base(dbPath) != "huzf.db" {
		return nil
	}

	if _, err := os.Stat(dbPath); err == nil {
		return nil
	} else if !errors.Is(err, os.ErrNotExist) {
		return err
	}

	legacyPath, err := firstExistingDB(legacyDBCandidates(dbPath, legacyDBFolders...))
	if err != nil {
		return err
	}
	if legacyPath == "" {
		return nil
	}

	tempFile, err := os.CreateTemp(filepath.Dir(dbPath), ".huzf-db-migration-*.db")
	if err != nil {
		return fmt.Errorf("create temporary database migration file: %w", err)
	}
	tempPath := tempFile.Name()
	if err := tempFile.Close(); err != nil {
		_ = os.Remove(tempPath)
		return fmt.Errorf("close temporary database migration file: %w", err)
	}
	if err := os.Remove(tempPath); err != nil {
		return fmt.Errorf("prepare temporary database migration file: %w", err)
	}
	defer os.Remove(tempPath)

	legacyDB, err := gorm.Open(sqlite.Open(legacyPath), &gorm.Config{Logger: logger.Discard})
	if err != nil {
		return fmt.Errorf("open legacy database %q: %w", legacyPath, err)
	}
	sqlDB, err := legacyDB.DB()
	if err != nil {
		return err
	}
	if err := legacyDB.Exec("VACUUM INTO ?", tempPath).Error; err != nil {
		_ = sqlDB.Close()
		return fmt.Errorf("copy legacy database to new filename: %w", err)
	}
	if err := sqlDB.Close(); err != nil {
		return fmt.Errorf("close legacy database after copy: %w", err)
	}

	if err := ValidateSQLiteDB(tempPath); err != nil {
		return fmt.Errorf("validate copied database: %w", err)
	}
	if err := os.Link(tempPath, dbPath); err != nil {
		if errors.Is(err, fs.ErrExist) {
			return nil
		}
		return fmt.Errorf("install migrated database: %w", err)
	}
	log.Printf("Migrated database from %s to %s; legacy database retained", legacyPath, dbPath)
	return nil
}

// initUser creates a default admin user if the users table is empty.
func initUser() error {
	empty, err := isTableEmpty("users")
	if err != nil {
		log.Printf("Error checking if users table is empty: %v", err)
		return err
	}
	if empty {
		hashedPassword, err := crypto.HashPasswordAsBcrypt(defaultPassword)

		if err != nil {
			log.Printf("Error hashing default password: %v", err)
			return err
		}

		user := &model.User{
			Username: defaultUsername,
			Password: hashedPassword,
		}
		return db.Create(user).Error
	}
	return nil
}

// runSeeders migrates user passwords to bcrypt and records seeder execution to prevent re-running.
func runSeeders(isUsersEmpty bool) error {
	empty, err := isTableEmpty("history_of_seeders")
	if err != nil {
		log.Printf("Error checking if users table is empty: %v", err)
		return err
	}

	if empty && isUsersEmpty {
		hashSeeder := &model.HistoryOfSeeders{
			SeederName: "UserPasswordHash",
		}
		return db.Create(hashSeeder).Error
	} else {
		var seedersHistory []string
		db.Model(&model.HistoryOfSeeders{}).Pluck("seeder_name", &seedersHistory)

		if !slices.Contains(seedersHistory, "UserPasswordHash") && !isUsersEmpty {
			var users []model.User
			db.Find(&users)

			for _, user := range users {
				hashedPassword, err := crypto.HashPasswordAsBcrypt(user.Password)
				if err != nil {
					log.Printf("Error hashing password for user '%s': %v", user.Username, err)
					return err
				}
				db.Model(&user).Update("password", hashedPassword)
			}

			hashSeeder := &model.HistoryOfSeeders{
				SeederName: "UserPasswordHash",
			}
			return db.Create(hashSeeder).Error
		}
	}

	return nil
}

// isTableEmpty returns true if the named table contains zero rows.
func isTableEmpty(tableName string) (bool, error) {
	var count int64
	err := db.Table(tableName).Count(&count).Error
	return count == 0, err
}

// InitDB sets up the database connection, migrates models, and runs seeders.
func InitDB(dbPath string) error {
	dir := filepath.Dir(dbPath)
	if err := os.MkdirAll(dir, fs.ModePerm); err != nil {
		return err
	}
	if err := migrateLegacyDB(dbPath); err != nil {
		return err
	}

	var gormLogger logger.Interface

	if config.IsDebug() {
		gormLogger = logger.Default
	} else {
		gormLogger = logger.Discard
	}

	c := &gorm.Config{
		Logger: gormLogger,
	}
	openedDB, err := gorm.Open(sqlite.Open(dbPath), c)
	if err != nil {
		return err
	}
	db = openedDB

	if err := initModels(); err != nil {
		return err
	}

	isUsersEmpty, err := isTableEmpty("users")
	if err != nil {
		return err
	}

	if err := initUser(); err != nil {
		return err
	}
	return runSeeders(isUsersEmpty)
}

// CloseDB closes the database connection if it exists.
func CloseDB() error {
	if db != nil {
		sqlDB, err := db.DB()
		if err != nil {
			return err
		}
		return sqlDB.Close()
	}
	return nil
}

// GetDB returns the global GORM database instance.
func GetDB() *gorm.DB {
	return db
}

func IsNotFound(err error) bool {
	return errors.Is(err, gorm.ErrRecordNotFound)
}

// IsSQLiteDB checks if the given file is a valid SQLite database by reading its signature.
func IsSQLiteDB(file io.ReaderAt) (bool, error) {
	signature := []byte("SQLite format 3\x00")
	buf := make([]byte, len(signature))
	_, err := file.ReadAt(buf, 0)
	if err != nil {
		return false, err
	}
	return bytes.Equal(buf, signature), nil
}

// Checkpoint performs a WAL checkpoint on the SQLite database to ensure data consistency.
func Checkpoint() error {
	// Update WAL
	err := db.Exec("PRAGMA wal_checkpoint;").Error
	if err != nil {
		return err
	}
	return nil
}

// ValidateSQLiteDB opens the provided sqlite DB path with a throw-away connection
// and runs a PRAGMA integrity_check to ensure the file is structurally sound.
// It does not mutate global state or run migrations.
func ValidateSQLiteDB(dbPath string) error {
	if _, err := os.Stat(dbPath); err != nil { // file must exist
		return err
	}
	gdb, err := gorm.Open(sqlite.Open(dbPath), &gorm.Config{Logger: logger.Discard})
	if err != nil {
		return err
	}
	sqlDB, err := gdb.DB()
	if err != nil {
		return err
	}
	defer sqlDB.Close()
	var res string
	if err := gdb.Raw("PRAGMA integrity_check;").Scan(&res).Error; err != nil {
		return err
	}
	if res != "ok" {
		return errors.New("sqlite integrity check failed: " + res)
	}
	return nil
}
