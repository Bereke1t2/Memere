"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import {
  AlertTriangle,
  Check,
  ChevronDown,
  ChevronRight,
  Copy,
  FileArchive,
  ImageIcon,
  Loader2,
  X,
} from "lucide-react";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { SUBJECT_LIST_ID, SubjectOptions } from "@/components/subject-options";
import { readExamZip, type ExamZip, type PackExam } from "@/lib/import/pack";
import { ParseError, resolvePreviewAnswers } from "@/lib/import/parse";
import type { ImportDocument, ImportDuplicateReport, ImportResult, ImportTagReport } from "@/lib/api/schemas";

/**
 * Imports a whole .zip of exams at once: one exam per paper in the zip.
 *
 * It follows the single-file import step for step, once per exam. Every exam is
 * checked for duplicates first: one that is already on the platform is shown and
 * left out, and the server refuses it anyway. Every question and its answer key
 * can be reviewed before anything is written. Each exam is imported atomically
 * on its own, so a failure on one leaves the others as they are, and running
 * the same zip again only adds what is still missing.
 */

interface Shared {
  subject: string;
  grade: string;
  durationMinutes: string;
  passMarks: string;
}

type DupState =
  | { status: "pending" }
  | { status: "checking" }
  | { status: "done"; report: ImportDuplicateReport }
  | { status: "failed"; message: string };

type RunState =
  | { status: "idle" }
  | { status: "running"; step: string }
  | { status: "done"; result: ImportResult }
  | { status: "skipped"; message: string }
  | { status: "failed"; message: string };

/** The result of "Update old tags" for one exam. */
type TagState =
  | { status: "running" }
  | { status: "done"; report: ImportTagReport }
  | { status: "failed"; message: string };

/** How many questions of an exam carry an old-curriculum unit. */
const oldTagCount = (exam: PackExam) => exam.document.questions.filter((q) => !!q.old_chapter).length;

interface Row {
  tag?: TagState;
  exam: PackExam;
  title: string;
  selected: boolean;
  dup: DupState;
  run: RunState;
}

class HttpError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

/**
 * Sends one request to a route handler. A batch makes ~100 requests, which can
 * run into the API's per-minute rate limit, so a 429 waits and tries again
 * rather than failing the exam.
 */
async function send<T>(url: string, init: RequestInit): Promise<T> {
  for (let attempt = 0; ; attempt++) {
    let res: Response;
    try {
      res = await fetch(url, init);
    } catch (err) {
      throw new Error(err instanceof Error ? err.message : "Network error.");
    }
    if (res.status === 429 && attempt < 5) {
      const wait = Number(res.headers.get("Retry-After")) || 15;
      await sleep(Math.min(wait, 60) * 1000);
      continue;
    }
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      const body = data as { message?: string; details?: Record<string, unknown> };
      let message = body.message || `Request failed with status ${res.status}`;
      if (body.details && typeof body.details === "object" && res.status === 422) {
        const fields = Object.entries(body.details)
          .slice(0, 3)
          .map(([k, v]) => `${k}: ${typeof v === "string" ? v : JSON.stringify(v)}`)
          .join("; ");
        if (fields) message += ` (${fields})`;
      }
      if (res.status === 401) {
        toast.error("Your session has expired. Please log in again.");
      }
      throw new HttpError(res.status, message);
    }
    return data as T;
  }
}

const postJson = <T,>(url: string, body: unknown) =>
  send<T>(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });

/** The document as it is sent: the shared header and the row's title applied. */
function buildDocument(
  row: Row,
  shared: Shared,
  courseId: string | undefined,
  imageUrls?: (string | undefined)[]
): ImportDocument {
  const doc = row.exam.document;
  return {
    ...doc,
    exam: {
      ...doc.exam!,
      title: row.title.trim(),
      subject: shared.subject.trim(),
      grade: Number(shared.grade) || 12,
      duration_minutes: Number(shared.durationMinutes) || 0,
      pass_marks: Number(shared.passMarks) || 0,
      ...(courseId && !doc.exam?.course_id ? { course_id: courseId } : {}),
    },
    questions: doc.questions.map((q, i) =>
      imageUrls?.[i] ? { ...q, image_url: imageUrls[i] } : q
    ),
  };
}

