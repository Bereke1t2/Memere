-- A student may pick their own timer when starting an exam. NULL keeps the
-- exam's own duration.
ALTER TABLE courses.exam_attempts
    ADD COLUMN duration_minutes INT
    CHECK (duration_minutes IS NULL OR duration_minutes BETWEEN 1 AND 600);

-- Chapter exams were sized at 1.5 minutes a question with a 10 minute floor,
-- so most of them got 10 minutes whatever they held. Size them by subject and
-- question count instead (kept in step with chapterMinutesPerQuestion).
UPDATE courses.exams e
SET duration_minutes = GREATEST(1, CEIL(q.n * (
        CASE
            WHEN lower(e.subject) LIKE '%math%' THEN 2.5
            WHEN lower(e.subject) LIKE '%physic%' THEN 2.0
            WHEN lower(e.subject) LIKE '%chem%' THEN 2.0
            WHEN lower(e.subject) LIKE '%english%' THEN 1.0
            ELSE 1.5
        END)))::int,
    updated_at = now()
FROM (
    SELECT exam_id, count(*) AS n FROM courses.exam_questions GROUP BY exam_id
) q
WHERE q.exam_id = e.id
  AND e.chapter IS NOT NULL
  AND e.deleted_at IS NULL;
