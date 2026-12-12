import { unzipSync } from "fflate";
import { IMPORT_FORMAT_VERSION, type ImportDocument, type ImportQuestion } from "@/lib/api/schemas";
import { htmlToText, parseJsonLenient } from "./dialects";
import { collectWarnings, parseImportFile, ParseError } from "./parse";

/**
 * Reads a .zip of past exams into one import document per exam.
 *
 * Two layouts are understood:
 *
 *   1. An exam pack, as the content team exports them: a `*manifest.json` that
 *      lists the exams, one JSON array of questions per exam, and an images
 *      folder with the figures the questions point at. One data file can hold
 *      two papers (2015 Natural/Social Science, 2018 Round 1/Round 3); they are
 *      told apart by the question id prefix, which is the manifest's exam id.
 *   2. Anything else: every .json/.html file in the zip is read on its own with
 *      the single-file importer, one exam per file.
 *
 * Nothing is uploaded here. The result is a proposal the batch dialog shows for
 * review; figures stay as bytes until the operator confirms.
 */

/** One exam found in the zip. */
export interface PackExam {
  /** Stable key: the manifest id, or the file path. */
  key: string;
  /** Where it came from, for the list. */
  source: string;
  document: ImportDocument;
  /** Per question, the zip path of its figure, if it has one. */
  figures: (string | undefined)[];
  warnings: string[];
  /** Set when this exam cannot be imported; the others still can. */
  error?: string;
}

export interface ExamZip {
  /** "pack" when a manifest was found, otherwise "files". */
  layout: "pack" | "files";
  subject?: string;
  exams: PackExam[];
  /** Figure bytes by zip path. */
  figures: Map<string, Uint8Array>;
  warnings: string[];
}

// Limits on what is unpacked, so a hostile or broken zip cannot exhaust memory.
const MAX_ENTRY_BYTES = 20 * 1024 * 1024;
const MAX_TOTAL_BYTES = 200 * 1024 * 1024;
const DATA_EXT = /\.(json|html?)$/i;
const IMAGE_EXT = /\.(png|jpe?g|gif|webp)$/i;

export function readExamZip(bytes: Uint8Array): ExamZip {
  let total = 0;
  let entries: Record<string, Uint8Array>;
  try {
    entries = unzipSync(bytes, {
      filter: (f) => {
        const name = f.name;
        if (name.endsWith("/") || name.startsWith("__MACOSX/") || /(^|\/)\./.test(name)) return false;
        if (!DATA_EXT.test(name) && !IMAGE_EXT.test(name)) return false;
        if (f.originalSize > MAX_ENTRY_BYTES) return false;
        total += f.originalSize;
        if (total > MAX_TOTAL_BYTES) {
          throw new ParseError("This zip unpacks to more than 200 MB, which is too large to import.");
        }
        return true;
      },
    });
  } catch (err) {
    if (err instanceof ParseError) throw err;
    throw new ParseError(
      `This file could not be opened as a zip: ${err instanceof Error ? err.message : "unknown error"}`
    );
  }

  const figures = new Map<string, Uint8Array>();
  const data = new Map<string, Uint8Array>();
  for (const [name, content] of Object.entries(entries)) {
    if (IMAGE_EXT.test(name)) figures.set(name, content);
    else data.set(name, content);
  }

  const manifest = findManifest(data);
  if (manifest) return readPack(manifest, data, figures);
  return readLooseFiles(data, figures);
}

// ---- exam packs ---------------------------------------------------------------

interface ManifestExam {
  id: string;
  jsonFile: string;
  label?: string;
  round?: string;
  year?: number;
  totalCount?: number;
}

interface Manifest {
  path: string;
  subject?: string;
  exams: ManifestExam[];
}

const decoder = new TextDecoder("utf-8");

