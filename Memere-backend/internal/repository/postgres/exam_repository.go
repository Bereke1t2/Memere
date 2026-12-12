package postgres

import (
	"context"
	"errors"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/repository"
	"github.com/Bereke1t2/Memere/memere-backend/internal/repository/postgres/sqlcgen"
	"github.com/Bereke1t2/Memere/memere-backend/pkg/apperror"
	"github.com/Bereke1t2/Memere/memere-backend/pkg/pagination"
)

// ExamRepo is the sqlc-backed implementation of repository.ExamRepository.
type ExamRepo struct {
	q    *sqlcgen.Queries
	pool *pgxpool.Pool
}

var _ repository.ExamRepository = (*ExamRepo)(nil)

// NewExamRepo builds an ExamRepo over a pgx pool.
func NewExamRepo(pool *pgxpool.Pool) *ExamRepo {
	return &ExamRepo{q: sqlcgen.New(pool), pool: pool}
}

func (r *ExamRepo) Create(ctx context.Context, e *entity.Exam) error {
	row, err := queriesFor(ctx, r.q).CreateExam(ctx, sqlcgen.CreateExamParams{
		CourseID:        toPgUUIDPtr(e.CourseID),
		Title:           e.Title,
		Subject:         e.Subject,
		Grade:           int32(e.Grade),
		DurationMinutes: int32(e.DurationMinutes),
		TotalMarks:      int32(e.TotalMarks),
		PassMarks:       int32(e.PassMarks),
		Instructions:    e.Instructions,
		IsPublished:     e.IsPublished,
		Chapter:         e.Chapter,
	})
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == uniqueViolation {
			return apperror.Conflict("a chapter exam for this chapter already exists", err)
		}
		return apperror.Internal(err)
	}
	year := e.Year
	*e = *examFromRow(row)
	if err := setExamYear(ctx, connFor(ctx, r.pool), e.ID, year); err != nil {
		return err
	}
	e.Year = year
	return nil
}

func (r *ExamRepo) FindByID(ctx context.Context, id uuid.UUID) (*entity.Exam, error) {
	row, err := queriesFor(ctx, r.q).GetExamByID(ctx, toPgUUID(id))
	if err != nil {
		return nil, mapExamErr(err)
	}
	exam := examFromRow(row)
	if err := fillExamYears(ctx, connFor(ctx, r.pool), []*entity.Exam{exam}); err != nil {
		return nil, err
	}
	return exam, nil
}

func (r *ExamRepo) List(ctx context.Context, filter repository.ExamFilter, cursor *pagination.Cursor, limit int) ([]*entity.Exam, *pagination.Cursor, error) {
	limit = pagination.NormalizeLimit(limit)

	params := sqlcgen.ListExamsParams{
		Subject:     filter.Subject,
		IsPublished: filter.IsPublished,
		IsChapter:   filter.IsChapter,
		RowLimit:    int32(limit + 1),
	}
	if filter.Grade != nil {
		g := int32(*filter.Grade)
		params.Grade = &g
	}
	if cursor != nil {
		params.AfterCreatedAt = pgTimestamptzValue(cursor.CreatedAt)
		params.AfterID = toPgUUID(cursor.ID)
	}

	rows, err := queriesFor(ctx, r.q).ListExams(ctx, params)
	if err != nil {
		return nil, nil, apperror.Internal(err)
	}

	var next *pagination.Cursor
	if len(rows) > limit {
		last := rows[limit-1]
		next = &pagination.Cursor{
			CreatedAt: fromPgTimestamptzValue(last.CreatedAt),
			ID:        fromPgUUID(last.ID),
		}
		rows = rows[:limit]
	}

	exams := make([]*entity.Exam, len(rows))
	for i, row := range rows {
		exams[i] = examFromRow(row)
	}
	if err := fillExamYears(ctx, connFor(ctx, r.pool), exams); err != nil {
		return nil, nil, err
	}
	return exams, next, nil
}

