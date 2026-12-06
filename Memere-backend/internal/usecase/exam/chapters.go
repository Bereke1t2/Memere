package exam

import (
	"context"
	"fmt"
	"math"
	"regexp"
	"strings"

	"github.com/google/uuid"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/repository"
	"github.com/Bereke1t2/Memere/memere-backend/pkg/apperror"
)

// Chapter exams.
//
// Every question may carry an optional chapter tag. For each group (one course
// or the standalone pool, one subject, one grade) the platform keeps one exam
// per chapter holding every chapter-tagged question from the group's PUBLISHED,
// hand-authored exams. Only published sources count, so a draft never leaks to
// students through a chapter exam, which is what makes it safe to publish
// chapter exams automatically.
//
// A chapter exam is rebuilt whenever something that feeds it changes: a source
// exam is published, unpublished, deleted or re-grouped, or one of its
// questions is added, edited, removed or reordered. The rebuild:
//
//   - creates the chapter exam the first time a chapter has questions, and
//     publishes it;
//   - adds, removes and re-orders links so the exam holds exactly the current
//     questions, in source order (oldest exam first), with each question's
//     marks from its source exam;
//   - skips a question whose text and options repeat one already in the
//     chapter, so a question imported twice is not asked twice;
//   - unpublishes a chapter exam left with no questions, and publishes it again
//     once it has questions.
//
// The duration follows the question count on every sync (minutes per question
// by subject). Pass marks are set on creation and then left to the author,
// except that pass marks are lowered when the total drops below them.

// chapterMinutesPerQuestion sizes a chapter exam's timer by subject. Keep it
// in step with migration 0030.
func chapterMinutesPerQuestion(subject string) float64 {
	s := strings.ToLower(subject)
	switch {
	case strings.Contains(s, "math"):
		return 2.5
	case strings.Contains(s, "physic"), strings.Contains(s, "chem"):
		return 2
	case strings.Contains(s, "english"):
		return 1
	default:
		return 1.5
	}
}

// errChapterExamManaged rejects hand edits to a chapter exam's question set.
func errChapterExamManaged() error {
	return apperror.Conflict("this is an automatic chapter exam: its questions come from the published exams of its subject, so edit them there", nil)
}

func isChapterExam(e *entity.Exam) bool { return e != nil && e.Chapter != nil }

// chapterGroupOf returns the group a hand-authored exam feeds.
func chapterGroupOf(e *entity.Exam) repository.ChapterGroup {
	return repository.ChapterGroup{CourseID: e.CourseID, Subject: strings.TrimSpace(e.Subject), Grade: e.Grade}
}

func groupKey(g repository.ChapterGroup) string {
	course := "-"
	if g.CourseID != nil {
		course = g.CourseID.String()
	}
	return fmt.Sprintf("%s|%s|%d", course, normText(g.Subject), g.Grade)
}

// resyncChapters rebuilds the chapter exams of every group the given exams
// feed, once per group. Chapter exams themselves are skipped. Call it inside the
// transaction that made the change, so a failed rebuild rolls the change back.
func (s *Service) resyncChapters(ctx context.Context, exams ...*entity.Exam) error {
	if s.bank == nil || s.questions == nil {
		return nil
	}
	done := map[string]bool{}
	for _, e := range exams {
		if e == nil || isChapterExam(e) {
			continue
		}
		g := chapterGroupOf(e)
		if g.Subject == "" || done[groupKey(g)] {
			continue
		}
		done[groupKey(g)] = true
		if err := s.syncChapterGroup(ctx, g); err != nil {
			return err
		}
	}
	return nil
}

type chapterBucket struct {
	display string
	items   []repository.ChapterSourceQuestion
}

// syncChapterGroup brings every chapter exam of one group in line with the
// group's current chapter-tagged questions.
func (s *Service) syncChapterGroup(ctx context.Context, g repository.ChapterGroup) error {
	sources, err := s.bank.ListChapterSourceQuestions(ctx, g)
	if err != nil {
		return err
	}

	ids := make([]uuid.UUID, 0, len(sources))
	for _, q := range sources {
		ids = append(ids, q.QuestionID)
	}
	answers, err := s.bank.ListAnswersByQuestions(ctx, ids)
	if err != nil {
		return err
	}

	// Bucket by normalized chapter name, keeping first-seen order and spelling.
	buckets := map[string]*chapterBucket{}
	var order []string
	seenID := map[string]map[uuid.UUID]bool{}
	seenFP := map[string]map[string]bool{}
	for _, q := range sources {
		key := normText(q.Chapter)
		if key == "" {
			continue
		}
		b := buckets[key]
		if b == nil {
			b = &chapterBucket{display: strings.Join(strings.Fields(q.Chapter), " ")}
			buckets[key] = b
			order = append(order, key)
			seenID[key] = map[uuid.UUID]bool{}
			seenFP[key] = map[string]bool{}
		}
		fp := questionFingerprint(q.Text, entityOptionTexts(answers[q.QuestionID]))
		if seenID[key][q.QuestionID] || seenFP[key][fp] {
			continue
		}
		seenID[key][q.QuestionID] = true
		seenFP[key][fp] = true
		b.items = append(b.items, q)
	}

	existing, err := s.bank.ListChapterExams(ctx, g)
	if err != nil {
		return err
	}
	byKey := map[string]*entity.Exam{}
	for _, e := range existing {
		byKey[normText(*e.Chapter)] = e
	}

	for _, key := range order {
		b := buckets[key]
		ex := byKey[key]
		created := false
		if ex == nil {
			ex, err = s.createChapterExam(ctx, g, b)
			if err != nil {
				return err
			}
			created = true
		}
		delete(byKey, key)
		if err := s.applyChapterQuestions(ctx, ex, b.items, created); err != nil {
			return err
		}
	}
	// Chapters that no longer have any questions.
	for _, ex := range existing {
		if _, still := byKey[normText(*ex.Chapter)]; still {
			if err := s.applyChapterQuestions(ctx, ex, nil, false); err != nil {
				return err
			}
		}
	}
	return nil
}

