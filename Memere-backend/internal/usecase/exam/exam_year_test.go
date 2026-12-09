package exam

import (
	"context"
	"testing"

	"github.com/Bereke1t2/Memere/memere-backend/pkg/apperror"
)

func intPtr(n int) *int { return &n }

func TestCreateExam_Year(t *testing.T) {
	h := newHarness(t)
	ctx := context.Background()
	base := CreateExamInput{Subject: "Mathematics", Grade: 12, DurationMinutes: 60, PassMarks: 1}

	in := base
	in.Title = "Mathematics EUEE 2015 E.C. — Natural Science"
	e, err := h.svc.CreateExam(ctx, admin(), in)
	if err != nil {
		t.Fatal(err)
	}
	if e.Year == nil || *e.Year != 2015 {
		t.Fatalf("year guessed from title = %v, want 2015", e.Year)
	}

	in = base
	in.Title = "Mathematics EUEE 2015 E.C."
	in.Year = intPtr(2016) // an explicit year wins over the title
	if e, err = h.svc.CreateExam(ctx, admin(), in); err != nil || e.Year == nil || *e.Year != 2016 {
		t.Fatalf("explicit year: got %v, %v", e, err)
	}

	in.Year = intPtr(0) // 0 means "no year", even when the title has one
	if e, err = h.svc.CreateExam(ctx, admin(), in); err != nil || e.Year != nil {
		t.Fatalf("year 0 should leave it unset, got %v, %v", e.Year, err)
	}

	in.Year = intPtr(1800)
	if _, err = h.svc.CreateExam(ctx, admin(), in); !apperror.IsCode(err, "VALIDATION_ERROR") {
		t.Fatalf("out-of-range year should fail validation, got %v", err)
	}
}

func TestUpdateExam_Year(t *testing.T) {
	h := newHarness(t)
	ctx := context.Background()
	actor := admin()
	e, err := h.svc.CreateExam(ctx, actor, CreateExamInput{
		Title: "2018 Biology First Round", Subject: "Biology", Grade: 12, DurationMinutes: 60, PassMarks: 1,
	})
	if err != nil {
		t.Fatal(err)
	}
	if e.Year != nil {
		t.Fatalf("an unclear title should not get a year, got %d", *e.Year)
	}

	if e, err = h.svc.UpdateExam(ctx, actor, e.ID, UpdateExamInput{Year: intPtr(2018)}); err != nil || e.Year == nil || *e.Year != 2018 {
		t.Fatalf("set year: got %v, %v", e, err)
	}
	// Other edits keep the year.
	title := "2018 Biology First Round (online)"
	if e, err = h.svc.UpdateExam(ctx, actor, e.ID, UpdateExamInput{Title: &title}); err != nil || e.Year == nil || *e.Year != 2018 {
		t.Fatalf("year lost on another edit: got %v, %v", e, err)
	}
	if e, err = h.svc.UpdateExam(ctx, actor, e.ID, UpdateExamInput{Year: intPtr(0)}); err != nil || e.Year != nil {
		t.Fatalf("clear year: got %v, %v", e, err)
	}
}
