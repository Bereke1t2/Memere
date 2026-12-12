-- The old-curriculum unit of a question that is only in the old curriculum,
-- like "Grade 12 Unit 1". Such questions have no chapter (new-curriculum
-- unit), so this is what groups them into old-curriculum chapter exams.
ALTER TABLE courses.questions
    ADD COLUMN old_chapter VARCHAR(150);
