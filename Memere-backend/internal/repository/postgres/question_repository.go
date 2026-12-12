package postgres

import (
	"context"
	"errors"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/repository"
	"github.com/Bereke1t2/Memere/memere-backend/internal/repository/postgres/sqlcgen"
	"github.com/Bereke1t2/Memere/memere-backend/pkg/apperror"
)

// QuestionRepo is the sqlc-backed implementation of repository.QuestionRepository.
type QuestionRepo struct {
	q    *sqlcgen.Queries
	pool *pgxpool.Pool
}

var _ repository.QuestionRepository = (*QuestionRepo)(nil)

// NewQuestionRepo builds a QuestionRepo over a pgx pool.
func NewQuestionRepo(pool *pgxpool.Pool) *QuestionRepo {
	return &QuestionRepo{q: sqlcgen.New(pool), pool: pool}
}

// Create inserts the question and its answer options through the same queries
// handle, so when run inside a WithinTx the question and its answer key commit
// atomically (the answer key is never left half-written).
func (r *QuestionRepo) Create(ctx context.Context, q *entity.Question, answers []*entity.Answer) error {
	queries := queriesFor(ctx, r.q)

	row, err := queries.CreateQuestion(ctx, sqlcgen.CreateQuestionParams{
		QuizID:      toPgUUIDNullable(q.QuizID),
		Text:        q.Text,
		Type:        string(q.Type),
		Points:      int32(q.Points),
		Explanation: q.Explanation,
		OrderIndex:  int32(q.OrderIndex),
		Subject:     q.Subject,
		Topic:       q.Topic,
		Chapter:     q.Chapter,
	})
	if err != nil {
		return apperror.Internal(err)
	}
	imageURL, oldChapter := q.ImageURL, q.OldChapter
	*q = *questionFromRow(row)
	if err := setQuestionImage(ctx, connFor(ctx, r.pool), q, imageURL); err != nil {
		return err
	}
	if err := setQuestionOldChapter(ctx, connFor(ctx, r.pool), q, oldChapter); err != nil {
		return err
	}

	for _, a := range answers {
		a.QuestionID = q.ID
		ar, err := queries.CreateAnswer(ctx, sqlcgen.CreateAnswerParams{
			QuestionID: toPgUUID(a.QuestionID),
			Text:       a.Text,
			IsCorrect:  a.IsCorrect,
			OrderIndex: int32(a.OrderIndex),
		})
		if err != nil {
			return apperror.Internal(err)
		}
		*a = *answerFromRow(ar)
	}
	return nil
}

func (r *QuestionRepo) FindByID(ctx context.Context, id uuid.UUID) (*entity.Question, error) {
	row, err := queriesFor(ctx, r.q).GetQuestionByID(ctx, toPgUUID(id))
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, apperror.NotFound("question not found", err)
		}
		return nil, apperror.Internal(err)
	}
	return questionFromRow(row), nil
}

func (r *QuestionRepo) ListByQuiz(ctx context.Context, quizID uuid.UUID) ([]*entity.Question, error) {
	rows, err := queriesFor(ctx, r.q).ListQuestionsByQuiz(ctx, toPgUUID(quizID))
	if err != nil {
		return nil, apperror.Internal(err)
	}
	questions := make([]*entity.Question, len(rows))
	for i, row := range rows {
		questions[i] = questionFromRow(row)
	}
	return questions, nil
}

// ListAnswers returns a question's options WITH the answer key — server-internal
// (grading / teacher) use only.
func (r *QuestionRepo) ListAnswers(ctx context.Context, questionID uuid.UUID) ([]*entity.Answer, error) {
	rows, err := queriesFor(ctx, r.q).ListAnswersByQuestion(ctx, toPgUUID(questionID))
	if err != nil {
		return nil, apperror.Internal(err)
	}
	answers := make([]*entity.Answer, len(rows))
	for i, row := range rows {
		answers[i] = answerFromRow(row)
	}
	return answers, nil
}

func (r *QuestionRepo) Update(ctx context.Context, q *entity.Question) error {
	row, err := queriesFor(ctx, r.q).UpdateQuestion(ctx, sqlcgen.UpdateQuestionParams{
		ID:          toPgUUID(q.ID),
		Text:        q.Text,
		Type:        string(q.Type),
		Points:      int32(q.Points),
		Explanation: q.Explanation,
		OrderIndex:  int32(q.OrderIndex),
		Subject:     q.Subject,
		Topic:       q.Topic,
		Chapter:     q.Chapter,
	})
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return apperror.NotFound("question not found", err)
		}
		return apperror.Internal(err)
	}
	*q = *questionFromRow(row)
	return nil
}

