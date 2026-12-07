package main

import (
	"testing"

	"github.com/mhsanaei/3x-ui/v2/util/crypto"
)

func TestHasDefaultCredentialsRecognizesCurrentAndLegacyDefaults(t *testing.T) {
	for _, credentials := range []struct {
		username string
		password string
	}{
		{username: "huzf", password: "huzf"},
		{username: "admin", password: "admin"},
	} {
		t.Run(credentials.username, func(t *testing.T) {
			hash, err := crypto.HashPasswordAsBcrypt(credentials.password)
			if err != nil {
				t.Fatalf("hash password: %v", err)
			}
			if !hasDefaultCredentials(credentials.username, hash) {
				t.Fatalf("hasDefaultCredentials(%q, password hash) = false", credentials.username)
			}
		})
	}
}

func TestHasDefaultCredentialsRejectsCustomizedCredentials(t *testing.T) {
	hash, err := crypto.HashPasswordAsBcrypt("custom-secret")
	if err != nil {
		t.Fatalf("hash password: %v", err)
	}
	if hasDefaultCredentials("custom-user", hash) {
		t.Fatal("custom credentials were reported as defaults")
	}
	if hasDefaultCredentials("huzf", hash) {
		t.Fatal("custom password for default username was reported as default")
	}
}
