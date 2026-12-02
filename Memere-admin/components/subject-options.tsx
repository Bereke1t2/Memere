/**
 * The platform's standard subject names, in the order the student app shows
 * them. Keep in sync with entity.CanonicalSubjects in the backend, which also
 * normalizes whatever is typed ("chemistry" becomes "Chemistry", "Math"
 * becomes "Mathematics").
 */
export const SUBJECTS = [
  "Mathematics",
  "Mathematics (Social)",
  "Physics",
  "Chemistry",
  "Biology",
  "English",
  "Scholastic Aptitude",
  "Geography",
  "History",
  "Economics",
  "Civics",
  "Psychology",
  "Amharic",
  "Information Technology",
] as const;

/** id of the shared <datalist>; pass it as `list` on a subject input. */
export const SUBJECT_LIST_ID = "subject-options";

/**
 * Suggestions for a subject text field. Rendering it more than once on a page
 * is harmless: every copy has the same id and the same options.
 */
export function SubjectOptions() {
  return (
    <datalist id={SUBJECT_LIST_ID}>
      {SUBJECTS.map((s) => (
        <option key={s} value={s} />
      ))}
    </datalist>
  );
}
