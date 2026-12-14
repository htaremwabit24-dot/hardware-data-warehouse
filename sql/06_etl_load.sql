-- =====================================================================
-- 06 ETL: staging -> dw (idempotent, re-runnable)
-- Dimension strategies implemented here:
--   SCD Type 1: branch, supplier, payment, channel, employee (overwrite)
--   SCD Type 2: product price/cost (versioned validity windows)
--   SCD Type 3: customer segment (current + one previous value)
--   Junk:       fact_sales.junk_key -> dw.dim_sales_junk (bands/flags)
--   Degenerate: transaction_id / purchase_order_id stored in facts
--   Role-playing: dim_date used as sale/order/receive/snapshot date
--   Hierarchy:  dim_employee.manager_key (parent-child dimension)
-- All procedures run inside the caller's transaction (serverless-friendly:
-- no CREATE EXTENSION, no pg_cron, no file access).
-- =====================================================================

-- ---- Metadata run-log helpers ----------------------------------------
CREATE OR REPLACE FUNCTION etl.start_run(p_procedure VARCHAR(80))
RETURNS BIGINT LANGUAGE plpgsql AS $$
DECLARE v_run_id BIGINT;
BEGIN
    INSERT INTO meta.etl_run_log (procedure_name, status)
    VALUES (p_procedure, 'RUNNING') RETURNING run_id INTO v_run_id;
    RETURN v_run_id;
END $$;

CREATE OR REPLACE FUNCTION etl.finish_run(p_run_id BIGINT, p_rows BIGINT,
                                          p_status VARCHAR(20), p_message TEXT DEFAULT NULL)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    UPDATE meta.etl_run_log
       SET finished_at = now(), status = p_status,
           rows_affected = p_rows, message = p_message
     WHERE run_id = p_run_id;
END $$;

-- ---- Date dimension ---------------------------------------------------
CREATE OR REPLACE PROCEDURE etl.load_dim_date(p_start DATE, p_end DATE)
LANGUAGE plpgsql AS $$
BEGIN
    WITH dates AS (
        SELECT (g)::date AS d FROM generate_series(p_start, p_end, INTERVAL '1 day') g
    ), enriched AS (
        SELECT
            CAST(to_char(d, 'YYYYMMDD') AS int) AS date_key,
            d AS full_date,
            EXTRACT(day FROM d)::smallint AS day_of_month,
            to_char(d, 'FMDay') AS day_name,
            EXTRACT(isodow FROM d)::smallint AS day_of_week,
            EXTRACT(isodow FROM d) >= 6 AS is_weekend,
            EXTRACT(week FROM d)::smallint AS week_of_year,
            EXTRACT(month FROM d)::smallint AS month_number,
            to_char(d, 'FMMonth') AS month_name,
            ((EXTRACT(month FROM d)::int - 1) / 3 + 1)::smallint AS quarter,
            EXTRACT(year FROM d)::int AS calendar_year,
            CASE WHEN EXTRACT(month FROM d) >= 7 THEN EXTRACT(year FROM d)::int
                 ELSE EXTRACT(year FROM d)::int - 1 END AS fiscal_year,
            ((EXTRACT(month FROM d)::int - 7 + 12) % 12) / 3 + 1 AS fiscal_quarter,
            (d = (date_trunc('month', d) + INTERVAL '1 month' - INTERVAL '1 day')::date) AS is_month_end
        FROM dates
    )
    INSERT INTO dw.dim_date
        (date_key, full_date, day_of_month, day_name, day_of_week, is_weekend,
         week_of_year, month_number, month_name, quarter, calendar_year,
         fiscal_year, fiscal_year_label, fiscal_quarter, is_month_end)
    SELECT date_key, full_date, day_of_month, day_name, day_of_week, is_weekend,
           week_of_year, month_number, month_name, quarter, calendar_year,
           fiscal_year,
           'FY' || fiscal_year::text || '/' || lpad(((fiscal_year + 1) % 100)::text, 2, '0'),
           fiscal_quarter::smallint, is_month_end
    FROM enriched
    ON CONFLICT (date_key) DO NOTHING;
END $$;

