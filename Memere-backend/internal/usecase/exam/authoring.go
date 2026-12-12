package exam

import (
	"context"
	"fmt"

	"github.com/google/uuid"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/repository"
	"github.com/Bereke1t2/Memere/memere-backend/pkg/apperror"
	"github.com/Bereke1t2/Memere/memere-backend/pkg/pagination"
	"github.com/Bereke1t2/Memere/memere-backend/pkg/validator"
)

const (
	maxExamTitleLen   = 200
	maxInstructionLen = 5000
	minGrade          = 1
	maxGrade          = 13 // Grade 1..12 and Freshman (13)
)

// CreateExamInput is the teacher-facing exam create request after decoding.
type CreateExamInput struct {
	CourseID        *uuid.UUID
	Title           string
	Subject         string
	Grade           int
	DurationMinutes int
	PassMarks       int
	Instructions    *string
	// Year is the Ethiopian-calendar exam year. Nil guesses it from the title
	// (only a plain "2015 E.C."); 0 leaves it unset.
	Year *int
}

// UpdateExamInput carries partial exam updates; nil fields are unchanged.
// TotalMarks is intentionally absent — it is derived from the question set.
type UpdateExamInput struct {
	Title           *string
	Subject         *string
	Grade           *int
	DurationMinutes *int
	PassMarks       *int
	Instructions    *string
	// Year sets the Ethiopian-calendar exam year; 0 clears it.
	Year *int
}

// CreateExam creates an exam, optionally under a course the actor owns.
// total_marks starts at 0 and is maintained from the question set as questions
// are added.
//
// A course-less (standalone) exam requires admin, matching loadOwnedExam: a
// teacher who created one could not subsequently edit it, so creating it is
// refused up front rather than handing back content its author is locked out of.
func (s *Service) CreateExam(ctx context.Context, actor *Actor, in CreateExamInput) (*entity.Exam, error) {
	if err := s.authorizeExamScope(ctx, actor, in.CourseID); err != nil {
		return nil, err
	}
	in.Subject = entity.NormalizeSubject(in.Subject)
	if details := validateExamInput(in.Title, in.Subject, in.Grade, in.DurationMinutes, in.PassMarks, 0, in.Instructions); len(details) > 0 {
		return nil, apperror.Validation(details, nil)
	}
	year := in.Year
	if year == nil {
		year = entity.GuessExamYear(in.Title)
	}
	year, err := examYear(year)
	if err != nil {
		return nil, err
	}

	exam := &entity.Exam{
		CourseID:        in.CourseID,
		Title:           in.Title,
		Subject:         in.Subject,
		Grade:           in.Grade,
		DurationMinutes: in.DurationMinutes,
		TotalMarks:      0,
		PassMarks:       in.PassMarks,
		Instructions:    in.Instructions,
		IsPublished:     false,
		Year:            year,
	}
	if err := s.exams.Create(ctx, exam); err != nil {
		return nil, err
	}
	return exam, nil
}

// InlineAnswerInput is one option for inline question creation.
type InlineAnswerInput struct {
	Text       string
	IsCorrect  bool
	OrderIndex int
}

// AddInlineQuestionInput is the payload for creating a question inline with an exam.
type AddInlineQuestionInput struct {
	Text        string
	Type        entity.QuestionType
	Marks       int
	Explanation *string
	OrderIndex  int
	Subject     *string
	Topic       *string
	Chapter     *string
	// OldChapter is the old-curriculum unit of a question only in the old
	// curriculum, like "Grade 12 Unit 1".
	OldChapter *string
	ImageURL   *string
	Answers    []InlineAnswerInput
}

// AddExamQuestion links a bank question to an exam and recomputes the exam's
// total_marks from the sum of its question marks, transactionally, so the
// header total never drifts from the parts (skill decision: total is derived).
func (s *Service) AddExamQuestion(ctx context.Context, actor *Actor, examID, questionID uuid.UUID, marks, orderIndex int) (*entity.Exam, error) {
	exam, err := s.loadOwnedExam(ctx, actor, examID)
	if err != nil {
		return nil, err
	}
	if isChapterExam(exam) {
		return nil, errChapterExamManaged()
	}
	if marks <= 0 {
		return nil, apperror.Validation(map[string]any{"marks": "must be positive"}, nil)
	}

	err = s.tx.WithinTx(ctx, func(ctx context.Context) error {
		eq := &entity.ExamQuestion{ExamID: examID, QuestionID: questionID, OrderIndex: orderIndex, Marks: marks}
		if err := s.exams.AddQuestion(ctx, eq); err != nil {
			return err
		}
		if err := s.retotal(ctx, exam); err != nil {
			return err
		}
		return s.resyncIfPublished(ctx, exam)
	})
	if err != nil {
		return nil, err
	}
	return exam, nil
}

