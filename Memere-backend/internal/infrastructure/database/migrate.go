package database

import (
	"errors"
	"fmt"
	"net/url"
	"strings"

	"github.com/golang-migrate/migrate/v4"
	_ "github.com/golang-migrate/migrate/v4/database/pgx/v5" // registers pgx5://
	"github.com/golang-migrate/migrate/v4/source/iofs"

	"github.com/Bereke1t2/Memere/memere-backend/config"
	"github.com/Bereke1t2/Memere/memere-backend/migrations"
)

// MigrateUp applies every pending embedded migration. It is a no-op when the
// schema is already current. The API runs it on startup when
// MIGRATE_ON_START is set, so a deploy can never run ahead of its schema;
// golang-migrate takes an advisory lock, so instances starting together do
// not race.
func MigrateUp(cfg config.DBConfig) error {
	src, err := iofs.New(migrations.FS, ".")
	if err != nil {
		return fmt.Errorf("load embedded migrations: %w", err)
	}
	dsn := MigrationDSN(cfg)
	dsn = strings.TrimPrefix(dsn, "postgresql://")
	dsn = strings.TrimPrefix(dsn, "postgres://")

	m, err := migrate.NewWithSourceInstance("iofs", src, "pgx5://"+dsn)
	if err != nil {
		return fmt.Errorf("init migrator: %w", err)
	}
	defer m.Close()

	if err := m.Up(); err != nil && !errors.Is(err, migrate.ErrNoChange) {
		return fmt.Errorf("migrate up: %w", err)
	}
	return nil
}

// MigrationDSN picks the connection string for migrations. DATABASE_MIGRATE_URL
// wins when set. Otherwise, behind Neon's transaction pooler the direct
// endpoint is used instead (the same host without "-pooler"): migrations hold a
// session-level advisory lock, which a transaction pooler cannot keep on one
// server connection.
func MigrationDSN(cfg config.DBConfig) string {
	if cfg.MigrateURL != "" {
		return cfg.MigrateURL
	}
	dsn := cfg.DSN()
	if !cfg.Pooled {
		return dsn
	}
	u, err := url.Parse(dsn)
	if err != nil || !strings.Contains(u.Hostname(), "-pooler.") {
		return dsn
	}
	host := strings.Replace(u.Hostname(), "-pooler.", ".", 1)
	if port := u.Port(); port != "" {
		host += ":" + port
	}
	u.Host = host
	return u.String()
}