-- ---- SCD Type 1 dimensions -------------------------------------------
CREATE OR REPLACE PROCEDURE etl.load_dim_branch()
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO dw.dim_branch
        (branch_id, branch_name, city, region, address, manager_name, phone, email, opening_date, is_active)
    SELECT branch_id, branch_name, city, region, address, manager_name, phone, email, opening_date, is_active
    FROM staging.branch_src
    ON CONFLICT (branch_id) DO UPDATE SET
        branch_name = EXCLUDED.branch_name, city = EXCLUDED.city, region = EXCLUDED.region,
        address = EXCLUDED.address, manager_name = EXCLUDED.manager_name,
        phone = EXCLUDED.phone, email = EXCLUDED.email,
        opening_date = EXCLUDED.opening_date, is_active = EXCLUDED.is_active;
END $$;

CREATE OR REPLACE PROCEDURE etl.load_dim_supplier()
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO dw.dim_supplier
        (supplier_id, supplier_name, contact_person, phone, email, city, country, payment_terms_days, supplier_rating)
    SELECT supplier_id, supplier_name, contact_person, phone, email, city, country, payment_terms_days, supplier_rating
    FROM staging.supplier_src
    ON CONFLICT (supplier_id) DO UPDATE SET
        supplier_name = EXCLUDED.supplier_name, contact_person = EXCLUDED.contact_person,
        phone = EXCLUDED.phone, email = EXCLUDED.email, city = EXCLUDED.city,
        country = EXCLUDED.country, payment_terms_days = EXCLUDED.payment_terms_days,
        supplier_rating = EXCLUDED.supplier_rating;
END $$;

CREATE OR REPLACE PROCEDURE etl.load_dim_payment_method()
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO dw.dim_payment_method (payment_code, payment_name)
    SELECT payment_code, payment_name FROM staging.payment_method_src
    ON CONFLICT (payment_code) DO UPDATE SET payment_name = EXCLUDED.payment_name;
END $$;

CREATE OR REPLACE PROCEDURE etl.load_dim_sales_channel()
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO dw.dim_sales_channel (channel_code, channel_name)
    SELECT channel_code, channel_name FROM staging.sales_channel_src
    ON CONFLICT (channel_code) DO UPDATE SET channel_name = EXCLUDED.channel_name;
END $$;

-- ---- SCD Type 2: product price / cost versions ------------------------
CREATE OR REPLACE PROCEDURE etl.load_dim_product()
LANGUAGE plpgsql AS $$
BEGIN
    -- 1) Load all historical versions from the price-history extract.
    WITH hist AS (
        SELECT h.product_sku, p.product_name, p.brand, p.category, p.subcategory,
               p.unit_of_measure, p.warranty_months, p.is_active,
               h.unit_cost, h.list_price, h.effective_from,
               LEAD(h.effective_from) OVER (PARTITION BY h.product_sku ORDER BY h.effective_from) AS next_from
        FROM staging.product_price_history_src h
        JOIN staging.product_src p ON p.product_sku = h.product_sku
    )
    INSERT INTO dw.dim_product
        (product_sku, product_name, brand, category, subcategory, unit_of_measure,
         current_unit_cost, current_list_price, warranty_months,
         effective_from, effective_to, is_current, is_active)
    SELECT product_sku, product_name, brand, category, subcategory, unit_of_measure,
           unit_cost, list_price, warranty_months,
           effective_from,
           COALESCE(next_from - 1, DATE '9999-12-31'),
           (next_from IS NULL),
           is_active
    FROM hist
    ON CONFLICT (product_sku, effective_from) DO UPDATE SET
        product_name = EXCLUDED.product_name, brand = EXCLUDED.brand,
        category = EXCLUDED.category, subcategory = EXCLUDED.subcategory,
        unit_of_measure = EXCLUDED.unit_of_measure,
        current_unit_cost = EXCLUDED.current_unit_cost,
        current_list_price = EXCLUDED.current_list_price,
        warranty_months = EXCLUDED.warranty_months,
        effective_to = EXCLUDED.effective_to, is_current = EXCLUDED.is_current,
        is_active = EXCLUDED.is_active;

    -- 2) Ongoing sync: if the current catalogue differs from the current
    --    version, expire it (yesterday) and open a new version today.
    UPDATE dw.dim_product d
       SET effective_to = CURRENT_DATE - 1, is_current = FALSE
      FROM staging.product_src s
     WHERE d.product_sku = s.product_sku AND d.is_current
       AND (d.current_list_price <> s.list_price OR d.current_unit_cost <> s.unit_cost
            OR d.product_name <> s.product_name OR d.category <> s.category);

    INSERT INTO dw.dim_product
        (product_sku, product_name, brand, category, subcategory, unit_of_measure,
         current_unit_cost, current_list_price, warranty_months,
         effective_from, effective_to, is_current, is_active)
    SELECT s.product_sku, s.product_name, s.brand, s.category, s.subcategory,
           s.unit_of_measure, s.unit_cost, s.list_price, s.warranty_months,
           CURRENT_DATE, DATE '9999-12-31', TRUE, s.is_active
    FROM staging.product_src s
    WHERE NOT EXISTS (
        SELECT 1 FROM dw.dim_product d
        WHERE d.product_sku = s.product_sku AND d.is_current
          AND d.current_list_price = s.list_price AND d.current_unit_cost = s.unit_cost)
    ON CONFLICT (product_sku, effective_from) DO UPDATE SET
        current_unit_cost = EXCLUDED.current_unit_cost,
        current_list_price = EXCLUDED.current_list_price,
        is_current = TRUE, effective_to = EXCLUDED.effective_to;
