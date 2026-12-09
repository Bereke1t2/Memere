import { getRouteAdminSession } from "@/lib/auth/session";
import { apiFetch } from "@/lib/api/server";
import { ApiError, friendlyMessage } from "@/lib/api/errors";

export const dynamic = "force-dynamic";

// Proxies the backend's admin-only server stats with the admin's own token.
export async function GET() {
  const session = await getRouteAdminSession();
  if (!session) {
    return Response.json({ message: "Unauthorized" }, { status: 401 });
  }

  try {
    return Response.json(await apiFetch("/admin/system/stats"));
  } catch (err: unknown) {
    if (err instanceof ApiError) {
      return Response.json({ message: friendlyMessage(err) }, { status: err.status });
    }
    const message = err instanceof Error ? err.message : "Failed to fetch system metrics";
    return Response.json({ message }, { status: 502 });
  }
}