func (r *ExamRepo) ListByCourse(ctx context.Context, courseID uuid.UUID) ([]*entity.Exam, error) {
	const q = `SELECT id, course_id, title, subject, grade, duration_minutes, total_marks,
		pass_marks, instructions, is_published, created_at, updated_at, deleted_at, chapter
		FROM courses.exams
		WHERE course_id = $1 AND deleted_at IS NULL
		ORDER BY created_at DESC, id DESC`

	conn := r.pool
	rows, err := conn.Query(ctx, q, toPgUUID(courseID))
	if err != nil {
		return nil, apperror.Internal(err)
	}
	defer rows.Close()

	var exams []*entity.Exam
	for rows.Next() {
		var row sqlcgen.CoursesExam
		if err := rows.Scan(
			&row.ID, &row.CourseID, &row.Title, &row.Subject, &row.Grade,
			&row.DurationMinutes, &row.TotalMarks, &row.PassMarks, &row.Instructions,
			&row.IsPublished, &row.CreatedAt, &row.UpdatedAt, &row.DeletedAt, &row.Chapter,
		); err != nil {
			return nil, apperror.Internal(err)
		}
		exams = append(exams, examFromRow(row))
	}
	if err := rows.Err(); err != nil {
		return nil, apperror.Internal(err)
	}
	rows.Close()
	if err := fillExamYears(ctx, connFor(ctx, r.pool), exams); err != nil {
		return nil, err
	}
	return exams, nil
}

func (r *ExamRepo) Update(ctx context.Context, e *entity.Exam) error {
	row, err := queriesFor(ctx, r.q).UpdateExam(ctx, sqlcgen.UpdateExamParams{
		ID:              toPgUUID(e.ID),
		Title:           e.Title,
		Subject:         e.Subject,
		Grade:           int32(e.Grade),
		DurationMinutes: int32(e.DurationMinutes),
		TotalMarks:      int32(e.TotalMarks),
		PassMarks:       int32(e.PassMarks),
		Instructions:    e.Instructions,
		IsPublished:     e.IsPublished,
	})
	if err != nil {
		return mapExamErr(err)
	}
	year := e.Year
	*e = *examFromRow(row)
	if err := setExamYear(ctx, connFor(ctx, r.pool), e.ID, year); err != nil {
		return err
	}
	e.Year = year
	return nil
}

// Delete soft-deletes the exam (Non-Negotiable #5).
func (r *ExamRepo) Delete(ctx context.Context, id uuid.UUID) error {
	if err := queriesFor(ctx, r.q).SoftDeleteExam(ctx, toPgUUID(id)); err != nil {
		return apperror.Internal(err)
	}
	return nil
}

func (r *ExamRepo) AddQuestion(ctx context.Context, eq *entity.ExamQuestion) error {
	row, err := queriesFor(ctx, r.q).AddExamQuestion(ctx, sqlcgen.AddExamQuestionParams{
		ExamID:     toPgUUID(eq.ExamID),
		QuestionID: toPgUUID(eq.QuestionID),
		OrderIndex: int32(eq.OrderIndex),
		Marks:      int32(eq.Marks),
	})
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == uniqueViolation {
			return apperror.Conflict("QUESTION_ALREADY_IN_EXAM", err)
		}
		return apperror.Internal(err)
	}
	*eq = *examQuestionFromRow(row)
	return nil
}

func (r *ExamRepo) ListQuestions(ctx context.Context, examID uuid.UUID) ([]*entity.ExamQuestion, error) {
	rows, err := queriesFor(ctx, r.q).ListExamQuestions(ctx, toPgUUID(examID))
	if err != nil {
		return nil, apperror.Internal(err)
	}
	out := make([]*entity.ExamQuestion, len(rows))
	for i, row := range rows {
		out[i] = examQuestionFromRow(row)
	}
	return out, nil
}

// UpdateQuestionLink re-points an existing link's per-exam order and marks.
func (r *ExamRepo) UpdateQuestionLink(ctx context.Context, eq *entity.ExamQuestion) error {
	row, err := queriesFor(ctx, r.q).UpdateExamQuestion(ctx, sqlcgen.UpdateExamQuestionParams{
		ExamID:     toPgUUID(eq.ExamID),
		QuestionID: toPgUUID(eq.QuestionID),
		OrderIndex: int32(eq.OrderIndex),
		Marks:      int32(eq.Marks),
	})
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return apperror.NotFound("question is not part of this exam", err)
		}
		return apperror.Internal(err)
	}
	*eq = *examQuestionFromRow(row)
	return nil
}

