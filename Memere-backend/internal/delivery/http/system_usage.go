package http

import (
	"bufio"
	"context"
	"math"
	"net/http"
	"runtime"
	"runtime/debug"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5/pgxpool"
	redis "github.com/redis/go-redis/v9"

	"github.com/Bereke1t2/Memere/memere-backend/config"
	"github.com/Bereke1t2/Memere/memere-backend/internal/delivery/middleware"
	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/service"
	"github.com/Bereke1t2/Memere/memere-backend/internal/infrastructure/cache"
	"github.com/Bereke1t2/Memere/memere-backend/internal/infrastructure/neon"
)

const (
	mb = 1024 * 1024
	gb = 1024 * mb

	// The bucket listing and the Neon API call are slow and (for B2) counted
	// against the daily free transaction allowance, so their results are kept
	// for a while. "Refresh" on the page can force a new read, at most once a
	// minute.
	storageCacheTTL = 15 * time.Minute
	neonCacheTTL    = 5 * time.Minute
	minForcedGap    = time.Minute

	sectionTimeout       = 15 * time.Second
	daysPerMonth         = 30
	minUptimeForEstimate = 10 * time.Minute
)

// SystemUsageHandler serves GET /api/v1/admin/system/usage: how much of each
// service (API server, Postgres, Redis, object storage) is used, next to the
// plan limits from config.Limits.
type SystemUsageHandler struct {
	cfg     *config.Config
	db      *pgxpool.Pool
	cache   *redis.Client
	store   service.ObjectStore
	neon    *neon.Client
	traffic *middleware.TrafficTracker
	started time.Time

	mu              sync.Mutex
	storageCached   *storageUsage
	storageCachedAt time.Time
	neonCached      *neonUsage
	neonCachedAt    time.Time
}

// NewSystemUsageHandler builds the handler. store may be nil.
func NewSystemUsageHandler(cfg *config.Config, db *pgxpool.Pool, cacheClient *redis.Client, store service.ObjectStore) *SystemUsageHandler {
	return &SystemUsageHandler{
		cfg:     cfg,
		db:      db,
		cache:   cacheClient,
		store:   store,
		neon:    neon.NewClient(cfg.Limits.NeonAPIKey),
		traffic: middleware.DefaultTraffic,
		started: startTime,
	}
}

type systemUsage struct {
	CheckedAt time.Time     `json:"checked_at"`
	API       apiUsage      `json:"api"`
	Database  databaseUsage `json:"database"`
	Redis     redisUsage    `json:"redis"`
	Storage   storageUsage  `json:"storage"`
}

type apiUsage struct {
	UptimeSeconds int64                      `json:"uptime_seconds"`
	CPUs          int                        `json:"cpus"`
	MemoryLimitMB float64                    `json:"memory_limit_mb"` // GOMEMLIMIT, 0 = not set
	HeapMB        float64                    `json:"heap_mb"`
	SysMB         float64                    `json:"sys_mb"`
	Goroutines    int                        `json:"goroutines"`
	Traffic       middleware.TrafficSnapshot `json:"traffic"`
	Limits        apiLimits                  `json:"limits"`
}

type apiLimits struct {
	GlobalPerIPPerMinute int   `json:"global_per_ip_per_minute"`
	AuthPerIP            int   `json:"auth_per_ip"`
	AuthWindowSeconds    int64 `json:"auth_window_seconds"`
	DBPoolMax            int32 `json:"db_pool_max"`
}

type databaseUsage struct {
	OK                bool         `json:"ok"`
	Error             string       `json:"error,omitempty"`
	Version           string       `json:"version"`
	SizeBytes         int64        `json:"size_bytes"`
	LimitBytes        int64        `json:"limit_bytes"`
	MaxConnections    int64        `json:"max_connections"`
	OpenConnections   int64        `json:"open_connections"`
	ActiveConnections int64        `json:"active_connections"`
	LatencyMS         float64      `json:"latency_ms"`
	Pool              poolUsage    `json:"pool"`
	Tables            []tableUsage `json:"tables"`
	Neon              *neonUsage   `json:"neon,omitempty"`
}

type poolUsage struct {
	Acquired int32 `json:"acquired"`
	Idle     int32 `json:"idle"`
	Total    int32 `json:"total"`
	Max      int32 `json:"max"`
}

type tableUsage struct {
	Name  string `json:"name"`
	Bytes int64  `json:"bytes"`
	Rows  int64  `json:"rows"`
}

