import { requireAdmin } from "@/lib/auth/session";
import { SystemHealthDashboard } from "@/components/dashboard/system-health-dashboard";
import { SystemUsagePanel } from "@/components/dashboard/system-usage-panel";

export const dynamic = "force-dynamic";

export default async function SystemHealthPage() {
  await requireAdmin();

  return (
    <div className="flex flex-col gap-6">
      <div>
        <h1 className="text-2xl font-bold tracking-tight">System Health & Diagnostics</h1>
        <p className="text-sm text-muted-foreground mt-0.5">
          How much of the database, Redis and file storage is used, plus live server telemetry
        </p>
      </div>

      <SystemUsagePanel />

      <div>
        <h2 className="text-lg font-semibold tracking-tight">Live server</h2>
        <p className="text-xs text-muted-foreground">CPU, memory and connection pools, sampled every few seconds.</p>
      </div>
      <SystemHealthDashboard />
    </div>
  );
}
