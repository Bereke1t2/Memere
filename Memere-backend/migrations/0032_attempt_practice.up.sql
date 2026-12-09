-- How a student chose to sit an exam.
--   mode: 'exam' grades at the end; 'practice' checks each answer as they go.
--         Practice attempts never count for points, the leaderboard or the
--         percentile.
--   include_old: false leaves out questions that are only in the old
--         curriculum (questions with no unit tag).
--   timed: false is a practice sitting with no timer shown. The server still
--         closes it after duration_minutes.
--   checked_answers: in practice, the answers the student already checked,
--         keyed by question id. A checked answer is locked.
ALTER TABLE courses.exam_attempts
    ADD COLUMN mode VARCHAR(10) NOT NULL DEFAULT 'exam'
        CHECK (mode IN ('exam', 'practice')),
    ADD COLUMN include_old BOOLEAN NOT NULL DEFAULT TRUE,
    ADD COLUMN timed BOOLEAN NOT NULL DEFAULT TRUE,
    ADD COLUMN checked_answers JSONB;