type neonUsage struct {
	Error             string     `json:"error,omitempty"`
	ProjectName       string     `json:"project_name,omitempty"`
	Region            string     `json:"region,omitempty"`
	StorageBytes      *int64     `json:"storage_bytes,omitempty"`
	ComputeHours      *float64   `json:"compute_hours,omitempty"`
	ComputeHoursLimit float64    `json:"compute_hours_limit"`
	ActiveHours       *float64   `json:"active_hours,omitempty"`
	DataTransferBytes *int64     `json:"data_transfer_bytes,omitempty"`
	WrittenDataBytes  *int64     `json:"written_data_bytes,omitempty"`
	PeriodStart       *time.Time `json:"period_start,omitempty"`
	PeriodEnd         *time.Time `json:"period_end,omitempty"`
	CheckedAt         time.Time  `json:"checked_at"`
}

type redisUsage struct {
	OK                   bool    `json:"ok"`
	Error                string  `json:"error,omitempty"`
	Provider             string  `json:"provider"`
	Version              string  `json:"version"`
	UsedMemoryBytes      int64   `json:"used_memory_bytes"`
	MaxMemoryBytes       int64   `json:"max_memory_bytes"` // 0 = unknown
	Keys                 int64   `json:"keys"`
	ConnectedClients     int64   `json:"connected_clients"`
	EvictedKeys          int64   `json:"evicted_keys"`
	HitRate              float64 `json:"hit_rate"` // -1 = no reads yet
	LatencyMS            float64 `json:"latency_ms"`
	CommandsSent         int64   `json:"commands_sent"`               // by this process since start
	CommandsPerMonthEst  int64   `json:"commands_per_month_estimate"` // -1 = not enough uptime yet
	MonthlyCommandLimit  int64   `json:"monthly_command_limit"`       // 0 = unknown
	ServerCommandsTotal  int64   `json:"server_commands_total"`       // as reported by the server
	PoolTotalConnections uint32  `json:"pool_total_connections"`
}

type storageUsage struct {
	OK           bool          `json:"ok"`
	Error        string        `json:"error,omitempty"`
	Provider     string        `json:"provider"`
	Bucket       string        `json:"bucket"`
	TotalBytes   int64         `json:"total_bytes"`
	TotalObjects int64         `json:"total_objects"`
	LimitBytes   int64         `json:"limit_bytes"`
	Prefixes     []prefixUsage `json:"prefixes"`
	CheckedAt    time.Time     `json:"checked_at"`
}

type prefixUsage struct {
	Prefix  string `json:"prefix"`
	Bytes   int64  `json:"bytes"`
	Objects int64  `json:"objects"`
}

// Get gathers every section in parallel. A failing section reports its error
// instead of failing the whole response. ?refresh=1 re-reads the cached
// sections (bucket listing, Neon API).
func (h *SystemUsageHandler) Get(c *gin.Context) {
	ctx := c.Request.Context()
	force := c.Query("refresh") == "1"

	out := systemUsage{CheckedAt: time.Now().UTC(), API: h.apiUsage()}
	var wg sync.WaitGroup
	wg.Add(3)
	go func() { defer wg.Done(); out.Database = h.databaseUsage(ctx, force) }()
	go func() { defer wg.Done(); out.Redis = h.redisUsage(ctx) }()
	go func() { defer wg.Done(); out.Storage = h.storageUsage(ctx, force) }()
	wg.Wait()

	c.JSON(http.StatusOK, out)
}

func (h *SystemUsageHandler) apiUsage() apiUsage {
	var m runtime.MemStats
	runtime.ReadMemStats(&m)
	limit := debug.SetMemoryLimit(-1) // reads without changing it
	var limitMB float64
	if limit > 0 && limit < math.MaxInt64 {
		limitMB = float64(limit) / mb
	}
	return apiUsage{
		UptimeSeconds: int64(time.Since(h.started).Seconds()),
		CPUs:          runtime.NumCPU(),
		MemoryLimitMB: limitMB,
		HeapMB:        float64(m.HeapAlloc) / mb,
		SysMB:         float64(m.Sys) / mb,
		Goroutines:    runtime.NumGoroutine(),
		Traffic:       h.traffic.Snapshot(),
		Limits: apiLimits{
			GlobalPerIPPerMinute: h.cfg.HTTP.RateLimitRPM,
			AuthPerIP:            h.cfg.HTTP.LoginRateLimit,
			AuthWindowSeconds:    int64(h.cfg.HTTP.LoginRateWindow.Seconds()),
			DBPoolMax:            h.cfg.DB.MaxConns,
		},
	}
}

