// Shared Postgres pool for Vercel serverless functions.
// A single pooled client (max 5) is reused across warm invocations via
// globalThis, which is the serverless-friendly pattern for `pg`.
// The database must be serverless PostgreSQL (e.g. Neon): Vercel hosts
// these functions, it does not host the database itself.
const { Pool, types } = require('pg');

// Keep DATE values as YYYY-MM-DD strings (avoid JS Date timezone shifts).
types.setTypeParser(1082, (val) => val);

function getPool() {
  if (globalThis.__dwPool) return globalThis.__dwPool;
  const url = process.env.DATABASE_URL;
  if (!url) {
    const err = new Error('DATABASE_URL is not configured');
    err.code = 'NO_DATABASE_URL';
    throw err;
  }
  const needsSsl = /sslmode=require|neon\.tech|supabase\.co/.test(url);
  globalThis.__dwPool = new Pool({
    connectionString: url,
    max: 5,
    connectionTimeoutMillis: 10000,
    idleTimeoutMillis: 30000,
    ssl: needsSsl ? { rejectUnauthorized: false } : undefined,
  });
  // Idle clients can drop (e.g. Neon suspends a compute pod); without a
  // listener pg raises an unhandled 'error' and crashes the invocation.
  globalThis.__dwPool.on('error', (err) => {
    console.error('Unexpected idle Postgres client error:', err.message);
  });
  return globalThis.__dwPool;
}

async function query(text, params) {
  const pool = getPool();
  return pool.query(text, params);
}

module.exports = { getPool, query };
