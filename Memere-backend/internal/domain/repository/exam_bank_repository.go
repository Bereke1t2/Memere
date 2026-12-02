package repository

import (
	"context"

	"github.com/google/uuid"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
)

// ChapterGroup is the scope chapter exams are built in: one course (nil for the
// standalone pool), one subject (matched case-insensitively) and one grade.
// Course exams only feed chapter exams of the same course, so a paid course's
// questions never leak into a free standalone exam.
type ChapterGroup struct {
	CourseID *uuid.UUID
	Subject  string
	Grade    int
}

// ChapterSourceQuestion is one chapter-tagged question of a published,
// hand-authored exam, with the marks its source exam gives it.
type ChapterSourceQuestion struct {
	QuestionID uuid.UUID
	Text       string
	Chapter    string
	Marks      int
}

// QuestionTextMatch is one existing exam question whose normalized text equals
// the text at InputIndex (0-based) of a duplicate lookup.
type QuestionTextMatch struct {
	InputIndex int
	QuestionID uuid.UUID
	ExamID     uuid.UUID
	ExamTitle  string
}

// ExamSubjectSummary is one subject on the student exam hub: how many full
// exams and chapter exams are open, and how many the student has completed.
type ExamSubjectSummary struct {
	Subject        string
	FullExams      int
	ChapterExams   int
	CompletedExams int
}

// ExamBankRepository holds the cross-exam reads used by duplicate-import
// detection and chapter-exam building. Results carry is_correct (through
// ListAnswersByQuestions) and are server-internal only.
type ExamBankRepository interface {
	// FindQuestionsMatchingText returns questions in live, hand-authored exams of
	// the given course (nil = standalone pool) whose text matches one of texts
	// after trimming, collapsing whitespace and lower-casing.
	FindQuestionsMatchingText(ctx context.Context, courseID *uuid.UUID, texts []string) ([]QuestionTextMatch, error)
	// ListAnswersByQuestions loads the options of many questions at once, keyed
	// by question id.
	ListAnswersByQuestions(ctx context.Context, questionIDs []uuid.UUID) (map[uuid.UUID][]*entity.Answer, error)
	// ListChapterExams returns the live chapter exams of a group.
	ListChapterExams(ctx context.Context, g ChapterGroup) ([]*entity.Exam, error)
	// ListChapterSourceQuestions returns every chapter-tagged question of the
	// group's published, hand-authored exams, in source order.
	ListChapterSourceQuestions(ctx context.Context, g ChapterGroup) ([]ChapterSourceQuestion, error)
	// ListPublishedSubjects summarizes the published exams per subject, with
	// completion counts for studentID (nil for a guest). grade nil = all grades.
	ListPublishedSubjects(ctx context.Context, studentID *uuid.UUID, grade *int) ([]ExamSubjectSummary, error)
}
