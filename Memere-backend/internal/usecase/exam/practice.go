package exam

import (
	"context"
	"strings"

	"github.com/google/uuid"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/repository"
	"github.com/Bereke1t2/Memere/memere-backend/internal/usecase/grading"
	"github.com/Bereke1t2/Memere/memere-backend/pkg/apperror"
)

// StartOptions are the choices a student makes when starting an exam.
type StartOptions struct {
	// TimerMinutes is the student's own timer; nil keeps the exam's.
	TimerMinutes *int
	// Mode is "exam" (the default) or "practice".
	Mode string
	// ExcludeOld leaves out questions that are only in the old curriculum
	// (questions with no unit tag).
	ExcludeOld bool
	// Untimed runs a practice sitting with no timer shown.
	Untimed bool
}

func (o StartOptions) mode() (entity.AttemptMode, error) {
	var mode entity.AttemptMode
	switch strings.ToLower(strings.TrimSpace(o.Mode)) {
	case "", string(entity.ModeExam):
		mode = entity.ModeExam
	case string(entity.ModePractice):
		mode = entity.ModePractice
	default:
		return "", apperror.BadRequest(`mode must be "exam" or "practice"`, nil)
	}
	if o.Untimed && mode != entity.ModePractice {
		return "", apperror.BadRequest("only practice can run without a timer", nil)
	}
	return mode, nil
}

// inQuestionSet reports whether a question with this unit tag belongs to the
// attempt: every question does, unless old-curriculum ones were left out.
func inQuestionSet(a *entity.ExamAttempt, chapter *string) bool {
	if a == nil || !a.ExcludeOld {
		return true
	}
	return chapter != nil && strings.TrimSpace(*chapter) != ""
}

// clientQuestionsFor keeps the questions that belong to the attempt.
func clientQuestionsFor(a *entity.ExamAttempt, qs []repository.ClientExamQuestion) []repository.ClientExamQuestion {
	if a == nil || !a.ExcludeOld {
		return qs
	}
	out := make([]repository.ClientExamQuestion, 0, len(qs))
	for _, q := range qs {
		if inQuestionSet(a, q.Chapter) {
			out = append(out, q)
		}
	}
	return out
}

// gradablesFor is the grading input for an attempt: the exam's questions,
// less the old-curriculum ones when the student left them out.
func (s *Service) gradablesFor(ctx context.Context, exam *entity.Exam, a *entity.ExamAttempt) ([]grading.GradableQuestion, error) {
	all, err := s.loadGradables(ctx, exam.ID)
	if err != nil || a == nil || !a.ExcludeOld {
		return all, err
	}
	out := make([]grading.GradableQuestion, 0, len(all))
	for _, g := range all {
		if inQuestionSet(a, g.Chapter) {
			out = append(out, g)
		}
	}
	return out, nil
}

// CheckResult is the feedback for one checked practice answer. It reveals
// the key for that question only.
type CheckResult struct {
	QuestionID       uuid.UUID
	Correct          bool
	Answer           any
	CorrectAnswerIDs []uuid.UUID
	// CorrectTexts are the accepted answers of a short-answer question (its
	// options are never sent to the client, so ids alone would say nothing).
	CorrectTexts []string
	Explanation  *string
}

// checkOne grades a single answer.
func checkOne(g grading.GradableQuestion, answer any) CheckResult {
	sub := parseSubmitted([]grading.GradableQuestion{g}, map[string]any{g.ID.String(): answer})
	o := grading.Grade([]grading.GradableQuestion{g}, sub).Outcomes[0]
	res := CheckResult{
		QuestionID:       g.ID,
		Correct:          o.Correct,
		Answer:           answer,
		CorrectAnswerIDs: o.CorrectAnswerIDs,
		Explanation:      g.Explanation,
	}
	if g.Type == entity.QuestionShortAnswer {
		for _, a := range g.Answers {
			if a.IsCorrect {
				res.CorrectTexts = append(res.CorrectTexts, a.Text)
			}
		}
	}
	return res
}

// checkedResults rebuilds the feedback for every answer already checked.
func checkedResults(gradables []grading.GradableQuestion, checked map[string]any) []CheckResult {
	out := make([]CheckResult, 0, len(checked))
	for _, g := range gradables {
		if answer, ok := checked[g.ID.String()]; ok {
			out = append(out, checkOne(g, answer))
		}
	}
	return out
}

// CheckAnswer checks one answer in a practice attempt and returns whether it
// is right, the correct answer and the explanation. The answer is locked: a
// second check, a later save or the final submit cannot change it, so the key
// can't be used to fix it afterwards.
func (s *Service) CheckAnswer(ctx context.Context, actor *Actor, attemptID, questionID uuid.UUID, answer any) (*CheckResult, error) {
	studentID := GuestUserID
	if actor != nil {
		studentID = actor.UserID
	}
	attempt, err := s.attempts.FindByID(ctx, attemptID, studentID)
	if err != nil {
		return nil, err
	}
	if attempt.Status != entity.AttemptInProgress {
		return nil, invalidState("attempt is not in progress")
	}
	if !attempt.IsPractice() {
		return nil, invalidState("answers are checked only in practice mode")
	}
	exam, err := s.exams.FindByID(ctx, attempt.ExamID)
	if err != nil {
		return nil, err
	}
	if s.expired(exam, attempt) {
		if _, err := s.finalizeExpired(ctx, exam, attempt); err != nil {
			return nil, err
		}
		return nil, invalidState("attempt has expired")
	}

	gradables, err := s.gradablesFor(ctx, exam, attempt)
	if err != nil {
		return nil, err
	}
	var question *grading.GradableQuestion
	for i := range gradables {
		if gradables[i].ID == questionID {
			question = &gradables[i]
			break
		}
	}
	if question == nil {
		return nil, apperror.NotFound("question is not in this exam", nil)
	}
	if selected, text := extractAnswer(answer); len(selected) == 0 && strings.TrimSpace(text) == "" {
		return nil, apperror.BadRequest("choose an answer first", nil)
	}

	stored, err := s.attempts.LockCheckedAnswer(ctx, attemptID, questionID.String(), answer)
	if err != nil {
		return nil, err
	}
	// Keep the auto-saved answers in step, so a submit from another device
	// sees the locked answer too.
	saved, _ := s.state.GetAnswers(ctx, attemptID)
	if saved == nil {
		saved = map[string]any{}
	}
	saved[questionID.String()] = stored
	_ = s.state.SaveAnswers(ctx, attemptID, saved, s.stateTTL(exam, attempt))

	res := checkOne(*question, stored)
	return &res, nil
}
