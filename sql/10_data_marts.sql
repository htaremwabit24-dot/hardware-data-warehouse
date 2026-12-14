-- =====================================================================
-- 10 Dependent data marts (built on the conformed dw dimensions/facts)
-- Independent marts would build their own dimensions and disagree;
-- DEPENDENT marts (this design) share dw.dim_* conformed dimensions, so
-- every mart reconciles to the same branch/product/customer definitions.
--   mart_sales      - daily & monthly sales aggregates
--   mart_inventory  - month-end stock position & current summary
--   mart_purchasing - supplier spend & branch/category purchasing
--   mart_finance    - branch monthly P&L view of facts (sales-COGS-stock)
-- Refresh: CALL etl.refresh_data_marts();  (also called by run_full_load
-- when this file has been applied)
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS mart_sales;
CREATE SCHEMA IF NOT EXISTS mart_inventory;
CREATE SCHEMA IF NOT EXISTS mart_purchasing;
CREATE SCHEMA IF NOT EXISTS mart_finance;

-- ---- mart_sales --------------------------------------------------------
CREATE TABLE mart_sales.fact_sales_daily_branch (
    date_key       INT NOT NULL REFERENCES dw.dim_date(date_key),
    branch_key     BIGINT NOT NULL REFERENCES dw.dim_branch(branch_key),
    sales_lines    INT NOT NULL,
    transactions   INT NOT NULL,
    net_quantity   BIGINT NOT NULL,
    sales_ex_tax   NUMERIC(18,2) NOT NULL,
    sales_inc_tax  NUMERIC(18,2) NOT NULL,
    profit_amount  NUMERIC(18,2) NOT NULL,
    return_lines   INT NOT NULL,
    PRIMARY KEY (date_key, branch_key)
);

CREATE TABLE mart_sales.fact_sales_monthly_category (
    calendar_year  INT NOT NULL,
    month_number   SMALLINT NOT NULL,
    month_name     VARCHAR(10) NOT NULL,
    category       VARCHAR(60) NOT NULL,
    sales_lines    INT NOT NULL,
    net_quantity   BIGINT NOT NULL,
    sales_inc_tax  NUMERIC(18,2) NOT NULL,
    profit_amount  NUMERIC(18,2) NOT NULL,
    margin_pct     NUMERIC(7,2),
    PRIMARY KEY (calendar_year, month_number, category)
);

-- ---- mart_inventory ------------------------------------------------------
CREATE TABLE mart_inventory.fact_inventory_monthly_branch (
    calendar_year    INT NOT NULL,
    month_number     SMALLINT NOT NULL,
    branch_key       BIGINT NOT NULL REFERENCES dw.dim_branch(branch_key),
    product_lines    INT NOT NULL,
    units_on_hand    BIGINT NOT NULL,
    inventory_value  NUMERIC(18,2) NOT NULL,
    below_reorder_lines INT NOT NULL,
    out_of_stock_lines  INT NOT NULL,
    PRIMARY KEY (calendar_year, month_number, branch_key)
);

CREATE TABLE mart_inventory.fact_inventory_current_branch_category (
    branch_key      BIGINT NOT NULL REFERENCES dw.dim_branch(branch_key),
    category        VARCHAR(60) NOT NULL,
    product_lines   INT NOT NULL,
    problem_lines   INT NOT NULL,
    units_on_hand   BIGINT NOT NULL,
    inventory_value NUMERIC(18,2) NOT NULL,
    PRIMARY KEY (branch_key, category)
);

-- ---- mart_purchasing -----------------------------------------------------
CREATE TABLE mart_purchasing.fact_purchases_monthly_supplier (
    calendar_year   INT NOT NULL,
    month_number    SMALLINT NOT NULL,
    supplier_key    BIGINT NOT NULL REFERENCES dw.dim_supplier(supplier_key),
    purchase_orders INT NOT NULL,
    purchase_lines  INT NOT NULL,
    units_purchased BIGINT NOT NULL,
    spend_inc_tax   NUMERIC(18,2) NOT NULL,
    PRIMARY KEY (calendar_year, month_number, supplier_key)
);

