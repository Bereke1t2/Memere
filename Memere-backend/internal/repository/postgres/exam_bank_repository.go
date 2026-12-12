package postgres

import (
	"context"
	"strings"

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
	old, err := r.oldChapterSourceQuestions(ctx, g)
	if err != nil {
		return nil, err
	}
	return append(out, old...), nil
}

// oldChapterSourceQuestions returns the old-curriculum-only questions (no
// chapter, an old_chapter) of the group's published year exams, named for
// their old-curriculum chapter exam ("Old curriculum · Grade 12 Unit 1").
// Hand-written because the committed sqlc output predates old_chapter.
func (r *ExamRepo) oldChapterSourceQuestions(ctx context.Context, g repository.ChapterGroup) ([]repository.ChapterSourceQuestion, error) {
	rows, err := connFor(ctx, r.pool).Query(ctx, `
SELECT q.id, q.text, q.old_chapter, eq.marks
FROM courses.exams e
JOIN courses.exam_questions eq ON eq.exam_id = e.id
JOIN courses.questions q ON q.id = eq.question_id
WHERE e.deleted_at IS NULL
  AND e.chapter IS NULL
  AND e.is_published
  AND e.course_id IS NOT DISTINCT FROM $1::uuid
  AND lower(e.subject) = lower($2::text)
  AND e.grade = $3::int
  AND (q.chapter IS NULL OR btrim(q.chapter) = '')
  AND q.old_chapter IS NOT NULL
  AND btrim(q.old_chapter) <> ''
ORDER BY e.created_at ASC, e.id ASC, eq.order_index ASC, eq.id ASC`,
		toPgUUIDPtr(g.CourseID), g.Subject, int32(g.Grade))
	if err != nil {
		return nil, apperror.Internal(err)
	}
	defer rows.Close()
	var out []repository.ChapterSourceQuestion
	for rows.Next() {
		var id pgtype.UUID
		var text, old string
		var marks int32
		if err := rows.Scan(&id, &text, &old, &marks); err != nil {
			return nil, apperror.Internal(err)
		}
		out = append(out, repository.ChapterSourceQuestion{
			QuestionID: fromPgUUID(id),
			Text:       text,
			Chapter:    entity.OldChapterPrefix + strings.TrimSpace(old),
			Marks:      int(marks),
		})
	}
	if err := rows.Err(); err != nil {
		return nil, apperror.Internal(err)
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
