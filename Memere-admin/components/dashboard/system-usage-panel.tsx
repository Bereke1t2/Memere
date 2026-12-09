"use client";

import { useState, type ReactNode } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { AlertTriangle, Database, Gauge, HardDrive, RefreshCw, Zap } from "lucide-react";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { formatBytes, formatCount } from "@/lib/format";
import type { SystemUsage } from "@/lib/api/system-usage";

const AUTO_REFRESH_MS = 60_000;

async function fetchUsage(refresh: boolean): Promise<SystemUsage> {
  const res = await fetch(`/api/admin/system-usage${refresh ? "?refresh=1" : ""}`);
  const json = await res.json().catch(() => null);
  if (!res.ok) throw new Error(json?.message ?? `HTTP ${res.status}`);
  return json as SystemUsage;
}

export function SystemUsagePanel() {
  const queryClient = useQueryClient();
  const [refreshing, setRefreshing] = useState(false);
  const query = useQuery({
    queryKey: ["system-usage"],
    queryFn: () => fetchUsage(false),
    refetchInterval: AUTO_REFRESH_MS,
  });
  const data = query.data ?? null;
  const error = query.error ? query.error.message : null;
  const loading = query.isFetching || refreshing;

  // "Refresh" asks the backend to re-read the cached parts too (bucket size,
  // Neon API), so it bypasses the plain query function.
  async function forceRefresh() {
    setRefreshing(true);
    try {
      queryClient.setQueryData(["system-usage"], await fetchUsage(true));
    } catch {
      await query.refetch();
    } finally {
      setRefreshing(false);
    }
  }

  return (
    <section className="flex flex-col gap-4">
      <div className="flex flex-col gap-2 sm:flex-row sm:items-end sm:justify-between">
        <div>
          <h2 className="text-lg font-semibold tracking-tight">Usage &amp; limits</h2>
          <p className="text-xs text-muted-foreground">
            Storage, connections and requests compared to the plan limits.
            {data && <> Checked {new Date(data.checked_at).toLocaleTimeString()}.</>}
          </p>
        </div>
        <Button
          variant="outline"
          size="sm"
          onClick={forceRefresh}
          disabled={loading}
          className="h-8 gap-1.5 text-xs"
        >
          <RefreshCw className={`h-3.5 w-3.5 ${loading ? "animate-spin" : ""}`} />
          Refresh
        </Button>
      </div>

      {error && (
        <div className="flex items-center gap-2 rounded-lg border border-destructive/40 bg-destructive/5 px-3 py-2 text-sm text-destructive">
          <AlertTriangle className="h-4 w-4" />
          Could not load usage: {error}
        </div>
      )}

      {!data && !error && (
        <div className="grid grid-cols-1 gap-4 md:grid-cols-2 xl:grid-cols-4">
          {Array.from({ length: 4 }).map((_, i) => (
            <Card key={i} className="h-56 animate-pulse bg-muted/30" />
          ))}
        </div>
      )}

      {data && (
        <>
          <div className="grid grid-cols-1 gap-4 md:grid-cols-2 xl:grid-cols-4">
            <DatabaseCard data={data} />
            <StorageCard data={data} />
            <RedisCard data={data} />
            <TrafficCard data={data} />
          </div>
          <div className="grid grid-cols-1 gap-4 lg:grid-cols-3">
            <NeonCard data={data} />
            <TablesCard data={data} />
            <FoldersCard data={data} />
          </div>
        </>
      )}
    </section>
  );
}

// ---- cards ------------------------------------------------------------------

function DatabaseCard({ data }: { data: SystemUsage }) {
  const db = data.database;
  return (
    <UsageCard
      title="Database (Postgres)"
      icon={<Database className="h-4 w-4 text-indigo-500" />}
      error={db.error}
      used={db.size_bytes}
      limit={db.limit_bytes}
      format={formatBytes}
    >
      <Row label="Connections open" value={`${db.open_connections} / ${formatCount(db.max_connections)}`} />
      <Row label="Running queries now" value={db.active_connections} />
      <Row label="API pool in use" value={`${db.pool.acquired} / ${db.pool.max}`} />
      <Row label="Ping" value={`${db.latency_ms} ms`} />
      {db.version && <Row label="Version" value={`Postgres ${db.version.split(" ")[0]}`} />}
    </UsageCard>
  );
}

