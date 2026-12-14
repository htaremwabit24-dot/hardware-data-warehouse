-- =====================================================================
-- 03 Seed staging transactions (simulated POS / ERP extracts) -- 10 YEARS
-- Horizon: 2016-01-01 .. 2025-12-31 (last 10 complete years).
-- Volumes grow year on year (young business in 2016, mature by 2025):
--   * 45,000 sales transactions, 1-4 lines each, ~3% returns
--   * 6,000 purchase-order lines from 10 suppliers
--   * Month-end inventory snapshots: 120 months x 6 branches x 48 products
-- setseed(0.42) makes the sample reproducible on any PostgreSQL install.
-- No BEGIN/COMMIT: migrate.mjs / consoles run the file atomically.
-- =====================================================================
SELECT setseed(0.42);

-- ---------------------------------------------------------------------
-- Sales: year-weighted transaction headers, then 1-4 lines each.
-- Branch weights: Mbarara 28%, Ntungamo 20%, Sheema 16%, Kabale 14%, Ibanda 12%, Isingiro 10%
-- Year weights:   2016:4% 2017:6% 2018:7% 2019:8% 2020:9% 2021:10%
--                 2022:11% 2023:12% 2024:14% 2025:19%   (cumulative below)
-- ---------------------------------------------------------------------
INSERT INTO staging.sales_line_src
    (transaction_id, line_no, sale_date, branch_id, product_sku, customer_id,
     employee_id, payment_code, channel_code, quantity, unit_price,
     discount_pct, tax_rate, is_return, return_reason)
WITH txn AS MATERIALIZED (
    SELECT
        seq,
        sale_date,
        branch_idx,
        'BR' || lpad(branch_idx::text, 3, '0') AS branch_id,
        'TXN' || to_char(sale_date, 'YYYYMMDD') || '-' || lpad(seq::text, 7, '0') AS transaction_id,
        CASE WHEN random() < 0.20 THEN NULL
             ELSE 'CUST' || lpad((1 + floor(random() * 120))::int::text, 4, '0') END AS customer_id,
        -- employees are stored 4-per-branch; a sale is made by Manager/Cashier/Sales Rep
        'EMP' || lpad(((branch_idx - 1) * 4 + 1 + floor(random() * 3))::int::text, 3, '0') AS employee_id,
        CASE WHEN r < 0.35 THEN 'CASH'
             WHEN r < 0.70 THEN 'MOBILE_MONEY'
             WHEN r < 0.85 THEN 'CARD'
             WHEN r < 0.95 THEN 'BANK_TRANSFER'
             ELSE 'CREDIT' END AS payment_code,
        CASE WHEN r2 < 0.75 THEN 'STORE'
             WHEN r2 < 0.85 THEN 'PHONE'
             WHEN r2 < 0.95 THEN 'ONLINE'
             ELSE 'WHOLESALE' END AS channel_code,
        (1 + floor(random() * 3))::int AS dummy_lines
    FROM (
        SELECT g AS seq,
               make_date(yr, 1, 1) + floor(random() * days_in_year)::int AS sale_date,
               random() AS r, random() AS r2,
               CASE WHEN rb < 0.28 THEN 1 WHEN rb < 0.48 THEN 2 WHEN rb < 0.64 THEN 3
                    WHEN rb < 0.78 THEN 4 WHEN rb < 0.90 THEN 5 ELSE 6 END AS branch_idx
        FROM (
            SELECT generate_series(1, 45000) AS g, random() AS rb, random() AS ry
        ) s
        CROSS JOIN LATERAL (
            SELECT CASE WHEN ry < 0.04 THEN 2016 WHEN ry < 0.10 THEN 2017
                        WHEN ry < 0.17 THEN 2018 WHEN ry < 0.25 THEN 2019
                        WHEN ry < 0.34 THEN 2020 WHEN ry < 0.44 THEN 2021
                        WHEN ry < 0.55 THEN 2022 WHEN ry < 0.67 THEN 2023
                        WHEN ry < 0.81 THEN 2024 ELSE 2025 END AS yr
        ) y0
        CROSS JOIN LATERAL (
            SELECT CASE WHEN y0.yr % 4 = 0 AND (y0.yr % 100 <> 0 OR y0.yr % 400 = 0)
                        THEN 366 ELSE 365 END AS days_in_year
        ) y1
    ) t
), prods AS (
    SELECT product_sku, list_price,
           ROW_NUMBER() OVER (ORDER BY product_sku) AS rn
    FROM staging.product_src
), hist AS (
    -- price valid for the sale year (SCD2 source also used by ETL staging checks)
    SELECT product_sku, extract(year FROM effective_from)::int AS yr, list_price AS hist_list_price
    FROM staging.product_price_history_src
), lines AS MATERIALIZED (
    -- One row per sale line. product_rn is drawn HERE, in the target list
    -- (evaluated per row). Drawing it in a JOIN .. ON or in a lateral
    -- OFFSET/LIMIT subquery is evaluated ONCE per query by the planner
    -- and silently assigns every line the same product - do not move it.
    SELECT t.transaction_id, t.sale_date, t.branch_id, t.customer_id,
           t.employee_id, t.payment_code, t.channel_code,
           ln.line_no,
           (random() < 0.03) AS is_return,
           (1 + floor(random() * 48))::int AS product_rn
    FROM txn t
    CROSS JOIN LATERAL generate_series(1, t.dummy_lines) AS ln(line_no)
)
SELECT
    t.transaction_id,
    t.line_no,
    t.sale_date,
    t.branch_id,
    p.product_sku,
    t.customer_id,
    t.employee_id,
    t.payment_code,
    t.channel_code,
    CASE WHEN random() < 0.10 THEN 5 + floor(random() * 20)::int
         ELSE 1 + floor(random() * 3)::int END AS quantity,
    -- sale price anchored on that year's historical list price (not 2025 price)
    round((h.hist_list_price * (0.92 + random() * 0.16))::numeric, 2) AS unit_price,
    CASE WHEN random() < 0.25 THEN round((random() * 15)::numeric, 2) ELSE 0 END AS discount_pct,
    18 AS tax_rate,
    t.is_return,
    CASE WHEN t.is_return
         THEN (ARRAY['Damaged item','Wrong item purchased','Faulty on arrival','Customer changed order'])[1 + floor(random() * 4)::int]
         ELSE NULL END AS return_reason
