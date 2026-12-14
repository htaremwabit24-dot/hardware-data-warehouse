-- =====================================================================
-- 07 Views & OLAP aggregates (dw schema)
-- OLAP in PostgreSQL terms: conformed star schema + aggregate
-- materialized views (pre-aggregated MOLAP-style cubes) + rollup/cube
-- SQL in 08_bi_queries.sql. Refresh MVs with etl.refresh_olap_mv().
-- =====================================================================

CREATE OR REPLACE VIEW dw.vw_branch_monthly_sales AS
SELECT d.calendar_year, d.month_number, d.month_name,
       b.branch_id, b.branch_name, b.city, b.region,
       COUNT(*) AS sales_lines,
       COUNT(DISTINCT f.transaction_id) AS transactions,
       SUM(f.quantity_sold) AS net_quantity,
       SUM(f.sales_ex_tax) AS sales_ex_tax,
       SUM(f.sales_inc_tax) AS sales_inc_tax,
       SUM(f.profit_amount) AS profit_amount,
       CASE WHEN SUM(f.sales_ex_tax) <> 0
            THEN SUM(f.profit_amount) / SUM(f.sales_ex_tax) * 100 END AS margin_pct,
       COUNT(*) FILTER (WHERE f.is_return) AS return_lines
FROM dw.fact_sales f
JOIN dw.dim_date d USING (date_key)
JOIN dw.dim_branch b USING (branch_key)
GROUP BY 1,2,3,4,5,6,7;

CREATE OR REPLACE VIEW dw.vw_branch_performance_summary AS
SELECT b.branch_id, b.branch_name, b.city, b.region,
       COUNT(*) AS sales_lines,
       COUNT(DISTINCT f.transaction_id) AS transactions,
       SUM(f.sales_ex_tax) AS sales_ex_tax,
       SUM(f.sales_inc_tax) AS sales_inc_tax,
       SUM(f.profit_amount) AS profit_amount,
       CASE WHEN SUM(f.sales_ex_tax) <> 0
            THEN SUM(f.profit_amount) / SUM(f.sales_ex_tax) * 100 END AS margin_pct,
       round(SUM(f.sales_inc_tax) * 100.0
             / NULLIF(SUM(SUM(f.sales_inc_tax)) OVER (), 0), 2) AS revenue_share_pct,
       RANK() OVER (ORDER BY SUM(f.sales_inc_tax) DESC) AS revenue_rank
FROM dw.fact_sales f
JOIN dw.dim_branch b USING (branch_key)
WHERE b.branch_id <> 'UNKNOWN'
GROUP BY 1,2,3,4;

CREATE OR REPLACE VIEW dw.vw_top_products AS
SELECT p.product_sku, p.product_name, p.brand, p.category, p.subcategory,
       SUM(f.quantity_sold) AS net_quantity,
       COUNT(*) AS sales_lines,
       SUM(f.sales_ex_tax) AS sales_ex_tax,
       SUM(f.sales_inc_tax) AS sales_inc_tax,
       SUM(f.profit_amount) AS profit_amount,
       CASE WHEN SUM(f.sales_ex_tax) <> 0
            THEN SUM(f.profit_amount) / SUM(f.sales_ex_tax) * 100 END AS margin_pct
FROM dw.fact_sales f
JOIN dw.dim_product p USING (product_key)
WHERE p.product_sku <> 'UNKNOWN'
GROUP BY 1,2,3,4,5;

CREATE OR REPLACE VIEW dw.vw_category_profitability AS
SELECT p.category,
       SUM(f.quantity_sold) AS net_quantity,
       SUM(f.sales_inc_tax) AS sales_inc_tax,
       SUM(f.profit_amount) AS profit_amount,
       CASE WHEN SUM(f.sales_ex_tax) <> 0
            THEN SUM(f.profit_amount) / SUM(f.sales_ex_tax) * 100 END AS margin_pct,
       COUNT(DISTINCT f.product_key) AS product_versions_sold
FROM dw.fact_sales f
JOIN dw.dim_product p USING (product_key)
GROUP BY 1
ORDER BY sales_inc_tax DESC;

