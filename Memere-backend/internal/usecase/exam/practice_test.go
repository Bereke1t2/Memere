package exam

import (
	"context"
	"errors"
	"sync"
	"testing"

	"github.com/google/uuid"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/repository"
	"github.com/Bereke1t2/Memere/memere-backend/pkg/apperror"
)

// fakeRanking records which attempts reached the ranking.
type fakeRanking struct {
	mu       sync.Mutex
	recorded int
}

func (f *fakeRanking) RecordExamScore(context.Context, uuid.UUID, uuid.UUID, float64) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.recorded++
	return nil
}
func (f *fakeRanking) PercentileRank(context.Context, uuid.UUID, uuid.UUID) (float64, bool, error) {
	return 0, false, nil
}
func (f *fakeRanking) GetTopN(context.Context, uuid.UUID, int) ([]repository.LeaderboardEntry, error) {
	return nil, nil
}
func (f *fakeRanking) GetRank(context.Context, uuid.UUID, uuid.UUID) (int64, int64, float64, bool, error) {
	return 0, 0, 0, false, nil
}
func (f *fakeRanking) RebuildFromScores(context.Context, uuid.UUID, map[uuid.UUID]float64) error {
	return nil
}

// questionIDs returns the seeded exam's two questions: the 5-mark multiple
// choice one and the 3-mark short answer one.
func (h *harness) questionIDs(exam *entity.Exam) (mc, short uuid.UUID) {
	ids := h.exams.examQs[exam.ID]
	return ids[0], ids[1]
}

// answerIDs returns the multiple choice question's right and wrong options.
func (h *harness) answerIDs(mc uuid.UUID) (right, wrong uuid.UUID) {
	for _, a := range h.exams.questions[mc].Answers {
		if a.IsCorrect {
			right = a.ID
		} else {
			wrong = a.ID
		}
	}
	return right, wrong
}

func pick(id uuid.UUID) any { return map[string]any{"selected": []any{id.String()}} }

func TestPractice_CheckRevealsKeyAndLocksAnswer(t *testing.T) {
	h := newHarness(t)
	exam := h.seedPublishedExam(t)
	mc, _ := h.questionIDs(exam)
	right, wrong := h.answerIDs(mc)
	h.exams.questions[mc].Question.Explanation = ptrStr("Two and two make four.")
	actor := student()
	ctx := context.Background()

	view, err := h.svc.StartExamWithOptions(ctx, actor, exam.ID, StartOptions{Mode: "practice"})
	if err != nil {
		t.Fatalf("start: %v", err)
	}
	if view.Mode != entity.ModePractice || !view.Timed || view.ExpiresAt == nil {
		t.Fatalf("view = mode %q timed %v expires %v", view.Mode, view.Timed, view.ExpiresAt)
	}

	res, err := h.svc.CheckAnswer(ctx, actor, view.AttemptID, mc, pick(wrong))
	if err != nil {
		t.Fatalf("check: %v", err)
	}
	if res.Correct || len(res.CorrectAnswerIDs) != 1 || res.CorrectAnswerIDs[0] != right {
		t.Fatalf("check = %+v, want wrong with key %v", res, right)
	}
	if res.Explanation == nil || *res.Explanation != "Two and two make four." {
		t.Fatalf("explanation = %v", res.Explanation)
	}

	// Checking again with the right answer keeps the first one.
	again, err := h.svc.CheckAnswer(ctx, actor, view.AttemptID, mc, pick(right))
	if err != nil {
		t.Fatalf("second check: %v", err)
	}
	if again.Correct {
		t.Fatal("a checked answer must stay locked")
	}

	// A save and the submit cannot change it either.
	if err := h.svc.SaveExamProgress(ctx, actor, view.AttemptID, map[string]any{mc.String(): pick(right)}); err != nil {
		t.Fatalf("save: %v", err)
	}
	result, err := h.svc.SubmitExam(ctx, actor, view.AttemptID, map[string]any{mc.String(): pick(right)})
	if err != nil {
		t.Fatalf("submit: %v", err)
	}
	if result.Score != 0 || result.Mode != entity.ModePractice {
		t.Fatalf("result = score %v mode %q, want 0 in practice", result.Score, result.Mode)
	}
}

func TestPractice_ResumeShowsCheckedAnswers(t *testing.T) {
	h := newHarness(t)
	exam := h.seedPublishedExam(t)
	mc, _ := h.questionIDs(exam)
	right, _ := h.answerIDs(mc)
	actor := student()
	ctx := context.Background()

	view, _ := h.svc.StartExamWithOptions(ctx, actor, exam.ID, StartOptions{Mode: "practice"})
	if _, err := h.svc.CheckAnswer(ctx, actor, view.AttemptID, mc, pick(right)); err != nil {
		t.Fatalf("check: %v", err)
	}
	resumed, err := h.svc.StartExam(ctx, actor, exam.ID)
	if err != nil {
		t.Fatalf("resume: %v", err)
	}
	if resumed.AttemptID != view.AttemptID || len(resumed.Checked) != 1 || !resumed.Checked[0].Correct {
		t.Fatalf("resumed = %+v", resumed)
	}
}

func TestPractice_ShortAnswerRevealsAcceptedText(t *testing.T) {
	h := newHarness(t)
	exam := h.seedPublishedExam(t)
	_, short := h.questionIDs(exam)
	actor := student()
	ctx := context.Background()

	view, _ := h.svc.StartExamWithOptions(ctx, actor, exam.ID, StartOptions{Mode: "practice"})
	res, err := h.svc.CheckAnswer(ctx, actor, view.AttemptID, short, map[string]any{"text": "Lyon"})
	if err != nil {
		t.Fatalf("check: %v", err)
	}
	if res.Correct || len(res.CorrectTexts) != 1 || res.CorrectTexts[0] != "Paris" {
		t.Fatalf("check = %+v", res)
	}
}

