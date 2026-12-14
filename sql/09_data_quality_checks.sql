-- =====================================================================
-- 09 Data-quality checks (results persisted to meta.data_quality_result)
-- =====================================================================

INSERT INTO meta.data_quality_result (check_name, schema_name, table_name, status, measured_value, details)
SELECT 'Branch count = 6', 'dw', 'dim_branch',
       CASE WHEN count(*) FILTER (WHERE branch_id <> 'UNKNOWN') = 6 THEN 'PASS' ELSE 'FAIL' END,
       count(*) FILTER (WHERE branch_id <> 'UNKNOWN')::text, 'Real (non-unknown) branches'
FROM dw.dim_branch;

INSERT INTO meta.data_quality_result (check_name, schema_name, table_name, status, measured_value, details)
SELECT 'Date dimension covers 2016-2025 (3653 days)', 'dw', 'dim_date',
       CASE WHEN count(*) = 3653 AND min(calendar_year) = 2016 AND max(calendar_year) = 2025 THEN 'PASS' ELSE 'FAIL' END,
       count(*)::text || ' days, ' || min(calendar_year) || '-' || max(calendar_year), '10-year horizon incl. leap years'
FROM dw.dim_date;

INSERT INTO meta.data_quality_result (check_name, schema_name, table_name, status, measured_value, details)
SELECT 'Staging sales lines reconciled to fact_sales', 'dw', 'fact_sales',
       CASE WHEN (SELECT count(*) FROM staging.sales_line_src) = (SELECT count(*) FROM dw.fact_sales)
            THEN 'PASS' ELSE 'FAIL' END,
       (SELECT count(*) FROM dw.fact_sales)::text,
       'staging=' || (SELECT count(*) FROM staging.sales_line_src) || ' fact=' || (SELECT count(*) FROM dw.fact_sales);

INSERT INTO meta.data_quality_result (check_name, schema_name, table_name, status, measured_value, details)
SELECT 'Sales amount reconciliation staging vs fact (inc tax)', 'dw', 'fact_sales',
       CASE WHEN abs(fact_total - staging_total) < 1000 THEN 'PASS' ELSE 'FAIL' END,
       'fact=' || round(fact_total) || ' staging=' || round(staging_total),
       'Tolerance UGX 1,000 for per-line NUMERIC(16,2) rounding over ~90k lines'
FROM (SELECT sum(sales_inc_tax) AS fact_total FROM dw.fact_sales) f,
     (SELECT sum(CASE WHEN is_return THEN -quantity ELSE quantity END
                     * unit_price * (1 - discount_pct/100.0) * (1 + tax_rate/100.0)) AS staging_total
        FROM staging.sales_line_src) s;

INSERT INTO meta.data_quality_result (check_name, schema_name, table_name, status, measured_value, details)
SELECT 'Unresolved product keys in fact_sales', 'dw', 'fact_sales',
       CASE WHEN count(*) FILTER (WHERE product_key = -1) = 0 THEN 'PASS' ELSE 'WARN' END,
       count(*) FILTER (WHERE product_key = -1)::text, 'product_key = -1 (Unknown) lines'
FROM dw.fact_sales;

INSERT INTO meta.data_quality_result (check_name, schema_name, table_name, status, measured_value, details)
SELECT 'Unresolved junk keys in fact_sales', 'dw', 'fact_sales',
       CASE WHEN count(*) FILTER (WHERE junk_key = -1) = 0 THEN 'PASS' ELSE 'WARN' END,
       count(*) FILTER (WHERE junk_key = -1)::text, 'junk_key = -1 (Unknown band) lines'
FROM dw.fact_sales;

INSERT INTO meta.data_quality_result (check_name, schema_name, table_name, status, measured_value, details)
SELECT 'Walk-in (unknown customer) share of sales lines', 'dw', 'fact_sales',
       CASE WHEN count(*) FILTER (WHERE customer_key = -1) * 100.0 / NULLIF(count(*),0) > 40 THEN 'WARN' ELSE 'PASS' END,
       round(count(*) FILTER (WHERE customer_key = -1) * 100.0 / NULLIF(count(*),0), 1)::text || '%',
       'Walk-ins have no loyalty account; expected ~20% in sample data'
FROM dw.fact_sales;

