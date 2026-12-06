package postgres

import (
	"context"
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
	timer := a.DurationMinutes
	*a = *examAttemptFromRow(row)
	if timer != nil {
		// duration_minutes is written by hand so the committed sqlc output does
		// not need regenerating for one optional column.
		if _, err := connFor(ctx, r.pool).Exec(ctx,
			`UPDATE courses.exam_attempts SET duration_minutes = $2 WHERE id = $1`,
			toPgUUID(a.ID), int32(*timer)); err != nil {
			return apperror.Internal(err)
		}
		a.DurationMinutes = timer
	}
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
	return r.withTimer(ctx, examAttemptFromRow(row))
}

func (r *ExamAttemptRepo) GetActive(ctx context.Context, studentID, examID uuid.UUID) (*entity.ExamAttempt, error) {
	row, err := queriesFor(ctx, r.q).GetActiveExamAttempt(ctx, sqlcgen.GetActiveExamAttemptParams{
		StudentID: toPgUUID(studentID),
		ExamID:    toPgUUID(examID),
	})
	if err != nil {
		return nil, mapExamAttemptErr(err)
	}
	return r.withTimer(ctx, examAttemptFromRow(row))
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
	return attempts, nil
}

func (r *ExamAttemptRepo) ListExpired(ctx context.Context, now time.Time, limit int) ([]*entity.ExamAttempt, error) {
	// Hand-written: the deadline uses the attempt's own timer when the student
	// picked one, else the exam's duration.
	rows, err := connFor(ctx, r.pool).Query(ctx, `
SELECT a.id, a.exam_id, a.student_id, a.started_at, a.submitted_at, a.score, a.percentage,
       a.answers_snapshot, a.status, a.created_at, a.updated_at, a.duration_minutes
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
		if err := rows.Scan(&row.ID, &row.ExamID, &row.StudentID, &row.StartedAt, &row.SubmittedAt,
			&row.Score, &row.Percentage, &row.AnswersSnapshot, &row.Status, &row.CreatedAt,
			&row.UpdatedAt, &timer); err != nil {
			return nil, apperror.Internal(err)
		}
		a := examAttemptFromRow(row)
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

// withTimer loads the timer the student picked for the attempt, if any.
func (r *ExamAttemptRepo) withTimer(ctx context.Context, a *entity.ExamAttempt) (*entity.ExamAttempt, error) {
	rows, err := connFor(ctx, r.pool).Query(ctx,
		`SELECT duration_minutes FROM courses.exam_attempts WHERE id = $1`, toPgUUID(a.ID))
	if err != nil {
		return nil, apperror.Internal(err)
	}
	defer rows.Close()
	if rows.Next() {
		var timer *int32
		if err := rows.Scan(&timer); err != nil {
			return nil, apperror.Internal(err)
		}
		if timer != nil {
			v := int(*timer)
			a.DurationMinutes = &v
		}
	}
	return a, rows.Err()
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
	*a = *examAttemptFromRow(row)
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
	*a = *examAttemptFromRow(row)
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
	*a = *examAttemptFromRow(row)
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
	row, err := queriesFor(ctx, r.q).GetStudentExamPoints(ctx, toPgUUID(studentID))
	if err != nil {
		return repository.StudentScoreTotals{}, apperror.Internal(err)
	}
	return repository.StudentScoreTotals{
		Points:        row.TotalPoints,
		Count:         row.ExamCount,
		AvgPercentage: row.AvgPercentage,
	}, nil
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

func examAttemptFromRow(row sqlcgen.CoursesExamAttempt) *entity.ExamAttempt {
	return &entity.ExamAttempt{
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
