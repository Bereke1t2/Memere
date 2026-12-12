package entity

import (
	"time"

	"github.com/google/uuid"
)

// ExamAttempt records one student sitting of an exam (spec §9.2). StartedAt is
// the server-side timer source of truth; the sweeper auto-submits at expiry.
// AnswersSnapshot is the student's answers at submission, never the answer key.
type ExamAttempt struct {
	ID              uuid.UUID
	ExamID          uuid.UUID
	StudentID       uuid.UUID
	StartedAt       time.Time
	SubmittedAt     *time.Time
	Score           *float64
	Percentage      *float64
	AnswersSnapshot map[string]any
	Status          AttemptStatus
	// DurationMinutes is the timer the student picked for this sitting; nil
	// means the exam's own duration.
	DurationMinutes *int
	// Mode is how the attempt runs: graded at the end, or checked as you go.
	Mode AttemptMode
	// ExcludeOld is true when old-curriculum-only questions are left out.
	// The zero value is the full question set.
	ExcludeOld bool
	// Untimed is true for a practice sitting with no timer shown.
	Untimed bool
	// OnlyQuestions limits the sitting to these questions, such as a retry of
	// the ones the student got wrong. Empty means every question.
	OnlyQuestions []uuid.UUID
	// Checked holds the practice answers already checked, by question id.
	// They are locked: later saves cannot change them.
	Checked   map[string]any
	CreatedAt time.Time
	UpdatedAt time.Time
}

// AttemptMode is how an exam attempt runs.
type AttemptMode string

const (
	// ModeExam grades the attempt at the end and counts toward points and
	// rankings.
	ModeExam AttemptMode = "exam"
	// ModePractice checks each answer as the student goes. It never counts
	// toward points, the leaderboard or the percentile.
	ModePractice AttemptMode = "practice"
)

// IsPractice reports whether the attempt is a practice sitting.
func (a *ExamAttempt) IsPractice() bool { return a.Mode == ModePractice }

// Trimmed reports whether the sitting leaves out some of the exam's questions.
func (a *ExamAttempt) Trimmed() bool { return a.ExcludeOld || len(a.OnlyQuestions) > 0 }

// Counts reports whether the attempt counts toward points and rankings: only
// exam-mode attempts over the full question set do.
func (a *ExamAttempt) Counts() bool { return !a.IsPractice() && !a.Trimmed() }
