UPDATE courses.exams e
SET duration_minutes = GREATEST(10, CEIL(q.n * 1.5))::int
FROM (
    SELECT exam_id, count(*) AS n FROM courses.exam_questions GROUP BY exam_id
) q
WHERE q.exam_id = e.id
  AND e.chapter IS NOT NULL;

ALTER TABLE courses.exam_attempts DROP COLUMN duration_minutes;
