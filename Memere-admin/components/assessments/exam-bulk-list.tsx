"use client";

import { useMemo, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { Eye, EyeOff, Loader2, Search, X } from "lucide-react";
import { toast } from "sonner";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { clientAction } from "@/lib/client-action";
import { formatGrade } from "@/lib/format";
import type { Exam } from "@/lib/api/schemas";

/**
 * The exams list with a checkbox on each row, so staff can publish or
 * unpublish many exams at once. Chapter exams are left out of the selection:
 * the server publishes and unpublishes them by itself from their sources.
 * Search and filters narrow what is shown; "select all" only picks the exams
 * that are currently shown.
 */

const selectClass =
  "h-9 rounded-md border border-input bg-background px-2 text-sm focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring";

type Status = "all" | "published" | "draft";
type Kind = "all" | "full" | "chapter";
export function ExamBulkList({
  exams,
  courseTitles,
}: {
  exams: Exam[];
  courseTitles: Record<string, string>;
}) {
  const router = useRouter();
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [working, setWorking] = useState<null | "publish" | "unpublish">(null);
  const [progress, setProgress] = useState(0);

  const [query, setQuery] = useState("");
  const [subject, setSubject] = useState("all");
  const [grade, setGrade] = useState("all");
  const [status, setStatus] = useState<Status>("all");
  const [kind, setKind] = useState<Kind>("all");

  const subjects = useMemo(
    () => [...new Set(exams.map((e) => e.subject).filter((s): s is string => !!s))].sort(),
    [exams]
  );
  const grades = useMemo(
    () => [...new Set(exams.map((e) => e.grade).filter((g): g is number => g != null))].sort((a, b) => a - b),
    [exams]
  );

  const visible = useMemo(() => {
    const q = query.trim().toLowerCase();
    return exams.filter((e) => {
      if (q && !`${e.title} ${e.subject ?? ""} ${e.year ?? ""}`.toLowerCase().includes(q)) return false;
      if (subject !== "all" && e.subject !== subject) return false;
      if (grade !== "all" && String(e.grade) !== grade) return false;
      if (status === "published" && !e.is_published) return false;
      if (status === "draft" && e.is_published) return false;
      if (kind === "full" && e.chapter) return false;
      if (kind === "chapter" && !e.chapter) return false;
      return true;
    });
  }, [exams, query, subject, grade, status, kind]);

  const filtering = query !== "" || subject !== "all" || grade !== "all" || status !== "all" || kind !== "all";
  function clearFilters() {
    setQuery("");
    setSubject("all");
    setGrade("all");
    setStatus("all");
    setKind("all");
  }

  const selectable = useMemo(() => visible.filter((e) => !e.chapter), [visible]);
  const drafts = useMemo(() => selectable.filter((e) => !e.is_published), [selectable]);
  const chosen = exams.filter((e) => !e.chapter && selected.has(e.id));
  const visibleChosen = selectable.filter((e) => selected.has(e.id)).length;
  const toPublish = chosen.filter((e) => !e.is_published);
  const toUnpublish = chosen.filter((e) => e.is_published);
  const allSelected = selectable.length > 0 && visibleChosen === selectable.length;

  function toggle(id: string) {
    setSelected((prev) => {
      const next = new Set(prev);
      if (next.has(id)) next.delete(id);
      else next.add(id);
      return next;
    });
  }

  function toggleAll() {
    setSelected((prev) => {
      const next = new Set(prev);
      for (const e of selectable) {
        if (allSelected) next.delete(e.id);
        else next.add(e.id);
      }
      return next;
    });
  }

  async function run(action: "publish" | "unpublish") {
    const targets = action === "publish" ? toPublish : toUnpublish;
    if (targets.length === 0) return;
    setWorking(action);
    setProgress(0);
    const failed: { exam: Exam; message: string }[] = [];
    // One at a time: each publish rebuilds the chapter exams of its subject,
    // and running them side by side would race on the same chapter rows.
    for (const exam of targets) {
      try {
        await clientAction(`/api/teacher/exams/${exam.id}/${action}`, {});
      } catch (err) {
        failed.push({ exam, message: err instanceof Error ? err.message : "Failed" });
      }
      setProgress((p) => p + 1);
    }
    const done = targets.length - failed.length;
    const verb = action === "publish" ? "published" : "unpublished";
    if (done > 0) toast.success(`${done} exam${done === 1 ? "" : "s"} ${verb}.`);
    if (failed.length > 0) {
      toast.error(
        `${failed.length} failed: ${failed
          .slice(0, 3)
          .map((f) => `${f.exam.title} (${f.message})`)
          .join("; ")}${failed.length > 3 ? "…" : ""}`
      );
    }
    // Keep only the failed ones selected so they can be retried.
    setSelected(new Set(failed.map((f) => f.exam.id)));
    setWorking(null);
    router.refresh();
  }

  const total = working === "publish" ? toPublish.length : toUnpublish.length;

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center gap-2">
        <div className="relative min-w-[220px] flex-1">
          <Search className="pointer-events-none absolute left-2.5 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" />
          <Input
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Search by title, subject or year"
            className="h-9 pl-8"
            aria-label="Search exams"
          />
        </div>
        <select className={selectClass} value={subject} onChange={(e) => setSubject(e.target.value)} aria-label="Subject">
          <option value="all">All subjects</option>
          {subjects.map((s) => (
            <option key={s} value={s}>
              {s}
            </option>
          ))}
        </select>
        <select className={selectClass} value={grade} onChange={(e) => setGrade(e.target.value)} aria-label="Grade">
          <option value="all">All grades</option>
          {grades.map((g) => (
            <option key={g} value={String(g)}>
              {formatGrade(g)}
            </option>
          ))}
        </select>
        <select
          className={selectClass}
          value={status}
          onChange={(e) => setStatus(e.target.value as Status)}
          aria-label="Status"
        >
          <option value="all">Published and drafts</option>
          <option value="published">Published only</option>
          <option value="draft">Drafts only</option>
        </select>
        <select className={selectClass} value={kind} onChange={(e) => setKind(e.target.value as Kind)} aria-label="Type">
          <option value="all">All types</option>
          <option value="full">Full exams</option>
          <option value="chapter">Chapter exams</option>
        </select>
        {filtering && (
          <Button size="sm" variant="ghost" onClick={clearFilters}>
            Clear filters
          </Button>
        )}
      </div>

      <p className="text-xs text-muted-foreground">
        {filtering ? `Showing ${visible.length} of ${exams.length} exams` : `${exams.length} exams`}
      </p>

      <div className="sticky top-0 z-10 flex flex-wrap items-center justify-between gap-3 rounded-lg border bg-background/95 px-4 py-2 backdrop-blur">
        <div className="flex flex-wrap items-center gap-3 text-sm">
          <label className="flex cursor-pointer items-center gap-2">
            <input
              type="checkbox"
              className="h-4 w-4 accent-primary"
              checked={allSelected}
              onChange={toggleAll}
              disabled={working !== null || selectable.length === 0}
              aria-label="Select all exams"
            />
            Select {filtering ? "shown" : "all"}
          </label>
          {drafts.length > 0 && (
            <button
              type="button"
              className="text-xs text-muted-foreground underline-offset-2 hover:underline disabled:opacity-50"
              onClick={() => setSelected((prev) => new Set([...prev, ...drafts.map((e) => e.id)]))}
              disabled={working !== null}
            >
              Select {filtering ? "shown" : "all"} drafts ({drafts.length})
            </button>
          )}
          {chosen.length > 0 && (
            <span className="text-muted-foreground">
              {chosen.length} selected
              {chosen.length > visibleChosen && ` (${chosen.length - visibleChosen} not shown)`}
            </span>
          )}
        </div>
        {chosen.length > 0 && (
          <div className="flex items-center gap-2">
            {working ? (
              <span className="flex items-center gap-1.5 text-sm text-muted-foreground">
                <Loader2 className="h-4 w-4 animate-spin" />
                {working === "publish" ? "Publishing" : "Unpublishing"} {progress}/{total}
              </span>
            ) : (
              <>
                <Button size="sm" onClick={() => run("publish")} disabled={toPublish.length === 0}>
                  <Eye className="mr-1.5 h-4 w-4" />
                  Publish ({toPublish.length})
                </Button>
                <Button
                  size="sm"
                  variant="outline"
                  onClick={() => run("unpublish")}
                  disabled={toUnpublish.length === 0}
                >
                  <EyeOff className="mr-1.5 h-4 w-4" />
                  Unpublish ({toUnpublish.length})
                </Button>
                <Button size="sm" variant="ghost" onClick={() => setSelected(new Set())} aria-label="Clear selection">
                  <X className="h-4 w-4" />
                </Button>
              </>
            )}
          </div>
        )}
      </div>

      {visible.length === 0 && (
        <p className="rounded-lg border border-dashed p-6 text-center text-sm text-muted-foreground">
          No exams match these filters.
        </p>
      )}

      {visible.map((exam) => {
        const canSelect = !exam.chapter;
        const isSelected = selected.has(exam.id);
        return (
          <div
            key={exam.id}
            className={`flex items-start gap-3 rounded-lg border p-4 transition-colors hover:bg-muted/40 ${
              isSelected ? "border-primary/60 bg-primary/5" : ""
            }`}
          >
            <input
              type="checkbox"
              className="mt-0.5 h-4 w-4 shrink-0 accent-primary disabled:opacity-30"
              checked={isSelected}
              onChange={() => toggle(exam.id)}
              disabled={!canSelect || working !== null}
              title={canSelect ? undefined : "Chapter exams are published automatically"}
              aria-label={`Select ${exam.title}`}
            />
            <Link href={`/exams/${exam.id}`} className="min-w-0 flex-1">
              <div className="flex flex-wrap items-start justify-between gap-3">
                <div className="min-w-0">
                  <p className="text-sm font-medium">
                    {exam.title}
                    {exam.chapter && (
                      <Badge variant="outline" className="ml-2 align-middle text-xs">
                        Chapter exam
                      </Badge>
                    )}
                  </p>
                  <div className="mt-1 flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-muted-foreground">
                    {exam.subject && <span>{exam.subject}</span>}
                    {exam.grade != null && <span>{formatGrade(exam.grade)}</span>}
                    {!exam.chapter && (
                      <span className={exam.year ? undefined : "text-amber-600 dark:text-amber-400"}>
                        {exam.year ? `${exam.year} E.C.` : "No year"}
                      </span>
                    )}
                    {exam.duration_minutes != null && <span>{exam.duration_minutes}m</span>}
                    <span>
                      {exam.pass_marks ?? 0}/{exam.total_marks ?? 0} to pass
                    </span>
                    <span>
                      {exam.course_id ? (courseTitles[exam.course_id] ?? "Course") : "Standalone"}
                    </span>
                  </div>
                </div>
                <Badge variant={exam.is_published ? "default" : "outline"} className="shrink-0 text-xs">
                  {exam.is_published ? "Published" : "Draft"}
                </Badge>
              </div>
            </Link>
          </div>
        );
      })}
    </div>
  );
}
