-- =====================================================================
-- 00 Run-all (LOCAL psql path)
-- Usage, from the project root:
--   psql -d hardware_dw -v ON_ERROR_STOP=1 -f sql/00_run_all.sql
-- \ir includes files relative to THIS script, so your working directory
-- does not matter. Execution order respects dependencies (marts before
-- the BI queries that read them; BI queries are SELECT-only reporting).
--
-- HOSTED path (Vercel/Neon): do NOT use this file. Use the Node runner:
--   npm install && DIRECT_URL=<unpooled connection string> npm run migrate
-- (scripts/migrate.mjs runs 01-07, 12, 10, 11, 09; 08 is reporting-only.)
-- =====================================================================
\set ON_ERROR_STOP on
\echo === 01 schemas + staging ===
\ir 01_schemas_and_staging.sql
\echo === 02 seed reference data ===
\ir 02_seed_staging_reference_data.sql
\echo === 03 seed 10-year transactions ===
\ir 03_seed_staging_transactions.sql
\echo === 04 dimensions ===
\ir 04_create_dimensions.sql
\echo === 05 facts ===
\ir 05_create_facts.sql
\echo === 06 ETL + initial 2016-2025 load ===
\ir 06_etl_load.sql
\echo === 07 views + OLAP aggregate ===
\ir 07_views.sql
\echo === 10 data marts ===
\ir 10_data_marts.sql
\echo === 11 metadata ===
\ir 11_metadata.sql
\echo === 12 Power BI datasets ===
\ir 12_powerbi_datasets.sql
\echo === 09 data-quality checks ===
\ir 09_data_quality_checks.sql
\echo === 08 BI / OLAP queries (reporting output follows) ===
\ir 08_bi_queries.sql
\echo === Build complete ===