// RemoveQuestion detaches a question from an exam, deleting the join row only.
// The question itself stays in the bank so other exams reusing it are unaffected.
func (r *ExamRepo) RemoveQuestion(ctx context.Context, examID, questionID uuid.UUID) error {
	err := queriesFor(ctx, r.q).RemoveExamQuestion(ctx, sqlcgen.RemoveExamQuestionParams{
		ExamID:     toPgUUID(examID),
		QuestionID: toPgUUID(questionID),
	})
	if err != nil {
		return apperror.Internal(err)
	}
	return nil
}

// GetExamWithQuestions loads the exam and, per linked question, its full answer
// set INCLUDING the answer key — for server-side grading only.
func (r *ExamRepo) GetExamWithQuestions(ctx context.Context, examID uuid.UUID) (*repository.ExamWithQuestions, error) {
	q := queriesFor(ctx, r.q)

	examRow, err := q.GetExamByID(ctx, toPgUUID(examID))
	if err != nil {
		return nil, mapExamErr(err)
	}
	linkRows, err := q.ListExamQuestions(ctx, toPgUUID(examID))
	if err != nil {
		return nil, apperror.Internal(err)
	}

	questions := make([]repository.QuestionWithAnswers, len(linkRows))
	for i, link := range linkRows {
		qRow, err := q.GetQuestionByID(ctx, link.QuestionID)
		if err != nil {
			return nil, apperror.Internal(err)
		}
		answerRows, err := q.ListAnswersByQuestion(ctx, link.QuestionID)
		if err != nil {
			return nil, apperror.Internal(err)
		}
		answers := make([]*entity.Answer, len(answerRows))
		for j, ar := range answerRows {
			answers[j] = answerFromRow(ar)
		}
		questions[i] = repository.QuestionWithAnswers{
			Question: questionFromRow(qRow),
			Answers:  answers,
		}
	}

	ids := make([]uuid.UUID, len(questions))
	for i, qa := range questions {
		ids[i] = qa.Question.ID
	}
	images, err := questionImages(ctx, connFor(ctx, r.pool), ids)
	if err != nil {
		return nil, err
	}
	olds, err := questionOldChapters(ctx, connFor(ctx, r.pool), ids)
	if err != nil {
		return nil, err
	}
	for _, qa := range questions {
		if url, ok := images[qa.Question.ID]; ok {
			qa.Question.ImageURL = &url
		}
		if old, ok := olds[qa.Question.ID]; ok {
			qa.Question.OldChapter = &old
		}
	}

	exam := examFromRow(examRow)
	if err := fillExamYears(ctx, connFor(ctx, r.pool), []*entity.Exam{exam}); err != nil {
		return nil, err
	}
	return &repository.ExamWithQuestions{
		Exam:      exam,
		Questions: questions,
	}, nil
}

// GetQuestionsForClient loads the exam's questions and options with the answer
// key structurally excluded.
func (r *ExamRepo) GetQuestionsForClient(ctx context.Context, examID uuid.UUID) ([]repository.ClientExamQuestion, error) {
	q := queriesFor(ctx, r.q)

	linkRows, err := q.ListExamQuestionsForClient(ctx, toPgUUID(examID))
	if err != nil {
		return nil, apperror.Internal(err)
	}

	out := make([]repository.ClientExamQuestion, len(linkRows))
	for i, link := range linkRows {
		answerRows, err := q.ListAnswersForClient(ctx, link.QuestionID)
		if err != nil {
			return nil, apperror.Internal(err)
		}
		answers := make([]repository.ClientAnswer, len(answerRows))
		for j, ar := range answerRows {
			answers[j] = repository.ClientAnswer{
				ID:         fromPgUUID(ar.ID),
				QuestionID: fromPgUUID(ar.QuestionID),
				Text:       ar.Text,
				OrderIndex: int(ar.OrderIndex),
			}
		}
		out[i] = repository.ClientExamQuestion{
			QuestionID: fromPgUUID(link.QuestionID),
			OrderIndex: int(link.OrderIndex),
			Marks:      int(link.Marks),
			Text:       link.Text,
			Type:       entity.QuestionType(link.Type),
			Subject:    link.Subject,
			Topic:      link.Topic,
			Answers:    answers,
		}
	}
	if err := r.fillClientImages(ctx, out); err != nil {
		return nil, err
	}
	if err := r.fillClientChapters(ctx, out); err != nil {
		return nil, err
	}
	return out, nil
}

