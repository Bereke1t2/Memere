-- A sitting over only some of an exam's questions, such as a retry of the
-- ones the student got wrong. NULL is the whole exam (less old-curriculum
-- questions when include_old is false). These sittings never count for points,
-- the leaderboard or the percentile.
ALTER TABLE courses.exam_attempts
    ADD COLUMN question_ids UUID[];
