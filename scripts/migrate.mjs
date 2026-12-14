// Warehouse migration runner (Vercel/Neon-friendly; no psql required).
//
//   npm install
//   DIRECT_URL=postgres://... npm run migrate
//
// Executes the numbered SQL files in dependency order over a single
// connection, each file in its own transaction. This replaces the psql
// \i / \ir includes in sql/00_run_all.sql for hosted deployments:
//   * works against remote serverless Postgres (Neon/Supabase) via URL
//   * no local PostgreSQL installation or PATH needed
//   * 08_bi_queries.sql is intentionally NOT run (SELECT-only reporting)
//   * 12_powerbi_datasets.sql runs after 07 (Power BI views, see
//     docs/POWERBI_GUIDE.md)
//
// Safety: 01_schemas_and_staging.sql drops/recreates schemas. If the
// target database already contains fact_sales rows, the run is refused
// unless ALLOW_DB_RESET=true (initial build only).

import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import pg from 'pg';

const FILES = [
  '01_schemas_and_staging.sql',
  '02_seed_staging_reference_data.sql',
  '03_seed_staging_transactions.sql',
  '04_create_dimensions.sql',
  '05_create_facts.sql',
  '06_etl_load.sql',   // includes the initial 10-year ETL load
  '07_views.sql',      // views + OLAP materialized view
  '12_powerbi_datasets.sql', // Power BI flat datasets (needs 07 views)
  '10_data_marts.sql', // data marts (initial build)
  '11_metadata.sql',   // lineage / dictionary / catalog views
  '09_data_quality_checks.sql',
];

const url = process.env.DIRECT_URL || process.env.DATABASE_URL;
if (!url) {
  console.error('Set DIRECT_URL (preferred for migrations) or DATABASE_URL.');
  process.exit(1);
}

const here = path.dirname(fileURLToPath(import.meta.url));
const sqlDir = path.join(here, '..', 'sql');
const needsSsl = /sslmode=require|neon\.tech|supabase\.co/.test(url);

const client = new pg.Client({
  connectionString: url,
  ssl: needsSsl ? { rejectUnauthorized: false } : undefined,
});

await client.connect();
try {
  const { rows } = await client.query(
    `SELECT count(*)::int AS n FROM information_schema.tables
     WHERE table_schema = 'dw' AND table_name = 'fact_sales'`
  );
  if (rows[0].n > 0) {
    const { rows: c } = await client.query('SELECT count(*)::int AS n FROM dw.fact_sales');
    if (c[0].n > 0 && process.env.ALLOW_DB_RESET !== 'true') {
      console.error(
        'Refusing to run: dw.fact_sales already has ' + c[0].n + ' rows and ' +
        '01_schemas_and_staging.sql drops/recreates schemas. ' +
        'Set ALLOW_DB_RESET=true only if you intend a full rebuild.'
      );
      process.exit(1);
    }
  }

  const buildStarted = Date.now();
  for (const file of FILES) {
    const sqlText = await readFile(path.join(sqlDir, file), 'utf8');
    const started = Date.now();
    process.stdout.write('Running ' + file + ' ... ');
    await client.query('BEGIN');
    try {
      await client.query(sqlText);
      await client.query('COMMIT');
      console.log('OK (' + ((Date.now() - started) / 1000).toFixed(1) + 's)');
    } catch (err) {
      await client.query('ROLLBACK');
      console.error('\nFAILED ' + file + ': ' + err.message);
      process.exit(1);
    }
  }
  console.log('Warehouse build complete in ' + ((Date.now() - buildStarted) / 1000).toFixed(1) + 's.');
} finally {
  await client.end();
}