END $$;

-- ---- SCD Types 1 + 3: customer (segment keeps one previous value) -----
CREATE OR REPLACE PROCEDURE etl.load_dim_customer()
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO dw.dim_customer
        (customer_id, customer_type, first_name, last_name, full_name,
         phone, email, city, region, loyalty_member, segment, registration_date)
    SELECT customer_id, customer_type, first_name, last_name,
           first_name || ' ' || last_name,
           phone, email, city, region, loyalty_member, segment, registration_date
    FROM staging.customer_src
    ON CONFLICT (customer_id) DO UPDATE SET
        customer_type = EXCLUDED.customer_type,
        first_name = EXCLUDED.first_name, last_name = EXCLUDED.last_name,
        full_name = EXCLUDED.full_name, phone = EXCLUDED.phone, email = EXCLUDED.email,
        city = EXCLUDED.city, region = EXCLUDED.region,
        loyalty_member = EXCLUDED.loyalty_member,
        previous_segment = CASE WHEN dw.dim_customer.segment IS DISTINCT FROM EXCLUDED.segment
                                THEN dw.dim_customer.segment
                                ELSE dw.dim_customer.previous_segment END,
        segment_changed_at = CASE WHEN dw.dim_customer.segment IS DISTINCT FROM EXCLUDED.segment
                                  THEN CURRENT_DATE
                                  ELSE dw.dim_customer.segment_changed_at END,
        segment = EXCLUDED.segment,
        registration_date = EXCLUDED.registration_date;
END $$;

-- ---- Employee dimension + hierarchy -----------------------------------
CREATE OR REPLACE PROCEDURE etl.load_dim_employee()
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO dw.dim_employee
        (employee_id, first_name, last_name, full_name, role, branch_key,
         phone, email, hire_date, is_active)
    SELECT e.employee_id, e.first_name, e.last_name,
           e.first_name || ' ' || e.last_name, e.role,
           COALESCE(b.branch_key, -1), e.phone, e.email, e.hire_date, TRUE
    FROM staging.employee_src e
    LEFT JOIN dw.dim_branch b ON b.branch_id = e.branch_id
    ON CONFLICT (employee_id) DO UPDATE SET
        first_name = EXCLUDED.first_name, last_name = EXCLUDED.last_name,
        full_name = EXCLUDED.full_name, role = EXCLUDED.role,
        branch_key = EXCLUDED.branch_key, phone = EXCLUDED.phone,
        email = EXCLUDED.email, hire_date = EXCLUDED.hire_date;

    -- Parent-child hierarchy: point each employee at their manager's key.
    UPDATE dw.dim_employee emp
       SET manager_key = mgr.employee_key
      FROM staging.employee_src s
      JOIN dw.dim_employee mgr ON mgr.employee_id = s.manager_employee_id
     WHERE emp.employee_id = s.employee_id
       AND s.manager_employee_id IS NOT NULL;
