package exam

import (
	"context"
	"fmt"
	"sort"
	"strings"

	"github.com/google/uuid"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
	"github.com/Bereke1t2/Memere/memere-backend/pkg/apperror"
)

// Duplicate-import detection.
//
// A question in an upload counts as "already added" when a live, hand-authored
// exam in the same destination (the same course, or the standalone pool) holds a
// question with the same text AND the same set of option texts. Text is compared
// after trimming, collapsing whitespace and lower-casing; option order and which
// option is marked correct are ignored, so a re-upload with a fixed answer key
// still counts as the same question. Comparing options as well as the stem
// matters: stems like "Which of the following is correct?" repeat across
// unrelated questions.
//
// Chapter exams are never reported, since every question in them also lives in
// a source exam.

// DuplicateQuestion is one question of the upload that already exists. Index is
// its 0-based position in the file.
type DuplicateQuestion struct {
	Index     int
	ExamID    uuid.UUID
	ExamTitle string
}

// DuplicateExam is an existing exam that holds some of the uploaded questions.
type DuplicateExam struct {
	ID               uuid.UUID
	Title            string
	MatchedQuestions int
}

// DuplicateReport says how much of an upload is already on the platform.
// AllDuplicate is true when every question in the file already exists, which
// blocks the import.
type DuplicateReport struct {
	TotalQuestions int
	Duplicates     []DuplicateQuestion
	Exams          []DuplicateExam
	AllDuplicate   bool
}

// CheckImportDuplicates reports which questions of an import already exist,
// without writing anything. The actor must be allowed to import into the
// document's destination, so the report never describes a course they cannot
// author in.
func (s *Service) CheckImportDuplicates(ctx context.Context, actor *Actor, in ImportExamInput) (*DuplicateReport, error) {
	if err := s.authorizeExamScope(ctx, actor, in.Exam.CourseID); err != nil {
		return nil, err
	}
	return s.findDuplicates(ctx, in.Exam.CourseID, in.Questions)
}

func (s *Service) findDuplicates(ctx context.Context, courseID *uuid.UUID, questions []AddInlineQuestionInput) (*DuplicateReport, error) {
	report := &DuplicateReport{TotalQuestions: len(questions)}
	if s.bank == nil || len(questions) == 0 {
		return report, nil
	}

	texts := make([]string, len(questions))
	for i, q := range questions {
		texts[i] = q.Text
	}
	matches, err := s.bank.FindQuestionsMatchingText(ctx, courseID, texts)
	if err != nil {
		return nil, err
	}
	if len(matches) == 0 {
		return report, nil
	}

	ids := make([]uuid.UUID, 0, len(matches))
	seenID := map[uuid.UUID]bool{}
	for _, m := range matches {
		if !seenID[m.QuestionID] {
			seenID[m.QuestionID] = true
			ids = append(ids, m.QuestionID)
		}
	}
	answers, err := s.bank.ListAnswersByQuestions(ctx, ids)
	if err != nil {
		return nil, err
	}

	// Matches arrive ordered by input index then oldest exam, so the first
	// confirmed match per question names the exam it was originally added in.
	matched := map[int]bool{}
	examCounts := map[uuid.UUID]*DuplicateExam{}
	var examOrder []uuid.UUID
	for _, m := range matches {
		if m.InputIndex < 0 || m.InputIndex >= len(questions) || matched[m.InputIndex] {
			continue
		}
		if optionSetKey(inlineOptionTexts(questions[m.InputIndex].Answers)) != optionSetKey(entityOptionTexts(answers[m.QuestionID])) {
			continue
		}
		matched[m.InputIndex] = true
		report.Duplicates = append(report.Duplicates, DuplicateQuestion{
			Index: m.InputIndex, ExamID: m.ExamID, ExamTitle: m.ExamTitle,
		})
		de := examCounts[m.ExamID]
		if de == nil {
			de = &DuplicateExam{ID: m.ExamID, Title: m.ExamTitle}
			examCounts[m.ExamID] = de
			examOrder = append(examOrder, m.ExamID)
		}
		de.MatchedQuestions++
	}

	sort.Slice(report.Duplicates, func(i, j int) bool {
		return report.Duplicates[i].Index < report.Duplicates[j].Index
	})
	for _, id := range examOrder {
		report.Exams = append(report.Exams, *examCounts[id])
	}
	sort.SliceStable(report.Exams, func(i, j int) bool {
		return report.Exams[i].MatchedQuestions > report.Exams[j].MatchedQuestions
	})
	report.AllDuplicate = len(report.Duplicates) == len(questions)
	return report, nil
}

// duplicateImportError is the 409 returned when every question of an import
// already exists. It names the exam(s) holding them so the author can find it.
func duplicateImportError(r *DuplicateReport) error {
	titles := make([]string, 0, len(r.Exams))
	exams := make([]map[string]any, 0, len(r.Exams))
	for _, e := range r.Exams {
		titles = append(titles, fmt.Sprintf("%q", e.Title))
		exams = append(exams, map[string]any{
			"id": e.ID, "title": e.Title, "matched_questions": e.MatchedQuestions,
		})
	}
	msg := "every question in this file has already been added"
	if len(titles) > 0 {
		msg += " (in " + strings.Join(titles, ", ") + ")"
	}
	err := apperror.Conflict(msg, nil)
	err.Details = map[string]any{"existing_exams": exams}
	return err
}

// authorizeExamScope checks the actor may create an exam in the destination:
// an admin for the standalone pool, the course's teacher (or an admin) for a
// course. It mirrors the check at the top of CreateExam.
func (s *Service) authorizeExamScope(ctx context.Context, actor *Actor, courseID *uuid.UUID) error {
	if !actor.isTeacherOrAdmin() {
		return apperror.Forbidden("only teachers may create exams", nil)
	}
	if courseID == nil {
		if !actor.isAdmin() {
			return apperror.Forbidden("only an admin may create a standalone exam", nil)
		}
		return nil
	}
	_, err := s.loadOwnedCourse(ctx, actor, *courseID)
	return err
}

// normText is the Go-side text normalization: trim, collapse whitespace runs to
// one space, lower-case. It is used for option texts and chapter names.
func normText(s string) string {
	return strings.ToLower(strings.Join(strings.Fields(s), " "))
}

// optionSetKey is an order-independent key for a set of option texts.
func optionSetKey(texts []string) string {
	norm := make([]string, len(texts))
	for i, t := range texts {
		norm[i] = normText(t)
	}
	sort.Strings(norm)
	return strings.Join(norm, "\x1f")
}

func inlineOptionTexts(in []InlineAnswerInput) []string {
	out := make([]string, len(in))
	for i, a := range in {
		out[i] = a.Text
	}
	return out
}

func entityOptionTexts(in []*entity.Answer) []string {
	out := make([]string, len(in))
	for i, a := range in {
		out[i] = a.Text
	}
	return out
}

// questionFingerprint identifies a question by its normalized text and option
// set, the same notion of "the same question" the duplicate check uses.
func questionFingerprint(text string, options []string) string {
	return normText(text) + "\x1e" + optionSetKey(options)
}
