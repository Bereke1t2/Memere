package database

import (
	"os"
	"testing"

	"github.com/Bereke1t2/Memere/memere-backend/config"
)

// TestMigrateUpIsIdempotent runs the startup migrator twice against a real
// database. It changes the schema, so it only runs when TEST_DATABASE_URL
// points at a throwaway database.
func TestMigrateUpIsIdempotent(t *testing.T) {
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL not set; skipping migration integration test")
	}
	cfg := config.DBConfig{URL: dsn}
	if err := MigrateUp(cfg); err != nil {
		t.Fatalf("first run: %v", err)
	}
	if err := MigrateUp(cfg); err != nil {
		t.Fatalf("second run should be a no-op: %v", err)
	}
}