function StorageCard({ data }: { data: SystemUsage }) {
  const s = data.storage;
  return (
    <UsageCard
      title={`File storage (${providerName(s.provider)})`}
      icon={<HardDrive className="h-4 w-4 text-emerald-500" />}
      error={s.error}
      used={s.total_bytes}
      limit={s.limit_bytes}
      format={formatBytes}
      limitNote={s.provider === "b2" ? "free tier" : "limit"}
    >
      <Row label="Files" value={formatCount(s.total_objects)} />
      <Row label="Bucket" value={s.bucket || "-"} />
      <Row label="Size checked" value={timeAgo(s.checked_at)} />
    </UsageCard>
  );
}

function RedisCard({ data }: { data: SystemUsage }) {
  const r = data.redis;
  const cmdLimit = r.monthly_command_limit;
  return (
    <UsageCard
      title={`Redis${r.provider ? ` (${r.provider})` : ""}`}
      icon={<Zap className="h-4 w-4 text-amber-500" />}
      error={r.error}
      used={r.used_memory_bytes}
      limit={r.max_memory_bytes}
      format={formatBytes}
      usedLabel="memory"
    >
      <Row label="Keys" value={formatCount(r.keys)} />
      <Row label="Commands since restart" value={formatCount(r.commands_sent)} />
      <Row
        label="Per month (est.)"
        value={
          r.commands_per_month_estimate < 0
            ? "in 10 min"
            : cmdLimit > 0
              ? `${formatCount(r.commands_per_month_estimate)} / ${formatCount(cmdLimit)}`
              : formatCount(r.commands_per_month_estimate)
        }
        warn={cmdLimit > 0 && r.commands_per_month_estimate > cmdLimit * 0.8}
      />
      <Row label="Cache hit rate" value={r.hit_rate < 0 ? "-" : `${r.hit_rate}%`} />
      <Row label="Evicted keys" value={formatCount(r.evicted_keys)} warn={r.evicted_keys > 0} />
      <Row label="Ping" value={`${r.latency_ms} ms`} />
    </UsageCard>
  );
}

function TrafficCard({ data }: { data: SystemUsage }) {
  const { traffic, limits } = data.api;
  return (
    <Card>
      <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-2">
        <CardTitle className="text-xs font-medium uppercase tracking-wider text-muted-foreground">
          API requests
        </CardTitle>
        <Gauge className="h-4 w-4 text-blue-500" />
      </CardHeader>
      <CardContent>
        <div className="flex items-baseline gap-1.5">
          <span className="text-2xl font-bold tracking-tight">{formatCount(traffic.last_minute)}</span>
          <span className="text-xs text-muted-foreground">in the last minute</span>
        </div>
        <p className="mt-1 text-xs text-muted-foreground">
          Server restarted {timeAgo(traffic.since)}
        </p>
        <div className="mt-3 space-y-1.5 border-t pt-2">
          <Row label="Last hour" value={formatCount(traffic.last_hour)} />
          <Row label="Busiest minute" value={formatCount(traffic.peak_per_minute)} />
          <Row label="Total since restart" value={formatCount(traffic.total)} />
          <Row label="Blocked (429)" value={formatCount(traffic.rate_limited)} warn={traffic.rate_limited > 0} />
          <Row label="Server errors (5xx)" value={formatCount(traffic.server_errors)} warn={traffic.server_errors > 0} />
        </div>
        <div className="mt-3 space-y-1.5 border-t pt-2">
          <p className="text-[11px] font-medium uppercase tracking-wider text-muted-foreground">Limits</p>
          <Row label="Requests per IP" value={`${limits.global_per_ip_per_minute} / min`} />
          <Row
            label="Login / sign-up per IP"
            value={`${limits.auth_per_ip} / ${formatDuration(limits.auth_window_seconds)}`}
          />
          <Row
            label="Server memory"
            value={
              data.api.memory_limit_mb > 0
                ? `${data.api.heap_mb.toFixed(0)} / ${data.api.memory_limit_mb.toFixed(0)} MB`
                : `${data.api.heap_mb.toFixed(0)} MB`
            }
          />
        </div>
      </CardContent>
    </Card>
  );
}