/**
 * The duplicate check validates the whole document, but only reads the
 * questions and the destination, so header fields not filled in yet are given
 * stand-in values.
 */
function checkDocument(row: Row, shared: Shared, courseId?: string): ImportDocument {
  const doc = buildDocument(row, shared, courseId);
  return {
    ...doc,
    exam: {
      ...doc.exam!,
      title: doc.exam!.title || "untitled",
      subject: doc.exam!.subject || "unknown",
      grade: doc.exam!.grade >= 1 && doc.exam!.grade <= 13 ? doc.exam!.grade : 12,
      duration_minutes: 1,
      pass_marks: 0,
    },
  };
}

export function ImportZipDialog({ courseId }: { courseId?: string }) {
  const [open, setOpen] = useState(false);
  const [fileName, setFileName] = useState("");
  const [reading, setReading] = useState(false);
  const [zip, setZip] = useState<ExamZip | null>(null);
  const [rows, setRows] = useState<Row[]>([]);
  const [error, setError] = useState<{ message: string; issues: string[] } | null>(null);
  const [shared, setShared] = useState<Shared>({ subject: "", grade: "12", durationMinutes: "", passMarks: "" });
  const [importing, setImporting] = useState(false);
  const [expanded, setExpanded] = useState<string | null>(null);
  const session = useRef(0);
  const inputRef = useRef<HTMLInputElement>(null);
  const router = useRouter();

  // Figures are previewed from the zip itself, through blob URLs that are
  // released when the zip is replaced or the dialog closes.
  const previewUrls = useMemo(() => {
    const map = new Map<string, string>();
    zip?.figures.forEach((bytes, path) => {
      map.set(path, URL.createObjectURL(new Blob([bytes as BlobPart], { type: mimeFor(path) })));
    });
    return map;
  }, [zip]);
  useEffect(() => () => previewUrls.forEach((u) => URL.revokeObjectURL(u)), [previewUrls]);

  function reset() {
    session.current++;
    setFileName("");
    setZip(null);
    setRows([]);
    setError(null);
    setReading(false);
    setImporting(false);
    setExpanded(null);
    setShared({ subject: "", grade: "12", durationMinutes: "", passMarks: "" });
    if (inputRef.current) inputRef.current.value = "";
  }

  function patchRow(key: string, patch: Partial<Row> | ((r: Row) => Partial<Row>)) {
    setRows((rs) => rs.map((r) => (r.exam.key === key ? { ...r, ...(typeof patch === "function" ? patch(r) : patch) } : r)));
  }

  async function handleFile(file: File) {
    reset();
    const mySession = session.current;
    setFileName(file.name);
    setReading(true);
    try {
      const result = readExamZip(new Uint8Array(await file.arrayBuffer()));
      if (mySession !== session.current) return;
      const seeded: Shared = {
        subject: result.subject ?? result.exams.find((e) => e.document.exam?.subject)?.document.exam?.subject ?? "",
        grade: "12",
        durationMinutes: "",
        passMarks: "",
      };
      const initial: Row[] = result.exams.map((exam) => ({
        exam,
        title: exam.document.exam?.title ?? "",
        selected: !exam.error,
        dup: { status: "pending" },
        run: { status: "idle" },
      }));
      setZip(result);
      setShared(seeded);
      setRows(initial);
      setReading(false);
      void checkAll(initial, seeded, mySession);
    } catch (err) {
      setReading(false);
      if (err instanceof ParseError) setError({ message: err.message, issues: err.issues });
      else setError({ message: err instanceof Error ? err.message : "Could not read this zip.", issues: [] });
    }
  }

  // One exam at a time, so the checks do not burst the API's rate limit.
  async function checkAll(list: Row[], sharedNow: Shared, mySession: number) {
    for (const row of list) {
      if (row.exam.error || row.exam.document.questions.length === 0) continue;
      if (mySession !== session.current) return;
      patchRow(row.exam.key, { dup: { status: "checking" } });
      try {
        const report = await postJson<ImportDuplicateReport>(
          "/api/teacher/assessments/import/check",
          checkDocument(row, sharedNow, courseId)
        );
        if (mySession !== session.current) return;
        patchRow(row.exam.key, (r) => ({
          dup: { status: "done", report },
          // An exam that is already on the platform is left out by default.
          selected: report.all_duplicate ? false : r.selected,
        }));
      } catch (err) {
        if (mySession !== session.current) return;
        patchRow(row.exam.key, {
          dup: { status: "failed", message: err instanceof Error ? err.message : "Check failed." },
        });
      }
    }
  }

  async function uploadFigure(path: string, cache: Map<string, string>): Promise<string> {
    const known = cache.get(path);
    if (known) return known;
    const bytes = zip!.figures.get(path);
    if (!bytes) throw new Error(`The figure ${path} is missing from the zip.`);
    const form = new FormData();
    form.append("file", new File([bytes as BlobPart], path.split("/").pop() ?? "figure", { type: mimeFor(path) }));
    const res = await send<{ url?: string }>("/api/teacher/question-images", { method: "POST", body: form });
    if (!res.url) throw new Error("The image upload returned no URL.");
    cache.set(path, res.url);
    return res.url;
  }

  async function handleImport() {
    const mySession = session.current;
    setImporting(true);
    const uploaded = new Map<string, string>();
    let created = 0;
    let failed = 0;

    for (const row of rows) {
      if (!row.selected || row.exam.error) continue;
      if (mySession !== session.current) return;
      const key = row.exam.key;
      try {
        const needed = row.exam.figures.filter((f): f is string => !!f);
        const imageUrls: (string | undefined)[] = [];
        let done = 0;
        for (let i = 0; i < row.exam.figures.length; i++) {
          const path = row.exam.figures[i];
          if (!path) continue;
          done++;
          patchRow(key, { run: { status: "running", step: `Uploading figures (${done}/${needed.length})` } });
          imageUrls[i] = await uploadFigure(path, uploaded);
        }
        patchRow(key, { run: { status: "running", step: "Creating exam" } });
        const result = await postJson<ImportResult>(
          "/api/teacher/assessments/import",
          buildDocument(row, shared, courseId, imageUrls)
        );
        created++;
        patchRow(key, { run: { status: "done", result }, selected: false });
      } catch (err) {
        const message = err instanceof Error ? err.message : "Import failed.";
        if (err instanceof HttpError && err.status === 409) {
          patchRow(key, {
            run: { status: "skipped", message: "Every question of this exam is already on the platform, so it was not imported again." },
            selected: false,
          });
        } else {
          failed++;
          patchRow(key, { run: { status: "failed", message } });
        }
      }
    }

    setImporting(false);
    if (created > 0) {
      toast.success(`Imported ${created} exam${created === 1 ? "" : "s"}.${failed ? ` ${failed} failed.` : ""}`);
      router.refresh();
    } else if (failed > 0) {
      toast.error(`${failed} exam${failed === 1 ? "" : "s"} failed to import.`);
    }
  }

  // Re-reads every exam that has old-curriculum units and stores them on the
  // questions already on the platform. Nothing is created, so it is safe for
  // exams imported before old units were kept.
  async function handleUpdateTags() {
    const mySession = session.current;
    setImporting(true);
    let updated = 0;
    let failed = 0;
    for (const row of rows) {
      if (row.exam.error || oldTagCount(row.exam) === 0) continue;
      if (mySession !== session.current) return;
      const key = row.exam.key;
      patchRow(key, { tag: { status: "running" } });
      try {
        const report = await postJson<ImportTagReport>(
          "/api/teacher/assessments/import/tags",
          checkDocument(row, shared, courseId)
        );
        updated += report.updated;
        patchRow(key, { tag: { status: "done", report } });
      } catch (err) {
        failed++;
        patchRow(key, { tag: { status: "failed", message: err instanceof Error ? err.message : "Failed." } });
      }
    }
    setImporting(false);
    if (failed > 0) toast.error(`Tags failed for ${failed} exam${failed === 1 ? "" : "s"}.`);
    else toast.success(`Old-curriculum units stored on ${updated} question${updated === 1 ? "" : "s"}.`);
    if (updated > 0) router.refresh();
  }

  const taggable = rows.filter((r) => !r.exam.error && oldTagCount(r.exam) > 0).length;
  const selected = rows.filter((r) => r.selected && !r.exam.error);
  const checking = rows.some(
    (r) => !r.exam.error && (r.dup.status === "checking" || r.dup.status === "pending")
  );
  const problems: string[] = [];
  if (zip) {
    if (!shared.subject.trim()) problems.push("A subject is required.");
    const grade = Number(shared.grade);
    if (!Number.isInteger(grade) || grade < 1 || grade > 13) problems.push("Grade must be between 1 and 13.");
    if (!(Number(shared.durationMinutes) > 0)) problems.push("A duration in minutes is required.");
    const pass = Number(shared.passMarks) || 0;
    for (const r of selected) {
      if (!r.title.trim()) problems.push(`${r.exam.key}: a title is required.`);
      const total = r.exam.document.questions.reduce((s, q) => s + (q.marks ?? q.points ?? 1), 0);
      if (pass > total) problems.push(`${r.exam.key}: pass marks (${pass}) exceed its ${total} marks.`);
    }
  }
  const totalQuestions = selected.reduce((s, r) => s + r.exam.document.questions.length, 0);

  return (
    <>
      <Button
        size="sm"
        variant="outline"
        onClick={() => {
          reset();
          setOpen(true);
        }}
      >
        <FileArchive className="h-4 w-4 mr-1.5" /> Import zip
      </Button>

      <Dialog
        open={open}
        onOpenChange={(o) => {
          if (importing) return;
          setOpen(o);
          if (!o) reset();
        }}
      >
        <DialogContent className="max-w-4xl max-h-[90vh] overflow-y-auto">
          <DialogHeader>
            <DialogTitle>Import exams from a zip</DialogTitle>
            <DialogDescription className="text-xs">
              Upload a <code>.zip</code> exam pack (a manifest, one data file per exam and the figures),
              or a zip of <code>.json</code>/<code>.html</code> exam files. Each paper becomes its own
              exam. Exams that were already added are found and left out. Nothing is saved until you
              press import.
            </DialogDescription>
          </DialogHeader>

          <div className="flex flex-col gap-4 py-2">
            <div className="flex items-center gap-3">
              <input
                ref={inputRef}
                type="file"
                accept=".zip,application/zip,application/x-zip-compressed"
                className="hidden"
                onChange={(e) => {
                  const file = e.target.files?.[0];
                  if (file) void handleFile(file);
                }}
              />
              <Button
                type="button"
                variant="secondary"
                size="sm"
                disabled={importing}
                onClick={() => inputRef.current?.click()}
              >
                Choose zip
              </Button>
              {fileName && (
                <span className="flex items-center gap-1.5 text-xs text-muted-foreground">
                  <FileArchive className="h-3.5 w-3.5" /> {fileName}
                </span>
              )}
              {reading && <Loader2 className="h-4 w-4 animate-spin text-muted-foreground" />}
            </div>

            {error && (
              <div className="rounded-md border border-destructive/40 bg-destructive/5 p-3">
                <p className="flex items-start gap-2 text-sm font-medium text-destructive">
                  <X className="h-4 w-4 mt-0.5 shrink-0" /> {error.message}
                </p>
                {error.issues.length > 0 && (
                  <ul className="mt-2 ml-6 list-disc text-xs text-destructive/90 space-y-0.5">
                    {error.issues.map((issue, i) => (
                      <li key={i}>{issue}</li>
                    ))}
                  </ul>
                )}
              </div>
            )}

            {zip && (
              <>
                {zip.warnings.length > 0 && (
                  <ul className="list-disc pl-5 text-xs text-amber-700 dark:text-amber-400">
                    {zip.warnings.map((w, i) => (
                      <li key={i}>{w}</li>
                    ))}
                  </ul>
                )}

                <div className="flex flex-col gap-3 rounded-md border p-3">
                  <p className="text-xs font-semibold uppercase tracking-wide text-muted-foreground">
                    Settings for every exam
                  </p>
                  <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                    <div className="grid gap-1.5">
                      <Label htmlFor="zip-subject" className="text-xs">Subject</Label>
                      <Input
                        id="zip-subject"
                        list={SUBJECT_LIST_ID}
                        value={shared.subject}
                        disabled={importing}
                        onChange={(e) => setShared((s) => ({ ...s, subject: e.target.value }))}
                      />
                      <SubjectOptions />
                    </div>
                    <div className="grid gap-1.5">
                      <Label htmlFor="zip-grade" className="text-xs">Grade</Label>
                      <Input
                        id="zip-grade"
                        type="number"
                        min="1"
                        max="13"
                        value={shared.grade}
                        disabled={importing}
                        onChange={(e) => setShared((s) => ({ ...s, grade: e.target.value }))}
                      />
                    </div>
                    <div className="grid gap-1.5">
                      <Label htmlFor="zip-dur" className="text-xs">Duration (min)</Label>
                      <Input
                        id="zip-dur"
                        type="number"
                        min="1"
                        placeholder="e.g. 180"
                        value={shared.durationMinutes}
                        disabled={importing}
                        onChange={(e) => setShared((s) => ({ ...s, durationMinutes: e.target.value }))}
                      />
                    </div>
                    <div className="grid gap-1.5">
                      <Label htmlFor="zip-pass" className="text-xs">Pass marks</Label>
                      <Input
                        id="zip-pass"
                        type="number"
                        min="0"
                        placeholder="0"
                        value={shared.passMarks}
                        disabled={importing}
                        onChange={(e) => setShared((s) => ({ ...s, passMarks: e.target.value }))}
                      />
                    </div>
                  </div>
                  {problems.length > 0 && (
                    <ul className="list-disc pl-5 text-xs text-destructive">
                      {problems.slice(0, 6).map((p, i) => (
                        <li key={i}>{p}</li>
                      ))}
                    </ul>
                  )}
                </div>

                <div className="flex items-center justify-between text-xs text-muted-foreground">
                  <span>
                    {rows.length} exam{rows.length === 1 ? "" : "s"} found · {selected.length} selected ·{" "}
                    {totalQuestions} questions
                  </span>
                  {checking && (
                    <span className="flex items-center gap-1.5">
                      <Loader2 className="h-3.5 w-3.5 animate-spin" /> Checking for duplicates…
                    </span>
                  )}
                </div>

                <div className="flex flex-col gap-2">
                  {rows.map((row) => (
                    <ExamRow
                      key={row.exam.key}
                      row={row}
                      disabled={importing}
                      expanded={expanded === row.exam.key}
                      previewUrls={previewUrls}
                      onToggleExpand={() => setExpanded((k) => (k === row.exam.key ? null : row.exam.key))}
                      onSelect={(v) => patchRow(row.exam.key, { selected: v })}
                      onTitle={(v) => patchRow(row.exam.key, { title: v })}
                    />
                  ))}
                </div>
              </>
            )}
          </div>

          <DialogFooter>
            <Button
              type="button"
              variant="outline"
              disabled={importing}
              onClick={() => {
                setOpen(false);
                reset();
              }}
            >
              Close
            </Button>
            {taggable > 0 && (
              <Button
                type="button"
                variant="secondary"
                onClick={handleUpdateTags}
                disabled={!zip || importing}
                title="For exams already imported: store the old-curriculum units on their questions. Creates nothing."
              >
                Update old tags ({taggable})
              </Button>
            )}
            <Button
              type="button"
              onClick={handleImport}
              disabled={!zip || importing || checking || selected.length === 0 || problems.length > 0}
            >
              {importing ? (
                <>
                  <Loader2 className="h-4 w-4 mr-1.5 animate-spin" /> Importing…
                </>
              ) : (
                `Import ${selected.length} exam${selected.length === 1 ? "" : "s"}`
              )}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  );
}

