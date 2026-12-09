import { getRouteAdminSession } from "@/lib/auth/session";
import { getSystemUsage } from "@/lib/api/system-usage";
import { ApiError, friendlyMessage } from "@/lib/api/errors";

export const dynamic = "force-dynamic";

export async function GET(req: Request) {
  const session = await getRouteAdminSession();
  if (!session) {
    return Response.json({ message: "Unauthorized" }, { status: 401 });
  }

  const refresh = new URL(req.url).searchParams.get("refresh") === "1";
  try {
    return Response.json(await getSystemUsage(refresh));
  } catch (err) {
    if (err instanceof ApiError) {
      return Response.json({ message: friendlyMessage(err) }, { status: err.status });
    }
    return Response.json({ message: "Failed to load usage." }, { status: 500 });
  }
}
