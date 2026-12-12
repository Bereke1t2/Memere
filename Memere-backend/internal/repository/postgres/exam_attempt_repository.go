package postgres

import (
	"context"
	"encoding/json"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/repository"
	"github.com/Bereke1t2/Memere/memere-backend/internal/repository/postgres/sqlcgen"
	"github.com/Bereke1t2/Memere/memere-backend/pkg/apperror"
)

// ExamAttemptRepo is the sqlc-backed implementation of
// repository.ExamAttemptRepository.
type ExamAttemptRepo struct {
	q    *sqlcgen.Queries
	pool *pgxpool.Pool
}

var _ repository.ExamAttemptRepository = (*ExamAttemptRepo)(nil)

// NewExamAttemptRepo builds an ExamAttemptRepo over a pgx pool.
func NewExamAttemptRepo(pool *pgxpool.Pool) *ExamAttemptRepo {
	return &ExamAttemptRepo{q: sqlcgen.New(pool), pool: pool}
}

func (r *ExamAttemptRepo) Create(ctx context.Context, a *entity.ExamAttempt) error {
	row, err := queriesFor(ctx, r.q).CreateExamAttempt(ctx, sqlcgen.CreateExamAttemptParams{
		ExamID:          toPgUUID(a.ExamID),
		StudentID:       toPgUUID(a.StudentID),
		AnswersSnapshot: toJSONB(a.AnswersSnapshot),
		Status:          string(a.Status),
	})
	if err != nil {
		return apperror.Internal(err)
	}
	want := *a
	*a = *examAttemptFromRow(row)
	// The sitting's options are written by hand so the committed sqlc output
	// does not need regenerating for these columns.
	mode := want.Mode
	if mode == "" {
		mode = entity.ModeExam
	}
	var timer *int32
	if want.DurationMinutes != nil {
		v := int32(*want.DurationMinutes)
		timer = &v
	}
	if _, err := connFor(ctx, r.pool).Exec(ctx,
		`UPDATE courses.exam_attempts
		 SET duration_minutes = $2, mode = $3, include_old = $4, timed = $5, question_ids = $6
		 WHERE id = $1`,
		toPgUUID(a.ID), timer, string(mode), !want.ExcludeOld, !want.Untimed,
		pgUUIDsOrNil(want.OnlyQuestions)); err != nil {
		return apperror.Internal(err)
	}
	a.DurationMinutes = want.DurationMinutes
	a.Mode = mode
	a.ExcludeOld = want.ExcludeOld
	a.Untimed = want.Untimed
	a.OnlyQuestions = want.OnlyQuestions
	return nil
}

func (r *ExamAttemptRepo) FindByID(ctx context.Context, id, studentID uuid.UUID) (*entity.ExamAttempt, error) {
	row, err := queriesFor(ctx, r.q).GetExamAttemptByID(ctx, sqlcgen.GetExamAttemptByIDParams{
		ID:        toPgUUID(id),
		StudentID: toPgUUID(studentID),
	})
	if err != nil {
		return nil, mapExamAttemptErr(err)
	}
	return r.withExtras(ctx, examAttemptFromRow(row))
}

func (r *ExamAttemptRepo) GetActive(ctx context.Context, studentID, examID uuid.UUID) (*entity.ExamAttempt, error) {
	row, err := queriesFor(ctx, r.q).GetActiveExamAttempt(ctx, sqlcgen.GetActiveExamAttemptParams{
		StudentID: toPgUUID(studentID),
		ExamID:    toPgUUID(examID),
	})
	if err != nil {
		return nil, mapExamAttemptErr(err)
	}
	return r.withExtras(ctx, examAttemptFromRow(row))
}

func (r *ExamAttemptRepo) ListByStudent(ctx context.Context, studentID uuid.UUID) ([]*entity.ExamAttempt, error) {
	rows, err := queriesFor(ctx, r.q).ListExamAttemptsByStudent(ctx, toPgUUID(studentID))
	if err != nil {
		return nil, apperror.Internal(err)
	}
	attempts := make([]*entity.ExamAttempt, len(rows))
	for i, row := range rows {
		attempts[i] = examAttemptFromRow(row)
	}
	if err := r.fillModes(ctx, attempts); err != nil {
		return nil, err
	}
	return attempts, nil
}