func (h *SystemUsageHandler) databaseUsage(ctx context.Context, force bool) databaseUsage {
	out := databaseUsage{LimitBytes: h.cfg.Limits.DBStorageLimitMB * mb, Tables: []tableUsage{}}
	if h.cfg.Limits.NeonAPIKey != "" && h.cfg.Limits.NeonProjectID != "" {
		out.Neon = h.neonUsage(ctx, force)
	}
	if h.db == nil {
		out.Error = "database not configured"
		return out
	}
	ctx, cancel := context.WithTimeout(ctx, sectionTimeout)
	defer cancel()

	st := h.db.Stat()
	out.Pool = poolUsage{Acquired: st.AcquiredConns(), Idle: st.IdleConns(), Total: st.TotalConns(), Max: st.MaxConns()}

	start := time.Now()
	if err := h.db.Ping(ctx); err != nil {
		out.Error = "database unreachable: " + err.Error()
		return out
	}
	out.LatencyMS = msSince(start)

	var maxConns string
	err := h.db.QueryRow(ctx, `
		SELECT current_setting('server_version'),
		       pg_database_size(current_database()),
		       current_setting('max_connections'),
		       (SELECT count(*) FROM pg_stat_activity WHERE backend_type = 'client backend'),
		       (SELECT count(*) FROM pg_stat_activity WHERE backend_type = 'client backend' AND state = 'active')`,
	).Scan(&out.Version, &out.SizeBytes, &maxConns, &out.OpenConnections, &out.ActiveConnections)
	if err != nil {
		out.Error = "size query failed: " + err.Error()
		return out
	}
	out.MaxConnections, _ = strconv.ParseInt(maxConns, 10, 64)

	rows, err := h.db.Query(ctx, `
		SELECT relname, pg_total_relation_size(relid), n_live_tup
		FROM pg_stat_user_tables
		ORDER BY pg_total_relation_size(relid) DESC
		LIMIT 10`)
	if err != nil {
		out.Error = "table query failed: " + err.Error()
		return out
	}
	defer rows.Close()
	for rows.Next() {
		var t tableUsage
		if err := rows.Scan(&t.Name, &t.Bytes, &t.Rows); err != nil {
			out.Error = "table query failed: " + err.Error()
			return out
		}
		out.Tables = append(out.Tables, t)
	}
	if err := rows.Err(); err != nil {
		out.Error = "table query failed: " + err.Error()
		return out
	}
	out.OK = true
	return out
}

func (h *SystemUsageHandler) neonUsage(ctx context.Context, force bool) *neonUsage {
	h.mu.Lock()
	cached, at := h.neonCached, h.neonCachedAt
	h.mu.Unlock()
	if cached != nil && (time.Since(at) < neonCacheTTL && !force || time.Since(at) < minForcedGap) {
		return cached
	}

	ctx, cancel := context.WithTimeout(ctx, sectionTimeout)
	defer cancel()
	out := &neonUsage{ComputeHoursLimit: h.cfg.Limits.NeonComputeHoursLimit, CheckedAt: time.Now().UTC()}
	p, err := h.neon.Project(ctx, h.cfg.Limits.NeonProjectID)
	if err != nil {
		out.Error = err.Error()
	} else {
		out.ProjectName = p.Name
		out.Region = p.RegionID
		out.StorageBytes = p.SyntheticStorageBytes
		out.ComputeHours = hours(p.ComputeTimeSeconds)
		out.ActiveHours = hours(p.ActiveTimeSeconds)
		out.DataTransferBytes = p.DataTransferBytes
		out.WrittenDataBytes = p.WrittenDataBytes
		out.PeriodStart = p.ConsumptionPeriodStart
		out.PeriodEnd = p.ConsumptionPeriodEnd
	}

	h.mu.Lock()
	h.neonCached, h.neonCachedAt = out, time.Now()
	h.mu.Unlock()
	return out
}

