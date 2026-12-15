# API Reference

Base URL: your Vercel deployment, e.g. `https://hardware-data-warehouse.vercel.app`.
All responses are JSON (`application/json`). Amounts are UGX; `*_inc_tax` includes 18% VAT.

Common error shape: `{"ok":false,"error":"…"}` with status `400` (bad action),
`401` (refresh unauthorised), `405` (wrong method), `500` (`DATABASE_URL` not set),
or `502` (database/query failure).

## GET /api/health

Warehouse liveness + headline counts. No parameters.

```json
{"ok":true,"service":"hardware-data-warehouse","checked_at":"2026-12-14T12:00:00.000Z",
 "branches":6,"sales_lines":90201,"purchase_lines":6000,"inventory_snapshots":34560,
 "first_date":"2016-01-01","last_date":"2025-12-31"}
```

Healthy deployment ⇒ `"branches": 6` and dates spanning 2016–2025.

## GET /api/version

Deployed release identity (no database access). Use it to confirm Vercel is
serving the release you just pushed.

```json
{"ok":true,"name":"hardware-data-warehouse","version":"1.9.0","description":"…","checked_at":"…"}
```

## GET /api/olap?action=<name>

Allowlisted OLAP actions (`api/olap.js`). Unknown actions return `400` listing the
valid ones. `monthlyBranch` takes `year` (2016–2025, default 2025) and `branch`
(`BR001`–`BR006` or `ALL`, default `ALL`). The three product-preference actions
(`branchTopProducts`, `branchLeastProducts`, `branchCategoryShare`) take the same
`branch` parameter (default `ALL` = top/bottom 5 for every branch). Invalid values
fall back to the defaults. All input is validated/bound as parameters — no SQL is
built from request text. "Preference" is ranked by net units sold (`SUM(quantity_sold)`;
returns are signed negative), over all 10 years.
`branchProducts` returns the complete product list for a branch (default `ALL`),
and `branchDailyTrend` takes `branch` (`BR001`–`BR006`, default `BR001`) and
`year` (2016–2025, default 2025), returning one row per calendar day with
zero-sales days included.

| Action | Source object | Contents |
|---|---|---|
| `branchSummary` (default) | `dw.vw_branch_performance_summary` | branch revenue, profit, margin %, share %, rank |
| `yearlyTrend` | `dw.fact_sales` ⋈ `dw.dim_date` | transactions, revenue inc. tax, profit per year |
| `yearlyBranchTrend` | `dw.fact_sales` ⋈ date/branch | year × branch revenue/profit/transactions/units + `yoy_growth_pct`, `share_of_year_pct`, `share_of_branch_10yr_pct` (60 rows) |
| `categoryYearlyTrend` | `dw.fact_sales` ⋈ date/product | year × category revenue/profit/transactions/units (80 rows) |
| `productMonthlySales?year=2025&branch=BR001` | `dw.fact_sales` ⋈ date/product/branch | monthly units/revenue for Top 5 + Bottom 5 products by annual units (`product_group` = top/bottom), 120 rows |
| `monthlyBranchCompare?year=2025` | `dw.fact_sales` ⋈ date/branch | month × branch revenue for one year (72 rows) |
| `category` | `dw.vw_category_profitability` | category revenue/profit/margin |
| `topProducts` | `dw.vw_top_products` | top 10 products by profit |
| `rollup` | `dw.fact_sales` with `ROLLUP(year, region, branch)` | subtotalled revenue (max 500 rows) |
| `monthlyBranch?year=2025&branch=BR001` | `dw.mv_sales_monthly_branch_category` | monthly slice of the OLAP cube |
| `branchTopProducts?branch=BR001` | `dw.fact_sales` ⋈ branch/product (view: `dw.vw_branch_product_performance`) | most-bought products per branch (top 5 by units) + `qty_share_pct` |
| `branchLeastProducts?branch=BR001` | same as above | least-bought products per branch (bottom 5 by units, sold ≥1 only) + `qty_share_pct` |
| `branchCategoryShare?branch=BR001` | same joins, grouped by category | category revenue share within branch (`revenue_share_pct`) |
| `branchProducts?branch=BR001` | `dw.fact_sales` ⋈ branch/product | products sold in the branch with sales lines, net units, revenue and profit |
| `branchDailyTrend?branch=BR001&year=2025` | `dw.fact_sales` ⋈ `dw.dim_date` ⋈ `dw.dim_branch` | daily revenue and transaction counts for the selected branch/year (zero-sale dates included) |
| `monthlyCategory` | `dw.mv_sales_monthly_branch_category` rolled up | year × category totals |
| `paymentChannelMix` | `dw.vw_payment_channel_mix` | payment × channel revenue + share % |
| `customerSegments` | `dw.vw_customer_segment_summary` | segment revenue, customers, avg basket |
| `supplierPerformance` | `dw.vw_supplier_performance` | supplier spend, orders, rating, avg unit cost |
| `inventoryProblems` | `dw.vw_inventory_current` | out-of-stock / below-reorder lines (max 100) |
| `metadata` | `meta.vw_etl_run_history` | last 10 ETL runs |
| `warehouseCatalog` | PostgreSQL catalog (`pg_class`, `pg_namespace`) | dimensions, warehouse facts, data mart objects, and metadata objects with object types |

The dashboard also checks for objects named `factless_*`. No factless fact
tables are currently modeled; the dashboard labels this explicitly rather
than presenting a nonexistent table.

Example: `GET /api/olap?action=monthlyBranch&year=2025&branch=BR001`
→ `{"ok":true,"action":"monthlyBranch","rows":[{calendar_year, month_number, month_name, branch_id, …}]}`

## POST /api/refresh

Rebuilds the OLAP materialized view and all data marts
(`CALL etl.refresh_olap_mv()` + `CALL etl.refresh_data_marts()`).

- Header required: `x-refresh-secret: $REFRESH_SECRET` (exact, timing-safe match).
- Disabled entirely (`401`) unless `REFRESH_SECRET` is set in Vercel env vars.
- Intended for Vercel Cron or manual operator calls; response
  `{"ok":true,"refreshed":["dw.mv_sales_monthly_branch_category","all data marts"]}`.

## Environment variables used

| Variable | Used by | Notes |
|---|---|---|
| `DATABASE_URL` | all `/api/*` DB endpoints | Neon **pooled** string with `?sslmode=require` |
| `REFRESH_SECRET` | `POST /api/refresh` | long random secret; unset ⇒ endpoint disabled |
| `DIRECT_URL` | `npm run migrate` only (local) | Neon unpooled string — never set in Vercel |