// fillModes loads each attempt's mode and question set in one query, so the
// history can label practice attempts.
func (r *ExamAttemptRepo) fillModes(ctx context.Context, attempts []*entity.ExamAttempt) error {
	if len(attempts) == 0 {
		return nil
	}
	ids := make([]pgtype.UUID, len(attempts))
	byID := make(map[uuid.UUID]*entity.ExamAttempt, len(attempts))
	for i, a := range attempts {
		ids[i] = toPgUUID(a.ID)
		byID[a.ID] = a
	}
	rows, err := connFor(ctx, r.pool).Query(ctx,
		`SELECT id, mode, include_old, timed FROM courses.exam_attempts WHERE id = ANY($1)`, ids)
	if err != nil {
		return apperror.Internal(err)
	}
	defer rows.Close()
	for rows.Next() {
		var id pgtype.UUID
		var mode string
		var includeOld, timed bool
		if err := rows.Scan(&id, &mode, &includeOld, &timed); err != nil {
			return apperror.Internal(err)
		}
		if a, ok := byID[fromPgUUID(id)]; ok {
			a.Mode = entity.AttemptMode(mode)
			a.ExcludeOld = !includeOld
			a.Untimed = !timed
		}
	}
	return rows.Err()
}

func (r *ExamAttemptRepo) ListExpired(ctx context.Context, now time.Time, limit int) ([]*entity.ExamAttempt, error) {
	// Hand-written: the deadline uses the attempt's own timer when the student
	// picked one, else the exam's duration.
	rows, err := connFor(ctx, r.pool).Query(ctx, `
SELECT a.id, a.exam_id, a.student_id, a.started_at, a.submitted_at, a.score, a.percentage,
       a.answers_snapshot, a.status, a.created_at, a.updated_at, a.duration_minutes,
       a.mode, a.include_old, a.timed, a.checked_answers, a.question_ids
FROM courses.exam_attempts a
JOIN courses.exams e ON e.id = a.exam_id
WHERE a.status = 'in_progress'
  AND a.started_at + (COALESCE(a.duration_minutes, e.duration_minutes) * interval '1 minute') < $1
ORDER BY a.started_at ASC
LIMIT $2`, pgTimestamptzValue(now), int32(limit))
	if err != nil {
		return nil, apperror.Internal(err)
	}
	defer rows.Close()
	var attempts []*entity.ExamAttempt
	for rows.Next() {
		var row sqlcgen.CoursesExamAttempt
		var timer *int32
		var mode string
		var includeOld, timed bool
		var checked []byte
		var only []pgtype.UUID
		if err := rows.Scan(&row.ID, &row.ExamID, &row.StudentID, &row.StartedAt, &row.SubmittedAt,
			&row.Score, &row.Percentage, &row.AnswersSnapshot, &row.Status, &row.CreatedAt,
			&row.UpdatedAt, &timer, &mode, &includeOld, &timed, &checked, &only); err != nil {
			return nil, apperror.Internal(err)
		}
		a := examAttemptFromRow(row)
		a.Mode = entity.AttemptMode(mode)
		a.ExcludeOld = !includeOld
		a.Untimed = !timed
		a.Checked = fromJSONB(checked)
		a.OnlyQuestions = fromPgUUIDs(only)
		if timer != nil {
			v := int(*timer)
			a.DurationMinutes = &v
		}
		attempts = append(attempts, a)
	}
	if err := rows.Err(); err != nil {
		return nil, apperror.Internal(err)
	}
	return attempts, nil
}