CREATE OR REPLACE VIEW dw.vw_inventory_current AS
WITH latest AS (SELECT max(date_key) AS max_date_key FROM dw.fact_inventory_snapshot)
SELECT d.full_date AS snapshot_date, b.branch_id, b.branch_name, b.city, b.region,
       p.product_sku, p.product_name, p.category, p.subcategory,
       i.quantity_on_hand, i.quantity_reserved, i.quantity_available,
       i.quantity_on_order, i.unit_cost, i.inventory_value, i.reorder_level,
       CASE WHEN i.quantity_on_hand = 0 THEN 'Out of stock'
            WHEN i.is_below_reorder THEN 'Below reorder level'
            ELSE 'OK' END AS stock_status
FROM dw.fact_inventory_snapshot i
JOIN latest l ON l.max_date_key = i.date_key
JOIN dw.dim_date d USING (date_key)
JOIN dw.dim_branch b USING (branch_key)
JOIN dw.dim_product p USING (product_key);

CREATE OR REPLACE VIEW dw.vw_inventory_by_branch_category AS
SELECT branch_id, branch_name, region, category,
       COUNT(*) AS product_lines,
       COUNT(*) FILTER (WHERE stock_status <> 'OK') AS problem_lines,
       SUM(quantity_on_hand) AS units_on_hand,
       SUM(inventory_value) AS inventory_value
FROM dw.vw_inventory_current
GROUP BY 1,2,3,4;

CREATE OR REPLACE VIEW dw.vw_supplier_performance AS
SELECT s.supplier_id, s.supplier_name, s.city, s.country, s.payment_terms_days, s.supplier_rating,
       COUNT(*) AS purchase_lines,
       COUNT(DISTINCT fp.purchase_order_id) AS purchase_orders,
       COUNT(DISTINCT fp.branch_key) AS branches_supplied,
       SUM(fp.quantity_purchased) AS units_purchased,
       SUM(fp.total_cost_inc_tax) AS spend_inc_tax,
       round(AVG(fp.unit_cost), 2) AS avg_unit_cost,
       max(dr.full_date) AS last_received_date
FROM dw.fact_purchases fp
JOIN dw.dim_supplier s USING (supplier_key)
JOIN dw.dim_date dr ON dr.date_key = fp.receive_date_key
GROUP BY 1,2,3,4,5,6;

CREATE OR REPLACE VIEW dw.vw_customer_segment_summary AS
SELECT c.customer_type, c.segment, c.loyalty_member,
       COUNT(DISTINCT f.customer_key) AS customers,
       COUNT(DISTINCT f.transaction_id) AS transactions,
       COUNT(*) AS sales_lines,
       SUM(f.sales_inc_tax) AS sales_inc_tax,
       SUM(f.profit_amount) AS profit_amount,
       CASE WHEN COUNT(DISTINCT f.transaction_id) > 0
            THEN SUM(f.sales_inc_tax) / COUNT(DISTINCT f.transaction_id) END AS avg_basket_inc_tax
FROM dw.fact_sales f
JOIN dw.dim_customer c USING (customer_key)
GROUP BY 1,2,3;

CREATE OR REPLACE VIEW dw.vw_employee_sales AS
SELECT e.employee_id, e.full_name, e.role,
       b.branch_id, b.branch_name,
       COUNT(*) AS sales_lines,
       COUNT(DISTINCT f.transaction_id) AS transactions,
       SUM(f.sales_inc_tax) AS sales_inc_tax,
       SUM(f.profit_amount) AS profit_amount,
       COUNT(*) FILTER (WHERE f.is_return) AS return_lines
FROM dw.fact_sales f
JOIN dw.dim_employee e USING (employee_key)
JOIN dw.dim_branch b ON b.branch_key = e.branch_key
WHERE e.employee_id <> 'UNKNOWN'
GROUP BY 1,2,3,4,5;

CREATE OR REPLACE VIEW dw.vw_payment_channel_mix AS
SELECT pay.payment_name, ch.channel_name,
       COUNT(DISTINCT f.transaction_id) AS transactions,
       SUM(f.sales_inc_tax) AS sales_inc_tax,
       round(SUM(f.sales_inc_tax) * 100.0
             / NULLIF(SUM(SUM(f.sales_inc_tax)) OVER (), 0), 2) AS share_pct
