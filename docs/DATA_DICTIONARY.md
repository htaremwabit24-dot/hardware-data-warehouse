# Data Dictionary (summary)

The authoritative, queryable dictionary lives in the database:
`meta.data_dictionary` (seeded by `sql/11_metadata.sql`) plus
`meta.vw_column_catalog` (live `information_schema` columns) and
`meta.vw_data_lineage`. This page summarises the core objects.

## Dimensions

| Table | Grain | Key strategy |
|---|---|---|
| `dw.dim_date` | 1 row/day, 2016-2025 (3,653) | smart key YYYYMMDD; calendar + fiscal (Jul-Jun) attributes |
| `dw.dim_branch` | 1 row/branch (6 + Unknown) | BR001..BR006 natural key, SCD1 |
| `dw.dim_product` | 1 row/product **version** (480 + Unknown) | SCD2 validity windows; facts join version valid on transaction date |
| `dw.dim_customer` | 1 row/customer (120 + walk-in Unknown) | SCD1 + SCD3 segment history (`previous_segment`) |
| `dw.dim_supplier` | 1 row/supplier (10 + Unknown) | SCD1, rating + payment terms |
| `dw.dim_employee` | 1 row/employee (24 + Unknown) | SCD1 + `manager_key` hierarchy + home `branch_key` |
| `dw.dim_payment_method` | 5 + Unknown | CASH / MOBILE_MONEY / CARD / BANK_TRANSFER / CREDIT |
| `dw.dim_sales_channel` | 4 + Unknown | STORE / PHONE / ONLINE / WHOLESALE |
| `dw.dim_sales_junk` | 960 combos + Unknown | is_return x discount band x payment x channel x quantity band |

## Facts

| Table | Grain | Measures |
|---|---|---|
| `dw.fact_sales` | transaction line (90,201) | signed qty, gross/discount/ex-tax/VAT/inc-tax amounts, cost & profit frozen at sale, margin %, return flag/reason, junk + degenerate keys |
| `dw.fact_purchases` | PO line (6,000) | qty received, unit/gross/VAT/total cost, order + receive role-playing dates, supplier + branch + receiver |
| `dw.fact_inventory_snapshot` | date/branch/product (34,560) | on-hand/reserved/available/on-order, unit cost, inventory value, reorder level, below-reorder flag |
| `dw.mv_sales_monthly_branch_category` | month/branch/category | pre-aggregated OLAP cube slice (lines, txns, qty, ex/inc-tax revenue, profit) |

## Data marts

| Schema | Tables | Grain |
|---|---|---|
| `mart_sales` | `fact_sales_daily_branch`, `fact_sales_monthly_category` | day/branch; month/category |
| `mart_inventory` | `fact_inventory_monthly_branch`, `fact_inventory_current_branch_category` | month/branch; latest snapshot branch/category |
| `mart_purchasing` | `fact_purchases_monthly_supplier`, `fact_purchases_monthly_branch_category` | month/supplier; month/branch/category |
| `mart_finance` | `fact_branch_monthly_pnl` | month/branch: sales, COGS, gross profit/margin, purchases spend, closing stock value |

## Staging & metadata

`staging.*_src` mirrors source extracts verbatim (POS sales lines, ERP purchase
lines, month-end inventory snapshots, product/supplier/customer/employee/branch
reference extracts, product price history). `meta.*` holds the source registry,
ETL run log, lineage, curated dictionary (PII flagged — customer/employee
phone & email), DQ results and release notes.

## Amount conventions (UGX)

`gross = signed_qty * unit_price` · `discount = gross * discount_pct%` ·
`sales_ex_tax = gross - discount` · `tax = sales_ex_tax * 18%` ·
`sales_inc_tax = sales_ex_tax + tax` · `profit = sales_ex_tax - qty*unit_cost_at_sale`.
Returns are signed negative rows, so plain `SUM()` over any period is net.
