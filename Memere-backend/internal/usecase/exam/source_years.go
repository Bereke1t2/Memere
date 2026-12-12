package exam

import (
	"context"

	"github.com/google/uuid"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
)

// sourceYearReader is the optional repository method that finds the exam year
// a question came from. Chapter exams reuse the questions of the subject's
// year exams, so the year of the year exam that holds a question is where it
// came from.
type sourceYearReader interface {
	// SourceYears maps each question to the earliest exam year among the
	// published, non-chapter exams that hold it. Questions with no such exam
	// are left out.
	SourceYears(ctx context.Context, questionIDs []uuid.UUID) (map[uuid.UUID]int, error)
}

// sourceYears returns the source year of each question of a chapter exam. A
// year exam already says its year, so it gets nothing.
func (s *Service) sourceYears(ctx context.Context, exam *entity.Exam, ids []uuid.UUID) (map[uuid.UUID]int, error) {
	r, ok := s.exams.(sourceYearReader)
	if !ok || !isChapterExam(exam) || len(ids) == 0 {
		return nil, nil
	}
	return r.SourceYears(ctx, ids)
}

func (s *Service) fillViewYears(ctx context.Context, exam *entity.Exam, v *ExamAttemptClientView) error {
	ids := make([]uuid.UUID, len(v.Questions))
	for i, q := range v.Questions {
		ids[i] = q.QuestionID
	}
	years, err := s.sourceYears(ctx, exam, ids)
	if err != nil {
		return err
	}
	for i := range v.Questions {
		if y, ok := years[v.Questions[i].QuestionID]; ok {
			v.Questions[i].SourceYear = &y
		}
	}
	return nil
}

func (s *Service) fillResultYears(ctx context.Context, exam *entity.Exam, r *ExamResult) error {
	ids := make([]uuid.UUID, len(r.Feedback))
	for i, f := range r.Feedback {
		ids[i] = f.QuestionID
	}
	years, err := s.sourceYears(ctx, exam, ids)
	if err != nil {
		return err
	}
	for i := range r.Feedback {
		if y, ok := years[r.Feedback[i].QuestionID]; ok {
			r.Feedback[i].SourceYear = &y
		}
	}
	return nil
}