// AddInlineExamQuestion creates a question and attaches it to the exam.
func (s *Service) AddInlineExamQuestion(ctx context.Context, actor *Actor, examID uuid.UUID, in AddInlineQuestionInput) (*entity.Exam, error) {
	exam, err := s.loadOwnedExam(ctx, actor, examID)
	if err != nil {
		return nil, err
	}
	if isChapterExam(exam) {
		return nil, errChapterExamManaged()
	}
	if in.Marks <= 0 {
		return nil, apperror.Validation(map[string]any{"marks": "must be positive"}, nil)
	}
	if in.Text == "" {
		return nil, apperror.Validation(map[string]any{"text": "must not be empty"}, nil)
	}
	if len(in.Answers) < 2 {
		return nil, apperror.Validation(map[string]any{"answers": "must have at least 2 options"}, nil)
	}

	qType := in.Type
	if qType == "" {
		qType = entity.QuestionMultipleChoice
	}

	q := &entity.Question{
		Text:        in.Text,
		Type:        qType,
		Points:      in.Marks,
		Explanation: in.Explanation,
		OrderIndex:  in.OrderIndex,
		Subject:     entity.NormalizeSubjectPtr(in.Subject),
		Topic:       in.Topic,
		Chapter:     in.Chapter,
		OldChapter:  in.OldChapter,
	}
	answers := make([]*entity.Answer, len(in.Answers))
	for i, a := range in.Answers {
		answers[i] = &entity.Answer{
			Text:       a.Text,
			IsCorrect:  a.IsCorrect,
			OrderIndex: a.OrderIndex,
		}
	}

	err = s.tx.WithinTx(ctx, func(ctx context.Context) error {
		if s.questions != nil {
			if err := s.questions.Create(ctx, q, answers); err != nil {
				return err
			}
		}
		eq := &entity.ExamQuestion{ExamID: examID, QuestionID: q.ID, OrderIndex: in.OrderIndex, Marks: in.Marks}
		if err := s.exams.AddQuestion(ctx, eq); err != nil {
			return err
		}
		if err := s.retotal(ctx, exam); err != nil {
			return err
		}
		return s.resyncIfPublished(ctx, exam)
	})
	if err != nil {
		return nil, err
	}
	return exam, nil
}

// ListExamQuestions returns an exam's question links (ownership-checked).
func (s *Service) ListExamQuestions(ctx context.Context, actor *Actor, examID uuid.UUID) ([]*entity.ExamQuestion, error) {
	if _, err := s.loadOwnedExam(ctx, actor, examID); err != nil {
		return nil, err
	}
	return s.exams.ListQuestions(ctx, examID)
}

// UpdateExam applies partial updates to an exam the actor owns.
func (s *Service) UpdateExam(ctx context.Context, actor *Actor, examID uuid.UUID, in UpdateExamInput) (*entity.Exam, error) {
	exam, err := s.loadOwnedExam(ctx, actor, examID)
	if err != nil {
		return nil, err
	}
	before := *exam
	if in.Subject != nil {
		subject := entity.NormalizeSubject(*in.Subject)
		in.Subject = &subject
	}

	if isChapterExam(exam) {
		// Subject and grade define which questions a chapter exam holds.
		if (in.Subject != nil && normText(*in.Subject) != normText(exam.Subject)) ||
			(in.Grade != nil && *in.Grade != exam.Grade) {
			return nil, apperror.Validation(map[string]any{
				"subject": "the subject and grade of an automatic chapter exam cannot be changed",
			}, nil)
		}
	}

	if in.Title != nil {
		exam.Title = *in.Title
	}
	if in.Subject != nil {
		exam.Subject = *in.Subject
	}
	if in.Grade != nil {
		exam.Grade = *in.Grade
	}
	if in.DurationMinutes != nil {
		exam.DurationMinutes = *in.DurationMinutes
	}
	if in.PassMarks != nil {
		exam.PassMarks = *in.PassMarks
	}
	if in.Instructions != nil {
		exam.Instructions = in.Instructions
	}
	if in.Year != nil {
		year, err := examYear(in.Year)
		if err != nil {
			return nil, err
		}
		exam.Year = year
	}

	if details := validateExamInput(exam.Title, exam.Subject, exam.Grade, exam.DurationMinutes, exam.PassMarks, exam.TotalMarks, exam.Instructions); len(details) > 0 {
		return nil, apperror.Validation(details, nil)
	}
	err = s.tx.WithinTx(ctx, func(ctx context.Context) error {
		if err := s.exams.Update(ctx, exam); err != nil {
			return err
		}
		// A published exam that moves to another subject or grade leaves one
		// group's chapter exams and joins another's, so both are rebuilt.
		if !exam.IsPublished || (chapterGroupOf(&before) == chapterGroupOf(exam) && before.Subject == exam.Subject) {
			return nil
		}
		return s.resyncChapters(ctx, &before, exam)
	})
	if err != nil {
		return nil, err
	}
	return exam, nil
}