END $$;

-- ---- Fact: sales -------------------------------------------------------
CREATE OR REPLACE PROCEDURE etl.load_fact_sales()
LANGUAGE plpgsql AS $$
DECLARE v_run BIGINT; v_rows BIGINT;
BEGIN
    v_run := etl.start_run('etl.load_fact_sales');
    WITH calc AS (
        SELECT s.*,
               CASE WHEN s.discount_pct = 0 THEN 'No discount'
                    WHEN s.discount_pct <= 10 THEN 'Low 1-10%'
                    WHEN s.discount_pct <= 25 THEN 'Medium 11-25%'
                    ELSE 'High >25%' END AS discount_band,
               CASE WHEN s.quantity = 1 THEN 'Single unit'
                    WHEN s.quantity <= 3 THEN '2-3 units'
                    WHEN s.quantity <= 10 THEN '4-10 units'
                    ELSE 'Bulk >10' END AS quantity_band,
               CASE WHEN s.is_return THEN -s.quantity ELSE s.quantity END AS signed_qty
        FROM staging.sales_line_src s
    ), src AS (
        SELECT c.*,
               CAST(to_char(c.sale_date, 'YYYYMMDD') AS int) AS dkey,
               COALESCE(b.branch_key, -1) AS bkey,
               COALESCE(p.product_key, -1) AS pkey,
               COALESCE(cu.customer_key, -1) AS ckey,
               COALESCE(emp.employee_key, -1) AS ekey,
               COALESCE(pay.payment_key, -1) AS paykey,
               COALESCE(ch.channel_key, -1) AS chkey,
               COALESCE(j.junk_key, -1) AS jkey,
               COALESCE(p.current_unit_cost, 0) AS unit_cost_at_sale_calc
        FROM calc c
        LEFT JOIN dw.dim_branch b ON b.branch_id = c.branch_id
        LEFT JOIN dw.dim_product p ON p.product_sku = c.product_sku
                                  AND c.sale_date BETWEEN p.effective_from AND p.effective_to
        LEFT JOIN dw.dim_customer cu ON cu.customer_id = c.customer_id
        LEFT JOIN dw.dim_employee emp ON emp.employee_id = c.employee_id
        LEFT JOIN dw.dim_payment_method pay ON pay.payment_code = c.payment_code
        LEFT JOIN dw.dim_sales_channel ch ON ch.channel_code = c.channel_code
        LEFT JOIN dw.dim_sales_junk j ON j.is_return = c.is_return
                                     AND j.discount_band = c.discount_band
                                     AND j.payment_code = c.payment_code
                                     AND j.channel_code = c.channel_code
                                     AND j.quantity_band = c.quantity_band
    ), amounts AS (
        SELECT src.*,
               (signed_qty * unit_price) AS gross_calc,
               ((signed_qty * unit_price) * discount_pct / 100.0) AS discount_calc
        FROM src
    )
    INSERT INTO dw.fact_sales
        (transaction_id, line_no, date_key, branch_key, product_key, customer_key,
         employee_key, payment_key, channel_key, junk_key,
         quantity_sold, unit_price, gross_amount, discount_amount,
         sales_ex_tax, tax_amount, sales_inc_tax,
         unit_cost_at_sale, cost_amount, profit_amount, margin_pct,
         is_return, return_reason)
    SELECT transaction_id, line_no, dkey, bkey, pkey, ckey, ekey, paykey, chkey, jkey,
           signed_qty, unit_price, gross_calc, discount_calc,
           (gross_calc - discount_calc),
           ((gross_calc - discount_calc) * tax_rate / 100.0),
           ((gross_calc - discount_calc) * (1 + tax_rate / 100.0)),
           unit_cost_at_sale_calc,
           (signed_qty * unit_cost_at_sale_calc),
           ((gross_calc - discount_calc) - (signed_qty * unit_cost_at_sale_calc)),
           CASE WHEN (gross_calc - discount_calc) <> 0
                THEN (((gross_calc - discount_calc) - (signed_qty * unit_cost_at_sale_calc))
                      / (gross_calc - discount_calc) * 100.0) END,
           is_return, return_reason
    FROM amounts
    ON CONFLICT (transaction_id, line_no) DO UPDATE SET
        date_key = EXCLUDED.date_key, branch_key = EXCLUDED.branch_key,
        product_key = EXCLUDED.product_key, customer_key = EXCLUDED.customer_key,
        employee_key = EXCLUDED.employee_key, payment_key = EXCLUDED.payment_key,
        channel_key = EXCLUDED.channel_key, junk_key = EXCLUDED.junk_key,
        quantity_sold = EXCLUDED.quantity_sold, unit_price = EXCLUDED.unit_price,
        gross_amount = EXCLUDED.gross_amount, discount_amount = EXCLUDED.discount_amount,
        sales_ex_tax = EXCLUDED.sales_ex_tax, tax_amount = EXCLUDED.tax_amount,
        sales_inc_tax = EXCLUDED.sales_inc_tax,
        unit_cost_at_sale = EXCLUDED.unit_cost_at_sale, cost_amount = EXCLUDED.cost_amount,
        profit_amount = EXCLUDED.profit_amount, margin_pct = EXCLUDED.margin_pct,
        is_return = EXCLUDED.is_return, return_reason = EXCLUDED.return_reason;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    PERFORM etl.finish_run(v_run, v_rows, 'SUCCESS', 'fact_sales loaded from staging.sales_line_src');
