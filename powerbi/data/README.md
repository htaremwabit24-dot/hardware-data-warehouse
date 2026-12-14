# Power BI datasets (CSV exports)

Generated from the warehouse views in `sql/12_powerbi_datasets.sql` against a
PostgreSQL database loaded with `sql/00_run_all.sql` (deterministic seed, so
re-running the build reproduces these exact values). Import these files in
Power BI Desktop via **Get Data → Text/CSV** — see `docs/POWERBI_GUIDE.md`.

| File | Source view | Rows | Grain |
|---|---|---|---|
| `branch_product_performance.csv` | `dw.vw_powerbi_branch_product` | 288 | branch × product, with `qty_rank_in_branch`, `is_top5_by_units`, `is_bottom5_by_units`, `qty_share_pct_of_branch` |
| `branch_category_share.csv` | `dw.vw_powerbi_branch_category` | 48 | branch × category, with `revenue_share_pct_of_branch` |
| `monthly_branch_sales.csv` | `dw.vw_powerbi_monthly_branch` | 720 | branch × month (`month_date` = 1st of month) |
| `branch_summary.csv` | `dw.vw_powerbi_branch_summary` | 6 | branch headlines + `revenue_rank` |

Regenerate after rebuilding the database (adjust host/port/db):

```powershell
psql -h localhost -p 5432 -U postgres -d hardware_dw -f sql/12_powerbi_datasets.sql
psql -h localhost -p 5432 -U postgres -d hardware_dw -c "\copy (SELECT * FROM dw.vw_powerbi_branch_product ORDER BY branch_id, qty_rank_in_branch) TO 'powerbi/data/branch_product_performance.csv' CSV HEADER"
psql -h localhost -p 5432 -U postgres -d hardware_dw -c "\copy (SELECT * FROM dw.vw_powerbi_branch_category ORDER BY branch_id, sales_inc_tax DESC) TO 'powerbi/data/branch_category_share.csv' CSV HEADER"
psql -h localhost -p 5432 -U postgres -d hardware_dw -c "\copy (SELECT * FROM dw.vw_powerbi_monthly_branch ORDER BY branch_id, month_date) TO 'powerbi/data/monthly_branch_sales.csv' CSV HEADER"
psql -h localhost -p 5432 -U postgres -d hardware_dw -c "\copy (SELECT * FROM dw.vw_powerbi_branch_summary ORDER BY revenue_rank) TO 'powerbi/data/branch_summary.csv' CSV HEADER"
```

For Neon, replace `-h localhost -p 5432 -U postgres` with the project's
direct (unpooled) connection details, e.g. `psql "postgres://USER:PASSWORD@HOST/hardware_dw?sslmode=require" …`.
