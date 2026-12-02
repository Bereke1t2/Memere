DROP INDEX IF EXISTS courses.idx_questions_text_norm;
DROP INDEX IF EXISTS courses.uq_exams_chapter_group;
ALTER TABLE courses.exams DROP COLUMN IF EXISTS chapter;
ALTER TABLE courses.questions DROP COLUMN IF EXISTS chapter;
