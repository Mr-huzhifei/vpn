package database

import (
	"path/filepath"
	"testing"

	"github.com/mhsanaei/3x-ui/v2/database/model"
	"github.com/mhsanaei/3x-ui/v2/util/crypto"
)

func TestInitDBCreatesHuzfDefaultCredentialsForNewDatabase(t *testing.T) {
	if err := InitDB(filepath.Join(t.TempDir(), "huzf.db")); err != nil {
		t.Fatalf("initialize fresh database: %v", err)
	}
	defer func() {
		if err := CloseDB(); err != nil {
			t.Errorf("close fresh database: %v", err)
		}
	}()

	var user model.User
	if err := GetDB().First(&user).Error; err != nil {
		t.Fatalf("load initial user: %v", err)
	}
	if user.Username != "huzf" {
		t.Fatalf("initial username = %q, want huzf", user.Username)
	}
	if !crypto.CheckPasswordHash(user.Password, "huzf") {
		t.Fatal("initial password does not match huzf")
	}
}
