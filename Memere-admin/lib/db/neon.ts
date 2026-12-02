import "server-only";
import { Pool, type QueryResult } from "pg";

declare global {
  var __neon_pool: Pool | undefined;
}

/**
 * The connection string comes from the environment only (Vercel project
 * settings in production, .env.local in development). It used to fall back to
 * a hard-coded production URL, which leaked the database password into the
 * repository.
 */
function createPool(): Pool {
  const connectionString = process.env.DATABASE_URL;
  if (!connectionString) {
    throw new Error(
      "DATABASE_URL is not set. Add it to the admin's environment (Vercel project settings, or .env.local)."
    );
  }
  return new Pool({
    connectionString,
    ssl: true,
    max: 10,
    idleTimeoutMillis: 30000,
    connectionTimeoutMillis: 10000,
  });
}

/** The pool is created on first use, so a build without the variable still works. */
function getPool(): Pool {
  globalThis.__neon_pool ??= createPool();
  return globalThis.__neon_pool;
}

export const dbPool = {
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  query: (text: string, params?: unknown[]): Promise<QueryResult<any>> =>
    getPool().query(text, params),
};
