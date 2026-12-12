package entity

import (
	"time"

	"github.com/google/uuid"
)

// Question belongs to a Quiz (spec §4.2.5). Explanation is revealed only after
// grading. OrderIndex fixes the canonical (un-randomized) display order. Subject
// and Topic are optional analytics tags (spec §9.3: subject breakdown and
// weak-areas-by-topic); both nil when untagged. Chapter is an optional
// free-text tag ("Unit 3") that groups exam questions into auto-built chapter
// exams; nil when untagged. ImageURL is an optional figure the question text
// refers to; nil when the question has none. OldChapter is the old-curriculum
// unit ("Grade 12 Unit 1") of a question only in the old curriculum; it
// groups those into old-curriculum chapter exams.
type Question struct {
	ID          uuid.UUID
	QuizID      uuid.UUID
	Text        string
	Type        QuestionType
	Points      int
	Explanation *string
	OrderIndex  int
	Subject     *string
	Topic       *string
	Chapter     *string
	OldChapter  *string
	ImageURL    *string
	CreatedAt   time.Time
	UpdatedAt   time.Time
}

// OldChapterPrefix starts the chapter name of an old-curriculum chapter exam,
// like "Old curriculum · Grade 12 Unit 1", so the app can tell them apart.
const OldChapterPrefix = "Old curriculum · "