EXCEPTION WHEN OTHERS THEN
    PERFORM etl.finish_run(v_run, NULL, 'FAILED', SQLERRM);
    RAISE;
END $$;

-- ---- Fact: purchases ---------------------------------------------------
CREATE OR REPLACE PROCEDURE etl.load_fact_purchases()
LANGUAGE plpgsql AS $$
DECLARE v_run BIGINT; v_rows BIGINT;
BEGIN
    v_run := etl.start_run('etl.load_fact_purchases');
    INSERT INTO dw.fact_purchases
        (purchase_order_id, line_no, order_date_key, receive_date_key,
         branch_key, product_key, supplier_key, employee_key,
         quantity_purchased, unit_cost, gross_cost, tax_amount, total_cost_inc_tax)
    SELECT s.purchase_order_id, s.line_no,
           CAST(to_char(s.order_date, 'YYYYMMDD') AS int),
           CAST(to_char(s.receive_date, 'YYYYMMDD') AS int),
           COALESCE(b.branch_key, -1), COALESCE(p.product_key, -1),
           COALESCE(sup.supplier_key, -1), COALESCE(emp.employee_key, -1),
           s.quantity, s.unit_cost,
           (s.quantity * s.unit_cost),
           ((s.quantity * s.unit_cost) * s.tax_rate / 100.0),
           ((s.quantity * s.unit_cost) * (1 + s.tax_rate / 100.0))
    FROM staging.purchase_line_src s
    LEFT JOIN dw.dim_branch b ON b.branch_id = s.branch_id
    LEFT JOIN dw.dim_product p ON p.product_sku = s.product_sku
                              AND s.receive_date BETWEEN p.effective_from AND p.effective_to
    LEFT JOIN dw.dim_supplier sup ON sup.supplier_id = s.supplier_id
    LEFT JOIN dw.dim_employee emp ON emp.employee_id = s.employee_id
    ON CONFLICT (purchase_order_id, line_no) DO UPDATE SET
        order_date_key = EXCLUDED.order_date_key, receive_date_key = EXCLUDED.receive_date_key,
        branch_key = EXCLUDED.branch_key, product_key = EXCLUDED.product_key,
        supplier_key = EXCLUDED.supplier_key, employee_key = EXCLUDED.employee_key,
        quantity_purchased = EXCLUDED.quantity_purchased, unit_cost = EXCLUDED.unit_cost,
        gross_cost = EXCLUDED.gross_cost, tax_amount = EXCLUDED.tax_amount,
        total_cost_inc_tax = EXCLUDED.total_cost_inc_tax;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    PERFORM etl.finish_run(v_run, v_rows, 'SUCCESS', 'fact_purchases loaded from staging.purchase_line_src');