func (h *SystemUsageHandler) redisUsage(ctx context.Context) redisUsage {
	out := redisUsage{
		HitRate:             -1,
		CommandsSent:        cache.CommandsSent(),
		MonthlyCommandLimit: h.cfg.Limits.RedisMonthlyCommandLimit,
		MaxMemoryBytes:      h.cfg.Limits.RedisMemoryLimitMB * mb,
	}
	// A projection from a few minutes of data is mostly noise (start-up
	// commands dominate it), so it is only made after minUptimeForEstimate.
	out.CommandsPerMonthEst = -1
	if uptime := time.Since(h.started); uptime >= minUptimeForEstimate {
		perSecond := float64(out.CommandsSent) / uptime.Seconds()
		out.CommandsPerMonthEst = int64(perSecond * daysPerMonth * 24 * 3600)
	}
	if h.cache == nil {
		out.Error = "redis not configured"
		return out
	}
	out.Provider = redisProvider(h.cache.Options().Addr)
	out.PoolTotalConnections = h.cache.PoolStats().TotalConns

	ctx, cancel := context.WithTimeout(ctx, sectionTimeout)
	defer cancel()

	start := time.Now()
	if err := h.cache.Ping(ctx).Err(); err != nil {
		out.Error = "redis unreachable: " + err.Error()
		return out
	}
	out.LatencyMS = msSince(start)

	info, err := h.cache.Info(ctx).Result()
	if err != nil {
		out.Error = "INFO failed: " + err.Error()
		return out
	}
	fields := parseRedisInfo(info)
	out.Version = fields["redis_version"]
	out.UsedMemoryBytes = infoInt(fields, "used_memory")
	if maxMem := infoInt(fields, "maxmemory"); maxMem > 0 {
		out.MaxMemoryBytes = maxMem
	}
	out.ConnectedClients = infoInt(fields, "connected_clients")
	out.EvictedKeys = infoInt(fields, "evicted_keys")
	out.ServerCommandsTotal = infoInt(fields, "total_commands_processed")
	hits, misses := infoInt(fields, "keyspace_hits"), infoInt(fields, "keyspace_misses")
	if hits+misses > 0 {
		out.HitRate = math.Round(float64(hits)/float64(hits+misses)*1000) / 10
	}
	if n, err := h.cache.DBSize(ctx).Result(); err == nil {
		out.Keys = n
	}
	out.OK = true
	return out
}

func (h *SystemUsageHandler) storageUsage(ctx context.Context, force bool) storageUsage {
	h.mu.Lock()
	cached, at := h.storageCached, h.storageCachedAt
	h.mu.Unlock()
	if cached != nil && (time.Since(at) < storageCacheTTL && !force || time.Since(at) < minForcedGap) {
		return *cached
	}

	out := storageUsage{
		Provider:   h.cfg.Storage.Provider,
		Bucket:     h.bucketName(),
		LimitBytes: int64(h.cfg.Limits.StorageLimitGB * gb),
		Prefixes:   []prefixUsage{},
		CheckedAt:  time.Now().UTC(),
	}
	reporter, ok := h.store.(service.UsageReporter)
	if !ok {
		out.Error = "this storage provider cannot report its size"
		return out
	}
	ctx, cancel := context.WithTimeout(ctx, 2*sectionTimeout)
	defer cancel()
	u, err := reporter.Usage(ctx)
	if err != nil {
		// Keep showing the last good numbers rather than nothing.
		if cached != nil {
			stale := *cached
			stale.Error = "could not refresh: " + err.Error()
			return stale
		}
		out.Error = err.Error()
		return out
	}
	out.OK = true
	out.TotalBytes = u.TotalBytes
	out.TotalObjects = u.TotalObjects
	for _, p := range u.Prefixes {
		out.Prefixes = append(out.Prefixes, prefixUsage{Prefix: p.Prefix, Bytes: p.Bytes, Objects: p.Objects})
	}

	h.mu.Lock()
	h.storageCached, h.storageCachedAt = &out, time.Now()
	h.mu.Unlock()
	return out
}

func (h *SystemUsageHandler) bucketName() string {
	if h.cfg.Storage.Provider == "b2" {
		return h.cfg.Storage.B2Bucket
	}
	return h.cfg.Storage.Bucket
}

// parseRedisInfo turns the INFO reply ("key:value" lines, "#" section headers)
// into a map.
func parseRedisInfo(info string) map[string]string {
	fields := map[string]string{}
	sc := bufio.NewScanner(strings.NewReader(info))
	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		if k, v, ok := strings.Cut(line, ":"); ok {
			fields[k] = v
		}
	}
	return fields
}

func infoInt(fields map[string]string, key string) int64 {
	n, _ := strconv.ParseInt(fields[key], 10, 64)
	return n
}

// redisProvider guesses the hosting provider from the Redis address.
func redisProvider(addr string) string {
	host := strings.ToLower(addr)
	switch {
	case strings.Contains(host, "upstash.io"):
		return "Upstash"
	case strings.Contains(host, "redis-cloud.com"), strings.Contains(host, "redislabs.com"):
		return "Redis Cloud"
	case strings.HasPrefix(host, "red-"), strings.Contains(host, "render.com"):
		return "Render Key Value"
	case strings.HasPrefix(host, "localhost"), strings.HasPrefix(host, "127.0.0.1"), strings.HasPrefix(host, "redis:"):
		return "Local"
	default:
		return "Other"
	}
}

func hours(seconds *int64) *float64 {
	if seconds == nil {
		return nil
	}
	h := math.Round(float64(*seconds)/3600*100) / 100
	return &h
}

func msSince(t time.Time) float64 {
	return math.Round(float64(time.Since(t).Microseconds())/100) / 10
}
