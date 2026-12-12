package exam

import (
	"time"

	"github.com/google/uuid"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
)

// AnswerClientView is one option as shown to a student: no is_correct field
// exists on this type, so the answer key cannot be serialized to a client.
type AnswerClientView struct {
	ID         uuid.UUID
	Text       string
	OrderIndex int
}

// QuestionClientView is one exam question as shown to a student during an
// attempt: prompt, options, and the per-exam marks — no answer key, no
// explanation (revealed only in the post-submission result).
type QuestionClientView struct {
	QuestionID uuid.UUID
	Text       string
	Type       entity.QuestionType
	Marks      int
	Subject    *string
	Topic      *string
	Chapter    *string
	// SourceYear is the exam year a chapter exam's question came from.
	SourceYear *int
	ImageURL   *string
	Answers    []AnswerClientView
}

// ExamAttemptClientView is the live attempt handed to a student: the questions in
// the attempt's order plus the server-side timing facts and the exam's total
// marks. It never contains scores or answer keys.
type ExamAttemptClientView struct {
	AttemptID        uuid.UUID
	ExamID           uuid.UUID
	Status           entity.AttemptStatus
	StartedAt        time.Time
	ExpiresAt        *time.Time
	RemainingSeconds *int
	TotalMarks       int
	Questions        []QuestionClientView
	// Mode, IncludeOld and Timed are the options the attempt started with.
	Mode       entity.AttemptMode
	IncludeOld bool
	Timed      bool
	// Checked are the practice answers already checked, with their keys, so a
	// resumed practice attempt shows its feedback again.
	Checked []CheckResult
}

// FeedbackAnswerView is an answer option with its key and text revealed post-grading.
type FeedbackAnswerView struct {
	ID         uuid.UUID
	Text       string
	IsCorrect  bool
	OrderIndex int
}

// QuestionFeedback is the per-question outcome in a graded result. CorrectAnswerIDs,
// prompt text, options, and explanation are revealed post-submission per §4.2.5.
type QuestionFeedback struct {
	QuestionID       uuid.UUID
	QuestionText     string
	Type             entity.QuestionType
	Subject          *string
	Topic            *string
	Chapter          *string
	OldChapter       *string
	SourceYear       *int
	Correct          bool
	MarksAwarded     int
	MarksPossible    int
	SelectedAnswers  []uuid.UUID
	CorrectAnswerIDs []uuid.UUID
	Explanation      *string
	ImageURL         *string
	Answers          []FeedbackAnswerView
}

// SubjectScore is the per-subject (or per-topic) tally for §9.3 analytics.
type SubjectScore struct {
	Earned   int
	Possible int
}

// ExamResult is the post-submission result with feedback. Score/percentage are
// the server-computed authority; passed is decided against the exam's absolute
// pass_marks (not a percentage), per §4.2.6.
type ExamResult struct {
	AttemptID        uuid.UUID
	ExamID           uuid.UUID
	Status           entity.AttemptStatus
	Score            float64
	TotalMarks       int
	Percentage       float64
	PassMarks        int
	Passed           bool
	SubmittedAt      *time.Time
	Feedback         []QuestionFeedback
	SubjectBreakdown map[string]SubjectScore
	Mode             entity.AttemptMode
	IncludeOld       bool
	StartedAt        time.Time
	// Retry is true for a sitting over only the questions missed before.
	Retry bool
}
