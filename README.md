# Hardware Business Data Warehouse (6 branches, 10 years)

GitHub: <https://github.com/htaremwabit24-dot/hardware-data-warehouse> ·
Deploy guide: [`docs/VERCEL_DEPLOYMENT.md`](docs/VERCEL_DEPLOYMENT.md) ·
Git workflow: [`docs/GIT_WORKFLOW.md`](docs/GIT_WORKFLOW.md) ·
API reference: [`docs/API.md`](docs/API.md) ·
Power BI report guide: [`docs/POWERBI_GUIDE.md`](docs/POWERBI_GUIDE.md) ·
Database overview: [`docs/DATABASE_OVERVIEW.md`](docs/DATABASE_OVERVIEW.md)

A PostgreSQL star-schema warehouse for a hardware shop with **six branches**
(BR001 Mbarara, BR002 Ntungamo, BR003 Sheema, BR004 Kabale, BR005 Ibanda,
BR006 Isingiro), holding **10 years of records (2016-2025)**:

| Object | Rows (verified seed) |
|---|---|
| `dw.dim_date` | 3,653 days (2016-01-01 .. 2025-12-31 incl. leap years) |
| `dw.dim_product` | 481 SCD2 versions = 48 products x 10 years + Unknown |
| `dw.fact_sales` | 90,201 lines / 45,000 transactions |
| `dw.fact_purchases` | 6,000 PO lines (10 suppliers) |
| `dw.fact_inventory_snapshot` | 34,560 = 120 month-ends x 6 branches x 48 products |
| `mart_finance.fact_branch_monthly_pnl` | 720 = 120 months x 6 branches |

```
POS tills / ERP stock / CRM / HR / catalogue
        |   nightly extracts (simulated by sql/02-03 staging seeds)
        v
staging.*  (raw, as extracted)
        |   ETL: etl.run_full_load()  (sql/06_etl_load.sql)
        v
dw.*       conformed dimensions + sales / purchases / inventory facts
        |   views + OLAP materialized view (sql/07_views.sql)
        v
mart_sales / mart_inventory / mart_purchasing / mart_finance  (sql/10_data_marts.sql)
        |
        +--> BI/OLAP queries (sql/08_bi_queries.sql)
        +--> Vercel dashboard + API (index.html, api/*.js)
meta.*     run logs, lineage, data dictionary, DQ results (sql/11_metadata.sql)
```

## Dimension types implemented

| Type | Where | Notes |
|---|---|---|
| Conformed dimensions | all `dw.dim_*` shared by every fact/mart | single version of branch/product/customer etc. |
| SCD Type 1 | branch, supplier, payment, channel, employee | overwrite on change (`ON CONFLICT DO UPDATE`) |
| SCD Type 2 | `dim_product` price/cost | validity windows `effective_from/to`, `is_current`; facts join the version valid on the transaction date (~8%/yr price history 2016-2025) |
| SCD Type 3 | `dim_customer.segment` | keeps `previous_segment` + `segment_changed_at` |
| Junk dimension | `dw.dim_sales_junk` (960 combos + Unknown) | bundles is_return, discount band, payment, channel, quantity band into `fact_sales.junk_key` |
| Degenerate dimension | `fact_sales.transaction_id`, `fact_purchases.purchase_order_id` | descriptive keys kept in the fact, no dimension table |
| Role-playing dimension | `dim_date` | sale date in `fact_sales`; **order_date_key + receive_date_key** in `fact_purchases`; snapshot date in inventory (see Q20 in 08) |
| Parent-child / hierarchy | `dim_employee.manager_key` | self-referencing; branch managers are roots (see Q15) |
| Outrigger (snowflake element) | product `category/subcategory` | kept denormalised on `dim_product` deliberately: star joins stay simple for BI tools; a separate category table can be normalised later without changing facts |
| Unknown members | key `-1` in every dimension | walk-in customers, unresolved keys never fail the load |

Fact grains: `fact_sales` = 1 row per transaction **line** (returns are signed
negative rows, `is_return`); `fact_purchases` = 1 row per PO line;
`fact_inventory_snapshot` = 1 row per snapshot date/branch/product.

Amounts (UGX): `sales_ex_tax` = qty*price after discount; `sales_inc_tax` adds
18% VAT; `profit_amount` = ex-tax revenue minus cost frozen at sale time.

## Data marts (dependent marts on conformed dimensions)

`mart_sales` (daily branch totals, monthly category), `mart_inventory`
(month-end position, current branch/category), `mart_purchasing` (monthly
supplier spend, monthly branch/category), `mart_finance` (branch monthly
P&L: sales, COGS, gross profit, purchases, closing stock). Rebuild any time
with `CALL etl.refresh_data_marts();` — also run automatically by
`etl.run_full_load()` when present.

## OLAP

- Pre-aggregated cube slice: `dw.mv_sales_monthly_branch_category`
  (month x branch x category); refresh with `CALL etl.refresh_olap_mv();`
  or `POST /api/refresh` on Vercel.
