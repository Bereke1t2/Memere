package entity

import (
	"time"

	"github.com/google/uuid"
)

// Exam is a timed mock exam (spec §4.2.6 / §9.2). DurationMinutes drives the
// server-enforced timer; the client timer is display-only (Non-Negotiable #2).
type Exam struct {
	ID              uuid.UUID
	CourseID        *uuid.UUID
	Title           string
	Subject         string
	Grade           int
	DurationMinutes int
	TotalMarks      int
	PassMarks       int
	Instructions    *string
	IsPublished     bool
	// Chapter is non-nil only on a chapter exam: one the platform builds and
	// keeps in sync from the chapter-tagged questions of its group's published
	// exams. Its question set is never edited by hand.
	Chapter *string
	// Year is the exam's year in the Ethiopian calendar (2018 for "2018 E.C."),
	// used to list past entrance exams by year. Nil when not known.
	Year *int
	// QuestionCount is how many questions the exam holds. Filled on reads.
	QuestionCount int
	// OldQuestionCount is how many of them are only in the old curriculum
	// (no unit tag). Filled on reads.
	OldQuestionCount int
	CreatedAt        time.Time
	UpdatedAt        time.Time
	DeletedAt        *time.Time
}
