package dto

import (
	"time"

	"github.com/google/uuid"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/repository"
	"github.com/Bereke1t2/Memere/memere-backend/internal/usecase/exam"
)

// CreateExamRequest is the body of POST /courses/:id/exams. The course id comes
// from the path.
type CreateExamRequest struct {
	// CourseID is read on the standalone POST /exams route only; on the nested
	// POST /courses/:id/exams route the course comes from the path and this is
	// ignored. A nil value on the standalone route creates a course-less exam.
	CourseID        *uuid.UUID `json:"course_id"`
	Title           string     `json:"title"`
	Subject         string     `json:"subject"`
	Grade           int        `json:"grade"`
	DurationMinutes int        `json:"duration_minutes"`
	PassMarks       int        `json:"pass_marks"`
	Instructions    *string    `json:"instructions"`
	// Year is the Ethiopian-calendar exam year. Omit it to guess from the
	// title; 0 leaves it unset.
	Year *int `json:"year"`
}

// UpdateExamRequest is the body of PUT /exams/:id.
type UpdateExamRequest struct {
	Title           *string `json:"title"`
	Subject         *string `json:"subject"`
	Grade           *int    `json:"grade"`
	DurationMinutes *int    `json:"duration_minutes"`
	PassMarks       *int    `json:"pass_marks"`
	Instructions    *string `json:"instructions"`
	// Year sets the Ethiopian-calendar exam year; 0 clears it.
	Year *int `json:"year"`
}

// AddExamQuestionRequest is the body of POST /exams/:id/questions. It can reference
// an existing question by id or create a new question inline.
type AddExamQuestionRequest struct {
	QuestionID  *uuid.UUID         `json:"question_id,omitempty"`
	Marks       int                `json:"marks"`
	OrderIndex  int                `json:"order_index"`
	Text        *string            `json:"text,omitempty"`
	Type        *string            `json:"type,omitempty"`
	Explanation *string            `json:"explanation,omitempty"`
	Subject     *string            `json:"subject,omitempty"`
	Topic       *string            `json:"topic,omitempty"`
	Chapter     *string            `json:"chapter,omitempty"`
	Answers     []AddAnswerRequest `json:"answers,omitempty"`
}

// SubmitExamRequest is the body of POST /exam-attempts/:id/submit.
type SubmitExamRequest struct {
	Answers map[string]any `json:"answers"`
}

// ExamResponse is the authoring-side view of an exam.
type ExamResponse struct {
	ID              uuid.UUID  `json:"id"`
	CourseID        *uuid.UUID `json:"course_id"`
	Title           string     `json:"title"`
	Subject         string     `json:"subject"`
	Grade           int        `json:"grade"`
	DurationMinutes int        `json:"duration_minutes"`
	TotalMarks      int        `json:"total_marks"`
	PassMarks       int        `json:"pass_marks"`
	Instructions    *string    `json:"instructions"`
	IsPublished     bool       `json:"is_published"`
	// Chapter is set only on an automatic chapter exam.
	Chapter *string `json:"chapter,omitempty"`
	// Year is the Ethiopian-calendar exam year, null when not known.
	Year *int `json:"year"`
	// QuestionCount is how many questions the exam holds.
	QuestionCount int       `json:"question_count"`
	CreatedAt     time.Time `json:"created_at"`
	UpdatedAt     time.Time `json:"updated_at"`
}

// NewExamResponse maps an exam entity to its response.
func NewExamResponse(e *entity.Exam) ExamResponse {
	return ExamResponse{
		ID:              e.ID,
		CourseID:        e.CourseID,
		Title:           e.Title,
		Subject:         e.Subject,
		Grade:           e.Grade,
		DurationMinutes: e.DurationMinutes,
		TotalMarks:      e.TotalMarks,
		PassMarks:       e.PassMarks,
		Instructions:    e.Instructions,
		IsPublished:     e.IsPublished,
		Chapter:         e.Chapter,
		Year:            e.Year,
		QuestionCount:   e.QuestionCount,
		CreatedAt:       e.CreatedAt,
		UpdatedAt:       e.UpdatedAt,
	}
}

// ExamSubjectResponse is one subject tile on the student exam hub.
type ExamSubjectResponse struct {
	Subject        string `json:"subject"`
	FullExams      int    `json:"full_exams"`
	ChapterExams   int    `json:"chapter_exams"`
	CompletedExams int    `json:"completed_exams"`
}