// fillClientImages sets the figure URL on every client question that has one.
func (r *ExamRepo) fillClientImages(ctx context.Context, qs []repository.ClientExamQuestion) error {
	ids := make([]uuid.UUID, len(qs))
	for i, q := range qs {
		ids[i] = q.QuestionID
	}
	images, err := questionImages(ctx, connFor(ctx, r.pool), ids)
	if err != nil {
		return err
	}
	for i := range qs {
		if url, ok := images[qs[i].QuestionID]; ok {
			qs[i].ImageURL = &url
		}
	}
	return nil
}

func mapExamErr(err error) error {
	if errors.Is(err, pgx.ErrNoRows) {
		return apperror.NotFound("exam not found", err)
	}
	return apperror.Internal(err)
}

func examFromRow(row sqlcgen.CoursesExam) *entity.Exam {
	return &entity.Exam{
		ID:              fromPgUUID(row.ID),
		CourseID:        fromPgUUIDPtr(row.CourseID),
		Title:           row.Title,
		Subject:         row.Subject,
		Grade:           int(row.Grade),
		DurationMinutes: int(row.DurationMinutes),
		TotalMarks:      int(row.TotalMarks),
		PassMarks:       int(row.PassMarks),
		Instructions:    row.Instructions,
		IsPublished:     row.IsPublished,
		Chapter:         row.Chapter,
		CreatedAt:       fromPgTimestamptzValue(row.CreatedAt),
		UpdatedAt:       fromPgTimestamptzValue(row.UpdatedAt),
		DeletedAt:       fromPgTimestamptz(row.DeletedAt),
	}
}

func examQuestionFromRow(row sqlcgen.CoursesExamQuestion) *entity.ExamQuestion {
	return &entity.ExamQuestion{
		ID:         fromPgUUID(row.ID),
		ExamID:     fromPgUUID(row.ExamID),
		QuestionID: fromPgUUID(row.QuestionID),
		OrderIndex: int(row.OrderIndex),
		Marks:      int(row.Marks),
	}
}

// The exam year is read and written with hand-written SQL, like image_url and
// the attempt timer, because the committed sqlc output is stale and
// regenerating it touches many unrelated files.

// setExamYear stores an exam's year (nil clears it).
func setExamYear(ctx context.Context, db dbTX, id uuid.UUID, year *int) error {
	if _, err := db.Exec(ctx,
		`UPDATE courses.exams SET exam_year = $2 WHERE id = $1`,
		toPgUUID(id), year,
	); err != nil {
		return apperror.Internal(err)
	}
	return nil
}

// fillExamYears loads the year and question count of every exam in one query.
func fillExamYears(ctx context.Context, db dbTX, exams []*entity.Exam) error {
	if len(exams) == 0 {
		return nil
	}
	ids := make([]pgtype.UUID, len(exams))
	for i, e := range exams {
		ids[i] = toPgUUID(e.ID)
	}
	rows, err := db.Query(ctx,
		`SELECT e.id, e.exam_year,
		        (SELECT count(*) FROM courses.exam_questions q WHERE q.exam_id = e.id),
		        (SELECT count(*) FROM courses.exam_questions eq
		           JOIN courses.questions qq ON qq.id = eq.question_id
		          WHERE eq.exam_id = e.id AND (qq.chapter IS NULL OR btrim(qq.chapter) = ''))
		 FROM courses.exams e WHERE e.id = ANY($1)`,
		ids,
	)
	if err != nil {
		return apperror.Internal(err)
	}
	defer rows.Close()
	years := make(map[uuid.UUID]int, len(exams))
	counts := make(map[uuid.UUID]int, len(exams))
	olds := make(map[uuid.UUID]int, len(exams))
	for rows.Next() {
		var id pgtype.UUID
		var year *int32
		var count, old int64
		if err := rows.Scan(&id, &year, &count, &old); err != nil {
			return apperror.Internal(err)
		}
		key := fromPgUUID(id)
		if year != nil {
			years[key] = int(*year)
		}
		counts[key] = int(count)
		olds[key] = int(old)
	}
	if err := rows.Err(); err != nil {
		return apperror.Internal(err)
	}
	for _, e := range exams {
		if y, ok := years[e.ID]; ok {
			e.Year = &y
		} else {
			e.Year = nil
		}
		e.QuestionCount = counts[e.ID]
		e.OldQuestionCount = olds[e.ID]
	}
	return nil
}

