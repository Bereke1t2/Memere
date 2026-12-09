package middleware

import (
	"testing"
	"time"
)

func TestTrafficTrackerCountsPerMinute(t *testing.T) {
	now := time.Date(2026, 12, 9, 10, 0, 5, 0, time.UTC)
	tr := NewTrafficTracker(func() time.Time { return now })

	for i := 0; i < 3; i++ {
		tr.Record(200)
	}
	tr.Record(429)
	tr.Record(503)

	now = now.Add(time.Minute) // 10:01
	tr.Record(200)

	s := tr.Snapshot()
	if s.Total != 6 {
		t.Fatalf("total = %d, want 6", s.Total)
	}
	if s.LastMinute != 5 {
		t.Fatalf("last minute = %d, want 5 (the full 10:00 minute)", s.LastMinute)
	}
	if s.LastHour != 6 {
		t.Fatalf("last hour = %d, want 6", s.LastHour)
	}
	if s.PeakPerMinute != 5 {
		t.Fatalf("peak = %d, want 5", s.PeakPerMinute)
	}
	if s.RateLimited != 1 || s.ServerErrors != 1 {
		t.Fatalf("429s = %d, 5xx = %d, want 1 and 1", s.RateLimited, s.ServerErrors)
	}

	// An hour later the old buckets fall out of the window but totals stay.
	now = now.Add(2 * time.Hour)
	s = tr.Snapshot()
	if s.LastHour != 0 || s.LastMinute != 0 {
		t.Fatalf("stale buckets counted: hour=%d minute=%d", s.LastHour, s.LastMinute)
	}
	if s.Total != 6 {
		t.Fatalf("total after an hour = %d, want 6", s.Total)
	}
}