- Operator queries in `sql/08_bi_queries.sql`: roll-up, drill-down
  (calendar + fiscal), cube/grouping sets, slice/dice, pivot-style
  conditional aggregation, YoY/MoM window analytics, rolling 12-month.
- Indexes on every fact foreign key; percentage shares via window functions.

## Metadata

`meta.source_system_registry`, `meta.etl_run_log` (written by ETL),
`meta.data_lineage`, `meta.data_dictionary` (PII flagged), 
`meta.data_quality_result` (written by `sql/09_data_quality_checks.sql`),
`meta.dw_release`, plus catalog views `meta.vw_table_catalog`,
`vw_column_catalog`, `vw_etl_run_history`, `vw_data_lineage`.

## Run it locally (PostgreSQL 14+)

Local path:

```bash
createdb hardware_dw
psql -d hardware_dw -v ON_ERROR_STOP=1 -f sql/00_run_all.sql
```

Or step by step in this order: `01, 02, 03, 04, 05, 06` (ETL + initial load),
`07` (views/OLAP), `10` (marts), `11` (metadata), `09` (DQ checks), then
`08` (BI queries, reporting output).

Hosted path (no psql needed):

```bash
npm install
DIRECT_URL='postgres://...unpooled...' npm run migrate
```

`scripts/migrate.mjs` runs files 01-07, 10, 11, 09 against DIRECT_URL/DATABASE_URL,
each in its own transaction, and refuses to rebuild a populated database unless
`ALLOW_DB_RESET=true`.

After loading, verify:

```sql
SELECT * FROM meta.vw_etl_run_history;
SELECT check_name, status, measured_value FROM meta.data_quality_result ORDER BY dq_result_id DESC LIMIT 15;
SELECT * FROM dw.vw_branch_performance_summary ORDER BY revenue_rank;
```

## Deploy on Vercel

**Important:** Vercel hosts the dashboard and API functions only — it cannot
host the PostgreSQL database. The database must be serverless PostgreSQL.
Use **Neon** (free tier, works well with Vercel):

1. **Create the database (Neon):** neon.tech -> New Project (name `hardware_dw`,
   region near your users) -> copy the two connection strings it shows:
   the **pooled** one (`...-pooler...`) for the app and the **direct/unpooled**
   one for migrations. Both end with `?sslmode=require`.
2. **Load the warehouse once:** on your machine, in this folder:
   `npm install`, then
   `DIRECT_URL='<direct connection string>' npm run migrate`
   (set `ALLOW_DB_RESET=true` in the same command only if rebuilding).
   This builds all schemas, 10 years of data, ETL, views, marts and metadata.
3. **Push this folder to GitHub** (a fresh repo is fine) — or use the Vercel CLI below.
4. **Import into Vercel:** vercel.com -> Add New -> Project -> import the repo.
   Framework preset **Other** (zero build: static `index.html` + `api/*.js`
   functions are auto-detected; `vercel.json` only raises function timeout).
   Root directory = this folder.
5. **Environment variables** (Vercel > Settings > Environment Variables):
   `DATABASE_URL` = Neon **pooled** string; `REFRESH_SECRET` = a long random
   secret (used by the refresh endpoint/cron). Redeploy after adding them.
6. **Verify:** open your deployment, check the dashboard loads KPI cards, and
   visit `/api/health` (expect `"ok": true, "branches": 6`).

CLI alternative to steps 3-4: `npm i -g vercel` (or `npx vercel`), run
`vercel` in this folder and follow the login prompts, then
`vercel env add DATABASE_URL`, `vercel env add REFRESH_SECRET`, `vercel --prod`.

Refreshing OLAP/marts after new data lands: `CALL etl.refresh_olap_mv(); CALL etl.refresh_data_marts();`
in a SQL console, or `POST /api/refresh` with header `x-refresh-secret`
(Vercel Cron can call it on a schedule; the endpoint is disabled without the secret).

The dashboard visualizes yearly revenue as a line chart, yearly transactions as a bar chart, and category revenue shares as a pie chart, alongside its branch and detail tables.
The branch selector provides the selected branch's daily revenue trend by year, a complete products-sold table, and product preference charts: most-bought (Top 5) and least-bought (Bottom 5, among products sold at least once), the Top 5 share of units, category revenue share, and a most/least comparison table. Backed by the `branchDailyTrend`, `branchProducts`, `branchTopProducts`, `branchLeastProducts`, and `branchCategoryShare` API actions.
The dashboard also compares sales trends across years and branches: revenue-by-year lines for all six branches, branch-share and year-share pies of 10-year revenue, monthly revenue lines per branch for a chosen year, and a year×branch pivot table with YoY growth (`yearlyBranchTrend` / `monthlyBranchCompare` actions), plus additional line graphs for transactions, profit and units sold by year per branch and revenue by year per category (`categoryYearlyTrend`).
A further section shows monthly line graphs for the Top 5 products that record the most sales in certain months and the Bottom 5 products that are not normally sold much in each branch, with data-generated recommendations, alongside a highest-to-lowest branch-contributions ranking (revenue/profit share and cumulative share) — see [`docs/RECOMMENDATIONS.md`](docs/RECOMMENDATIONS.md).
The same graphs are generated in **Power BI Desktop** from `powerbi/data/*.csv` (`dw.vw_powerbi_*` views in `sql/12_powerbi_datasets.sql`, DAX in `powerbi/measures.dax`) — build steps in [`docs/POWERBI_GUIDE.md`](docs/POWERBI_GUIDE.md).

