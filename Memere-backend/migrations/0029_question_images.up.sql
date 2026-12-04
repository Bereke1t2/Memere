-- An optional figure for a question: a graph, a diagram or a table that the
-- question text refers to ("as in the figure below"). It holds the absolute URL
-- the backend serves the image from, set by the import or the question editor.
ALTER TABLE courses.questions ADD COLUMN image_url TEXT;