EXCEPTION WHEN OTHERS THEN
    PERFORM etl.finish_run(v_run, NULL, 'FAILED', SQLERRM);
    RAISE;
END $$;

-- ---- Fact: inventory snapshot ------------------------------------------
CREATE OR REPLACE PROCEDURE etl.load_fact_inventory_snapshot()
LANGUAGE plpgsql AS $$
DECLARE v_run BIGINT; v_rows BIGINT;
BEGIN
    v_run := etl.start_run('etl.load_fact_inventory_snapshot');
    INSERT INTO dw.fact_inventory_snapshot
        (date_key, branch_key, product_key, quantity_on_hand, quantity_reserved,
         quantity_available, quantity_on_order, unit_cost, inventory_value,
         reorder_level, is_below_reorder)
    SELECT CAST(to_char(s.snapshot_date, 'YYYYMMDD') AS int),
           COALESCE(b.branch_key, -1), COALESCE(p.product_key, -1),
           s.quantity_on_hand, s.quantity_reserved,
           (s.quantity_on_hand - s.quantity_reserved),
           s.quantity_on_order, s.unit_cost,
           (s.quantity_on_hand * s.unit_cost),
           s.reorder_level,
           (s.quantity_on_hand <= s.reorder_level)
    FROM staging.inventory_snapshot_src s
    LEFT JOIN dw.dim_branch b ON b.branch_id = s.branch_id
    LEFT JOIN dw.dim_product p ON p.product_sku = s.product_sku
                              AND s.snapshot_date BETWEEN p.effective_from AND p.effective_to
    ON CONFLICT (date_key, branch_key, product_key) DO UPDATE SET
        quantity_on_hand = EXCLUDED.quantity_on_hand,
        quantity_reserved = EXCLUDED.quantity_reserved,
        quantity_available = EXCLUDED.quantity_available,
        quantity_on_order = EXCLUDED.quantity_on_order,
        unit_cost = EXCLUDED.unit_cost, inventory_value = EXCLUDED.inventory_value,
        reorder_level = EXCLUDED.reorder_level, is_below_reorder = EXCLUDED.is_below_reorder;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    PERFORM etl.finish_run(v_run, v_rows, 'SUCCESS', 'fact_inventory_snapshot loaded from staging.inventory_snapshot_src');
EXCEPTION WHEN OTHERS THEN
    PERFORM etl.finish_run(v_run, NULL, 'FAILED', SQLERRM);
    RAISE;
END $$;

-- ---- Master load ---------------------------------------------------------
CREATE OR REPLACE PROCEDURE etl.run_full_load(
    p_start DATE DEFAULT DATE '2016-01-01',
    p_end   DATE DEFAULT DATE '2025-12-31')
LANGUAGE plpgsql AS $$
DECLARE v_run BIGINT;
BEGIN
    v_run := etl.start_run('etl.run_full_load');
    CALL etl.load_dim_date(p_start, p_end);
    CALL etl.load_dim_branch();
    CALL etl.load_dim_supplier();
    CALL etl.load_dim_payment_method();
    CALL etl.load_dim_sales_channel();
    CALL etl.load_dim_product();       -- SCD2 (history + current sync)
    CALL etl.load_dim_customer();      -- SCD1 + Type-3 segment
    CALL etl.load_dim_employee();      -- SCD1 + hierarchy
    CALL etl.load_fact_sales();
    CALL etl.load_fact_purchases();
    CALL etl.load_fact_inventory_snapshot();
    -- Data marts are built by 10_data_marts.sql; refresh if present.
    IF EXISTS (SELECT 1 FROM pg_proc pr
               JOIN pg_namespace n ON n.oid = pr.pronamespace
              WHERE n.nspname = 'etl' AND pr.proname = 'refresh_data_marts') THEN
        CALL etl.refresh_data_marts();
    END IF;
    PERFORM etl.finish_run(v_run, NULL, 'SUCCESS',
                           'Full load ' || p_start || ' .. ' || p_end || ' complete');
EXCEPTION WHEN OTHERS THEN
    PERFORM etl.finish_run(v_run, NULL, 'FAILED', SQLERRM);
    RAISE;
END $$;

-- Initial 10-year load (2016-2025)
CALL etl.run_full_load();