function findManifest(data: Map<string, Uint8Array>): Manifest | null {
  for (const [path, content] of data) {
    if (!/manifest\.json$/i.test(path)) continue;
    let raw: unknown;
    try {
      raw = parseJsonLenient(decoder.decode(content)).value;
    } catch {
      continue;
    }
    if (!raw || typeof raw !== "object") continue;
    const obj = raw as Record<string, unknown>;
    if (!Array.isArray(obj.exams)) continue;
    const exams = obj.exams.filter(
      (e): e is ManifestExam =>
        !!e && typeof e === "object" && typeof (e as ManifestExam).id === "string" &&
        typeof (e as ManifestExam).jsonFile === "string"
    );
    if (exams.length === 0) continue;
    return { path, subject: typeof obj.subject === "string" ? obj.subject.trim() : undefined, exams };
  }
  return null;
}

/**
 * Paths inside a manifest are relative to the pack root, which is usually the
 * folder above the manifest's own (`maths/data/x_manifest.json` lists
 * `data/x_2002.json`). Both candidates are tried.
 */
function resolveIn(manifestPath: string, rel: string, has: (p: string) => boolean): string | undefined {
  const clean = rel.replace(/^\.?\//, "");
  const dir = manifestPath.includes("/") ? manifestPath.slice(0, manifestPath.lastIndexOf("/") + 1) : "";
  const parent = dir ? dir.replace(/[^/]*\/$/, "") : "";
  for (const base of [parent, dir, ""]) {
    if (has(base + clean)) return base + clean;
  }
  return undefined;
}

/** One question as the pack files write it. Every field is untrusted. */
interface PackRow {
  id?: unknown;
  qNum?: unknown;
  round?: unknown;
  questionText?: unknown;
  options?: unknown;
  correctAnswer?: unknown;
  explanation?: unknown;
  image?: unknown;
  imageContainsOptions?: unknown;
  inNewCurriculum?: unknown;
  newGrade?: unknown;
  newUnit?: unknown;
  newUnitTitle?: unknown;
  oldGrade?: unknown;
  oldUnit?: unknown;
}

function readPack(manifest: Manifest, data: Map<string, Uint8Array>, figures: Map<string, Uint8Array>): ExamZip {
  const subject = manifest.subject;
  const parsedFiles = new Map<string, { rows: unknown[]; repairs: number } | Error>();

  const exams = manifest.exams.map((me): PackExam => {
    const source = me.jsonFile;
    const title = [subject, "EUEE", me.label?.trim() || me.id].filter(Boolean).join(" ");
    const empty: PackExam = {
      key: me.id,
      source,
      document: examDocument(title, subject, me.round, []),
      figures: [],
      warnings: [],
    };

    const path = resolveIn(manifest.path, me.jsonFile, (p) => data.has(p));
    if (!path) return { ...empty, error: `The data file ${me.jsonFile} is not in the zip.` };

    let file = parsedFiles.get(path);
    if (!file) {
      try {
        const read = parseJsonLenient(decoder.decode(data.get(path)!));
        file = Array.isArray(read.value)
          ? { rows: read.value, repairs: read.repairs }
          : new Error(`${me.jsonFile} is not a list of questions.`);
      } catch (err) {
        file = new Error(`${me.jsonFile} is not valid JSON: ${err instanceof Error ? err.message : "parse failed"}`);
      }
      parsedFiles.set(path, file);
    }
    if (file instanceof Error) return { ...empty, error: file.message };

    const rows = rowsForExam(file.rows as PackRow[], me);
    if (rows.length === 0) return { ...empty, error: `No questions for ${me.id} were found in ${me.jsonFile}.` };

    try {
      const converted = convertRows(rows, (img) =>
        resolveIn(manifest.path, img, (p) => figures.has(p))
      );
      const document = examDocument(title, subject, me.round, converted.questions);
      const warnings = [...converted.warnings, ...collectWarnings(document)];
      if (me.totalCount && me.totalCount !== rows.length) {
        warnings.unshift(
          `The manifest says ${me.totalCount} questions, but ${rows.length} were found for this exam.`
        );
      }
      if (file.repairs > 0) {
        warnings.push(`${file.repairs} invalid escape sequence(s) in ${me.jsonFile} were read as literal backslashes.`);
      }
      return { ...empty, document, figures: converted.figures, warnings };
    } catch (err) {
      return { ...empty, error: err instanceof Error ? err.message : "This exam could not be read." };
    }
  });

  return { layout: "pack", subject, exams, figures, warnings: [] };
}

/**
 * Picks this exam's questions out of a data file. A file holding two papers
 * prefixes every question id with its exam id ("2015_ns_q3"); a file holding one
 * paper may not, in which case all of it belongs to this exam.
 */
function rowsForExam(rows: PackRow[], me: ManifestExam): PackRow[] {
  const prefix = `${me.id}_q`;
  const byId = rows.filter((r) => typeof r.id === "string" && r.id.startsWith(prefix));
  let picked = byId;
  if (picked.length === 0 && me.round) {
    picked = rows.filter((r) => r.round === me.round);
  }
  if (picked.length === 0) picked = rows;
  return [...picked].sort((a, b) => num(a.qNum, 0) - num(b.qNum, 0));
}

// LaTeX written with a single backslash inside JSON turns \frac into a form feed
// followed by "rac", \text into a tab + "ext", and so on. Each such control
// character is directly followed by a letter, and real question content never
// contains one, so mapping it back to backslash + letter restores the command
// exactly.
const CONTROL_TO_ESCAPE: Record<string, string> = {
  "\t": "\\t",
  "\f": "\\f",
  "\v": "\\v",
  "\b": "\\b",
  "\r": "\\r",
};

export function repairLatexEscapes(s: string): { text: string; repairs: number } {
  let repairs = 0;
  const text = s.replace(/[\t\f\v\b\r](?=[A-Za-z])/g, (c) => {
    repairs++;
    return CONTROL_TO_ESCAPE[c];
  });
  return { text, repairs };
}

// The markup the pack files use. Any other "<" is maths ("x<k"), not a tag,
// and is escaped so the HTML reader keeps it as text.
const KNOWN_TAG = /<(?!\/?\s*(?:br|b|strong|i|em|u|p|div|span|ul|ol|li|table|thead|tbody|tr|td|th|sub|sup)\b)/gi;

/**
 * Readies one field for htmlToText: stray "<" are escaped, and table cells are
 * separated with " | " so a frequency table reads "X | 0-9 | 10-19" rather than
 * running its cells together. Rows already become lines.
 */
export function prepareMarkup(s: string): string {
  return s.replace(KNOWN_TAG, "&lt;").replace(/<\/\s*t[hd]\s*>\s*(?=<\s*t[hd]\b)/gi, " | ");
}

interface Converted {
  questions: ImportQuestion[];
  figures: (string | undefined)[];
  warnings: string[];
}

function convertRows(rows: PackRow[], resolveFigure: (img: string) => string | undefined): Converted {
  const questions: ImportQuestion[] = [];
  const figures: (string | undefined)[] = [];
  let repaired = 0;
  let leftoverControl = 0;
  let oldOnly = 0;
  let oldUntagged = 0;
  let optionsInFigure = 0;
  const disagreements: string[] = [];

  const clean = (raw: unknown): string => {
    const { text, repairs } = repairLatexEscapes(typeof raw === "string" ? raw : "");
    repaired += repairs;
    if (/[\t\f\v\b\r]/.test(text.replace(/\r\n/g, "\n"))) leftoverControl++;
    return htmlToText(prepareMarkup(text));
  };

  rows.forEach((row, i) => {
    const n = i + 1;
    const text = clean(row.questionText);
    if (!text) throw new ParseError(`Question ${n} has no question text.`);

    // Options come as {"A": "...", "B": "..."} (or a plain list). Letter keys are
    // put in letter order so "B" is always the second option.
    let labels: string[];
    let options: string[];
    if (Array.isArray(row.options)) {
      options = row.options.map((o) => clean(String(o ?? "")));
      labels = options.map((_, j) => String.fromCharCode(65 + j));
    } else if (row.options && typeof row.options === "object") {
      const entries = Object.entries(row.options as Record<string, unknown>).sort(([a], [b]) =>
        a.localeCompare(b)
      );
      labels = entries.map(([k]) => k.trim().toUpperCase());
      options = entries.map(([, v]) => clean(String(v ?? "")));
    } else {
      throw new ParseError(`Question ${n} ("${clip(text)}") has no options.`);
    }
    if (options.length < 2) {
      throw new ParseError(`Question ${n} ("${clip(text)}") has ${options.length} option(s); at least 2 are required.`);
    }
    const blank = options.findIndex((o) => !o);
    if (blank >= 0) {
      throw new ParseError(`Question ${n} ("${clip(text)}") has an empty option ${labels[blank]}.`);
    }

    // The answer key is a letter ("B") or a 0-based index. Anything else aborts
    // this exam rather than guessing, since it decides how every sitting is graded.
    let correct = -1;
    if (typeof row.correctAnswer === "string") {
      correct = labels.indexOf(row.correctAnswer.trim().toUpperCase());
    } else if (typeof row.correctAnswer === "number" && Number.isInteger(row.correctAnswer)) {
      correct = row.correctAnswer;
    }
    if (correct < 0 || correct >= options.length) {
      throw new ParseError(
        `Question ${n} ("${clip(text)}") has answer ${JSON.stringify(row.correctAnswer)}, which is not one of its options.`
      );
    }

    const explanation = clean(row.explanation);
    // The explanations end with "the correct option is (B)". When that and the
    // key disagree, one of them is wrong, so the operator is told.
    const stated = [...explanation.matchAll(/correct\s+(?:option|answer|choice)\s+is\s*\(?\s*([A-Z])\b/gi)].pop();
    if (stated && labels.indexOf(stated[1].toUpperCase()) !== correct) {
      disagreements.push(`question ${n} (key ${labels[correct]}, explanation says ${stated[1].toUpperCase()})`);
    }

    let figure: string | undefined;
    if (typeof row.image === "string" && row.image.trim()) {
      figure = resolveFigure(row.image.trim());
      if (!figure) {
        throw new ParseError(`Question ${n} needs the figure ${row.image}, which is not in the zip.`);
      }
    }
    if (row.imageContainsOptions === true) optionsInFigure++;

    // Questions in the current curriculum are tagged with their grade and unit,
    // which builds the automatic chapter exams. Old-curriculum-only questions
    // stay in the paper but join no chapter.
    const grade = num(row.newGrade, 0);
    const unit = num(row.newUnit, 0);
    const unitTitle = typeof row.newUnitTitle === "string" ? row.newUnitTitle.trim() : "";
    const inCurriculum = row.inNewCurriculum !== false && grade > 0 && unit > 0 && !!unitTitle;
    if (!inCurriculum) oldOnly++;
    const chapter = inCurriculum ? `Grade ${grade} Unit ${unit}: ${unitTitle}`.slice(0, 150) : undefined;
    // Old-curriculum-only questions keep their old grade and unit, which builds
    // the old-curriculum chapter exams. The pack has no old unit titles.
    const oldGrade = num(row.oldGrade, 0);
    const oldUnit = num(row.oldUnit, 0);
    const oldChapter = !inCurriculum && oldGrade > 0 && oldUnit > 0 ? `Grade ${oldGrade} Unit ${oldUnit}` : undefined;
    if (!inCurriculum && !oldChapter) oldUntagged++;

    questions.push({
      text,
      type: "multiple_choice",
      points: 1,
      marks: 1,
      ...(explanation ? { explanation } : {}),
      ...(inCurriculum ? { topic: unitTitle } : {}),
      ...(chapter ? { chapter } : {}),
      ...(oldChapter ? { old_chapter: oldChapter } : {}),
      options,
      correct,
    });
    figures.push(figure);
  });

  const warnings: string[] = [];
  if (disagreements.length > 0) {
    warnings.push(
      `${disagreements.length} answer key(s) contradict their own explanation, check them: ${disagreements.slice(0, 5).join("; ")}${disagreements.length > 5 ? " …" : ""}`
    );
  }
  if (repaired > 0) {
    warnings.push(
      `${repaired} LaTeX command(s) written with a single backslash (\\frac, \\text, …) were repaired.`
    );
  }
  if (leftoverControl > 0) {
    warnings.push(`${leftoverControl} question(s) still contain stray control characters. Check their text.`);
  }
  if (optionsInFigure > 0) {
    warnings.push(`${optionsInFigure} question(s) show their options inside the figure.`);
  }
  if (oldOnly > 0) {
    warnings.push(
      oldUntagged > 0
        ? `${oldOnly} question(s) are only in the old curriculum; ${oldUntagged} of them have no old unit and join no chapter exam.`
        : `${oldOnly} question(s) are only in the old curriculum. They join the old-curriculum chapter exams of their old unit.`
    );
  }
  return { questions, figures, warnings };
}

function examDocument(
  title: string,
  subject: string | undefined,
  round: string | undefined,
  questions: ImportQuestion[]
): ImportDocument {
  return {
    version: IMPORT_FORMAT_VERSION,
    kind: "exam",
    exam: {
      title: title.slice(0, 200),
      subject: subject ?? "",
      // The national exam is sat at the end of grade 12.
      grade: 12,
      duration_minutes: 0,
      pass_marks: 0,
      ...(round ? { instructions: `Past paper: ${round}.` } : {}),
    },
    questions,
  };
}

// ---- loose files ----------------------------------------------------------------

function readLooseFiles(data: Map<string, Uint8Array>, figures: Map<string, Uint8Array>): ExamZip {
  const exams: PackExam[] = [];
  const paths = [...data.keys()].sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
  for (const path of paths) {
    const name = path.split("/").pop() ?? path;
    const fallbackTitle = name.replace(DATA_EXT, "").trim();
    try {
      const result = parseImportFile(name, decoder.decode(data.get(path)!), "exam");
      if (result.document.kind !== "exam" || !result.document.exam) {
        exams.push(looseError(path, fallbackTitle, "This file describes a quiz, not an exam."));
        continue;
      }
      const document: ImportDocument = {
        ...result.document,
        exam: { ...result.document.exam, title: result.document.exam.title || fallbackTitle },
      };
      exams.push({
        key: path,
        source: path,
        document,
        figures: document.questions.map(() => undefined),
        warnings: result.warnings,
      });
    } catch (err) {
      const message =
        err instanceof ParseError
          ? [err.message, ...err.issues.slice(0, 3)].join(" ")
          : err instanceof Error
            ? err.message
            : "Could not read this file.";
      exams.push(looseError(path, fallbackTitle, message));
    }
  }

  const warnings: string[] = [];
  if (exams.length === 0) {
    throw new ParseError("This zip has no exam files in it.", [
      "Expected an exam pack with a *manifest.json, or .json/.html exam files.",
    ]);
  }
  if (figures.size > 0) {
    warnings.push(
      `${figures.size} image(s) in this zip are not used: only exam packs with a manifest link questions to figures.`
    );
  }
  return { layout: "files", exams, figures: new Map(), warnings };
}

function looseError(path: string, title: string, error: string): PackExam {
  return {
    key: path,
    source: path,
    document: examDocument(title, undefined, undefined, []),
    figures: [],
    warnings: [],
    error,
  };
}

// ---- helpers --------------------------------------------------------------------

function num(v: unknown, fallback: number): number {
  const n = typeof v === "number" ? v : typeof v === "string" ? Number(v) : NaN;
  return Number.isFinite(n) ? n : fallback;
}

function clip(s: string, max = 48): string {
  const flat = s.replace(/\s+/g, " ");
  return flat.length > max ? `${flat.slice(0, max)}…` : flat;
}