// withExtras loads the options the student picked for the attempt (timer,
// mode, question set) and the practice answers already checked.
func (r *ExamAttemptRepo) withExtras(ctx context.Context, a *entity.ExamAttempt) (*entity.ExamAttempt, error) {
	rows, err := connFor(ctx, r.pool).Query(ctx,
		`SELECT duration_minutes, mode, include_old, timed, checked_answers, question_ids
		 FROM courses.exam_attempts WHERE id = $1`, toPgUUID(a.ID))
	if err != nil {
		return nil, apperror.Internal(err)
	}
	defer rows.Close()
	if rows.Next() {
		var timer *int32
		var mode string
		var includeOld, timed bool
		var checked []byte
		var only []pgtype.UUID
		if err := rows.Scan(&timer, &mode, &includeOld, &timed, &checked, &only); err != nil {
			return nil, apperror.Internal(err)
		}
		if timer != nil {
			v := int(*timer)
			a.DurationMinutes = &v
		}
		a.Mode = entity.AttemptMode(mode)
		a.ExcludeOld = !includeOld
		a.Untimed = !timed
		a.Checked = fromJSONB(checked)
		a.OnlyQuestions = fromPgUUIDs(only)
	}
	return a, rows.Err()
}

// LockCheckedAnswer stores a practice answer the student checked, unless one
// is already stored for that question. It returns the stored answer (the new
// one, or the earlier one when the question was already checked).
func (r *ExamAttemptRepo) LockCheckedAnswer(ctx context.Context, attemptID uuid.UUID, questionID string, answer any) (any, error) {
	raw, err := json.Marshal(answer)
	if err != nil {
		return nil, apperror.Internal(err)
	}
	conn := connFor(ctx, r.pool)
	if _, err := conn.Exec(ctx,
		`UPDATE courses.exam_attempts
		 SET checked_answers = COALESCE(checked_answers, '{}'::jsonb) || jsonb_build_object($2::text, $3::jsonb)
		 WHERE id = $1 AND status = 'in_progress'
		   AND NOT jsonb_exists(COALESCE(checked_answers, '{}'::jsonb), $2::text)`,
		toPgUUID(attemptID), questionID, string(raw)); err != nil {
		return nil, apperror.Internal(err)
	}
	var stored []byte
	err = queryOne(ctx, conn,
		`SELECT checked_answers -> $2::text FROM courses.exam_attempts WHERE id = $1`,
		[]any{toPgUUID(attemptID), questionID}, &stored)
	if err != nil {
		return nil, mapExamAttemptErr(err)
	}
	if stored == nil {
		return nil, apperror.New(409, "INVALID_ATTEMPT_STATE", "attempt is not in progress", nil)
	}
	var out any
	if err := json.Unmarshal(stored, &out); err != nil {
		return nil, apperror.Internal(err)
	}
	return out, nil
}

func (r *ExamAttemptRepo) Update(ctx context.Context, a *entity.ExamAttempt) error {
	row, err := queriesFor(ctx, r.q).UpdateExamAttempt(ctx, sqlcgen.UpdateExamAttemptParams{
		ID:              toPgUUID(a.ID),
		AnswersSnapshot: toJSONB(a.AnswersSnapshot),
		Status:          string(a.Status),
		SubmittedAt:     toPgTimestamptz(a.SubmittedAt),
	})
	if err != nil {
		return mapExamAttemptErr(err)
	}
	*a = *keepExtras(a, examAttemptFromRow(row))
	return nil
}

// ClaimForGrading runs the conditional UPDATE ... WHERE status='in_progress'.
// pgx.ErrNoRows means another writer already moved the row — claimed=false.
func (r *ExamAttemptRepo) ClaimForGrading(ctx context.Context, a *entity.ExamAttempt) (bool, error) {
	row, err := queriesFor(ctx, r.q).ClaimExamAttemptForGrading(ctx, sqlcgen.ClaimExamAttemptForGradingParams{
		ID:              toPgUUID(a.ID),
		Status:          string(a.Status),
		AnswersSnapshot: toJSONB(a.AnswersSnapshot),
		SubmittedAt:     toPgTimestamptz(a.SubmittedAt),
	})
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, apperror.Internal(err)
	}
	*a = *keepExtras(a, examAttemptFromRow(row))
	return true, nil
}

func (r *ExamAttemptRepo) Grade(ctx context.Context, a *entity.ExamAttempt) error {
	row, err := queriesFor(ctx, r.q).GradeExamAttempt(ctx, sqlcgen.GradeExamAttemptParams{
		ID:         toPgUUID(a.ID),
		Score:      toPgNumericPtr(a.Score),
		Percentage: toPgNumericPtr(a.Percentage),
	})
	if err != nil {
		return mapExamAttemptErr(err)
	}
	*a = *keepExtras(a, examAttemptFromRow(row))
	return nil
}

