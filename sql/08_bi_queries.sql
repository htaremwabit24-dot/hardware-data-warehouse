-- =====================================================================
-- 08 BI / OLAP queries
-- Run section by section in psql / DBeaver / any SQL console.
-- OLAP operations shown: ROLL-UP, DRILL-DOWN, SLICE, DICE, PIVOT-style
-- conditional aggregation, CUBE / GROUPING SETS, window YoY & MoM.
-- =====================================================================

-- Q1. Branch league table (all 10 years)
SELECT * FROM dw.vw_branch_performance_summary ORDER BY revenue_rank;

-- Q2. 10-year growth: revenue by calendar year
SELECT d.calendar_year,
       COUNT(DISTINCT f.transaction_id) AS transactions,
       SUM(f.sales_inc_tax) AS revenue_inc_tax,
       SUM(f.profit_amount) AS profit,
       round(SUM(f.profit_amount) / NULLIF(SUM(f.sales_ex_tax),0) * 100, 2) AS margin_pct
FROM dw.fact_sales f JOIN dw.dim_date d USING (date_key)
GROUP BY 1 ORDER BY 1;

-- Q3. Year-on-year growth by branch (window LAG over yearly totals)
WITH yearly AS (
    SELECT d.calendar_year, b.branch_name, SUM(f.sales_inc_tax) AS revenue
    FROM dw.fact_sales f
    JOIN dw.dim_date d USING (date_key)
    JOIN dw.dim_branch b USING (branch_key)
    GROUP BY 1, 2
)
SELECT calendar_year, branch_name, revenue,
       round((revenue - LAG(revenue) OVER w) * 100.0 / NULLIF(LAG(revenue) OVER w, 0), 1) AS yoy_growth_pct
FROM yearly
WINDOW w AS (PARTITION BY branch_name ORDER BY calendar_year)
ORDER BY branch_name, calendar_year;

-- Q4. Month-on-month trend + rolling 12-month revenue (OLAP window)
WITH monthly AS (
    SELECT date_trunc('month', d.full_date) AS month_start,
           SUM(f.sales_inc_tax) AS revenue
    FROM dw.fact_sales f JOIN dw.dim_date d USING (date_key)
    GROUP BY 1
)
SELECT month_start, revenue,
       round(sum(revenue) OVER (ORDER BY month_start ROWS BETWEEN 11 PRECEDING AND CURRENT ROW), 2) AS rolling_12m_revenue,
       round((revenue - LAG(revenue) OVER (ORDER BY month_start)) * 100.0
             / NULLIF(LAG(revenue) OVER (ORDER BY month_start), 0), 1) AS mom_growth_pct
FROM monthly ORDER BY month_start;

-- Q5. ROLL-UP: year -> region -> branch, with subtotals (GROUP BY ROLLUP)
SELECT COALESCE(d.calendar_year::text, 'All years') AS year_label,
       COALESCE(b.region, 'All regions') AS region,
       COALESCE(b.branch_name, 'All branches') AS branch_name,
       SUM(f.sales_inc_tax) AS revenue_inc_tax,
       SUM(f.profit_amount) AS profit
FROM dw.fact_sales f
JOIN dw.dim_date d USING (date_key)
JOIN dw.dim_branch b USING (branch_key)
GROUP BY ROLLUP (d.calendar_year, b.region, b.branch_name)
ORDER BY GROUPING(d.calendar_year), d.calendar_year, GROUPING(b.region), b.region, branch_name;

-- Q6. DRILL-DOWN path: year -> quarter -> month (fiscal calendar)
SELECT d.fiscal_year_label, 'Q' || d.fiscal_quarter AS fiscal_qtr_label,
       d.month_name, SUM(f.sales_inc_tax) AS revenue_inc_tax
FROM dw.fact_sales f JOIN dw.dim_date d USING (date_key)
GROUP BY ROLLUP (d.fiscal_year_label, d.fiscal_quarter, d.month_number, d.month_name)
ORDER BY 1, 2, 3;

-- Q7. CUBE: category x payment method (all combinations incl. totals)
SELECT COALESCE(p.category, 'All categories') AS category,
       COALESCE(pay.payment_name, 'All payments') AS payment_name,
       SUM(f.sales_inc_tax) AS revenue_inc_tax,
       COUNT(DISTINCT f.transaction_id) AS transactions