INSERT INTO meta.data_quality_result (check_name, schema_name, table_name, status, measured_value, details)
SELECT 'Reserved quantity exceeds on-hand (inventory)', 'dw', 'fact_inventory_snapshot',
       CASE WHEN count(*) FILTER (WHERE quantity_reserved > quantity_on_hand) = 0 THEN 'PASS' ELSE 'FAIL' END,
       count(*) FILTER (WHERE quantity_reserved > quantity_on_hand)::text, 'Invalid stock positions'
FROM dw.fact_inventory_snapshot;

INSERT INTO meta.data_quality_result (check_name, schema_name, table_name, status, measured_value, details)
SELECT 'Negative-margin sales lines share', 'dw', 'fact_sales',
       CASE WHEN count(*) FILTER (WHERE NOT is_return AND margin_pct < 0) * 100.0 / NULLIF(count(*),0) > 10 THEN 'WARN' ELSE 'PASS' END,
       round(count(*) FILTER (WHERE NOT is_return AND margin_pct < 0) * 100.0 / NULLIF(count(*),0), 2)::text || '%',
       'Non-return lines sold below cost (deep discounts / data errors)'
FROM dw.fact_sales;

INSERT INTO meta.data_quality_result (check_name, schema_name, table_name, status, measured_value, details)
SELECT 'Inventory snapshots cover 120 months', 'dw', 'fact_inventory_snapshot',
       CASE WHEN count(DISTINCT date_key) = 120 THEN 'PASS' ELSE 'FAIL' END,
       count(DISTINCT date_key)::text || ' snapshot dates', 'Month-end 2016-01 .. 2025-12'
FROM dw.fact_inventory_snapshot;

INSERT INTO meta.data_quality_result (check_name, schema_name, table_name, status, measured_value, details)
SELECT 'Unresolved supplier keys in fact_purchases', 'dw', 'fact_purchases',
       CASE WHEN count(*) FILTER (WHERE supplier_key = -1) = 0 THEN 'PASS' ELSE 'WARN' END,
       count(*) FILTER (WHERE supplier_key = -1)::text, 'supplier_key = -1 lines'
FROM dw.fact_purchases;

INSERT INTO meta.data_quality_result (check_name, schema_name, table_name, status, measured_value, details)
SELECT 'Products with exactly one current SCD2 version', 'dw', 'dim_product',
       CASE WHEN count(*) = 0 THEN 'PASS' ELSE 'FAIL' END,
       count(*)::text, 'SKUs whose current-version count <> 1'
FROM (SELECT product_sku FROM dw.dim_product WHERE product_sku <> 'UNKNOWN'
      GROUP BY 1 HAVING sum(is_current::int) <> 1) bad;

INSERT INTO meta.data_quality_result (check_name, schema_name, table_name, status, measured_value, details)
SELECT 'No sales outside 2016-2025 horizon', 'dw', 'fact_sales',
       CASE WHEN max(d.full_date) <= DATE '2025-12-31' AND min(d.full_date) >= DATE '2016-01-01'
            THEN 'PASS' ELSE 'FAIL' END,
       min(d.full_date)::text || ' .. ' || max(d.full_date)::text, 'Fact date range vs dim_date horizon'
FROM dw.fact_sales f JOIN dw.dim_date d USING (date_key);

INSERT INTO meta.data_quality_result (check_name, schema_name, table_name, status, measured_value, details)
SELECT 'Employee hierarchy roots (manager_key = -1)', 'dw', 'dim_employee',
       CASE WHEN count(*) FILTER (WHERE e.manager_key = -1 AND e.employee_id <> 'UNKNOWN') = 6 THEN 'PASS' ELSE 'WARN' END,
       count(*) FILTER (WHERE e.manager_key = -1 AND e.employee_id <> 'UNKNOWN')::text,
       'Expected 6 branch-manager roots (excluding the Unknown member)'
FROM dw.dim_employee e;

INSERT INTO meta.data_quality_result (check_name, schema_name, table_name, status, measured_value, details)
SELECT 'Return lines have a return reason', 'dw', 'fact_sales',
       CASE WHEN count(*) FILTER (WHERE is_return AND return_reason IS NULL) = 0 THEN 'PASS' ELSE 'WARN' END,
       count(*) FILTER (WHERE is_return AND return_reason IS NULL)::text || ' of '
       || count(*) FILTER (WHERE is_return)::text || ' returns missing reason', 'Returns audit completeness'
FROM dw.fact_sales;

-- Latest DQ results
SELECT run_at, check_name, status, measured_value, details
FROM meta.data_quality_result
ORDER BY dq_result_id DESC
LIMIT 15;