// PublishExam makes an exam visible to students (ownership-checked).
func (s *Service) PublishExam(ctx context.Context, actor *Actor, examID uuid.UUID) (*entity.Exam, error) {
	return s.setPublished(ctx, actor, examID, true)
}

// UnpublishExam hides an exam from students (ownership-checked).
func (s *Service) UnpublishExam(ctx context.Context, actor *Actor, examID uuid.UUID) (*entity.Exam, error) {
	return s.setPublished(ctx, actor, examID, false)
}

func (s *Service) setPublished(ctx context.Context, actor *Actor, examID uuid.UUID, published bool) (*entity.Exam, error) {
	exam, err := s.loadOwnedExam(ctx, actor, examID)
	if err != nil {
		return nil, err
	}
	exam.IsPublished = published
	err = s.tx.WithinTx(ctx, func(ctx context.Context) error {
		if err := s.exams.Update(ctx, exam); err != nil {
			return err
		}
		return s.resyncChapters(ctx, exam)
	})
	if err != nil {
		return nil, err
	}
	return exam, nil
}

// DeleteExam soft-deletes an exam the actor owns.
func (s *Service) DeleteExam(ctx context.Context, actor *Actor, examID uuid.UUID) error {
	exam, err := s.loadOwnedExam(ctx, actor, examID)
	if err != nil {
		return err
	}
	return s.tx.WithinTx(ctx, func(ctx context.Context) error {
		if err := s.exams.Delete(ctx, examID); err != nil {
			return err
		}
		if !exam.IsPublished {
			return nil
		}
		return s.resyncChapters(ctx, exam)
	})
}

// ListExams returns exams matching the filter. Non-privileged callers
// (anonymous/student) see published exams only; teachers/admins may filter
// freely (including their unpublished exams).
func (s *Service) ListExams(ctx context.Context, actor *Actor, filter repository.ExamFilter, cursor *pagination.Cursor, limit int) ([]*entity.Exam, *pagination.Cursor, error) {
	if !actor.isTeacherOrAdmin() {
		published := true
		filter.IsPublished = &published
	}
	return s.exams.List(ctx, filter, cursor, limit)
}

// loadOwnedCourse loads a course and asserts the actor may author under it.
func (s *Service) loadOwnedCourse(ctx context.Context, actor *Actor, courseID uuid.UUID) (*entity.Course, error) {
	course, err := s.courses.FindByID(ctx, courseID)
	if err != nil {
		return nil, err
	}
	if !actor.ownsCourse(course) {
		return nil, apperror.Forbidden("you do not own this course", nil)
	}
	return course, nil
}

// loadOwnedExam loads an exam and asserts the actor may author it: an admin, or
// the teacher who owns the exam's parent course. A course-less exam is editable
// by admins only.
func (s *Service) loadOwnedExam(ctx context.Context, actor *Actor, examID uuid.UUID) (*entity.Exam, error) {
	if !actor.isTeacherOrAdmin() {
		return nil, apperror.Forbidden("only teachers may author exams", nil)
	}
	exam, err := s.exams.FindByID(ctx, examID)
	if err != nil {
		return nil, err
	}
	if actor.Role == entity.RoleAdmin {
		return exam, nil
	}
	if exam.CourseID == nil {
		return nil, apperror.Forbidden("only an admin may edit a standalone exam", nil)
	}
	if _, err := s.loadOwnedCourse(ctx, actor, *exam.CourseID); err != nil {
		return nil, err
	}
	return exam, nil
}

// examYear checks a requested exam year. 0 means "no year" and becomes nil.
func examYear(year *int) (*int, error) {
	if year == nil || *year == 0 {
		return nil, nil
	}
	if *year < entity.MinExamYear || *year > entity.MaxExamYear {
		return nil, apperror.Validation(map[string]any{
			"year": fmt.Sprintf("must be between %d and %d (Ethiopian calendar)", entity.MinExamYear, entity.MaxExamYear),
		}, nil)
	}
	y := *year
	return &y, nil
}

func validateExamInput(title, subject string, grade, duration, passMarks, totalMarks int, instructions *string) map[string]any {
	v := validator.New()
	v.Required("title", title)
	v.MaxLen("title", title, maxExamTitleLen)
	v.Required("subject", subject)
	v.InRange("grade", grade, minGrade, maxGrade)
	if duration <= 0 {
		v.Add("duration_minutes", "must be positive")
	}
	if passMarks < 0 {
		v.Add("pass_marks", "must not be negative")
	}
	// pass_marks must be reachable. total_marks is 0 until questions are added, so
	// only enforce the relation once the exam has marks.
	if totalMarks > 0 && passMarks > totalMarks {
		v.Add("pass_marks", "must not exceed total_marks")
	}
	if instructions != nil {
		v.MaxLen("instructions", *instructions, maxInstructionLen)
	}
	return v.Map()
}