func (r *ExamAttemptRepo) ListGradedBySubject(ctx context.Context, studentID uuid.UUID, subject string) ([]*entity.ExamAttempt, error) {
	rows, err := queriesFor(ctx, r.q).ListGradedExamAttemptsBySubject(ctx, sqlcgen.ListGradedExamAttemptsBySubjectParams{
		StudentID: toPgUUID(studentID),
		Subject:   subject,
	})
	if err != nil {
		return nil, apperror.Internal(err)
	}
	attempts := make([]*entity.ExamAttempt, len(rows))
	for i, row := range rows {
		attempts[i] = examAttemptFromRow(row)
	}
	return attempts, nil
}

func (r *ExamAttemptRepo) Stats(ctx context.Context, examID uuid.UUID) (repository.ExamAttemptStats, error) {
	row, err := queriesFor(ctx, r.q).GetExamAttemptStats(ctx, toPgUUID(examID))
	if err != nil {
		return repository.ExamAttemptStats{}, apperror.Internal(err)
	}
	return repository.ExamAttemptStats{
		TotalAttempts: int(row.TotalAttempts),
		AvgPercentage: row.AvgPercentage,
		PassedCount:   int(row.PassedCount),
	}, nil
}

func (r *ExamAttemptRepo) SumBestScores(ctx context.Context, studentID uuid.UUID) (repository.StudentScoreTotals, error) {
	// Hand-written: only exam-mode attempts over the full question set earn
	// points. Practice and trimmed sittings never do.
	var totals repository.StudentScoreTotals
	err := queryOne(ctx, connFor(ctx, r.pool), `
SELECT
    COALESCE(SUM(best.best_score), 0)::float8      AS total_points,
    COUNT(*)                                       AS exam_count,
    COALESCE(AVG(best.best_percentage), 0)::float8 AS avg_percentage
FROM (
    SELECT exam_id,
           MAX(score)      AS best_score,
           MAX(percentage) AS best_percentage
    FROM courses.exam_attempts
    WHERE student_id = $1 AND status = 'graded' AND score IS NOT NULL
      AND mode = 'exam' AND include_old
    GROUP BY exam_id
) best`, []any{toPgUUID(studentID)}, &totals.Points, &totals.Count, &totals.AvgPercentage)
	if err != nil {
		return repository.StudentScoreTotals{}, apperror.Internal(err)
	}
	return totals, nil
}

func (r *ExamAttemptRepo) StatsByExamIDs(ctx context.Context, examIDs []uuid.UUID) ([]repository.ExamOverviewStat, error) {
	rows, err := queriesFor(ctx, r.q).ListExamAttemptStatsByExamIDs(ctx, toPgUUIDs(examIDs))
	if err != nil {
		return nil, apperror.Internal(err)
	}
	out := make([]repository.ExamOverviewStat, len(rows))
	for i, row := range rows {
		out[i] = repository.ExamOverviewStat{
			ExamID:           fromPgUUID(row.ExamID),
			TotalAttempts:    int(row.TotalAttempts),
			DistinctStudents: int(row.DistinctStudents),
			AvgPercentage:    row.AvgPercentage,
			PassedCount:      int(row.PassedCount),
			InProgressCount:  int(row.InProgressCount),
			LastSubmittedAt:  fromPgTimestamptz(row.LastSubmittedAt),
		}
	}
	return out, nil
}

func (r *ExamAttemptRepo) ScoreDistribution(ctx context.Context, examID uuid.UUID) ([]repository.ScoreBucket, error) {
	rows, err := queriesFor(ctx, r.q).GetExamScoreDistribution(ctx, toPgUUID(examID))
	if err != nil {
		return nil, apperror.Internal(err)
	}
	out := make([]repository.ScoreBucket, len(rows))
	for i, row := range rows {
		out[i] = repository.ScoreBucket{Bucket: int(row.Bucket), Attempts: int(row.Attempts)}
	}
	return out, nil
}

