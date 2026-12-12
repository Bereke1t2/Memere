import { updateExamImportTags } from "@/lib/api/endpoints";
import { ImportDocumentSchema } from "@/lib/api/schemas";
import { withStaff, validationResponse } from "@/lib/api/route-guard";

// Re-reads an exam file that was already imported and stores its
// old-curriculum unit tags on the matching questions. Creates nothing.
export async function POST(req: Request) {
  const body = await req.json().catch(() => ({}));
  const parsed = ImportDocumentSchema.safeParse(body);
  if (!parsed.success) {
    return validationResponse(parsed.error.issues.map((i) => `${i.path.join(".")}: ${i.message}`));
  }
  if (parsed.data.kind !== "exam") {
    return validationResponse(["kind: tag updates are only available for exams"]);
  }
  return withStaff("Failed to update the tags.", () => updateExamImportTags(parsed.data));
}