func (s *Service) createChapterExam(ctx context.Context, g repository.ChapterGroup, b *chapterBucket) (*entity.Exam, error) {
	chapter := truncateRunes(b.display, 150)
	ex := &entity.Exam{
		CourseID:        g.CourseID,
		Title:           chapterExamTitle(g, chapter),
		Subject:         g.Subject,
		Grade:           g.Grade,
		DurationMinutes: chapterDuration(g.Subject, len(b.items)),
		Chapter:         &chapter,
	}
	if err := s.exams.Create(ctx, ex); err != nil {
		return nil, err
	}
	return ex, nil
}

// applyChapterQuestions makes the exam's links match items exactly, then
// re-derives the header. created marks an exam made in this sync.
func (s *Service) applyChapterQuestions(ctx context.Context, ex *entity.Exam, items []repository.ChapterSourceQuestion, created bool) error {
	links, err := s.exams.ListQuestions(ctx, ex.ID)
	if err != nil {
		return err
	}
	current := make(map[uuid.UUID]*entity.ExamQuestion, len(links))
	for _, l := range links {
		current[l.QuestionID] = l
	}
	want := make(map[uuid.UUID]bool, len(items))
	for _, it := range items {
		want[it.QuestionID] = true
	}

	for _, l := range links {
		if !want[l.QuestionID] {
			if err := s.exams.RemoveQuestion(ctx, ex.ID, l.QuestionID); err != nil {
				return err
			}
		}
	}
	total := 0
	for i, it := range items {
		total += it.Marks
		if l := current[it.QuestionID]; l != nil {
			if l.OrderIndex != i || l.Marks != it.Marks {
				l.OrderIndex, l.Marks = i, it.Marks
				if err := s.exams.UpdateQuestionLink(ctx, l); err != nil {
					return err
				}
			}
			continue
		}
		if err := s.exams.AddQuestion(ctx, &entity.ExamQuestion{
			ExamID: ex.ID, QuestionID: it.QuestionID, OrderIndex: i, Marks: it.Marks,
		}); err != nil {
			return err
		}
	}

	before := *ex
	ex.TotalMarks = total
	switch {
	case len(items) == 0:
		ex.IsPublished = false
	case created || len(links) == 0:
		ex.IsPublished = true
	}
	if created || ex.PassMarks > total {
		ex.PassMarks = (total + 1) / 2
	}
	if len(items) > 0 {
		ex.DurationMinutes = chapterDuration(ex.Subject, len(items))
	}
	if ex.TotalMarks == before.TotalMarks && ex.IsPublished == before.IsPublished &&
		ex.PassMarks == before.PassMarks && ex.DurationMinutes == before.DurationMinutes && !created {
		return nil
	}
	return s.exams.Update(ctx, ex)
}

// chapterNamesGrade matches a chapter name that states its own grade, such as
// "Grade 10 Unit 3: Circles" from a national exam that tests grades 9 to 12.
var chapterNamesGrade = regexp.MustCompile(`(?i)^grade\s*\d+\b`)

func chapterExamTitle(g repository.ChapterGroup, chapter string) string {
	// The group's grade is the grade of the source exams. When the chapter names
	// its own grade, that is the one a student cares about, and repeating the
	// exam's grade in front of it ("Grade 12 · Grade 10 Unit 3") only confuses.
	if chapterNamesGrade.MatchString(strings.TrimSpace(chapter)) {
		return truncateRunes(fmt.Sprintf("%s · %s", g.Subject, chapter), maxExamTitleLen)
	}
	return truncateRunes(fmt.Sprintf("%s · Grade %d · %s", g.Subject, g.Grade, chapter), maxExamTitleLen)
}

func chapterDuration(subject string, questions int) int {
	m := int(math.Ceil(float64(questions) * chapterMinutesPerQuestion(subject)))
	if m < 1 {
		m = 1
	}
	return m
}

func truncateRunes(s string, n int) string {
	r := []rune(s)
	if len(r) <= n {
		return s
	}
	return strings.TrimSpace(string(r[:n]))
}

// ListExamSubjects summarizes the published exams per subject for the student
// exam hub, counting what the actor (nil for a guest) has completed.
func (s *Service) ListExamSubjects(ctx context.Context, actor *Actor, grade *int) ([]repository.ExamSubjectSummary, error) {
	if s.bank == nil {
		return []repository.ExamSubjectSummary{}, nil
	}
	var studentID *uuid.UUID
	if actor != nil {
		id := actor.UserID
		studentID = &id
	}
	return s.bank.ListPublishedSubjects(ctx, studentID, grade)
}