func TestCheck_RejectedOutsidePractice(t *testing.T) {
	h := newHarness(t)
	exam := h.seedPublishedExam(t)
	mc, _ := h.questionIDs(exam)
	right, _ := h.answerIDs(mc)
	actor := student()
	ctx := context.Background()

	view, _ := h.svc.StartExam(ctx, actor, exam.ID)
	_, err := h.svc.CheckAnswer(ctx, actor, view.AttemptID, mc, pick(right))
	var appErr *apperror.AppError
	if !errors.As(err, &appErr) || appErr.Code != "INVALID_ATTEMPT_STATE" {
		t.Fatalf("err = %v, want INVALID_ATTEMPT_STATE", err)
	}
}

func TestCheck_NeedsAnAnswer(t *testing.T) {
	h := newHarness(t)
	exam := h.seedPublishedExam(t)
	mc, _ := h.questionIDs(exam)
	actor := student()
	ctx := context.Background()

	view, _ := h.svc.StartExamWithOptions(ctx, actor, exam.ID, StartOptions{Mode: "practice"})
	if _, err := h.svc.CheckAnswer(ctx, actor, view.AttemptID, mc, map[string]any{"selected": []any{}}); err == nil {
		t.Fatal("an empty answer must be rejected")
	}
}

func TestPractice_NotRanked(t *testing.T) {
	h := newHarness(t)
	ranking := &fakeRanking{}
	h.svc.ranking = ranking
	exam := h.seedPublishedExam(t)
	ctx := context.Background()

	p := student()
	pv, _ := h.svc.StartExamWithOptions(ctx, p, exam.ID, StartOptions{Mode: "practice"})
	if _, err := h.svc.SubmitExam(ctx, p, pv.AttemptID, nil); err != nil {
		t.Fatalf("submit practice: %v", err)
	}
	if ranking.recorded != 0 {
		t.Fatalf("practice reached the ranking %d times", ranking.recorded)
	}

	e := student()
	ev, _ := h.svc.StartExam(ctx, e, exam.ID)
	if _, err := h.svc.SubmitExam(ctx, e, ev.AttemptID, nil); err != nil {
		t.Fatalf("submit exam: %v", err)
	}
	if ranking.recorded != 1 {
		t.Fatalf("exam recorded %d times, want 1", ranking.recorded)
	}
}

func TestStart_UntimedOnlyInPractice(t *testing.T) {
	h := newHarness(t)
	exam := h.seedPublishedExam(t)
	ctx := context.Background()

	if _, err := h.svc.StartExamWithOptions(ctx, student(), exam.ID, StartOptions{Untimed: true}); err == nil {
		t.Fatal("an untimed exam-mode sitting must be rejected")
	}
	view, err := h.svc.StartExamWithOptions(ctx, student(), exam.ID, StartOptions{Mode: "practice", Untimed: true})
	if err != nil {
		t.Fatalf("start: %v", err)
	}
	if view.Timed || view.ExpiresAt != nil || view.RemainingSeconds != nil {
		t.Fatalf("untimed view = timed %v expires %v", view.Timed, view.ExpiresAt)
	}
}

func TestStart_RejectsUnknownMode(t *testing.T) {
	h := newHarness(t)
	exam := h.seedPublishedExam(t)
	if _, err := h.svc.StartExamWithOptions(context.Background(), student(), exam.ID, StartOptions{Mode: "quiz"}); err == nil {
		t.Fatal("an unknown mode must be rejected")
	}
}

func TestExcludeOld_LeavesOutUntaggedQuestions(t *testing.T) {
	h := newHarness(t)
	ranking := &fakeRanking{}
	h.svc.ranking = ranking
	exam := h.seedPublishedExam(t)
	mc, short := h.questionIDs(exam)
	right, _ := h.answerIDs(mc)
	// Only the multiple choice question is in the new curriculum.
	h.exams.questions[mc].Question.Chapter = ptrStr("Grade 9 Unit 1: Numbers")
	actor := student()
	ctx := context.Background()

	view, err := h.svc.StartExamWithOptions(ctx, actor, exam.ID, StartOptions{ExcludeOld: true})
	if err != nil {
		t.Fatalf("start: %v", err)
	}
	if len(view.Questions) != 1 || view.Questions[0].QuestionID != mc || view.TotalMarks != 5 || view.IncludeOld {
		t.Fatalf("view = %d questions, total %d, include_old %v", len(view.Questions), view.TotalMarks, view.IncludeOld)
	}

	res, err := h.svc.SubmitExam(ctx, actor, view.AttemptID, map[string]any{
		mc.String():    pick(right),
		short.String(): map[string]any{"text": "Paris"},
	})
	if err != nil {
		t.Fatalf("submit: %v", err)
	}
	// Out of 5 marks, not 8; the pass mark shrinks from 5/8 to 4/5.
	if res.TotalMarks != 5 || res.Score != 5 || res.PassMarks != 4 || !res.Passed || len(res.Feedback) != 1 {
		t.Fatalf("result = %+v", res)
	}
	if ranking.recorded != 0 {
		t.Fatal("a trimmed sitting must not be ranked")
	}
}

func TestExcludeOld_NeedsNewCurriculumQuestions(t *testing.T) {
	h := newHarness(t)
	exam := h.seedPublishedExam(t)
	if _, err := h.svc.StartExamWithOptions(context.Background(), student(), exam.ID, StartOptions{ExcludeOld: true}); err == nil {
		t.Fatal("an exam with only old questions cannot drop them all")
	}
}
