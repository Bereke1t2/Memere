import { checkExamImportDuplicates } from "@/lib/api/endpoints";
import { ImportDocumentSchema } from "@/lib/api/schemas";
import { withStaff, validationResponse } from "@/lib/api/route-guard";

// Asks the backend which questions of an exam import already exist in the
// destination. Read-only: the import preview calls it before the operator
// confirms, so an exam that is already on the platform is caught up front.
export async function POST(req: Request) {
  const body = await req.json().catch(() => ({}));
  const parsed = ImportDocumentSchema.safeParse(body);
  if (!parsed.success) {
    return validationResponse(parsed.error.issues.map((i) => `${i.path.join(".")}: ${i.message}`));
  }
  if (parsed.data.kind !== "exam") {
    return validationResponse(["kind: duplicate checks are only available for exams"]);
  }
  return withStaff("Failed to check for duplicates.", () => checkExamImportDuplicates(parsed.data));
}
