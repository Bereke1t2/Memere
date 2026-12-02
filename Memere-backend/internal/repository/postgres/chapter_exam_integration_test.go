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
	"github.com/Bereke1t2/Memere/memere-backend/pkg/apperror"
)

// TestChapterExamsAndDuplicateImports drives the duplicate-import check and the
// chapter-exam sync end to end against a real database. It WRITES rows, so it
// only runs when TEST_DATABASE_URL points at a throwaway database (DB_HOST alone
// is not enough). Each run uses its own random subject, so runs do not collide.
func TestChapterExamsAndDuplicateImports(t *testing.T) {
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
	subject := "Biology-" + uuid.NewString()[:8]
	group := repository.ChapterGroup{Subject: subject, Grade: 12}

	str := func(s string) *string { return &s }
	// Duplicate detection is scoped to the destination (here the standalone
	// pool), not the subject, so every question text carries the run id to keep
	// earlier runs from counting as duplicates.
	run := uuid.NewString()[:8]
	q := func(text, chapter string, marks int, opts ...string) exam.AddInlineQuestionInput {
		answers := make([]exam.InlineAnswerInput, len(opts))
		for i, o := range opts {
			answers[i] = exam.InlineAnswerInput{Text: o, IsCorrect: i == 0, OrderIndex: i}
		}
		in := exam.AddInlineQuestionInput{Text: text + " [" + run + "]", Marks: marks, Answers: answers}
		if chapter != "" {
			in.Chapter = str(chapter)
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
			out[*e.Chapter] = e
		}
		return out
	}
	questionCount := func(e *entity.Exam) int {
		t.Helper()
		links, err := examRepo.ListQuestions(ctx, e.ID)
		if err != nil {
			t.Fatalf("ListQuestions: %v", err)
		}
		return len(links)
	}

	q1 := q("What is the powerhouse of the cell?", "Unit 1", 2, "Mitochondria", "Nucleus", "Ribosome")
	q2 := q("Which organelle makes proteins?", "unit  1", 1, "Ribosome", "Golgi", "Vacuole")
	q3 := q("What carries genetic information?", "Unit 2", 1, "DNA", "ATP", "Glucose")
	q4 := q("Untagged question?", "", 1, "Yes", "No")

	// 1. Import exam A. It is a draft, so no chapter exam exists yet.
	examA, n, err := svc.ImportExam(ctx, admin, doc("Paper A", q1, q2, q3, q4))
	if err != nil || n != 4 {
		t.Fatalf("import A: n=%d err=%v", n, err)
	}
	if got := chapterExams(); len(got) != 0 {
		t.Fatalf("draft exam must not feed chapter exams, got %d", len(got))
	}

	// 2. Publishing A builds "Unit 1" (q1 + q2, spelled two ways) and "Unit 2".
	if _, err := svc.PublishExam(ctx, admin, examA.ID); err != nil {
		t.Fatalf("publish A: %v", err)
	}
	ch := chapterExams()
	if len(ch) != 2 || ch["Unit 1"] == nil || ch["Unit 2"] == nil {
		t.Fatalf("want chapter exams Unit 1 and Unit 2, got %v", keys(ch))
	}
	if c := questionCount(ch["Unit 1"]); c != 2 || ch["Unit 1"].TotalMarks != 3 || !ch["Unit 1"].IsPublished {
		t.Fatalf("Unit 1: count=%d total=%d published=%v", c, ch["Unit 1"].TotalMarks, ch["Unit 1"].IsPublished)
	}
	if ch["Unit 1"].PassMarks > ch["Unit 1"].TotalMarks || ch["Unit 1"].DurationMinutes <= 0 {
		t.Fatalf("Unit 1 header invalid: %+v", ch["Unit 1"])
	}

	// 3. The same file again is blocked, check and import alike.
	report, err := svc.CheckImportDuplicates(ctx, admin, doc("Paper A again", q1, q2, q3, q4))
	if err != nil || !report.AllDuplicate || len(report.Duplicates) != 4 || len(report.Exams) != 1 || report.Exams[0].ID != examA.ID {
		t.Fatalf("full duplicate report wrong: %+v err=%v", report, err)
	}
	if _, _, err := svc.ImportExam(ctx, admin, doc("Paper A again", q1, q2, q3, q4)); apperror.CodeOf(err) != "CONFLICT" {
		t.Fatalf("re-import must be 409, got %v", err)
	}

	// Whitespace/case changes and reordered options still count as the same question.
	reworded := q("  what is the POWERHOUSE   of the cell? ", "Unit 1", 2, "ribosome", "Mitochondria", "nucleus")
	// Same stem, different options: a different question.
	otherOpts := q("Which organelle makes proteins?", "Unit 1", 1, "Lysosome", "Golgi", "Vacuole")
	q5 := q("Where does photosynthesis happen?", "Unit 2", 3, "Chloroplast", "Mitochondria")
	report, err = svc.CheckImportDuplicates(ctx, admin, doc("Paper B", reworded, otherOpts, q5))
	if err != nil || report.AllDuplicate || len(report.Duplicates) != 1 || report.Duplicates[0].Index != 0 {
		t.Fatalf("partial duplicate report wrong: %+v err=%v", report, err)
	}

	// 4. A partial overlap imports. Once published, the repeated question is not
	// asked twice in Unit 1.
	examB, _, err := svc.ImportExam(ctx, admin, doc("Paper B", reworded, otherOpts, q5))
	if err != nil {
		t.Fatalf("import B: %v", err)
	}
	if _, err := svc.PublishExam(ctx, admin, examB.ID); err != nil {
		t.Fatalf("publish B: %v", err)
	}
	ch = chapterExams()
	if c := questionCount(ch["Unit 1"]); c != 3 { // q1, q2, otherOpts
		t.Fatalf("Unit 1 should hold 3 questions after B, got %d", c)
	}
	if c := questionCount(ch["Unit 2"]); c != 2 || ch["Unit 2"].TotalMarks != 4 {
		t.Fatalf("Unit 2 should hold q3+q5 (4 marks), got %d / %d", c, ch["Unit 2"].TotalMarks)
	}

	// 5. Re-tagging a question moves it between chapter exams.
	authored, err := svc.GetExamForAuthoring(ctx, admin, examA.ID)
	if err != nil {
		t.Fatalf("authoring view: %v", err)
	}
	var q3ID uuid.UUID
	for _, aq := range authored.Questions {
		if aq.Text == q3.Text { // q3.Text already carries the run id
			q3ID = aq.ID
			if aq.Chapter == nil || *aq.Chapter != "Unit 2" {
				t.Fatalf("authoring view lost the chapter: %v", aq.Chapter)
			}
		}
	}
	if _, err := svc.UpdateExamQuestion(ctx, admin, examA.ID, q3ID, exam.UpdateExamQuestionInput{Chapter: str("Unit 1")}); err != nil {
		t.Fatalf("retag q3: %v", err)
	}
	ch = chapterExams()
	if questionCount(ch["Unit 1"]) != 4 || questionCount(ch["Unit 2"]) != 1 {
		t.Fatalf("retag not applied: unit1=%d unit2=%d", questionCount(ch["Unit 1"]), questionCount(ch["Unit 2"]))
	}

	// 6. A chapter exam's question set cannot be edited by hand.
	if _, err := svc.RemoveExamQuestion(ctx, admin, ch["Unit 2"].ID, uuid.New()); apperror.CodeOf(err) != "CONFLICT" {
		t.Fatalf("editing a chapter exam must be 409, got %v", err)
	}

	// 7. Deleting A drops its questions; B's copy of q1 takes its place.
	if err := svc.DeleteExam(ctx, admin, examA.ID); err != nil {
		t.Fatalf("delete A: %v", err)
	}
	ch = chapterExams()
	if c := questionCount(ch["Unit 1"]); c != 2 { // reworded q1 + otherOpts
		t.Fatalf("Unit 1 after deleting A: want 2, got %d", c)
	}
	// With A gone, its questions are no longer "already added".
	report, err = svc.CheckImportDuplicates(ctx, admin, doc("Paper A", q2, q3, q4))
	if err != nil || len(report.Duplicates) != 0 {
		t.Fatalf("deleted exam must not count as a duplicate: %+v err=%v", report, err)
	}

	// 8. Unpublishing the last source empties and hides every chapter exam.
	if _, err := svc.UnpublishExam(ctx, admin, examB.ID); err != nil {
		t.Fatalf("unpublish B: %v", err)
	}
	for name, e := range chapterExams() {
		if questionCount(e) != 0 || e.IsPublished || e.TotalMarks != 0 {
			t.Fatalf("%s should be empty and hidden: %+v", name, e)
		}
	}

	// 9. Publishing again brings them back without creating new exams.
	before := chapterExams()
	if _, err := svc.PublishExam(ctx, admin, examB.ID); err != nil {
		t.Fatalf("republish B: %v", err)
	}
	after := chapterExams()
	if len(after) != len(before) || after["Unit 1"].ID != before["Unit 1"].ID || !after["Unit 1"].IsPublished {
		t.Fatalf("republish should reuse and republish chapter exams")
	}

	// 10. The hub summary and the kind filter see one full exam (B) and two
	// chapter exams for this subject.
	grade := 12
	subjects, err := svc.ListExamSubjects(ctx, nil, &grade)
	if err != nil {
		t.Fatalf("ListExamSubjects: %v", err)
	}
	var found *repository.ExamSubjectSummary
	for i := range subjects {
		if subjects[i].Subject == subject {
			found = &subjects[i]
		}
	}
	if found == nil || found.FullExams != 1 || found.ChapterExams != 2 || found.CompletedExams != 0 {
		t.Fatalf("subject summary wrong: %+v", found)
	}
	isChapter := true
	chapterList, _, err := examRepo.List(ctx, repository.ExamFilter{Subject: &subject, IsChapter: &isChapter}, nil, 50)
	if err != nil || len(chapterList) != 2 {
		t.Fatalf("kind=chapter filter: got %d err=%v", len(chapterList), err)
	}
	isChapter = false
	fullList, _, err := examRepo.List(ctx, repository.ExamFilter{Subject: &subject, IsChapter: &isChapter}, nil, 50)
	if err != nil || len(fullList) != 1 || fullList[0].ID != examB.ID {
		t.Fatalf("kind=full filter: got %d err=%v", len(fullList), err)
	}
}

func keys(m map[string]*entity.Exam) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	return out
}