API endpoints: `GET /api/health`, `GET /api/version`,
`GET /api/olap?action=branchSummary|yearlyTrend|yearlyBranchTrend|monthlyBranchCompare|categoryYearlyTrend|productMonthlySales|category|topProducts|rollup|monthlyCategory|paymentChannelMix|customerSegments|supplierPerformance|inventoryProblems|metadata`,
`GET /api/olap?action=warehouseCatalog` for warehouse dimensions, facts, data
marts, and metadata objects (no factless fact table is currently modeled),
and slice example `GET /api/olap?action=monthlyBranch&year=2025&branch=BR001`
plus per-branch product preference
`branchTopProducts|branchLeastProducts|branchCategoryShare|branchProducts` (each takes `&branch=BR001`, default ALL),
`branchDailyTrend` (takes `&branch=BR001&year=2025`),
`POST /api/refresh` (secret-protected). Full reference: [`docs/API.md`](docs/API.md).

### Hosting blockers deliberately removed

No local PostgreSQL/binaries required for deployment (Node migration runner);
no psql `\\i` includes on the hosted path; no extensions, `pg_cron`, file
`COPY`, or untrusted PL languages (plain plpgsql procedures only — Neon-safe);
no `BEGIN/COMMIT` in seed files (the runner wraps each file); pooled
connection string for serverless functions with a reused `pg` pool; SSL for
Neon/Supabase hosts; zero-build static front end (nothing compiles at deploy
time, so no build-time DATABASE_URL is needed); destructive schema reset in
`01_...sql` is guarded by the migration runner on populated databases.

## File guide

| File | Purpose |
|---|---|
| `sql/00_run_all.sql` | local psql entry point (ordered includes) |
| `sql/01_schemas_and_staging.sql` | schemas (dw/staging/etl/meta/marts) + staging + metadata tables |
| `sql/02_seed_staging_reference_data.sql` | 6 branches, 48 products, 10 suppliers, 24 staff, 120 customers, price history |
| `sql/03_seed_staging_transactions.sql` | 10-year sales/purchases/inventory extracts (2016-2025) |
| `sql/04_create_dimensions.sql` | dimension tables incl. SCD2 product, junk dimension, Unknown members |
| `sql/05_create_facts.sql` | fact tables + indexes |
| `sql/06_etl_load.sql` | ETL procedures (SCD1/2/3, junk, hierarchy) + initial load + run logging |
| `sql/07_views.sql` | BI views + OLAP materialized view |
| `sql/08_bi_queries.sql` | 23 BI/OLAP example queries |
| `sql/09_data_quality_checks.sql` | 15 DQ checks persisted to `meta` |
| `sql/10_data_marts.sql` | 4 dependent data marts + builder |
| `sql/11_metadata.sql` | source registry, lineage, dictionary, catalog views |
| `api/*.js`, `index.html` | Vercel dashboard + serverless OLAP API |
| `scripts/migrate.mjs` | hosted-database build runner (`npm run migrate`) |
| `sql/12_powerbi_datasets.sql` | flat Power BI datasets (branch×product ranks/shares, branch×category, monthly) |
| `powerbi/data/*.csv`, `powerbi/measures.dax` | CSV exports of the Power BI views + DAX measures for the report |
| `docs/POWERBI_GUIDE.md` | step-by-step Power BI Desktop report build (most/least-bought graphs & pies per branch) |
| `docs/ERD.md`, `docs/DATA_DICTIONARY.md` | diagrams and column dictionary |
| `docs/VERCEL_DEPLOYMENT.md` | step-by-step GitHub → Neon → Vercel import/deploy guide |
| `docs/GIT_WORKFLOW.md` | how to make commits (daily loop, message format, undo) |
| `docs/API.md` | HTTP API reference (`/api/health`, `/api/version`, `/api/olap`, `/api/refresh`) |
| `docs/DATABASE_OVERVIEW.md` | generated snapshot of every schema/table/view/routine in the warehouse |
| `docs/RECOMMENDATIONS.md` | seasonal peaks, slow sellers per branch, branch contributions ranked, and recommendations |

## Assumptions

Sample data is simulated (deterministic seed via `setseed(0.42)`);
volumes grow 2016→2025 and branches are weighted BR001 largest. Prices inflate
~8%/year historically. Fiscal year starts 1 July. VAT 18%. Walk-in customers
(~20% of lines) map to the Unknown customer. Product/customer/branch attributes
are SCD1 except product price/cost (SCD2) and customer segment (SCD3).
Currency is UGX throughout.