FROM dw.fact_sales f
JOIN dw.dim_product p USING (product_key)
JOIN dw.dim_payment_method pay USING (payment_key)
GROUP BY CUBE (p.category, pay.payment_name)
ORDER BY revenue_inc_tax DESC NULLS LAST
LIMIT 30;

-- Q8. SLICE: one branch, one year, electrical category only
--     (change the two literals to slice differently / DICE = add channel)
SELECT p.product_name, SUM(f.quantity_sold) AS qty, SUM(f.sales_inc_tax) AS revenue_inc_tax
FROM dw.fact_sales f
JOIN dw.dim_date d USING (date_key)
JOIN dw.dim_branch b USING (branch_key)
JOIN dw.dim_product p USING (product_key)
WHERE b.branch_id = 'BR001' AND d.calendar_year = 2025 AND p.category = 'Electrical'
GROUP BY 1 ORDER BY revenue_inc_tax DESC;

-- Q9. Top 10 products by profit (latest SCD2 name/category via fact join)
SELECT * FROM dw.vw_top_products ORDER BY profit_amount DESC LIMIT 10;

-- Q10. Category profitability, best margin first
SELECT category, sales_inc_tax, profit_amount, margin_pct
FROM dw.vw_category_profitability ORDER BY margin_pct DESC;

-- Q11. Junk-dimension analysis: discount-band profitability & return mix
SELECT j.discount_band, j.is_return,
       COUNT(*) AS lines, SUM(f.sales_inc_tax) AS revenue_inc_tax,
       round(AVG(f.margin_pct), 2) AS avg_margin_pct
FROM dw.fact_sales f JOIN dw.dim_sales_junk j USING (junk_key)
GROUP BY 1, 2 ORDER BY 1, 2;

-- Q12. Customer segments & average basket (mart view)
SELECT * FROM dw.vw_customer_segment_summary ORDER BY sales_inc_tax DESC;

-- Q13. Repeat / valuable customers: top contractors by spend
SELECT c.full_name, c.customer_type, c.city,
       COUNT(DISTINCT f.transaction_id) AS transactions,
       SUM(f.sales_inc_tax) AS spend_inc_tax
FROM dw.fact_sales f JOIN dw.dim_customer c USING (customer_key)
WHERE c.customer_type = 'Contractor'
GROUP BY 1,2,3 ORDER BY spend_inc_tax DESC LIMIT 15;

-- Q14. Employee leaderboard within each branch (RANK per branch)
SELECT branch_name, full_name, role, sales_inc_tax,
       RANK() OVER (PARTITION BY branch_name ORDER BY sales_inc_tax DESC) AS branch_rank
FROM dw.vw_employee_sales ORDER BY branch_name, branch_rank;

-- Q15. Employee hierarchy (parent-child dimension self-join)
SELECT e.full_name AS employee, e.role, b.branch_name,
       m.full_name AS reports_to
FROM dw.dim_employee e
JOIN dw.dim_branch b ON b.branch_key = e.branch_key
LEFT JOIN dw.dim_employee m ON m.employee_key = e.manager_key
WHERE e.employee_id <> 'UNKNOWN'
ORDER BY b.branch_name, e.role;

-- Q16. Returns: rate by branch (return lines / total lines)
SELECT b.branch_name,
       COUNT(*) AS total_lines,
       COUNT(*) FILTER (WHERE f.is_return) AS return_lines,
       round(COUNT(*) FILTER (WHERE f.is_return) * 100.0 / COUNT(*), 2) AS return_rate_pct,
       SUM(-f.sales_inc_tax) FILTER (WHERE f.is_return) AS refunded_inc_tax
FROM dw.fact_sales f JOIN dw.dim_branch b USING (branch_key)
GROUP BY 1 ORDER BY return_rate_pct DESC;

-- Q17. Current stock problems (latest snapshot): out / below reorder
SELECT branch_name, region, product_sku, product_name, category,
       quantity_on_hand, reorder_level, inventory_value, stock_status
FROM dw.vw_inventory_current
WHERE stock_status <> 'OK'
ORDER BY inventory_value DESC LIMIT 25;

-- Q18. Dead stock: in stock now but no sale in the last 180 days of data
WITH last_sale AS (SELECT max(full_date) AS max_d FROM dw.dim_date d
                   WHERE EXISTS (SELECT 1 FROM dw.fact_sales f WHERE f.date_key = d.date_key))