CREATE TABLE mart_purchasing.fact_purchases_monthly_branch_category (
    calendar_year  INT NOT NULL,
    month_number   SMALLINT NOT NULL,
    branch_key     BIGINT NOT NULL REFERENCES dw.dim_branch(branch_key),
    category       VARCHAR(60) NOT NULL,
    purchase_lines INT NOT NULL,
    units_purchased BIGINT NOT NULL,
    spend_inc_tax  NUMERIC(18,2) NOT NULL,
    PRIMARY KEY (calendar_year, month_number, branch_key, category)
);

-- ---- mart_finance --------------------------------------------------------
CREATE TABLE mart_finance.fact_branch_monthly_pnl (
    calendar_year          INT NOT NULL,
    month_number           SMALLINT NOT NULL,
    branch_key             BIGINT NOT NULL REFERENCES dw.dim_branch(branch_key),
    sales_ex_tax           NUMERIC(18,2) NOT NULL,
    sales_inc_tax          NUMERIC(18,2) NOT NULL,
    cogs                   NUMERIC(18,2) NOT NULL,   -- SUM(fact_sales.cost_amount)
    gross_profit           NUMERIC(18,2) NOT NULL,
    gross_margin_pct       NUMERIC(7,2),
    purchases_spend_inc_tax NUMERIC(18,2) NOT NULL,
    month_end_inventory_value NUMERIC(18,2) NOT NULL,
    PRIMARY KEY (calendar_year, month_number, branch_key)
);

