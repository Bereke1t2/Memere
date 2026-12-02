package database

import (
	"testing"

	"github.com/Bereke1t2/Memere/memere-backend/config"
)

func TestMigrationDSN(t *testing.T) {
	const pooled = "postgresql://u:p@ep-blue-1-pooler.c-6.eu-central-1.aws.neon.tech/neondb?sslmode=require"
	const direct = "postgresql://u:p@ep-blue-1.c-6.eu-central-1.aws.neon.tech/neondb?sslmode=require"

	cases := []struct {
		name string
		cfg  config.DBConfig
		want string
	}{
		{"pooled Neon uses the direct endpoint", config.DBConfig{URL: pooled, Pooled: true}, direct},
		{"not pooled is left alone", config.DBConfig{URL: pooled}, pooled},
		{"explicit override wins", config.DBConfig{URL: pooled, Pooled: true, MigrateURL: "postgres://x"}, "postgres://x"},
		{"pooled non-Neon host is left alone", config.DBConfig{URL: "postgres://u:p@pgbouncer:6432/db", Pooled: true}, "postgres://u:p@pgbouncer:6432/db"},
	}
	for _, tc := range cases {
		if got := MigrationDSN(tc.cfg); got != tc.want {
			t.Errorf("%s: got %q, want %q", tc.name, got, tc.want)
		}
	}
}