SELECT i.branch_name, i.product_sku, i.product_name, i.quantity_on_hand, i.inventory_value
FROM dw.vw_inventory_current i
WHERE NOT EXISTS (
    SELECT 1 FROM dw.fact_sales f
    JOIN dw.dim_product p USING (product_key)
    JOIN dw.dim_date d USING (date_key)
    WHERE p.product_sku = i.product_sku
      AND d.full_date >= (SELECT max_d FROM last_sale) - INTERVAL '180 days')
ORDER BY i.inventory_value DESC LIMIT 25;

-- Q19. Supplier spend concentration (share of purchasing spend)
SELECT supplier_name, spend_inc_tax,
       round(spend_inc_tax * 100.0 / SUM(spend_inc_tax) OVER (), 2) AS spend_share_pct,
       branches_supplied, last_received_date
FROM dw.vw_supplier_performance ORDER BY spend_inc_tax DESC;

-- Q20. Role-playing date in action: purchase lead time (order -> receive)
SELECT round(AVG(r.full_date - o.full_date), 1) AS avg_lead_days,
       round(AVG(fp.total_cost_inc_tax), 2) AS avg_order_value_inc_tax
FROM dw.fact_purchases fp
JOIN dw.dim_date o ON o.date_key = fp.order_date_key
JOIN dw.dim_date r ON r.date_key = fp.receive_date_key;

-- Q21. Branch monthly P&L from the finance mart (latest 12 months shown)
SELECT calendar_year, month_number, b.branch_name, sales_inc_tax,
       gross_profit, gross_margin_pct, purchases_spend_inc_tax, month_end_inventory_value
FROM mart_finance.fact_branch_monthly_pnl pnl
JOIN dw.dim_branch b USING (branch_key)
WHERE (calendar_year, month_number) IN (
    SELECT DISTINCT calendar_year, month_number
    FROM mart_finance.fact_branch_monthly_pnl ORDER BY 1 DESC, 2 DESC LIMIT 12)
ORDER BY branch_name, calendar_year, month_number;

-- Q22. SCD2 check: price history of one product across versions
SELECT product_sku, current_list_price, current_unit_cost,
       effective_from, effective_to, is_current
FROM dw.dim_product
WHERE product_sku = 'HW-T002'
ORDER BY effective_from;

-- Q23. Channel mix over time (pivot-style: one column per year)
SELECT ch.channel_name,
       SUM(f.sales_inc_tax) FILTER (WHERE d.calendar_year = 2024) AS revenue_2024,
       SUM(f.sales_inc_tax) FILTER (WHERE d.calendar_year = 2025) AS revenue_2025
FROM dw.fact_sales f
JOIN dw.dim_date d USING (date_key)
JOIN dw.dim_sales_channel ch USING (channel_key)
GROUP BY 1 ORDER BY revenue_2025 DESC;

-- Q24. Most-bought products per branch (top 5 by net units sold)
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY branch_id ORDER BY net_quantity DESC, sales_inc_tax DESC) AS qty_rank
    FROM dw.vw_branch_product_performance)
SELECT branch_id, branch_name, qty_rank, product_name, category,
       net_quantity, sales_lines, sales_inc_tax, profit_amount
FROM ranked WHERE qty_rank <= 5
ORDER BY branch_id, qty_rank;

-- Q25. Least-bought products per branch (bottom 5 by net units, among
-- products that have sold at least once in that branch)
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY branch_id ORDER BY net_quantity ASC, sales_lines ASC) AS qty_rank
    FROM dw.vw_branch_product_performance)
SELECT branch_id, branch_name, qty_rank, product_name, category,
       net_quantity, sales_lines, sales_inc_tax, profit_amount
FROM ranked WHERE qty_rank <= 5
ORDER BY branch_id, net_quantity ASC;

-- Q26. Category revenue share per branch (pie-chart data per branch)
WITH agg AS (
    SELECT branch_id, branch_name, category, SUM(net_quantity) AS net_quantity,
           SUM(sales_inc_tax) AS sales_inc_tax, SUM(profit_amount) AS profit_amount
    FROM dw.vw_branch_product_performance
    GROUP BY 1, 2, 3)
SELECT branch_id, branch_name, category, net_quantity, sales_inc_tax, profit_amount,
       round(sales_inc_tax * 100.0 / NULLIF(SUM(sales_inc_tax) OVER (PARTITION BY branch_id), 0), 2) AS revenue_share_pct
FROM agg ORDER BY branch_id, sales_inc_tax DESC;
