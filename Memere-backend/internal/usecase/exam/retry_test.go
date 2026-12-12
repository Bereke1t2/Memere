package exam

import (
	"context"
	"testing"

	"github.com/google/uuid"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
)

// sitAndMissShort sits the seeded exam, gets the multiple choice question
// right and the short answer one wrong, and returns the graded attempt id.
func sitAndMissShort(t *testing.T, h *harness, actor *Actor, examID, mc, short, right uuid.UUID) uuid.UUID {
	t.Helper()
	ctx := context.Background()
	view, err := h.svc.StartExamWithOptions(ctx, actor, examID, StartOptions{})
	if err != nil {
		t.Fatalf("start: %v", err)
	}
	if _, err := h.svc.SubmitExam(ctx, actor, view.AttemptID, map[string]any{
		mc.String():    pick(right),
		short.String(): map[string]any{"text": "definitely wrong"},
	}); err != nil {
		t.Fatalf("submit: %v", err)
	}
	return view.AttemptID
}

func TestRetryWrong_OnlyMissedQuestionsAsPractice(t *testing.T) {
	h := newHarness(t)
	ranking := &fakeRanking{}
	h.svc.ranking = ranking
	exam := h.seedPublishedExam(t)
	mc, short := h.questionIDs(exam)
	right, _ := h.answerIDs(mc)
	actor := student()
	ctx := context.Background()
	first := sitAndMissShort(t, h, actor, exam.ID, mc, short, right)
	ranked := ranking.recorded

	view, err := h.svc.StartExamWithOptions(ctx, actor, exam.ID, StartOptions{RetryWrongFrom: &first})
	if err != nil {
		t.Fatalf("retry: %v", err)
	}
	if len(view.Questions) != 1 || view.Questions[0].QuestionID != short || view.Mode != entity.ModePractice || view.TotalMarks != 3 {
		t.Fatalf("retry view = %d questions, mode %q, total %d", len(view.Questions), view.Mode, view.TotalMarks)
	}
	res, err := h.svc.SubmitExam(ctx, actor, view.AttemptID, map[string]any{short.String(): map[string]any{"text": "Paris"}})
	if err != nil {
		t.Fatalf("submit retry: %v", err)
	}
	if !res.Retry || res.TotalMarks != 3 || len(res.Feedback) != 1 {
		t.Fatalf("retry result = %+v", res)
	}
	if ranking.recorded != ranked {
		t.Fatal("a retry must not be ranked")
	}
}

func TestRetryWrong_Rejections(t *testing.T) {
	h := newHarness(t)
	exam := h.seedPublishedExam(t)
	other := h.seedPublishedExam(t)
	mc, short := h.questionIDs(exam)
	right, _ := h.answerIDs(mc)
	actor := student()
	ctx := context.Background()
	first := sitAndMissShort(t, h, actor, exam.ID, mc, short, right)

	if _, err := h.svc.StartExamWithOptions(ctx, actor, other.ID, StartOptions{RetryWrongFrom: &first}); err == nil {
		t.Fatal("an attempt of another exam cannot be retried here")
	}
	if _, err := h.svc.StartExamWithOptions(ctx, student(), exam.ID, StartOptions{RetryWrongFrom: &first}); err == nil {
		t.Fatal("another student's attempt cannot be retried")
	}
	if _, err := h.svc.StartExamWithOptions(ctx, nil, exam.ID, StartOptions{RetryWrongFrom: &first}); err == nil {
		t.Fatal("a guest cannot retry")
	}
}

func TestRetryWrong_NothingToRetry(t *testing.T) {
	h := newHarness(t)
	exam := h.seedPublishedExam(t)
	mc, short := h.questionIDs(exam)
	right, _ := h.answerIDs(mc)
	actor := student()
	ctx := context.Background()
	view, err := h.svc.StartExamWithOptions(ctx, actor, exam.ID, StartOptions{})
	if err != nil {
		t.Fatalf("start: %v", err)
	}
	if _, err := h.svc.SubmitExam(ctx, actor, view.AttemptID, map[string]any{
		mc.String():    pick(right),
		short.String(): map[string]any{"text": "Paris"},
	}); err != nil {
		t.Fatalf("submit: %v", err)
	}
	if _, err := h.svc.StartExamWithOptions(ctx, actor, exam.ID, StartOptions{RetryWrongFrom: &view.AttemptID}); err == nil {
		t.Fatal("a perfect attempt has nothing to retry")
	}
}

func TestResult_CarriesUnitAndStart(t *testing.T) {
	h := newHarness(t)
	exam := h.seedPublishedExam(t)
	mc, short := h.questionIDs(exam)
	right, _ := h.answerIDs(mc)
	h.exams.questions[mc].Question.Chapter = ptrStr("Grade 11 Unit 2: Sets")
	actor := student()
	attempt := sitAndMissShort(t, h, actor, exam.ID, mc, short, right)
	res, err := h.svc.GetExamResult(context.Background(), actor, attempt)
	if err != nil {
		t.Fatalf("result: %v", err)
	}
	if res.StartedAt.IsZero() || res.Retry {
		t.Fatalf("started %v retry %v", res.StartedAt, res.Retry)
	}
	for _, f := range res.Feedback {
		if f.QuestionID == mc && (f.Chapter == nil || *f.Chapter != "Grade 11 Unit 2: Sets") {
			t.Fatalf("mc chapter = %v", f.Chapter)
		}
	}
}