func (r *ExamAttemptRepo) DailyAttempts(ctx context.Context, examIDs []uuid.UUID, since time.Time) ([]repository.DailyAttemptCount, error) {
	rows, err := queriesFor(ctx, r.q).ListDailyExamAttempts(ctx, sqlcgen.ListDailyExamAttemptsParams{
		Column1:   toPgUUIDs(examIDs),
		StartedAt: pgTimestamptzValue(since),
	})
	if err != nil {
		return nil, apperror.Internal(err)
	}
	out := make([]repository.DailyAttemptCount, len(rows))
	for i, row := range rows {
		out[i] = repository.DailyAttemptCount{Day: row.Day.Time, Attempts: int(row.Attempts)}
	}
	return out, nil
}

func (r *ExamAttemptRepo) CountDistinctStudents(ctx context.Context, examIDs []uuid.UUID) (int64, error) {
	n, err := queriesFor(ctx, r.q).CountDistinctExamStudents(ctx, toPgUUIDs(examIDs))
	if err != nil {
		return 0, apperror.Internal(err)
	}
	return n, nil
}

// toPgUUIDs converts a UUID slice for `= ANY($1::uuid[])` parameters.
func toPgUUIDs(ids []uuid.UUID) []pgtype.UUID {
	out := make([]pgtype.UUID, len(ids))
	for i, id := range ids {
		out[i] = toPgUUID(id)
	}
	return out
}

func mapExamAttemptErr(err error) error {
	if errors.Is(err, pgx.ErrNoRows) {
		return apperror.NotFound("exam attempt not found", err)
	}
	return apperror.Internal(err)
}

// keepExtras copies the hand-written columns from before onto a freshly
// scanned row, which the generated queries do not return.
func keepExtras(before, fresh *entity.ExamAttempt) *entity.ExamAttempt {
	fresh.DurationMinutes = before.DurationMinutes
	fresh.Mode = before.Mode
	fresh.ExcludeOld = before.ExcludeOld
	fresh.Untimed = before.Untimed
	fresh.Checked = before.Checked
	fresh.OnlyQuestions = before.OnlyQuestions
	return fresh
}

// pgUUIDsOrNil turns ids into a UUID[] value; empty is NULL.
func pgUUIDsOrNil(ids []uuid.UUID) []pgtype.UUID {
	if len(ids) == 0 {
		return nil
	}
	out := make([]pgtype.UUID, len(ids))
	for i, id := range ids {
		out[i] = toPgUUID(id)
	}
	return out
}

func fromPgUUIDs(ids []pgtype.UUID) []uuid.UUID {
	if len(ids) == 0 {
		return nil
	}
	out := make([]uuid.UUID, len(ids))
	for i, id := range ids {
		out[i] = fromPgUUID(id)
	}
	return out
}

func examAttemptFromRow(row sqlcgen.CoursesExamAttempt) *entity.ExamAttempt {
	return &entity.ExamAttempt{
		Mode:            entity.ModeExam,
		ID:              fromPgUUID(row.ID),
		ExamID:          fromPgUUID(row.ExamID),
		StudentID:       fromPgUUID(row.StudentID),
		StartedAt:       fromPgTimestamptzValue(row.StartedAt),
		SubmittedAt:     fromPgTimestamptz(row.SubmittedAt),
		Score:           fromPgNumericPtr(row.Score),
		Percentage:      fromPgNumericPtr(row.Percentage),
		AnswersSnapshot: fromJSONB(row.AnswersSnapshot),
		Status:          entity.AttemptStatus(row.Status),
		CreatedAt:       fromPgTimestamptzValue(row.CreatedAt),
		UpdatedAt:       fromPgTimestamptzValue(row.UpdatedAt),
	}
}

// queryOne runs a query expected to return one row and scans it into dest.
// It returns pgx.ErrNoRows when there is none.
func queryOne(ctx context.Context, db dbTX, sql string, args []any, dest ...any) error {
	rows, err := db.Query(ctx, sql, args...)
	if err != nil {
		return err
	}
	defer rows.Close()
	if !rows.Next() {
		if err := rows.Err(); err != nil {
			return err
		}
		return pgx.ErrNoRows
	}
	if err := rows.Scan(dest...); err != nil {
		return err
	}
	return rows.Err()
}
