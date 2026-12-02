-- One spelling per subject.
--
-- Subjects were free text, so production collected "chemistry" next to
-- "Chemistry", "Math" next to "Mathematics", and a "Pyschology" typo. The exam
-- hub groups by subject and chapter exams are keyed on it, so every variant
-- showed up as its own subject. The API now normalizes subjects on write
-- (entity.NormalizeSubject); this brings the existing rows in line with the
-- same rules: known names and aliases map to the canonical name, anything else
-- gets tidy spacing and a capital first letter.

CREATE TEMP TABLE subject_alias (alias TEXT PRIMARY KEY, canon TEXT NOT NULL);
INSERT INTO subject_alias (alias, canon) VALUES
    ('mathematics', 'Mathematics'),
    ('math', 'Mathematics'),
    ('maths', 'Mathematics'),
    ('math natural', 'Mathematics'),
    ('mathematics natural', 'Mathematics'),
    ('mathematics (natural)', 'Mathematics'),
    ('mathematics (social)', 'Mathematics (Social)'),
    ('math social', 'Mathematics (Social)'),
    ('maths social', 'Mathematics (Social)'),
    ('social math', 'Mathematics (Social)'),
    ('mathematics social', 'Mathematics (Social)'),
    ('math (social)', 'Mathematics (Social)'),
    ('physics', 'Physics'),
    ('chemistry', 'Chemistry'),
    ('biology', 'Biology'),
    ('english', 'English'),
    ('scholastic aptitude', 'Scholastic Aptitude'),
    ('scholastic aptitude test', 'Scholastic Aptitude'),
    ('aptitude', 'Scholastic Aptitude'),
    ('sat', 'Scholastic Aptitude'),
    ('geography', 'Geography'),
    ('history', 'History'),
    ('economics', 'Economics'),
    ('civics', 'Civics'),
    ('civic', 'Civics'),
    ('civics and ethical education', 'Civics'),
    ('psychology', 'Psychology'),
    ('pyschology', 'Psychology'),
    ('amharic', 'Amharic'),
    ('information technology', 'Information Technology'),
    ('it', 'Information Technology'),
    ('ict', 'Information Technology');

CREATE FUNCTION pg_temp.normalize_subject(s TEXT) RETURNS TEXT AS $$
    SELECT CASE
        WHEN t = '' THEN ''
        ELSE COALESCE(
            (SELECT canon FROM subject_alias WHERE alias = lower(t)),
            upper(left(t, 1)) || substr(t, 2)
        )
    END
    FROM (SELECT btrim(regexp_replace(s, '\s+', ' ', 'g')) AS t) x
$$ LANGUAGE sql;

-- A chapter exam is keyed on its subject. Renaming one could collide with a
-- chapter exam that already uses the canonical spelling, so chapter exams whose
-- subject changes are retired instead; the platform rebuilds them under the
-- canonical subject the next time one of their source exams changes.
UPDATE courses.exams
SET deleted_at = now(), is_published = false
WHERE chapter IS NOT NULL
  AND deleted_at IS NULL
  AND subject <> pg_temp.normalize_subject(subject);

UPDATE courses.exams
SET subject = pg_temp.normalize_subject(subject)
WHERE subject <> pg_temp.normalize_subject(subject);

UPDATE courses.courses
SET subject = pg_temp.normalize_subject(subject)
WHERE subject <> pg_temp.normalize_subject(subject);

-- Question subjects are optional tags; a blank one becomes NULL.
UPDATE courses.questions
SET subject = NULLIF(pg_temp.normalize_subject(subject), '')
WHERE subject IS NOT NULL
  AND subject IS DISTINCT FROM NULLIF(pg_temp.normalize_subject(subject), '');

DROP FUNCTION pg_temp.normalize_subject(TEXT);
DROP TABLE subject_alias;