function NeonCard({ data }: { data: SystemUsage }) {
  const neon = data.database.neon;
  return (
    <Card>
      <CardHeader className="pb-2">
        <CardTitle className="text-sm font-semibold">Neon billing period</CardTitle>
        <CardDescription className="text-xs">
          {neon?.period_start && neon?.period_end
            ? `${new Date(neon.period_start).toLocaleDateString()} to ${new Date(neon.period_end).toLocaleDateString()}`
            : "Compute and transfer used this month"}
        </CardDescription>
      </CardHeader>
      <CardContent className="space-y-1.5 text-xs">
        {!neon && (
          <p className="text-muted-foreground leading-relaxed">
            Not set up. Add <code>NEON_API_KEY</code> and <code>NEON_PROJECT_ID</code> to the backend env to see
            compute hours, storage and data transfer from Neon. Set <code>NEON_COMPUTE_HOURS_LIMIT</code> to your
            plan&apos;s monthly hours to get a limit bar.
          </p>
        )}
        {neon?.error && <p className="text-destructive">{neon.error}</p>}
        {neon && !neon.error && (
          <>
            {neon.compute_hours !== undefined && neon.compute_hours_limit > 0 && (
              <UsageBar used={neon.compute_hours} limit={neon.compute_hours_limit} format={(n) => `${n.toFixed(1)} h`} />
            )}
            <Row label="Compute hours" value={neon.compute_hours !== undefined ? `${neon.compute_hours.toFixed(1)} h` : "-"} />
            <Row label="Active hours" value={neon.active_hours !== undefined ? `${neon.active_hours.toFixed(1)} h` : "-"} />
            <Row label="Storage (billed)" value={neon.storage_bytes !== undefined ? formatBytes(neon.storage_bytes) : "-"} />
            <Row label="Data transfer" value={neon.data_transfer_bytes !== undefined ? formatBytes(neon.data_transfer_bytes) : "-"} />
            <Row label="Data written" value={neon.written_data_bytes !== undefined ? formatBytes(neon.written_data_bytes) : "-"} />
            {neon.region && <Row label="Region" value={neon.region} />}
          </>
        )}
      </CardContent>
    </Card>
  );
}

function TablesCard({ data }: { data: SystemUsage }) {
  const tables = data.database.tables ?? [];
  return (
    <Card>
      <CardHeader className="pb-2">
        <CardTitle className="text-sm font-semibold">Largest tables</CardTitle>
        <CardDescription className="text-xs">Size includes indexes. Row counts are estimates.</CardDescription>
      </CardHeader>
      <CardContent>
        <SimpleTable
          head={["Table", "Rows", "Size"]}
          rows={tables.map((t) => [t.name, formatCount(t.rows), formatBytes(t.bytes)])}
        />
      </CardContent>
    </Card>
  );
}

function FoldersCard({ data }: { data: SystemUsage }) {
  const prefixes = data.storage.prefixes ?? [];
  return (
    <Card>
      <CardHeader className="pb-2">
        <CardTitle className="text-sm font-semibold">File storage by folder</CardTitle>
        <CardDescription className="text-xs">Videos (hls, originals) usually take the most space.</CardDescription>
      </CardHeader>
      <CardContent>
        <SimpleTable
          head={["Folder", "Files", "Size"]}
          rows={prefixes.map((p) => [p.prefix, formatCount(p.objects), formatBytes(p.bytes)])}
        />
      </CardContent>
    </Card>
  );
}

// ---- building blocks --------------------------------------------------------