// NewExamSubjectListResponse maps the hub's subject summaries.
func NewExamSubjectListResponse(in []repository.ExamSubjectSummary) []ExamSubjectResponse {
	out := make([]ExamSubjectResponse, len(in))
	for i, s := range in {
		out[i] = ExamSubjectResponse{
			Subject: s.Subject, FullExams: s.FullExams,
			ChapterExams: s.ChapterExams, CompletedExams: s.CompletedExams,
		}
	}
	return out
}

// NewExamListResponse maps a page of exams (used for GET /mock-exams).
func NewExamListResponse(exams []*entity.Exam) []ExamResponse {
	out := make([]ExamResponse, 0, len(exams))
	for _, e := range exams {
		out = append(out, NewExamResponse(e))
	}
	return out
}

// ExamQuestionClientResponse is one exam question shown during an attempt: prompt,
// options and per-exam marks — no answer key, no explanation.
type ExamQuestionClientResponse struct {
	QuestionID uuid.UUID              `json:"question_id"`
	Text       string                 `json:"text"`
	Type       string                 `json:"type"`
	Marks      int                    `json:"marks"`
	Subject    *string                `json:"subject"`
	Topic      *string                `json:"topic"`
	Chapter    *string                `json:"chapter,omitempty"`
	ImageURL   *string                `json:"image_url,omitempty"`
	Answers    []AnswerClientResponse `json:"answers"`
}

// StartExamResponse is the live exam attempt handed to a student.
type StartExamResponse struct {
	AttemptID        uuid.UUID                    `json:"attempt_id"`
	ExamID           uuid.UUID                    `json:"exam_id"`
	Status           string                       `json:"status"`
	StartedAt        time.Time                    `json:"started_at"`
	ExpiresAt        *time.Time                   `json:"expires_at"`
	RemainingSeconds *int                         `json:"remaining_seconds"`
	TotalMarks       int                          `json:"total_marks"`
	Questions        []ExamQuestionClientResponse `json:"questions"`
}

// NewStartExamResponse maps the live exam attempt view to its response.
func NewStartExamResponse(v *exam.ExamAttemptClientView) StartExamResponse {
	questions := make([]ExamQuestionClientResponse, 0, len(v.Questions))
	for _, q := range v.Questions {
		answers := make([]AnswerClientResponse, 0, len(q.Answers))
		for _, a := range q.Answers {
			answers = append(answers, AnswerClientResponse{ID: a.ID, Text: a.Text, OrderIndex: a.OrderIndex})
		}
		questions = append(questions, ExamQuestionClientResponse{
			QuestionID: q.QuestionID,
			Text:       q.Text,
			Type:       string(q.Type),
			Marks:      q.Marks,
			Subject:    q.Subject,
			Topic:      q.Topic,
			Chapter:    q.Chapter,
			ImageURL:   q.ImageURL,
			Answers:    answers,
		})
	}
	return StartExamResponse{
		AttemptID:        v.AttemptID,
		ExamID:           v.ExamID,
		Status:           string(v.Status),
		StartedAt:        v.StartedAt,
		ExpiresAt:        v.ExpiresAt,
		RemainingSeconds: v.RemainingSeconds,
		TotalMarks:       v.TotalMarks,
		Questions:        questions,
	}
}

// FeedbackAnswerResponse is one answer option revealed in the result review.
type FeedbackAnswerResponse struct {
	ID         uuid.UUID `json:"id"`
	Text       string    `json:"text"`
	IsCorrect  bool      `json:"is_correct"`
	OrderIndex int       `json:"order_index"`
}

// ExamQuestionFeedbackResponse is the per-question outcome in a graded exam
// result. Correct answers, prompt text, options, and explanation appear here post-submission.
type ExamQuestionFeedbackResponse struct {
	QuestionID       uuid.UUID                `json:"question_id"`
	QuestionText     string                   `json:"question_text"`
	Type             string                   `json:"type"`
	Subject          *string                  `json:"subject,omitempty"`
	Topic            *string                  `json:"topic,omitempty"`
	Correct          bool                     `json:"correct"`
	MarksAwarded     int                      `json:"marks_awarded"`
	MarksPossible    int                      `json:"marks_possible"`
	SelectedAnswers  []uuid.UUID              `json:"selected_answers"`
	CorrectAnswerIDs []uuid.UUID              `json:"correct_answer_ids"`
	Explanation      *string                  `json:"explanation"`
	ImageURL         *string                  `json:"image_url,omitempty"`
	Answers          []FeedbackAnswerResponse `json:"answers"`
}