FROM lines t
JOIN prods p ON p.rn = t.product_rn
JOIN hist  h ON h.product_sku = p.product_sku
            AND h.yr = extract(year FROM t.sale_date)::int;

-- ---------------------------------------------------------------------
-- Purchases: 6,000 lines (year-weighted like sales, receipt in same year).
-- Receiving employee = branch storekeeper (4th employee of that branch).
-- Unit cost anchored on that year's historical cost.
-- ---------------------------------------------------------------------
INSERT INTO staging.purchase_line_src
    (purchase_order_id, line_no, order_date, receive_date, branch_id,
     product_sku, supplier_id, employee_id, quantity, unit_cost, tax_rate)
WITH prods AS (
    SELECT product_sku,
           ROW_NUMBER() OVER (ORDER BY product_sku) AS rn
    FROM staging.product_src
), hist AS (
    SELECT product_sku, extract(year FROM effective_from)::int AS yr, unit_cost AS hist_unit_cost
    FROM staging.product_price_history_src
), orders AS (
    SELECT g AS seq,
           order_date,
           branch_idx,
           (1 + floor(random() * 48))::int AS product_rn,  -- per-row draw in target list (see sales NOTE)
           EXTRACT(year FROM order_date)::int AS yr
    FROM (
        SELECT make_date(yr, 1, 1) + floor(random() * GREATEST(days_in_year - 21, 1))::int AS order_date,
               CASE WHEN rb < 0.28 THEN 1 WHEN rb < 0.48 THEN 2 WHEN rb < 0.64 THEN 3
                    WHEN rb < 0.78 THEN 4 WHEN rb < 0.90 THEN 5 ELSE 6 END AS branch_idx,
               g
        FROM (
            SELECT generate_series(1, 6000) AS g, random() AS rb, random() AS ry
        ) s
        CROSS JOIN LATERAL (
            SELECT CASE WHEN ry < 0.04 THEN 2016 WHEN ry < 0.10 THEN 2017
                        WHEN ry < 0.17 THEN 2018 WHEN ry < 0.25 THEN 2019
                        WHEN ry < 0.34 THEN 2020 WHEN ry < 0.44 THEN 2021
                        WHEN ry < 0.55 THEN 2022 WHEN ry < 0.67 THEN 2023
                        WHEN ry < 0.81 THEN 2024 ELSE 2025 END AS yr
        ) y0
        CROSS JOIN LATERAL (
            SELECT CASE WHEN y0.yr % 4 = 0 AND (y0.yr % 100 <> 0 OR y0.yr % 400 = 0)
                        THEN 366 ELSE 365 END AS days_in_year
        ) y1
    ) t
)
SELECT
    'PO' || to_char(o.order_date, 'YYYYMM') || '-' || lpad(o.seq::text, 6, '0'),
    1,
    o.order_date,
    o.order_date + (3 + floor(random() * 18))::int,
    'BR' || lpad(o.branch_idx::text, 3, '0'),
    p.product_sku,
    'SUP' || lpad((1 + floor(random() * 10))::int::text, 3, '0'),
    'EMP' || lpad(((o.branch_idx - 1) * 4 + 4)::text, 3, '0'),
    CASE WHEN h.hist_unit_cost > 100000 THEN 2 + floor(random() * 8)::int
         WHEN h.hist_unit_cost > 30000  THEN 10 + floor(random() * 50)::int
         ELSE 25 + floor(random() * 150)::int END,
    round((h.hist_unit_cost * (0.95 + random() * 0.10))::numeric, 2),
    18
