import "server-only";

import { apiFetch } from "./server";

// Shape of GET /api/v1/admin/system/usage. Limits of 0 mean "not known"; the
// backend takes them from env (DB_STORAGE_LIMIT_MB, STORAGE_LIMIT_GB, ...).
export interface SystemUsage {
  checked_at: string;
  api: {
    uptime_seconds: number;
    cpus: number;
    memory_limit_mb: number;
    heap_mb: number;
    sys_mb: number;
    goroutines: number;
    traffic: {
      since: string;
      total: number;
      last_minute: number;
      last_hour: number;
      peak_per_minute: number;
      peak_at: string;
      rate_limited: number;
      server_errors: number;
    };
    limits: {
      global_per_ip_per_minute: number;
      auth_per_ip: number;
      auth_window_seconds: number;
      db_pool_max: number;
    };
  };
  database: {
    ok: boolean;
    error?: string;
    version: string;
    size_bytes: number;
    limit_bytes: number;
    max_connections: number;
    open_connections: number;
    active_connections: number;
    latency_ms: number;
    pool: { acquired: number; idle: number; total: number; max: number };
    tables: { name: string; bytes: number; rows: number }[];
    neon?: {
      error?: string;
      project_name?: string;
      region?: string;
      storage_bytes?: number;
      compute_hours?: number;
      compute_hours_limit: number;
      active_hours?: number;
      data_transfer_bytes?: number;
      written_data_bytes?: number;
      period_start?: string;
      period_end?: string;
      checked_at: string;
    };
  };
  redis: {
    ok: boolean;
    error?: string;
    provider: string;
    version: string;
    used_memory_bytes: number;
    max_memory_bytes: number;
    keys: number;
    connected_clients: number;
    evicted_keys: number;
    hit_rate: number;
    latency_ms: number;
    commands_sent: number;
    commands_per_month_estimate: number;
    monthly_command_limit: number;
    server_commands_total: number;
    pool_total_connections: number;
  };
  storage: {
    ok: boolean;
    error?: string;
    provider: string;
    bucket: string;
    total_bytes: number;
    total_objects: number;
    limit_bytes: number;
    prefixes: { prefix: string; bytes: number; objects: number }[];
    checked_at: string;
  };
}

export async function getSystemUsage(refresh: boolean): Promise<SystemUsage> {
  const data = await apiFetch(`/admin/system/usage${refresh ? "?refresh=1" : ""}`);
  return data as SystemUsage;
}
