package postgres

import (
	"context"
	"os"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/repository"
	"github.com/Bereke1t2/Memere/memere-backend/internal/usecase/exam"
)

// TestOldCurriculumChaptersAndTagUpdate checks that old-curriculum questions
// (no unit, an old unit) build their own chapter exams, and that re-reading a
// file with "update tags" fills in old units on questions imported without
// them. Like the other chapter test it WRITES rows, so it needs
// TEST_DATABASE_URL pointing at a throwaway database.
func TestOldCurriculumChaptersAndTagUpdate(t *testing.T) {
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL not set; skipping write-heavy integration test")
	}
	ctx := context.Background()
	pool, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Skipf("cannot create pool: %v", err)
	}
	defer pool.Close()
	if err := pool.Ping(ctx); err != nil {
		t.Skipf("database unreachable: %v", err)
	}

	examRepo := NewExamRepo(pool)
	svc := exam.NewService(examRepo, nil, NewCourseRepo(pool), nil, nil, NewTxManager(pool), nil, nil).
		WithQuestionRepo(NewQuestionRepo(pool)).
		WithBankRepo(examRepo)
	admin := &exam.Actor{UserID: uuid.New(), Role: entity.RoleAdmin}
	subject := "Maths-" + uuid.NewString()[:8]
	group := repository.ChapterGroup{Subject: subject, Grade: 12}
	run := uuid.NewString()[:8]
	str := func(s string) *string { return &s }

	q := func(text, chapter, old string, opts ...string) exam.AddInlineQuestionInput {
		answers := make([]exam.InlineAnswerInput, len(opts))
		for i, o := range opts {
			answers[i] = exam.InlineAnswerInput{Text: o, IsCorrect: i == 0, OrderIndex: i}
		}
		in := exam.AddInlineQuestionInput{Text: text + " [" + run + "]", Marks: 1, Answers: answers}
		if chapter != "" {
			in.Chapter = str(chapter)
		}
		if old != "" {
			in.OldChapter = str(old)
		}
		return in
	}
	doc := func(title string, qs ...exam.AddInlineQuestionInput) exam.ImportExamInput {
		return exam.ImportExamInput{
			Exam:      exam.CreateExamInput{Title: title, Subject: subject, Grade: 12, DurationMinutes: 30},
			Questions: qs,
		}
	}
	chapterExams := func() map[string]*entity.Exam {
		t.Helper()
		list, err := examRepo.ListChapterExams(ctx, group)
		if err != nil {
			t.Fatalf("ListChapterExams: %v", err)
		}
		out := map[string]*entity.Exam{}
		for _, e := range list {
			if e.IsPublished {
				out[*e.Chapter] = e
			}
		}
		return out
	}
	count := func(e *entity.Exam) int {
		t.Helper()
		links, err := examRepo.ListQuestions(ctx, e.ID)
		if err != nil {
			t.Fatalf("ListQuestions: %v", err)
		}
		return len(links)
	}

	newQ := q("Solve x+1=2", "Grade 9 Unit 1: Equations", "Grade 10 Unit 2", "1", "2", "3")
	oldQ := q("What is a matrix?", "", "Grade 12 Unit 1", "A table", "A number")
	bareQ := q("Old question with no unit?", "", "", "Yes", "No")

	examA, _, err := svc.ImportExam(ctx, admin, doc("Paper A", newQ, oldQ, bareQ))
	if err != nil {
		t.Fatalf("import A: %v", err)
	}
	if _, err := svc.PublishExam(ctx, admin, examA.ID); err != nil {
		t.Fatalf("publish A: %v", err)
	}
	ch := chapterExams()
	oldName := entity.OldChapterPrefix + "Grade 12 Unit 1"
	if len(ch) != 2 || ch["Grade 9 Unit 1: Equations"] == nil || ch[oldName] == nil {
		t.Fatalf("want the new unit and one old-curriculum chapter, got %v", keys(ch))
	}
	if c := count(ch[oldName]); c != 1 {
		t.Fatalf("old chapter has %d questions, want 1", c)
	}

	// The old unit reaches grading (and so results and downloads).
	tree, err := examRepo.GetExamWithQuestions(ctx, examA.ID)
	if err != nil {
		t.Fatalf("GetExamWithQuestions: %v", err)
	}
	found := false
	for _, qa := range tree.Questions {
		if qa.Question.OldChapter != nil && *qa.Question.OldChapter == "Grade 12 Unit 1" {
			found = true
		}
	}
	if !found {
		t.Fatal("old chapter not read back with the exam's questions")
	}

	// Paper B was imported before old units were kept: no old tags.
	untagged := q("What is a determinant?", "", "", "A number", "A table")
	examB, _, err := svc.ImportExam(ctx, admin, doc("Paper B", untagged))
	if err != nil {
		t.Fatalf("import B: %v", err)
	}
	if _, err := svc.PublishExam(ctx, admin, examB.ID); err != nil {
		t.Fatalf("publish B: %v", err)
	}
	if c := count(chapterExams()[oldName]); c != 1 {
		t.Fatalf("untagged question must not join, old chapter has %d", c)
	}

	// Re-reading the file with old units fills them in and rebuilds chapters.
	// Reordered options still match; different options do not.
	tagged := q("What is a determinant?", "", "Grade 12 Unit 1", "A table", "A number")
	stranger := q("What is a determinant?", "", "Grade 12 Unit 1", "A vector", "A number")
	report, err := svc.UpdateImportTags(ctx, admin, doc("Paper B", tagged, stranger))
	if err != nil {
		t.Fatalf("update tags: %v", err)
	}
	if report.Tagged != 2 || report.Matched != 1 || report.Updated != 1 || len(report.Unmatched) != 1 || report.Unmatched[0] != 1 {
		t.Fatalf("report = %+v", report)
	}
	if c := count(chapterExams()[oldName]); c != 2 {
		t.Fatalf("old chapter has %d questions after tag update, want 2", c)
	}
}