FROM orders o
JOIN prods p ON p.rn = o.product_rn
JOIN hist  h ON h.product_sku = p.product_sku AND h.yr = o.yr;

-- ---------------------------------------------------------------------
-- Inventory snapshots: last day of every month 2016-2025 (120 months),
-- every branch/product: 120 x 6 x 48 = 34,560 rows. Unit cost = that
-- year's historical cost.
-- ---------------------------------------------------------------------
INSERT INTO staging.inventory_snapshot_src
    (snapshot_date, branch_id, product_sku, quantity_on_hand,
     quantity_reserved, quantity_on_order, unit_cost, reorder_level)
WITH snaps AS (
    SELECT (DATE '2016-01-31' + (g || ' months')::interval)::date AS snapshot_date
    FROM generate_series(0, 119) AS g
), branches AS (
    SELECT branch_id FROM staging.branch_src
), base AS (
    SELECT s.snapshot_date, b.branch_id, p.product_sku, p.list_price, h.hist_unit_cost,
           CASE WHEN p.list_price > 100000 THEN floor(random() * 25)::int
                WHEN p.list_price > 30000  THEN floor(random() * 120)::int
                ELSE floor(random() * 300)::int END AS on_hand,
           CASE WHEN p.list_price > 100000 THEN 5
                WHEN p.list_price > 30000  THEN 25
                ELSE 50 END AS reorder_level
    FROM snaps s
    CROSS JOIN branches b
    CROSS JOIN staging.product_src p
    JOIN (
        SELECT product_sku, extract(year FROM effective_from)::int AS yr, unit_cost AS hist_unit_cost
        FROM staging.product_price_history_src
    ) h ON h.product_sku = p.product_sku
       AND h.yr = extract(year FROM s.snapshot_date)::int
), based AS (
    -- Apply the ~5% out-of-stock zeroing FIRST, so reserved/on-order below
    -- are derived from the final on-hand figure (reserved can then never
    -- exceed on-hand, which the DQ checks in 09 verify).
    SELECT *, CASE WHEN random() < 0.05 THEN 0 ELSE on_hand END AS on_hand_final
    FROM base
)
SELECT
    snapshot_date, branch_id, product_sku,
    on_hand_final,
    floor(on_hand_final * random() * 0.2)::int,
    CASE WHEN on_hand_final < reorder_level THEN 50 + floor(random() * 100)::int ELSE 0 END,
    hist_unit_cost,
    reorder_level
FROM based;
