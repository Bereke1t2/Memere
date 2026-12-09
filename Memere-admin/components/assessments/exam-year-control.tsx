"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { CalendarDays, Loader2, Pencil } from "lucide-react";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { clientAction } from "@/lib/client-action";

/**
 * Shows and edits an exam's year (Ethiopian calendar). The student app lists
 * past entrance exams by this year, so an exam without one only shows up
 * under its subject.
 */
export function ExamYearControl({ examId, year }: { examId: string; year: number | null }) {
  const [editing, setEditing] = useState(false);
  const [value, setValue] = useState(year ? String(year) : "");
  const [saving, setSaving] = useState(false);
  const router = useRouter();

  async function save(next: number) {
    if (next !== 0 && (!Number.isInteger(next) || next < 1950 || next > 2100)) {
      toast.error("Enter a year between 1950 and 2100 (E.C.).");
      return;
    }
    setSaving(true);
    try {
      await clientAction(`/api/teacher/exams/${examId}`, { year: next }, "PUT");
      toast.success(next ? `Year set to ${next} E.C.` : "Year removed.");
      setEditing(false);
      router.refresh();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Failed to save the year.");
    } finally {
      setSaving(false);
    }
  }

  if (!editing) {
    return (
      <button
        type="button"
        onClick={() => {
          setValue(year ? String(year) : "");
          setEditing(true);
        }}
        className="inline-flex items-center gap-1 rounded-md border border-dashed px-2 py-0.5 text-xs hover:bg-muted"
        title="Set the exam year"
      >
        <CalendarDays className="h-3 w-3" />
        {year ? `${year} E.C.` : "No year"}
        <Pencil className="h-3 w-3 opacity-60" />
      </button>
    );
  }

  return (
    <form
      className="inline-flex items-center gap-1.5"
      onSubmit={(e) => {
        e.preventDefault();
        save(value.trim() ? Number(value) : 0);
      }}
    >
      <Input
        autoFocus
        type="number"
        min="1950"
        max="2100"
        placeholder="e.g. 2018"
        value={value}
        onChange={(e) => setValue(e.target.value)}
        className="h-7 w-24 text-xs"
        aria-label="Exam year (E.C.)"
      />
      <span className="text-xs text-muted-foreground">E.C.</span>
      <Button type="submit" size="sm" className="h-7 px-2 text-xs" disabled={saving}>
        {saving ? <Loader2 className="h-3 w-3 animate-spin" /> : "Save"}
      </Button>
      {year != null && (
        <Button type="button" size="sm" variant="ghost" className="h-7 px-2 text-xs" disabled={saving} onClick={() => save(0)}>
          Remove
        </Button>
      )}
      <Button type="button" size="sm" variant="ghost" className="h-7 px-2 text-xs" disabled={saving} onClick={() => setEditing(false)}>
        Cancel
      </Button>
    </form>
  );
}
