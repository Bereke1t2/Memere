-- Chapters on questions, auto-built chapter exams, and duplicate-import lookup.
--
-- questions.chapter is an optional free-text tag ("Unit 3", "Chapter 3: Cell
-- Biology"). It sits beside subject/topic and is set from the import file or the
-- question editor.
ALTER TABLE courses.questions ADD COLUMN chapter VARCHAR(150);

-- exams.chapter marks an exam the platform builds and keeps in sync by itself:
-- every chapter-tagged question from the published exams of one course (or the
-- standalone pool), subject and grade, grouped by chapter. NULL for every exam a
-- person authored. Authors cannot change the question set of a chapter exam; it
-- is rebuilt whenever one of its source exams changes.
ALTER TABLE courses.exams ADD COLUMN chapter VARCHAR(150);

-- One chapter exam per (course, subject, grade, chapter). course_id is NULL for
-- the standalone pool, so it is folded to a fixed uuid to take part in the key.
CREATE UNIQUE INDEX uq_exams_chapter_group ON courses.exams (
    COALESCE(course_id, '00000000-0000-0000-0000-000000000000'::uuid),
    lower(subject),
    grade,
    lower(chapter)
) WHERE chapter IS NOT NULL AND deleted_at IS NULL;

-- Duplicate-import lookup matches question text after trimming, collapsing
-- whitespace and lower-casing. The text can be a long passage, so the index is on
-- an md5 of the normalized text rather than the text itself. Queries must use
-- this exact expression for the index to apply.
CREATE INDEX idx_questions_text_norm ON courses.questions (
    md5(lower(regexp_replace(btrim(text), '\s+', ' ', 'g')))
);
