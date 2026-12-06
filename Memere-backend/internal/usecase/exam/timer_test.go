package exam

import (
	"context"
	"testing"
	"time"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
)

func TestStartExamWithTimer_UsesPickedTimer(t *testing.T) {
	h := newHarness(t)
	exam := h.seedPublishedExam(t) // 60 minutes
	stu := student()
	five := 5
	v, err := h.svc.StartExamWithTimer(context.Background(), stu, exam.ID, &five)
	if err != nil {
		t.Fatalf("start: %v", err)
	}
	if v.RemainingSeconds == nil || *v.RemainingSeconds != 5*60 {
		t.Fatalf("remaining = %v, want 300", v.RemainingSeconds)
	}

	h.advance(6 * time.Minute) // past the picked timer, inside the exam's own
	res, err := h.svc.SubmitExam(context.Background(), stu, v.AttemptID, map[string]any{})
	if err != nil {
		t.Fatalf("submit: %v", err)
	}
	if res.Status != entity.AttemptGraded {
		t.Fatalf("status = %v, want graded", res.Status)
	}
	if !h.svc.expired(exam, &entity.ExamAttempt{StartedAt: h.clock.Add(-6 * time.Minute), DurationMinutes: &five}) {
		t.Error("a 5 minute sitting should be expired after 6 minutes")
	}
}

func TestStartExamWithTimer_LongerThanExam(t *testing.T) {
	h := newHarness(t)
	exam := h.seedPublishedExam(t) // 60 minutes
	stu := student()
	ninety := 90
	v, err := h.svc.StartExamWithTimer(context.Background(), stu, exam.ID, &ninety)
	if err != nil {
		t.Fatalf("start: %v", err)
	}
	h.advance(75 * time.Minute)
	if err := h.svc.SaveExamProgress(context.Background(), stu, v.AttemptID, map[string]any{}); err != nil {
		t.Fatalf("save inside the picked timer should work: %v", err)
	}
}

func TestStartExamWithTimer_RejectsOutOfRange(t *testing.T) {
	h := newHarness(t)
	exam := h.seedPublishedExam(t)
	for _, m := range []int{0, -3, MaxCustomTimerMinutes + 1} {
		m := m
		if _, err := h.svc.StartExamWithTimer(context.Background(), student(), exam.ID, &m); err == nil {
			t.Errorf("timer %d: want an error", m)
		}
	}
}

func TestChapterDuration_BySubjectAndCount(t *testing.T) {
	cases := []struct {
		subject   string
		questions int
		want      int
	}{
		{"Mathematics", 4, 10},
		{"Mathematics", 1, 3},
		{"Physics", 3, 6},
		{"English", 7, 7},
		{"Biology", 5, 8},
		{"Biology", 0, 1},
	}
	for _, c := range cases {
		if got := chapterDuration(c.subject, c.questions); got != c.want {
			t.Errorf("chapterDuration(%q, %d) = %d, want %d", c.subject, c.questions, got, c.want)
		}
	}
}
