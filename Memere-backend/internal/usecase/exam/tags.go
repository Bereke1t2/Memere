package exam

import (
	"context"
	"strings"

	"github.com/google/uuid"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
	"github.com/Bereke1t2/Memere/memere-backend/pkg/apperror"
)

// oldChapterWriter is the optional repository method that stores
// old-curriculum unit tags.
type oldChapterWriter interface {
	SetOldChapters(ctx context.Context, tags map[uuid.UUID]string) error
}

// TagUpdateReport says what an "update tags" import did.
type TagUpdateReport struct {
	// Tagged is how many questions in the file carry an old-curriculum unit.
	Tagged int
	// Matched is how many of those were found among existing exam questions
	// (same text and same options).
	Matched int
	// Updated is how many existing questions got the tag (one file question
	// can match the same question in several exams' banks).
	Updated int
	// Unmatched lists the 0-based file positions of tagged questions that
	// matched nothing.
	Unmatched []int
}

// UpdateImportTags reads an import document that was already imported and
// stores its old-curriculum unit tags on the matching existing questions,
// creating nothing. A question matches on the same normalized text and the
// same option set, like the duplicate check. The chapter exams of every exam
// touched are rebuilt, so old-curriculum chapters appear right away.
func (s *Service) UpdateImportTags(ctx context.Context, actor *Actor, in ImportExamInput) (*TagUpdateReport, error) {
	if s.bank == nil {
		return nil, apperror.Internal(nil)
	}
	writer, ok := s.exams.(oldChapterWriter)
	if !ok {
		return nil, apperror.Internal(nil)
	}
	if err := s.authorizeExamScope(ctx, actor, in.Exam.CourseID); err != nil {
		return nil, err
	}

	report := &TagUpdateReport{Unmatched: []int{}}
	var texts []string
	var index []int // position in the file of each looked-up text
	for i, q := range in.Questions {
		if q.OldChapter == nil || strings.TrimSpace(*q.OldChapter) == "" {
			continue
		}
		report.Tagged++
		texts = append(texts, q.Text)
		index = append(index, i)
	}
	if len(texts) == 0 {
		return report, nil
	}

	matches, err := s.bank.FindQuestionsMatchingText(ctx, in.Exam.CourseID, texts)
	if err != nil {
		return nil, err
	}
	ids := make([]uuid.UUID, 0, len(matches))
	for _, m := range matches {
		ids = append(ids, m.QuestionID)
	}
	answers, err := s.bank.ListAnswersByQuestions(ctx, ids)
	if err != nil {
		return nil, err
	}

	tags := map[uuid.UUID]string{}
	examIDs := map[uuid.UUID]bool{}
	matched := map[int]bool{}
	for _, m := range matches {
		if m.InputIndex < 0 || m.InputIndex >= len(index) {
			continue
		}
		q := in.Questions[index[m.InputIndex]]
		if optionSetKey(inlineOptionTexts(q.Answers)) != optionSetKey(entityOptionTexts(answers[m.QuestionID])) {
			continue
		}
		matched[m.InputIndex] = true
		tags[m.QuestionID] = truncateRunes(strings.TrimSpace(*q.OldChapter), 150)
		examIDs[m.ExamID] = true
	}
	report.Matched = len(matched)
	report.Updated = len(tags)
	for i := range index {
		if !matched[i] {
			report.Unmatched = append(report.Unmatched, index[i])
		}
	}
	if len(tags) == 0 {
		return report, nil
	}

	err = s.tx.WithinTx(ctx, func(ctx context.Context) error {
		if err := writer.SetOldChapters(ctx, tags); err != nil {
			return err
		}
		exams := make([]*entity.Exam, 0, len(examIDs))
		for id := range examIDs {
			e, err := s.exams.FindByID(ctx, id)
			if err != nil {
				return err
			}
			exams = append(exams, e)
		}
		return s.resyncChapters(ctx, exams...)
	})
	if err != nil {
		return nil, err
	}
	return report, nil
}