function UsageCard({
  title,
  icon,
  error,
  used,
  limit,
  format,
  usedLabel = "used",
  limitNote = "limit",
  children,
}: {
  title: string;
  icon: ReactNode;
  error?: string;
  used: number;
  limit: number;
  format: (n: number) => string;
  usedLabel?: string;
  limitNote?: string;
  children: ReactNode;
}) {
  return (
    <Card>
      <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-2">
        <CardTitle className="text-xs font-medium uppercase tracking-wider text-muted-foreground">{title}</CardTitle>
        {icon}
      </CardHeader>
      <CardContent>
        {error && (
          <Badge variant="destructive" className="mb-2 max-w-full whitespace-normal text-[11px] font-normal">
            {error}
          </Badge>
        )}
        <div className="flex items-baseline gap-1.5">
          <span className="text-2xl font-bold tracking-tight">{format(used)}</span>
          <span className="text-xs text-muted-foreground">
            {limit > 0 ? `of ${format(limit)} ${limitNote}` : usedLabel}
          </span>
        </div>
        {limit > 0 && <UsageBar used={used} limit={limit} format={format} />}
        <div className="mt-3 space-y-1.5 border-t pt-2">{children}</div>
      </CardContent>
    </Card>
  );
}

function UsageBar({ used, limit, format }: { used: number; limit: number; format: (n: number) => string }) {
  const pct = Math.min((used / limit) * 100, 100);
  const color = pct > 85 ? "bg-destructive" : pct > 60 ? "bg-amber-500" : "bg-emerald-500";
  return (
    <div className="mt-2">
      <div className="h-2 w-full overflow-hidden rounded-full bg-secondary">
        <div className={`h-full ${color} transition-all`} style={{ width: `${Math.max(pct, 1)}%` }} />
      </div>
      <div className="mt-1 flex justify-between text-xs text-muted-foreground">
        <span>{pct < 1 ? "<1" : pct.toFixed(0)}% used</span>
        <span>{format(Math.max(limit - used, 0))} left</span>
      </div>
    </div>
  );
}

function Row({ label, value, warn }: { label: string; value: ReactNode; warn?: boolean }) {
  return (
    <div className="flex items-center justify-between gap-2 text-xs">
      <span className="text-muted-foreground">{label}</span>
      <span className={`whitespace-nowrap text-right font-medium tabular-nums ${warn ? "text-amber-600 dark:text-amber-400" : ""}`}>{value}</span>
    </div>
  );
}

function SimpleTable({ head, rows }: { head: string[]; rows: string[][] }) {
  if (rows.length === 0) {
    return <p className="text-xs text-muted-foreground">No data.</p>;
  }
  return (
    <table className="w-full text-xs">
      <thead>
        <tr className="text-muted-foreground">
          {head.map((h, i) => (
            <th key={h} className={`pb-1.5 font-medium ${i === 0 ? "text-left" : "text-right"}`}>
              {h}
            </th>
          ))}
        </tr>
      </thead>
      <tbody>
        {rows.map((r) => (
          <tr key={r[0]} className="border-t">
            {r.map((cell, i) => (
              <td key={i} className={`py-1.5 tabular-nums ${i === 0 ? "font-mono" : "text-right"}`}>
                {cell}
              </td>
            ))}
          </tr>
        ))}
      </tbody>
    </table>
  );
}

// ---- helpers ----------------------------------------------------------------

function providerName(provider: string): string {
  switch (provider) {
    case "b2":
      return "Backblaze B2";
    case "gdrive":
      return "Google Drive";
    case "minio":
      return "MinIO";
    default:
      return provider.toUpperCase();
  }
}

function formatDuration(seconds: number): string {
  if (seconds <= 0) return "-";
  if (seconds % 3600 === 0) return `${seconds / 3600} h`;
  if (seconds % 60 === 0) return `${seconds / 60} min`;
  return `${seconds} s`;
}

function timeAgo(iso: string): string {
  const secs = Math.max(0, Math.round((Date.now() - new Date(iso).getTime()) / 1000));
  if (secs < 60) return "just now";
  if (secs < 3600) return `${Math.round(secs / 60)} min ago`;
  if (secs < 86400) return `${Math.round(secs / 3600)} h ago`;
  return `${Math.round(secs / 86400)} d ago`;
}