// ExamResultResponse is the post-submission exam result. passed is decided
// against the exam's absolute pass_marks (§4.2.6).
type ExamResultResponse struct {
	AttemptID        uuid.UUID                       `json:"attempt_id"`
	ExamID           uuid.UUID                       `json:"exam_id"`
	Status           string                          `json:"status"`
	Score            float64                         `json:"score"`
	TotalMarks       int                             `json:"total_marks"`
	Percentage       float64                         `json:"percentage"`
	PassMarks        int                             `json:"pass_marks"`
	Passed           bool                            `json:"passed"`
	SubmittedAt      *time.Time                      `json:"submitted_at"`
	Feedback         []ExamQuestionFeedbackResponse  `json:"feedback"`
	SubjectBreakdown map[string]SubjectScoreResponse `json:"subject_breakdown"`
}

// NewExamResultResponse maps a graded exam result to its response.
func NewExamResultResponse(r *exam.ExamResult) ExamResultResponse {
	feedback := make([]ExamQuestionFeedbackResponse, 0, len(r.Feedback))
	for _, f := range r.Feedback {
		answers := make([]FeedbackAnswerResponse, 0, len(f.Answers))
		for _, a := range f.Answers {
			answers = append(answers, FeedbackAnswerResponse{
				ID:         a.ID,
				Text:       a.Text,
				IsCorrect:  a.IsCorrect,
				OrderIndex: a.OrderIndex,
			})
		}
		feedback = append(feedback, ExamQuestionFeedbackResponse{
			QuestionID:       f.QuestionID,
			QuestionText:     f.QuestionText,
			Type:             string(f.Type),
			Subject:          f.Subject,
			Topic:            f.Topic,
			Correct:          f.Correct,
			MarksAwarded:     f.MarksAwarded,
			MarksPossible:    f.MarksPossible,
			SelectedAnswers:  f.SelectedAnswers,
			CorrectAnswerIDs: f.CorrectAnswerIDs,
			Explanation:      f.Explanation,
			ImageURL:         f.ImageURL,
			Answers:          answers,
		})
	}
	breakdown := make(map[string]SubjectScoreResponse, len(r.SubjectBreakdown))
	for k, v := range r.SubjectBreakdown {
		breakdown[k] = SubjectScoreResponse{Earned: v.Earned, Possible: v.Possible}
	}
	return ExamResultResponse{
		AttemptID:        r.AttemptID,
		ExamID:           r.ExamID,
		Status:           string(r.Status),
		Score:            r.Score,
		TotalMarks:       r.TotalMarks,
		Percentage:       r.Percentage,
		PassMarks:        r.PassMarks,
		Passed:           r.Passed,
		SubmittedAt:      r.SubmittedAt,
		Feedback:         feedback,
		SubjectBreakdown: breakdown,
	}
}

// ExamAttemptHistoryResponse is an entry in a student's attempt history.
type ExamAttemptHistoryResponse struct {
	AttemptID   uuid.UUID  `json:"attempt_id"`
	ExamID      uuid.UUID  `json:"exam_id"`
	Status      string     `json:"status"`
	Score       *float64   `json:"score"`
	Percentage  *float64   `json:"percentage"`
	StartedAt   time.Time  `json:"started_at"`
	SubmittedAt *time.Time `json:"submitted_at"`
}

// NewExamAttemptHistoryResponse maps an entity.ExamAttempt to history item.
func NewExamAttemptHistoryResponse(a *entity.ExamAttempt) ExamAttemptHistoryResponse {
	return ExamAttemptHistoryResponse{
		AttemptID:   a.ID,
		ExamID:      a.ExamID,
		Status:      string(a.Status),
		Score:       a.Score,
		Percentage:  a.Percentage,
		StartedAt:   a.StartedAt,
		SubmittedAt: a.SubmittedAt,
	}
}

// NewExamAttemptHistoryListResponse maps a slice of entity.ExamAttempt.
func NewExamAttemptHistoryListResponse(attempts []*entity.ExamAttempt) []ExamAttemptHistoryResponse {
	res := make([]ExamAttemptHistoryResponse, 0, len(attempts))
	for _, a := range attempts {
		res = append(res, NewExamAttemptHistoryResponse(a))
	}
	return res
}

// StartExamRequest is the optional body of POST /mock-exams/:id/start.
// DurationMinutes is the timer the student picked for this sitting; omit it to
// keep the exam's own duration.
type StartExamRequest struct {
	DurationMinutes *int `json:"duration_minutes"`
}