// fillClientChapters sets the unit tag ("Grade 12 Unit 3: Ecology") on every
// client question that has one, so the exam screen can show it.
func (r *ExamRepo) fillClientChapters(ctx context.Context, qs []repository.ClientExamQuestion) error {
	if len(qs) == 0 {
		return nil
	}
	ids := make([]pgtype.UUID, len(qs))
	for i, q := range qs {
		ids[i] = toPgUUID(q.QuestionID)
	}
	rows, err := connFor(ctx, r.pool).Query(ctx,
		`SELECT id, chapter FROM courses.questions
		 WHERE id = ANY($1) AND chapter IS NOT NULL AND chapter <> ''`, ids)
	if err != nil {
		return apperror.Internal(err)
	}
	defer rows.Close()
	chapters := make(map[uuid.UUID]string, len(qs))
	for rows.Next() {
		var id pgtype.UUID
		var chapter string
		if err := rows.Scan(&id, &chapter); err != nil {
			return apperror.Internal(err)
		}
		chapters[fromPgUUID(id)] = chapter
	}
	if err := rows.Err(); err != nil {
		return apperror.Internal(err)
	}
	for i := range qs {
		if c, ok := chapters[qs[i].QuestionID]; ok {
			qs[i].Chapter = &c
		}
	}
	return nil
}

// SourceYears maps each question to the earliest year among the published,
// non-chapter exams that hold it, for the year tags on chapter exams.
func (r *ExamRepo) SourceYears(ctx context.Context, questionIDs []uuid.UUID) (map[uuid.UUID]int, error) {
	out := make(map[uuid.UUID]int, len(questionIDs))
	if len(questionIDs) == 0 {
		return out, nil
	}
	ids := make([]pgtype.UUID, len(questionIDs))
	for i, id := range questionIDs {
		ids[i] = toPgUUID(id)
	}
	rows, err := connFor(ctx, r.pool).Query(ctx,
		`SELECT eq.question_id, min(e.exam_year)
		   FROM courses.exam_questions eq
		   JOIN courses.exams e ON e.id = eq.exam_id
		  WHERE eq.question_id = ANY($1)
		    AND e.chapter IS NULL
		    AND e.deleted_at IS NULL
		    AND e.is_published
		    AND e.exam_year IS NOT NULL
		  GROUP BY eq.question_id`,
		ids,
	)
	if err != nil {
		return nil, apperror.Internal(err)
	}
	defer rows.Close()
	for rows.Next() {
		var id pgtype.UUID
		var year int32
		if err := rows.Scan(&id, &year); err != nil {
			return nil, apperror.Internal(err)
		}
		out[fromPgUUID(id)] = int(year)
	}
	if err := rows.Err(); err != nil {
		return nil, apperror.Internal(err)
	}
	return out, nil
}

// SetOldChapters stores the old-curriculum unit of each question, by id.
func (r *ExamRepo) SetOldChapters(ctx context.Context, tags map[uuid.UUID]string) error {
	db := connFor(ctx, r.pool)
	for id, tag := range tags {
		if _, err := db.Exec(ctx,
			`UPDATE courses.questions SET old_chapter = $2, updated_at = now() WHERE id = $1`,
			toPgUUID(id), tag); err != nil {
			return apperror.Internal(err)
		}
	}
	return nil
}
