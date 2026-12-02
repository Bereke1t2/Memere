-- name: CreateExam :one
INSERT INTO courses.exams (
    course_id, title, subject, grade, duration_minutes, total_marks,
    pass_marks, instructions, is_published, chapter
) VALUES (
    $1, $2, $3, $4, $5, $6, $7, $8, $9, $10
)
RETURNING *;

-- name: GetExamByID :one
SELECT * FROM courses.exams
WHERE id = $1 AND deleted_at IS NULL;

-- name: ListExams :many
-- Keyset (cursor) pagination ordered by (created_at, id) DESC. Nullable filter
-- args are ignored when NULL. Soft-deleted exams are excluded.
SELECT * FROM courses.exams
WHERE deleted_at IS NULL
  AND (sqlc.narg('subject')::text IS NULL OR subject = sqlc.narg('subject'))
  AND (sqlc.narg('grade')::int IS NULL OR grade = sqlc.narg('grade'))
  AND (sqlc.narg('is_published')::bool IS NULL OR is_published = sqlc.narg('is_published'))
  AND (sqlc.narg('is_chapter')::bool IS NULL OR (chapter IS NOT NULL) = sqlc.narg('is_chapter'))
  AND (
      sqlc.narg('after_created_at')::timestamptz IS NULL
      OR (created_at, id) < (sqlc.narg('after_created_at')::timestamptz, sqlc.narg('after_id')::uuid)
  )
ORDER BY created_at DESC, id DESC
LIMIT sqlc.arg('row_limit');

-- name: UpdateExam :one
UPDATE courses.exams
SET title = $2,
    subject = $3,
    grade = $4,
    duration_minutes = $5,
    total_marks = $6,
    pass_marks = $7,
    instructions = $8,
    is_published = $9
WHERE id = $1 AND deleted_at IS NULL
RETURNING *;

-- name: SoftDeleteExam :exec
-- Non-Negotiable #5: tombstone, never physically DELETE.
UPDATE courses.exams
SET deleted_at = now()
WHERE id = $1 AND deleted_at IS NULL;

-- ListPublishedExamSubjects is the student exam hub's home screen in one query:
-- per subject, how many full mock exams and chapter exams are open, and how
-- many of them the given student (NULL for a guest) has a graded attempt on.
-- Exams without questions are left out, since they cannot be taken.
-- name: ListPublishedExamSubjects :many
SELECT
    e.subject AS subject,
    (count(*) FILTER (WHERE e.chapter IS NULL))::int     AS full_exams,
    (count(*) FILTER (WHERE e.chapter IS NOT NULL))::int AS chapter_exams,
    (count(*) FILTER (WHERE EXISTS (
        SELECT 1 FROM courses.exam_attempts a
        WHERE a.exam_id = e.id
          AND a.student_id = sqlc.narg('student_id')::uuid
          AND a.status = 'graded'
    )))::int AS completed_exams
FROM courses.exams e
WHERE e.deleted_at IS NULL
  AND e.is_published
  AND e.total_marks > 0
  AND (sqlc.narg('grade')::int IS NULL OR e.grade = sqlc.narg('grade'))
GROUP BY e.subject
ORDER BY e.subject ASC;

-- ListChapterExams returns the auto-built chapter exams of one group: a course
-- (NULL = the standalone pool), a subject (case-insensitive) and a grade.
-- name: ListChapterExams :many
SELECT * FROM courses.exams
WHERE chapter IS NOT NULL
  AND deleted_at IS NULL
  AND course_id IS NOT DISTINCT FROM sqlc.narg('course_id')::uuid
  AND lower(subject) = lower(sqlc.arg('subject')::text)
  AND grade = sqlc.arg('grade')::int
ORDER BY created_at ASC, id ASC;

-- ListChapterSourceQuestions returns every chapter-tagged question of the
-- published, hand-authored exams in one group, in source order (oldest exam
-- first, then each exam's own question order). Chapter exams are built from it.
-- name: ListChapterSourceQuestions :many
SELECT
    q.id      AS question_id,
    q.text    AS text,
    q.chapter AS chapter,
    eq.marks  AS marks
FROM courses.exams e
JOIN courses.exam_questions eq ON eq.exam_id = e.id
JOIN courses.questions q ON q.id = eq.question_id
WHERE e.deleted_at IS NULL
  AND e.chapter IS NULL
  AND e.is_published
  AND e.course_id IS NOT DISTINCT FROM sqlc.narg('course_id')::uuid
  AND lower(e.subject) = lower(sqlc.arg('subject')::text)
  AND e.grade = sqlc.arg('grade')::int
  AND q.chapter IS NOT NULL
  AND btrim(q.chapter) <> ''
ORDER BY e.created_at ASC, e.id ASC, eq.order_index ASC, eq.id ASC;

-- FindExamQuestionsMatchingText finds questions already in a live, hand-authored
-- exam of the same course (NULL = the standalone pool) whose text matches one of
-- the given texts after trimming, collapsing whitespace and lower-casing. Both
-- sides are normalized here with the same expression as idx_questions_text_norm,
-- so the match is exact and indexed. input_index is 1-based.
-- name: FindExamQuestionsMatchingText :many
WITH input AS (
    SELECT u.ord::int AS input_index,
           md5(lower(regexp_replace(btrim(u.t), '\s+', ' ', 'g'))) AS text_hash
    FROM unnest(sqlc.arg('texts')::text[]) WITH ORDINALITY AS u(t, ord)
)
SELECT
    input.input_index AS input_index,
    q.id              AS question_id,
    e.id              AS exam_id,
    e.title           AS exam_title
FROM input
JOIN courses.questions q
  ON md5(lower(regexp_replace(btrim(q.text), '\s+', ' ', 'g'))) = input.text_hash
JOIN courses.exam_questions eq ON eq.question_id = q.id
JOIN courses.exams e ON e.id = eq.exam_id
WHERE e.deleted_at IS NULL
  AND e.chapter IS NULL
  AND e.course_id IS NOT DISTINCT FROM sqlc.narg('course_id')::uuid
ORDER BY input.input_index ASC, e.created_at ASC, e.id ASC;
