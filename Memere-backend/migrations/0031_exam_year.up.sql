-- The exam year, in the Ethiopian calendar (e.g. 2018 for "2018 E.C."), so the
-- exam hub can list past entrance exams by year. NULL for chapter exams and for
-- exams whose year is not known yet; the admin sets those by hand.
ALTER TABLE courses.exams
    ADD COLUMN exam_year INT
    CHECK (exam_year IS NULL OR exam_year BETWEEN 1950 AND 2100);

CREATE INDEX idx_exams_exam_year ON courses.exams (exam_year)
    WHERE exam_year IS NOT NULL AND deleted_at IS NULL;

-- Fill in the year where the title states it plainly, like "Mathematics EUEE
-- 2015 E.C." or "History 2016 E.C. / 2024 G.C.". A year that ends a range
-- ("2012/13 - 2017 E.C.", "2017-2018 E.C.") belongs to a multi-year question
-- bank, not to one exam, so it is skipped. Kept in step with
-- entity.GuessExamYear.
UPDATE courses.exams
SET exam_year = substring(title FROM '(?<![-–] ?)(?<!\d)(\d{4}) ?E\.? ?C')::int
WHERE chapter IS NULL
  AND deleted_at IS NULL
  AND substring(title FROM '(?<![-–] ?)(?<!\d)(\d{4}) ?E\.? ?C') IS NOT NULL;
