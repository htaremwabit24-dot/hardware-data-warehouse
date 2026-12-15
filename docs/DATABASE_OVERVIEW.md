# Database Overview — entire warehouse system

Generated 2026-12-15 from a local PostgreSQL 18.7 rebuild of `hardware_dw`
(`psql -f sql/00_run_all.sql`, which includes `sql/12_powerbi_datasets.sql`;
deterministic seed `setseed(0.42)`). Database size: **82 MB**.

> ✅ This exact build was loaded into the deployed Neon database on
> 2026-12-15 (`psql <direct-url> -f sql/00_run_all.sql`, exit 0) and verified
> there: identical counts and 2025 branch revenues to the local build
> (82 MB). The live site confirms it —
> <https://hardware-data-warehouse.vercel.app/api/health> returns
> `"branches":6, "sales_lines":90201` and `branchSummary` shows the Western
> branches below. (The deployed *code* may lag this snapshot until the
> Vercel project is redeployed from GitHub `main` — see
> `docs/VERCEL_DEPLOYMENT.md`.)

## Branches (current seed)

| ID | Branch | City | Region |
|---|---|---|---|
| BR001 | Mbarara Branch | Mbarara | Western |
| BR002 | Ntungamo Branch | Ntungamo | Western |
| BR003 | Sheema Branch | Sheema | Western |
| BR004 | Kabale Branch | Kabale | Western |
| BR005 | Ibanda Branch | Ibanda | Western |
| BR006 | Isingiro Branch | Isingiro | Western |

Core verified counts: `dw.fact_sales` **90,201**, `dw.fact_purchases` **6,000**,
`dw.fact_inventory_snapshot` **34,560**, `dw.dim_date` **3,653** (2016-2025),
`dw.vw_powerbi_branch_product` **288**, `vw_powerbi_monthly_branch` **720**.

## All objects by schema (58 objects, 37 tables, 16 routines)

### `dw` — 1 materialized view, 12 tables, 17 views

| Object | Type | Est. rows | Size |
|---|---|---|---|
| `mv_sales_monthly_branch_category` | materialized view | — | 880 KB |
| `dim_branch` | table | 7 | 48 KB |
| `dim_customer` | table | 121 | 104 KB |
| `dim_date` | table | 3,653 | 608 KB |
| `dim_employee` | table | 25 | 56 KB |
| `dim_payment_method` | table | 6 | 40 KB |
| `dim_product` | table | 481 | 208 KB |
| `dim_sales_channel` | table | 5 | 40 KB |
| `dim_sales_junk` | table | 961 | 288 KB |
| `dim_supplier` | table | 11 | 40 KB |
| `fact_inventory_snapshot` | table | 34,560 | 7 MB |
| `fact_purchases` | table | 6,000 | 2 MB |
| `fact_sales` | table | 90,201 | 32 MB |
| `vw_branch_monthly_sales` | view | — | 0 B |
| `vw_branch_performance_summary` | view | — | 0 B |
| `vw_branch_product_performance` | view | — | 0 B |
| `vw_category_profitability` | view | — | 0 B |
| `vw_customer_segment_summary` | view | — | 0 B |
| `vw_employee_sales` | view | — | 0 B |
| `vw_inventory_by_branch_category` | view | — | 0 B |
| `vw_inventory_current` | view | — | 0 B |
| `vw_payment_channel_mix` | view | — | 0 B |
| `vw_powerbi_branch_category` | view | — | 0 B |
| `vw_powerbi_branch_product` | view | — | 0 B |
| `vw_powerbi_branch_summary` | view | — | 0 B |
| `vw_powerbi_monthly_branch` | view | — | 0 B |
| `vw_returns_analysis` | view | — | 0 B |
| `vw_sales_junk_summary` | view | — | 0 B |
| `vw_supplier_performance` | view | — | 0 B |
| `vw_top_products` | view | — | 0 B |

### `mart_finance` — 1 table