-- ---- Mart builder ---------------------------------------------------------
CREATE OR REPLACE PROCEDURE etl.refresh_data_marts()
LANGUAGE plpgsql AS $$
DECLARE v_run BIGINT; v_rows BIGINT := 0;
BEGIN
    v_run := etl.start_run('etl.refresh_data_marts');

    TRUNCATE mart_sales.fact_sales_daily_branch,
             mart_sales.fact_sales_monthly_category,
             mart_inventory.fact_inventory_monthly_branch,
             mart_inventory.fact_inventory_current_branch_category,
             mart_purchasing.fact_purchases_monthly_supplier,
             mart_purchasing.fact_purchases_monthly_branch_category,
             mart_finance.fact_branch_monthly_pnl;

    INSERT INTO mart_sales.fact_sales_daily_branch
    SELECT f.date_key, f.branch_key, COUNT(*), COUNT(DISTINCT f.transaction_id),
           SUM(f.quantity_sold), SUM(f.sales_ex_tax), SUM(f.sales_inc_tax),
           SUM(f.profit_amount), COUNT(*) FILTER (WHERE f.is_return)
    FROM dw.fact_sales f
    GROUP BY 1, 2;

    INSERT INTO mart_sales.fact_sales_monthly_category
    SELECT d.calendar_year, d.month_number, d.month_name, p.category,
           COUNT(*), SUM(f.quantity_sold), SUM(f.sales_inc_tax), SUM(f.profit_amount),
           CASE WHEN SUM(f.sales_ex_tax) <> 0
                THEN SUM(f.profit_amount) / SUM(f.sales_ex_tax) * 100 END
    FROM dw.fact_sales f
    JOIN dw.dim_date d USING (date_key)
    JOIN dw.dim_product p USING (product_key)
    GROUP BY 1, 2, 3, 4;

    INSERT INTO mart_inventory.fact_inventory_monthly_branch
    SELECT d.calendar_year, d.month_number, i.branch_key,
           COUNT(*), SUM(i.quantity_on_hand), SUM(i.inventory_value),
           COUNT(*) FILTER (WHERE i.is_below_reorder),
           COUNT(*) FILTER (WHERE i.quantity_on_hand = 0)
    FROM dw.fact_inventory_snapshot i
    JOIN dw.dim_date d USING (date_key)
    GROUP BY 1, 2, 3;

    INSERT INTO mart_inventory.fact_inventory_current_branch_category
    SELECT branch_key, category, COUNT(*),
           COUNT(*) FILTER (WHERE stock_status <> 'OK'),
           SUM(quantity_on_hand), SUM(inventory_value)
    FROM (SELECT b.branch_key, p.category, i.quantity_on_hand, i.inventory_value,
                 CASE WHEN i.quantity_on_hand = 0 THEN 'Out of stock'
                      WHEN i.is_below_reorder THEN 'Below reorder level' ELSE 'OK' END AS stock_status
          FROM dw.fact_inventory_snapshot i
          JOIN dw.dim_branch b USING (branch_key)
          JOIN dw.dim_product p USING (product_key)
          WHERE i.date_key = (SELECT max(date_key) FROM dw.fact_inventory_snapshot)) cur
    GROUP BY 1, 2;

    INSERT INTO mart_purchasing.fact_purchases_monthly_supplier
    SELECT d.calendar_year, d.month_number, fp.supplier_key,
           COUNT(DISTINCT fp.purchase_order_id), COUNT(*),
           SUM(fp.quantity_purchased), SUM(fp.total_cost_inc_tax)
    FROM dw.fact_purchases fp
    JOIN dw.dim_date d ON d.date_key = fp.receive_date_key
    GROUP BY 1, 2, 3;

    INSERT INTO mart_purchasing.fact_purchases_monthly_branch_category
    SELECT d.calendar_year, d.month_number, fp.branch_key, p.category,
           COUNT(*), SUM(fp.quantity_purchased), SUM(fp.total_cost_inc_tax)
    FROM dw.fact_purchases fp
    JOIN dw.dim_date d ON d.date_key = fp.receive_date_key
    JOIN dw.dim_product p USING (product_key)
    GROUP BY 1, 2, 3, 4;

    INSERT INTO mart_finance.fact_branch_monthly_pnl
    WITH sales AS (
        SELECT d.calendar_year, d.month_number, f.branch_key,
               SUM(f.sales_ex_tax) AS sex, SUM(f.sales_inc_tax) AS sinc,
               SUM(f.cost_amount) AS cogs, SUM(f.profit_amount) AS profit
        FROM dw.fact_sales f JOIN dw.dim_date d USING (date_key)
        GROUP BY 1, 2, 3
    ), purch AS (
        SELECT d.calendar_year, d.month_number, fp.branch_key,
               SUM(fp.total_cost_inc_tax) AS spend
        FROM dw.fact_purchases fp
        JOIN dw.dim_date d ON d.date_key = fp.receive_date_key
        GROUP BY 1, 2, 3
    ), inv AS (
        SELECT d.calendar_year, d.month_number, i.branch_key,
               SUM(i.inventory_value) AS value
        FROM dw.fact_inventory_snapshot i
        JOIN dw.dim_date d USING (date_key)
        GROUP BY 1, 2, 3
    ), months AS (
        SELECT calendar_year, month_number, branch_key FROM sales
        UNION SELECT calendar_year, month_number, branch_key FROM purch
        UNION SELECT calendar_year, month_number, branch_key FROM inv
    )
    SELECT m.calendar_year, m.month_number, m.branch_key,
           COALESCE(s.sex, 0), COALESCE(s.sinc, 0), COALESCE(s.cogs, 0),
           COALESCE(s.profit, 0),
           CASE WHEN COALESCE(s.sex, 0) <> 0
                THEN COALESCE(s.profit, 0) / s.sex * 100 END,
           COALESCE(p.spend, 0), COALESCE(i.value, 0)
    FROM months m
    LEFT JOIN sales s USING (calendar_year, month_number, branch_key)
    LEFT JOIN purch p USING (calendar_year, month_number, branch_key)
    LEFT JOIN inv   i USING (calendar_year, month_number, branch_key);

    SELECT (SELECT count(*) FROM mart_sales.fact_sales_daily_branch)
         + (SELECT count(*) FROM mart_finance.fact_branch_monthly_pnl)
      INTO v_rows;
    PERFORM etl.finish_run(v_run, v_rows, 'SUCCESS', 'All dependent data marts rebuilt from dw facts');
EXCEPTION WHEN OTHERS THEN
    PERFORM etl.finish_run(v_run, NULL, 'FAILED', SQLERRM);
    RAISE;
END $$;

-- Initial mart build
CALL etl.refresh_data_marts();
