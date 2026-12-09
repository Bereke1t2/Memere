ALTER TABLE courses.exam_attempts
    DROP COLUMN IF EXISTS checked_answers,
    DROP COLUMN IF EXISTS timed,
    DROP COLUMN IF EXISTS include_old,
    DROP COLUMN IF EXISTS mode;
