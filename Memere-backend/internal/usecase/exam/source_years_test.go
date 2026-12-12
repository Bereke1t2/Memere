package exam

import (
	"context"
	"testing"
)

func TestSourceYears_OnChapterExamsOnly(t *testing.T) {
	h := newHarness(t)
	exam := h.seedPublishedExam(t)
	mc, short := h.questionIDs(exam)
	h.exams.years[mc] = 2015
	ctx := context.Background()

	// A year exam already says its year: no tags.
	view, err := h.svc.StartExamWithOptions(ctx, student(), exam.ID, StartOptions{})
	if err != nil {
		t.Fatalf("start: %v", err)
	}
	for _, q := range view.Questions {
		if q.SourceYear != nil {
			t.Fatalf("year exam question %s has a source year", q.QuestionID)
		}
	}

	h.exams.exams[exam.ID].Chapter = ptrStr("Grade 12 Unit 1: Sets")
	view, err = h.svc.StartExamWithOptions(ctx, student(), exam.ID, StartOptions{})
	if err != nil {
		t.Fatalf("start chapter: %v", err)
	}
	for _, q := range view.Questions {
		switch q.QuestionID {
		case mc:
			if q.SourceYear == nil || *q.SourceYear != 2015 {
				t.Fatalf("mc source year = %v", q.SourceYear)
			}
		case short:
			if q.SourceYear != nil {
				t.Fatal("a question with no year exam gets no year")
			}
		}
	}

	dl, err := h.svc.GetExamForDownload(ctx, student(), exam.ID)
	if err != nil {
		t.Fatalf("download: %v", err)
	}
	for _, q := range dl.Questions {
		if q.ID == mc && (q.SourceYear == nil || *q.SourceYear != 2015) {
			t.Fatalf("download mc source year = %v", q.SourceYear)
		}
	}
}
