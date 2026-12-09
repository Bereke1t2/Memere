package postgres

import (
	"context"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/repository"
	"github.com/Bereke1t2/Memere/memere-backend/internal/repository/postgres/sqlcgen"
	"github.com/Bereke1t2/Memere/memere-backend/pkg/apperror"
)

var _ repository.ExamBankRepository = (*ExamRepo)(nil)

// FindQuestionsMatchingText runs the indexed normalized-text lookup. The SQL
// returns a 1-based input index; it is turned 0-based here.
func (r *ExamRepo) FindQuestionsMatchingText(ctx context.Context, courseID *uuid.UUID, texts []string) ([]repository.QuestionTextMatch, error) {
	if len(texts) == 0 {
		return nil, nil
	}
	rows, err := queriesFor(ctx, r.q).FindExamQuestionsMatchingText(ctx, sqlcgen.FindExamQuestionsMatchingTextParams{
		CourseID: toPgUUIDPtr(courseID),
		Texts:    texts,
	})
	if err != nil {
		return nil, apperror.Internal(err)
	}
	out := make([]repository.QuestionTextMatch, len(rows))
	for i, row := range rows {
		out[i] = repository.QuestionTextMatch{
			InputIndex: int(row.InputIndex) - 1,
			QuestionID: fromPgUUID(row.QuestionID),
			ExamID:     fromPgUUID(row.ExamID),
			ExamTitle:  row.ExamTitle,
		}
	}
	return out, nil
}

// ListAnswersByQuestions loads options for many questions in one query. It
// includes is_correct and is server-internal only.
func (r *ExamRepo) ListAnswersByQuestions(ctx context.Context, questionIDs []uuid.UUID) (map[uuid.UUID][]*entity.Answer, error) {
	out := make(map[uuid.UUID][]*entity.Answer, len(questionIDs))
	if len(questionIDs) == 0 {
		return out, nil
	}
	ids := make([]pgtype.UUID, len(questionIDs))
	for i, id := range questionIDs {
		ids[i] = toPgUUID(id)
	}
	rows, err := queriesFor(ctx, r.q).ListAnswersByQuestionIDs(ctx, ids)
	if err != nil {
		return nil, apperror.Internal(err)
	}
	for _, row := range rows {
		a := answerFromRow(row)
		out[a.QuestionID] = append(out[a.QuestionID], a)
	}
	return out, nil
}

func (r *ExamRepo) ListChapterExams(ctx context.Context, g repository.ChapterGroup) ([]*entity.Exam, error) {
	rows, err := queriesFor(ctx, r.q).ListChapterExams(ctx, sqlcgen.ListChapterExamsParams{
		CourseID: toPgUUIDPtr(g.CourseID),
		Subject:  g.Subject,
		Grade:    int32(g.Grade),
	})
	if err != nil {
		return nil, apperror.Internal(err)
	}
	out := make([]*entity.Exam, len(rows))
	for i, row := range rows {
		out[i] = examFromRow(row)
	}
	if err := fillExamYears(ctx, connFor(ctx, r.pool), out); err != nil {
		return nil, err
	}
	return out, nil
}

func (r *ExamRepo) ListChapterSourceQuestions(ctx context.Context, g repository.ChapterGroup) ([]repository.ChapterSourceQuestion, error) {
	rows, err := queriesFor(ctx, r.q).ListChapterSourceQuestions(ctx, sqlcgen.ListChapterSourceQuestionsParams{
		CourseID: toPgUUIDPtr(g.CourseID),
		Subject:  g.Subject,
		Grade:    int32(g.Grade),
	})
	if err != nil {
		return nil, apperror.Internal(err)
	}
	out := make([]repository.ChapterSourceQuestion, 0, len(rows))
	for _, row := range rows {
		if row.Chapter == nil {
			continue
		}
		out = append(out, repository.ChapterSourceQuestion{
			QuestionID: fromPgUUID(row.QuestionID),
			Text:       row.Text,
			Chapter:    *row.Chapter,
			Marks:      int(row.Marks),
		})
	}
	return out, nil
}

func (r *ExamRepo) ListPublishedSubjects(ctx context.Context, studentID *uuid.UUID, grade *int) ([]repository.ExamSubjectSummary, error) {
	params := sqlcgen.ListPublishedExamSubjectsParams{StudentID: toPgUUIDPtr(studentID)}
	if grade != nil {
		g := int32(*grade)
		params.Grade = &g
	}
	rows, err := queriesFor(ctx, r.q).ListPublishedExamSubjects(ctx, params)
	if err != nil {
		return nil, apperror.Internal(err)
	}
	out := make([]repository.ExamSubjectSummary, len(rows))
	for i, row := range rows {
		out[i] = repository.ExamSubjectSummary{
			Subject:        row.Subject,
			FullExams:      int(row.FullExams),
			ChapterExams:   int(row.ChapterExams),
			CompletedExams: int(row.CompletedExams),
		}
	}
	return out, nil
}
