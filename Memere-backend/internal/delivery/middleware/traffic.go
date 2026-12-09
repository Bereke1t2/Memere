package middleware

import (
	"net/http"
	"sync"
	"time"

	"github.com/gin-gonic/gin"
)

// trafficWindow is how many one-minute buckets the tracker keeps (one hour).
const trafficWindow = 60

// TrafficSnapshot is the request traffic this process has served. It is kept
// in memory, so it resets when the process restarts.
type TrafficSnapshot struct {
	Since         time.Time `json:"since"`
	Total         int64     `json:"total"`
	LastMinute    int64     `json:"last_minute"`
	LastHour      int64     `json:"last_hour"`
	PeakPerMinute int64     `json:"peak_per_minute"`
	PeakAt        time.Time `json:"peak_at"`
	RateLimited   int64     `json:"rate_limited"`  // 429 responses since start
	ServerErrors  int64     `json:"server_errors"` // 5xx responses since start
}

type trafficBucket struct {
	minute int64 // unix minute this bucket holds
	count  int64
}

// TrafficTracker counts requests per minute for the admin usage page.
type TrafficTracker struct {
	mu          sync.Mutex
	now         func() time.Time
	since       time.Time
	total       int64
	rateLimited int64
	serverErrs  int64
	peak        int64
	peakAt      time.Time
	buckets     [trafficWindow]trafficBucket
}

// NewTrafficTracker returns an empty tracker. now is the clock (nil = real time).
func NewTrafficTracker(now func() time.Time) *TrafficTracker {
	if now == nil {
		now = time.Now
	}
	return &TrafficTracker{now: now, since: now()}
}

// DefaultTraffic is the process-wide tracker the router installs.
var DefaultTraffic = NewTrafficTracker(nil)

// Record counts one finished request with its status code.
func (t *TrafficTracker) Record(status int) {
	t.mu.Lock()
	defer t.mu.Unlock()
	now := t.now()
	minute := now.Unix() / 60
	b := &t.buckets[minute%trafficWindow]
	if b.minute != minute {
		b.minute = minute
		b.count = 0
	}
	b.count++
	t.total++
	if b.count > t.peak {
		t.peak = b.count
		t.peakAt = now.Truncate(time.Minute)
	}
	switch {
	case status == http.StatusTooManyRequests:
		t.rateLimited++
	case status >= 500:
		t.serverErrs++
	}
}

// Snapshot returns the current counts. "Last minute" is the previous full
// minute, so the number does not drop to near zero at the start of each minute.
func (t *TrafficTracker) Snapshot() TrafficSnapshot {
	t.mu.Lock()
	defer t.mu.Unlock()
	current := t.now().Unix() / 60
	s := TrafficSnapshot{
		Since:         t.since,
		Total:         t.total,
		PeakPerMinute: t.peak,
		PeakAt:        t.peakAt,
		RateLimited:   t.rateLimited,
		ServerErrors:  t.serverErrs,
	}
	for _, b := range t.buckets {
		age := current - b.minute
		if age < 0 || age >= trafficWindow {
			continue
		}
		s.LastHour += b.count
		if age == 1 {
			s.LastMinute = b.count
		}
	}
	return s
}

// Traffic records every request in tracker after the handler chain finishes.
// Install it before the rate limiter so blocked (429) requests are counted.
func Traffic(tracker *TrafficTracker) gin.HandlerFunc {
	return func(c *gin.Context) {
		c.Next()
		tracker.Record(c.Writer.Status())
	}
}
