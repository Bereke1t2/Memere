DROP INDEX IF EXISTS courses.idx_exams_exam_year;
ALTER TABLE courses.exams DROP COLUMN IF EXISTS exam_year;
