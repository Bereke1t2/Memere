package http

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/gin-gonic/gin"

	"github.com/Bereke1t2/Memere/memere-backend/config"
	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/service"
)

func TestParseRedisInfo(t *testing.T) {
	info := "# Server\r\nredis_version:7.2.4\r\n\r\n# Memory\r\nused_memory:1048576\r\nmaxmemory:0\r\n# Stats\r\nkeyspace_hits:90\r\nkeyspace_misses:10\r\n"
	f := parseRedisInfo(info)
	if f["redis_version"] != "7.2.4" {
		t.Fatalf("version = %q", f["redis_version"])
	}
	if infoInt(f, "used_memory") != 1048576 || infoInt(f, "keyspace_hits") != 90 {
		t.Fatalf("bad ints: %v", f)
	}
	if infoInt(f, "missing") != 0 {
		t.Fatal("missing key should be 0")
	}
}

func TestRedisProvider(t *testing.T) {
	cases := map[string]string{
		"eu1-bold-cat-123.upstash.io:6379": "Upstash",
		"red-abc123:6379":                  "Render Key Value",
		"localhost:6379":                   "Local",
		"10.0.0.5:6379":                    "Other",
	}
	for addr, want := range cases {
		if got := redisProvider(addr); got != want {
			t.Errorf("redisProvider(%q) = %q, want %q", addr, got, want)
		}
	}
}

type fakeUsageStore struct {
	service.ObjectStore
	calls int
	err   error
}

func (f *fakeUsageStore) Usage(context.Context) (service.StorageUsage, error) {
	f.calls++
	if f.err != nil {
		return service.StorageUsage{}, f.err
	}
	return service.StorageUsage{
		TotalBytes: 3000, TotalObjects: 3,
		Prefixes: []service.PrefixUsage{{Prefix: "hls", Bytes: 2000, Objects: 2}, {Prefix: "lessons", Bytes: 1000, Objects: 1}},
	}, nil
}

func TestSystemUsageWithoutBackends(t *testing.T) {
	gin.SetMode(gin.TestMode)
	cfg := &config.Config{}
	cfg.Storage.Provider = "b2"
	cfg.Storage.B2Bucket = "memere"
	cfg.Limits.DBStorageLimitMB = 512
	cfg.Limits.StorageLimitGB = 10
	cfg.HTTP.RateLimitRPM = 120

	store := &fakeUsageStore{}
	h := NewSystemUsageHandler(cfg, nil, nil, store)
	r := gin.New()
	r.GET("/usage", h.Get)

	get := func(path string) systemUsage {
		w := httptest.NewRecorder()
		r.ServeHTTP(w, httptest.NewRequest(http.MethodGet, path, nil))
		if w.Code != http.StatusOK {
			t.Fatalf("status %d: %s", w.Code, w.Body.String())
		}
		var out systemUsage
		if err := json.Unmarshal(w.Body.Bytes(), &out); err != nil {
			t.Fatal(err)
		}
		return out
	}

	out := get("/usage")
	if out.Database.OK || out.Database.Error == "" {
		t.Fatalf("database without a pool should report an error: %+v", out.Database)
	}
	if out.Database.LimitBytes != 512*mb {
		t.Fatalf("db limit = %d", out.Database.LimitBytes)
	}
	if out.Redis.OK || out.Redis.Error == "" {
		t.Fatalf("redis without a client should report an error: %+v", out.Redis)
	}
	if !out.Storage.OK || out.Storage.TotalBytes != 3000 || out.Storage.Bucket != "memere" || len(out.Storage.Prefixes) != 2 {
		t.Fatalf("storage = %+v", out.Storage)
	}
	if out.API.Limits.GlobalPerIPPerMinute != 120 {
		t.Fatalf("api limits = %+v", out.API.Limits)
	}

	// The bucket listing is cached, and a forced refresh right away still uses
	// the cache (at most one forced read a minute).
	get("/usage")
	get("/usage?refresh=1")
	if store.calls != 1 {
		t.Fatalf("bucket listed %d times, want 1", store.calls)
	}
}

func TestSystemUsageStoreError(t *testing.T) {
	gin.SetMode(gin.TestMode)
	cfg := &config.Config{}
	h := NewSystemUsageHandler(cfg, nil, nil, &fakeUsageStore{err: errors.New("boom")})
	got := h.storageUsage(context.Background(), false)
	if got.OK || got.Error == "" {
		t.Fatalf("want error, got %+v", got)
	}
}