function ExamRow({
  row,
  disabled,
  expanded,
  previewUrls,
  onToggleExpand,
  onSelect,
  onTitle,
}: {
  row: Row;
  disabled: boolean;
  expanded: boolean;
  previewUrls: Map<string, string>;
  onToggleExpand: () => void;
  onSelect: (v: boolean) => void;
  onTitle: (v: string) => void;
}) {
  const { exam, dup, run } = row;
  const questions = exam.document.questions;
  const figureCount = exam.figures.filter(Boolean).length;
  const report = dup.status === "done" ? dup.report : null;
  const duplicateAt = new Map(report?.duplicate_questions.map((d) => [d.index, d.exam_title]) ?? []);
  const finished = run.status === "done" || run.status === "skipped";
  const locked = disabled || !!exam.error || finished || !!report?.all_duplicate;

  return (
    <div className={`rounded-md border ${exam.error ? "border-destructive/40" : ""}`}>
      <div className="flex flex-wrap items-center gap-2 p-2.5">
        <input
          type="checkbox"
          className="h-4 w-4 accent-primary"
          checked={row.selected}
          disabled={locked}
          onChange={(e) => onSelect(e.target.checked)}
          aria-label={`Import ${row.title}`}
        />
        <button
          type="button"
          className="text-muted-foreground hover:text-foreground disabled:opacity-40"
          onClick={onToggleExpand}
          disabled={!!exam.error}
          aria-label="Show questions"
        >
          {expanded ? <ChevronDown className="h-4 w-4" /> : <ChevronRight className="h-4 w-4" />}
        </button>
        <Input
          className="h-8 min-w-[16rem] flex-1 text-sm"
          value={row.title}
          disabled={disabled || finished || !!exam.error}
          onChange={(e) => onTitle(e.target.value)}
        />
        <Badge variant="secondary" className="text-xs">
          {questions.length} q
        </Badge>
        {figureCount > 0 && (
          <Badge variant="secondary" className="text-xs gap-1">
            <ImageIcon className="h-3 w-3" /> {figureCount}
          </Badge>
        )}
        <RowStatus row={row} />
      </div>

      {(exam.error || exam.warnings.length > 0 || (report && report.duplicate_count > 0) || run.status === "failed" || dup.status === "failed" || row.tag) && (
        <div className="border-t px-3 py-2 text-xs space-y-1">
          {row.tag?.status === "running" && (
            <p className="flex items-center gap-1.5 text-muted-foreground">
              <Loader2 className="h-3 w-3 animate-spin" /> Updating old-curriculum tags…
            </p>
          )}
          {row.tag?.status === "done" && (
            <p className={row.tag.report.unmatched.length > 0 ? "text-amber-700 dark:text-amber-400" : "text-emerald-700 dark:text-emerald-400"}>
              Old tags: {row.tag.report.matched} of {row.tag.report.tagged} questions found and tagged
              {row.tag.report.unmatched.length > 0 &&
                ` · not found: ${row.tag.report.unmatched.slice(0, 8).map((i) => `#${i + 1}`).join(", ")}${row.tag.report.unmatched.length > 8 ? "…" : ""} (import this exam first)`}
            </p>
          )}
          {row.tag?.status === "failed" && <p className="text-destructive">Tag update failed: {row.tag.message}</p>}
          {exam.error && <p className="text-destructive">{exam.error}</p>}
          {run.status === "failed" && <p className="text-destructive">Import failed: {run.message}</p>}
          {run.status === "skipped" && <p className="text-muted-foreground">{run.message}</p>}
          {dup.status === "failed" && (
            <p className="text-amber-700 dark:text-amber-400">
              Could not check for duplicates ({dup.message}). The server still refuses an exam that
              was already added in full.
            </p>
          )}
          {report && report.duplicate_count > 0 && (
            <p className={report.all_duplicate ? "text-destructive" : "text-amber-700 dark:text-amber-400"}>
              {report.all_duplicate
                ? "Already added: every question is in "
                : `${report.duplicate_count} of ${report.total_questions} questions are already in `}
              {report.existing_exams.map((e) => e.title).join(", ")}.
            </p>
          )}
          {exam.warnings.map((w, i) => (
            <p key={i} className="text-amber-700/90 dark:text-amber-400/90">{w}</p>
          ))}
        </div>
      )}

      {expanded && !exam.error && (
        <div className="border-t p-3 flex flex-col gap-3 max-h-[28rem] overflow-y-auto">
          <p className="text-xs font-semibold uppercase tracking-wide text-muted-foreground">
            Questions: the ticked option is what will be graded as correct
          </p>
          {questions.map((q, i) => {
            const figure = exam.figures[i];
            return (
              <div key={i} className="rounded-md border p-3">
                <p className="text-sm font-medium whitespace-pre-line">
                  {i + 1}. {q.text}
                </p>
                {(q.chapter || q.old_chapter || duplicateAt.has(i)) && (
                  <div className="mt-1.5 flex flex-wrap gap-1.5">
                    {q.chapter && <Badge variant="secondary" className="text-xs">{q.chapter}</Badge>}
                    {q.old_chapter && (
                      <Badge variant="outline" className="text-xs">Old curriculum · {q.old_chapter}</Badge>
                    )}
                    {duplicateAt.has(i) && (
                      <Badge variant="outline" className="text-xs gap-1 border-amber-500/50 text-amber-700 dark:text-amber-400">
                        <Copy className="h-3 w-3" /> Already in {duplicateAt.get(i)}
                      </Badge>
                    )}
                  </div>
                )}
                {figure && previewUrls.get(figure) && (
                  // eslint-disable-next-line @next/next/no-img-element
                  <img
                    src={previewUrls.get(figure)}
                    alt={`Figure for question ${i + 1}`}
                    className="mt-2 max-h-64 rounded border bg-white object-contain"
                  />
                )}
                <ul className="mt-2 space-y-1">
                  {resolvePreviewAnswers(q).map((a, j) => (
                    <li
                      key={j}
                      className={
                        a.isCorrect
                          ? "flex items-center gap-2 text-sm font-medium text-emerald-700 dark:text-emerald-400"
                          : "flex items-center gap-2 text-sm text-muted-foreground"
                      }
                    >
                      {a.isCorrect ? <Check className="h-3.5 w-3.5 shrink-0" /> : <span className="h-3.5 w-3.5 shrink-0" />}
                      <span>
                        {String.fromCharCode(65 + j)}. {a.text}
                      </span>
                    </li>
                  ))}
                </ul>
                {q.explanation && (
                  <p className="mt-2 text-xs text-muted-foreground border-t pt-2 whitespace-pre-line">
                    <span className="font-medium">Explanation: </span>
                    {q.explanation}
                  </p>
                )}
              </div>
            );
          })}
        </div>
      )}
    </div>
  );
}

function RowStatus({ row }: { row: Row }) {
  const { exam, dup, run } = row;
  if (exam.error) {
    return (
      <Badge variant="outline" className="text-xs gap-1 border-destructive/50 text-destructive">
        <X className="h-3 w-3" /> Cannot import
      </Badge>
    );
  }
  if (run.status === "running") {
    return (
      <span className="flex items-center gap-1.5 text-xs text-muted-foreground">
        <Loader2 className="h-3.5 w-3.5 animate-spin" /> {run.step}
      </span>
    );
  }
  if (run.status === "done") {
    return (
      <Badge variant="outline" className="text-xs gap-1 border-emerald-500/50 text-emerald-700 dark:text-emerald-400">
        <Check className="h-3 w-3" /> Imported
      </Badge>
    );
  }
  if (run.status === "skipped") {
    return (
      <Badge variant="outline" className="text-xs gap-1">
        <Copy className="h-3 w-3" /> Already added
      </Badge>
    );
  }
  if (run.status === "failed") {
    return (
      <Badge variant="outline" className="text-xs gap-1 border-destructive/50 text-destructive">
        <AlertTriangle className="h-3 w-3" /> Failed
      </Badge>
    );
  }
  if (dup.status === "checking" || dup.status === "pending") {
    return <Loader2 className="h-3.5 w-3.5 animate-spin text-muted-foreground" />;
  }
  if (dup.status === "done") {
    if (dup.report.all_duplicate) {
      return (
        <Badge variant="outline" className="text-xs gap-1 border-destructive/50 text-destructive">
          <Copy className="h-3 w-3" /> Already added
        </Badge>
      );
    }
    if (dup.report.duplicate_count > 0) {
      return (
        <Badge variant="outline" className="text-xs gap-1 border-amber-500/50 text-amber-700 dark:text-amber-400">
          <Copy className="h-3 w-3" /> {dup.report.duplicate_count} already added
        </Badge>
      );
    }
    return (
      <Badge variant="outline" className="text-xs">
        New
      </Badge>
    );
  }
  return null;
}

function mimeFor(path: string): string {
  const ext = path.split(".").pop()?.toLowerCase();
  if (ext === "jpg" || ext === "jpeg") return "image/jpeg";
  if (ext === "gif") return "image/gif";
  if (ext === "webp") return "image/webp";
  return "image/png";
}