| Object | Type | Est. rows | Size |
|---|---|---|---|
| `fact_branch_monthly_pnl` | table | 720 | 144 KB |

### `mart_inventory` — 2 tables

| Object | Type | Est. rows | Size |
|---|---|---|---|
| `fact_inventory_current_branch_category` | table | 48 | 24 KB |
| `fact_inventory_monthly_branch` | table | 720 | 128 KB |

### `mart_purchasing` — 2 tables

| Object | Type | Est. rows | Size |
|---|---|---|---|
| `fact_purchases_monthly_branch_category` | table | 3,405 | 616 KB |
| `fact_purchases_monthly_supplier` | table | 1,168 | 176 KB |

### `mart_sales` — 2 tables

| Object | Type | Est. rows | Size |
|---|---|---|---|
| `fact_sales_daily_branch` | table | 17,562 | 2 MB |
| `fact_sales_monthly_category` | table | 960 | 184 KB |

### `meta` — 6 tables, 4 views

| Object | Type | Est. rows | Size |
|---|---|---|---|
| `data_dictionary` | table | 22 | 48 KB |
| `data_lineage` | table | 15 | 48 KB |
| `data_quality_result` | table | 15 | 32 KB |
| `dw_release` | table | 3 | 48 KB |
| `etl_run_log` | table | 5 | 32 KB |
| `source_system_registry` | table | 5 | 48 KB |
| `vw_column_catalog` | view | — | 0 B |
| `vw_data_lineage` | view | — | 0 B |
| `vw_etl_run_history` | view | — | 0 B |
| `vw_table_catalog` | view | — | 0 B |

### `staging` — 11 tables

| Object | Type | Est. rows | Size |
|---|---|---|---|
| `branch_src` | table | 6 | 32 KB |
| `customer_src` | table | 120 | 64 KB |
| `employee_src` | table | 24 | 56 KB |
| `inventory_snapshot_src` | table | 34,560 | 4 MB |
| `payment_method_src` | table | 5 | 24 KB |
| `product_price_history_src` | table | 480 | 112 KB |
| `product_src` | table | 48 | 24 KB |
| `purchase_line_src` | table | 6,000 | 1 MB |
| `sales_channel_src` | table | 4 | 24 KB |
| `sales_line_src` | table | 90,201 | 20 MB |
| `supplier_src` | table | 10 | 24 KB |

## Routines (procedures/functions)

| Schema | Routine | Type |
|---|---|---|
| `etl` | `finish_run` | FUNCTION |
| `etl` | `load_dim_branch` | PROCEDURE |
| `etl` | `load_dim_customer` | PROCEDURE |
| `etl` | `load_dim_date` | PROCEDURE |
| `etl` | `load_dim_employee` | PROCEDURE |
| `etl` | `load_dim_payment_method` | PROCEDURE |
| `etl` | `load_dim_product` | PROCEDURE |
| `etl` | `load_dim_sales_channel` | PROCEDURE |
| `etl` | `load_dim_supplier` | PROCEDURE |
| `etl` | `load_fact_inventory_snapshot` | PROCEDURE |
| `etl` | `load_fact_purchases` | PROCEDURE |
| `etl` | `load_fact_sales` | PROCEDURE |
| `etl` | `refresh_data_marts` | PROCEDURE |
| `etl` | `refresh_olap_mv` | PROCEDURE |
| `etl` | `run_full_load` | PROCEDURE |
| `etl` | `start_run` | FUNCTION |

## Notes

- No `factless_*` objects exist (0 found) — the dashboard/API state this explicitly (see `docs/API.md`, `warehouseCatalog` action).
- Live catalog endpoint: `GET /api/olap?action=warehouseCatalog` lists dw/meta/mart objects from `pg_class` on the deployed database.
- Regenerate this file after a rebuild: restart/rebuild PostgreSQL from `sql/00_run_all.sql`, then re-export `pg_class`/`pg_stat_user_tables`/`information_schema.routines` as done for this snapshot.
