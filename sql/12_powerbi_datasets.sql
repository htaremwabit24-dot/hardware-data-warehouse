-- =====================================================================
-- 12 Power BI datasets (flat, Import-mode friendly views)
-- Target: PostgreSQL 14+ (run after 01-07/10/11; safe to re-run)
-- Run locally:  psql -d hardware_dw -f sql/12_powerbi_datasets.sql
-- Neon: paste into the Neon SQL editor, or export the CSVs in powerbi/data/.
-- One row per branch x product / branch x category / branch x month, with
-- ranks and shares precomputed so Power BI visuals only filter/sort --
-- see docs/POWERBI_GUIDE.md and powerbi/measures.dax.
-- =====================================================================

-- One row per branch x product (288 rows), ranks within branch by units.
CREATE OR REPLACE VIEW dw.vw_powerbi_branch_product AS
WITH ranked AS (
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY branch_id
                              ORDER BY net_quantity DESC, sales_inc_tax DESC) AS qty_rank_in_branch,
           ROW_NUMBER() OVER (PARTITION BY branch_id
                              ORDER BY net_quantity ASC, sales_lines ASC) AS qty_rank_asc_in_branch
    FROM dw.vw_branch_product_performance)
SELECT branch_id, branch_name, city, region,
       product_sku, product_name, category, subcategory,
       sales_lines, transactions, net_quantity,
       sales_ex_tax, sales_inc_tax, profit_amount, margin_pct,
       qty_rank_in_branch,
       qty_rank_in_branch <= 5 AS is_top5_by_units,
       qty_rank_asc_in_branch <= 5 AS is_bottom5_by_units,
       round(net_quantity * 100.0
             / NULLIF(SUM(net_quantity) OVER (PARTITION BY branch_id), 0), 2) AS qty_share_pct_of_branch,
       round(sales_inc_tax * 100.0
             / NULLIF(SUM(sales_inc_tax) OVER (PARTITION BY branch_id), 0), 2) AS revenue_share_pct_of_branch
FROM ranked;

-- One row per branch x category (pie-chart source per branch).
CREATE OR REPLACE VIEW dw.vw_powerbi_branch_category AS
WITH agg AS (
    SELECT branch_id, branch_name, city, region, category,
           COUNT(*) AS sales_lines,
           SUM(net_quantity) AS net_quantity,
           SUM(sales_ex_tax) AS sales_ex_tax,
           SUM(sales_inc_tax) AS sales_inc_tax,
           SUM(profit_amount) AS profit_amount
    FROM dw.vw_branch_product_performance
    GROUP BY 1, 2, 3, 4, 5)
SELECT *,
       round(sales_inc_tax * 100.0
             / NULLIF(SUM(sales_inc_tax) OVER (PARTITION BY branch_id), 0), 2) AS revenue_share_pct_of_branch,
       round(net_quantity * 100.0
             / NULLIF(SUM(net_quantity) OVER (PARTITION BY branch_id), 0), 2) AS qty_share_pct_of_branch
FROM agg;

-- One row per branch x month (trend charts), with a real month date for
-- Power BI date axes / slicers.
CREATE OR REPLACE VIEW dw.vw_powerbi_monthly_branch AS
SELECT make_date(calendar_year, month_number, 1) AS month_date,
       calendar_year, month_number, month_name,
       branch_id, branch_name, city, region,
       sales_lines, transactions, net_quantity,
       sales_ex_tax, sales_inc_tax, profit_amount, margin_pct, return_lines
FROM dw.vw_branch_monthly_sales;

-- Branch headline summary (cards/table page), passthrough with a stable name.
CREATE OR REPLACE VIEW dw.vw_powerbi_branch_summary AS
SELECT * FROM dw.vw_branch_performance_summary;

COMMENT ON VIEW dw.vw_powerbi_branch_product IS
  'Power BI dataset: branch x product units/revenue with qty ranks (top/bottom 5 flags) and branch shares';
COMMENT ON VIEW dw.vw_powerbi_branch_category IS
  'Power BI dataset: branch x category revenue/units with within-branch shares (pie charts)';
COMMENT ON VIEW dw.vw_powerbi_monthly_branch IS
  'Power BI dataset: branch x month trend rows with month_date for date axes';