// UpdateWithAnswers rewrites the question row and replaces its answer set,
// through the same queries handle so a WithinTx caller commits both atomically.
// The old options are deleted and the new ones re-inserted rather than diffed:
// an author freely reorders, retypes and adds/removes options, so the set has no
// stable identity to diff against, and a wholesale replace cannot leave a stale
// option carrying is_correct behind.
func (r *QuestionRepo) UpdateWithAnswers(ctx context.Context, q *entity.Question, answers []*entity.Answer) error {
	queries := queriesFor(ctx, r.q)

	row, err := queries.UpdateQuestion(ctx, sqlcgen.UpdateQuestionParams{
		ID:          toPgUUID(q.ID),
		Text:        q.Text,
		Type:        string(q.Type),
		Points:      int32(q.Points),
		Explanation: q.Explanation,
		OrderIndex:  int32(q.OrderIndex),
		Subject:     q.Subject,
		Topic:       q.Topic,
		Chapter:     q.Chapter,
	})
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return apperror.NotFound("question not found", err)
		}
		return apperror.Internal(err)
	}
	*q = *questionFromRow(row)

	if err := queries.DeleteAnswersByQuestion(ctx, toPgUUID(q.ID)); err != nil {
		return apperror.Internal(err)
	}
	for _, a := range answers {
		a.QuestionID = q.ID
		ar, err := queries.CreateAnswer(ctx, sqlcgen.CreateAnswerParams{
			QuestionID: toPgUUID(a.QuestionID),
			Text:       a.Text,
			IsCorrect:  a.IsCorrect,
			OrderIndex: int32(a.OrderIndex),
		})
		if err != nil {
			return apperror.Internal(err)
		}
		*a = *answerFromRow(ar)
	}
	return nil
}

// Delete removes the question; its answers cascade via the FK. Questions are not
// user-facing content with a tombstone — they are removed with their quiz tree.
func (r *QuestionRepo) Delete(ctx context.Context, id uuid.UUID) error {
	if err := queriesFor(ctx, r.q).DeleteQuestion(ctx, toPgUUID(id)); err != nil {
		return apperror.Internal(err)
	}
	return nil
}

// setQuestionImage stores the question's figure URL. image_url is written by a
// hand-written statement rather than the generated CreateQuestion so the
// committed sqlc output does not need regenerating for one optional column.
func setQuestionImage(ctx context.Context, db dbTX, q *entity.Question, imageURL *string) error {
	if imageURL == nil || *imageURL == "" {
		return nil
	}
	if _, err := db.Exec(ctx, `UPDATE courses.questions SET image_url = $2 WHERE id = $1`, toPgUUID(q.ID), *imageURL); err != nil {
		return apperror.Internal(err)
	}
	q.ImageURL = imageURL
	return nil
}

// questionImages returns the figure URL of every given question that has one.
func questionImages(ctx context.Context, db dbTX, ids []uuid.UUID) (map[uuid.UUID]string, error) {
	out := map[uuid.UUID]string{}
	if len(ids) == 0 {
		return out, nil
	}
	pgIDs := make([]pgtype.UUID, len(ids))
	for i, id := range ids {
		pgIDs[i] = toPgUUID(id)
	}
	rows, err := db.Query(ctx,
		`SELECT id, image_url FROM courses.questions WHERE id = ANY($1) AND image_url IS NOT NULL AND image_url <> ''`, pgIDs)
	if err != nil {
		return nil, apperror.Internal(err)
	}
	defer rows.Close()
	for rows.Next() {
		var id pgtype.UUID
		var url string
		if err := rows.Scan(&id, &url); err != nil {
			return nil, apperror.Internal(err)
		}
		out[fromPgUUID(id)] = url
	}
	if err := rows.Err(); err != nil {
		return nil, apperror.Internal(err)
	}
	return out, nil
}

// setQuestionOldChapter stores the old-curriculum unit, by hand like image_url.
func setQuestionOldChapter(ctx context.Context, db dbTX, q *entity.Question, oldChapter *string) error {
	if oldChapter == nil || strings.TrimSpace(*oldChapter) == "" {
		return nil
	}
	v := strings.TrimSpace(*oldChapter)
	if _, err := db.Exec(ctx, `UPDATE courses.questions SET old_chapter = $2 WHERE id = $1`, toPgUUID(q.ID), v); err != nil {
		return apperror.Internal(err)
	}
	q.OldChapter = &v
	return nil
}

// questionOldChapters returns the old-curriculum unit of every given question
// that has one.
func questionOldChapters(ctx context.Context, db dbTX, ids []uuid.UUID) (map[uuid.UUID]string, error) {
	out := map[uuid.UUID]string{}
	if len(ids) == 0 {
		return out, nil
	}
	pgIDs := make([]pgtype.UUID, len(ids))
	for i, id := range ids {
		pgIDs[i] = toPgUUID(id)
	}
	rows, err := db.Query(ctx,
		`SELECT id, old_chapter FROM courses.questions
		  WHERE id = ANY($1) AND old_chapter IS NOT NULL AND btrim(old_chapter) <> ''`, pgIDs)
	if err != nil {
		return nil, apperror.Internal(err)
	}
	defer rows.Close()
	for rows.Next() {
		var id pgtype.UUID
		var v string
		if err := rows.Scan(&id, &v); err != nil {
			return nil, apperror.Internal(err)
		}
		out[fromPgUUID(id)] = v
	}
	if err := rows.Err(); err != nil {
		return nil, apperror.Internal(err)
	}
	return out, nil
}