FROM dw.fact_sales f
JOIN dw.dim_payment_method pay USING (payment_key)
JOIN dw.dim_sales_channel ch USING (channel_key)
GROUP BY 1,2;

CREATE OR REPLACE VIEW dw.vw_returns_analysis AS
SELECT b.branch_id, b.branch_name, p.product_sku, p.product_name, p.category,
       COUNT(*) AS return_lines,
       SUM(-f.quantity_sold) AS units_returned,
       SUM(-f.sales_inc_tax) AS refunded_inc_tax
FROM dw.fact_sales f
JOIN dw.dim_branch b USING (branch_key)
JOIN dw.dim_product p USING (product_key)
WHERE f.is_return
GROUP BY 1,2,3,4,5;

CREATE OR REPLACE VIEW dw.vw_sales_junk_summary AS
SELECT j.junk_description, j.is_return, j.discount_band, j.payment_code,
       j.channel_code, j.quantity_band,
       COUNT(*) AS sales_lines,
       SUM(f.sales_inc_tax) AS sales_inc_tax,
       SUM(f.profit_amount) AS profit_amount
FROM dw.fact_sales f
JOIN dw.dim_sales_junk j USING (junk_key)
GROUP BY 1,2,3,4,5,6;

-- Per-branch product performance: units sold is the customer-preference
-- measure (returns are signed negative rows, so SUM(quantity_sold) is net).
-- Powers the dashboard's most/least-bought product charts (see Q24/Q25 in 08).
CREATE OR REPLACE VIEW dw.vw_branch_product_performance AS
SELECT b.branch_id, b.branch_name, b.city, b.region,
       p.product_sku, p.product_name, p.category, p.subcategory,
       COUNT(*) AS sales_lines,
       COUNT(DISTINCT f.transaction_id) AS transactions,
       SUM(f.quantity_sold) AS net_quantity,
       SUM(f.sales_ex_tax) AS sales_ex_tax,
       SUM(f.sales_inc_tax) AS sales_inc_tax,
       SUM(f.profit_amount) AS profit_amount,
       CASE WHEN SUM(f.sales_ex_tax) <> 0
            THEN SUM(f.profit_amount) / SUM(f.sales_ex_tax) * 100 END AS margin_pct
FROM dw.fact_sales f
JOIN dw.dim_branch b USING (branch_key)
JOIN dw.dim_product p USING (product_key)
WHERE p.product_sku <> 'UNKNOWN' AND b.branch_id <> 'UNKNOWN'
GROUP BY 1,2,3,4,5,6,7,8;

-- ---------------------------------------------------------------------
-- OLAP aggregate (MOLAP-style pre-aggregation): month x branch x category
-- ---------------------------------------------------------------------
CREATE MATERIALIZED VIEW dw.mv_sales_monthly_branch_category AS
SELECT d.calendar_year, d.month_number, d.month_name,
       b.branch_id, b.branch_name, b.region, p.category,
       COUNT(*) AS sales_lines,
       COUNT(DISTINCT f.transaction_id) AS transactions,
       SUM(f.quantity_sold) AS net_quantity,
       SUM(f.sales_ex_tax) AS sales_ex_tax,
       SUM(f.sales_inc_tax) AS sales_inc_tax,
       SUM(f.profit_amount) AS profit_amount
FROM dw.fact_sales f
JOIN dw.dim_date d USING (date_key)
JOIN dw.dim_branch b USING (branch_key)
JOIN dw.dim_product p USING (product_key)
GROUP BY 1,2,3,4,5,6,7
WITH DATA;

CREATE OR REPLACE PROCEDURE etl.refresh_olap_mv()
LANGUAGE plpgsql AS $$
BEGIN
    REFRESH MATERIALIZED VIEW dw.mv_sales_monthly_branch_category;
END $$;

COMMENT ON MATERIALIZED VIEW dw.mv_sales_monthly_branch_category IS
 'Pre-aggregated OLAP cube slice (month x branch x category); refresh via etl.refresh_olap_mv()';
