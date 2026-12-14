-- =====================================================================
-- Hardware Business Data Warehouse - 01 Schemas and Staging
-- Target: PostgreSQL 14+
-- WARNING: drops dw / staging / etl schemas (with data) so the whole
-- build is re-runnable from scratch. Do not run against production.
-- =====================================================================
DROP SCHEMA IF EXISTS dw CASCADE;
DROP SCHEMA IF EXISTS staging CASCADE;
DROP SCHEMA IF EXISTS etl CASCADE;
DROP SCHEMA IF EXISTS meta CASCADE;
DROP SCHEMA IF EXISTS mart_sales CASCADE;
DROP SCHEMA IF EXISTS mart_inventory CASCADE;
DROP SCHEMA IF EXISTS mart_purchasing CASCADE;
DROP SCHEMA IF EXISTS mart_finance CASCADE;

CREATE SCHEMA staging;
CREATE SCHEMA dw;
CREATE SCHEMA etl;
CREATE SCHEMA meta;

COMMENT ON SCHEMA staging IS 'Raw source-system (OLTP/POS) extracts, loaded as-is before ETL';
COMMENT ON SCHEMA dw IS 'Data warehouse star schema: dimensions, facts, views';
COMMENT ON SCHEMA etl IS 'ETL procedures that load staging -> dw';
COMMENT ON SCHEMA meta IS 'Warehouse metadata: run logs, lineage, data dictionary, DQ results (see 11_metadata.sql)';
-- Data-mart schemas (mart_sales, mart_inventory, mart_purchasing, mart_finance)
-- are created by 10_data_marts.sql and dropped/recreated above on a full rebuild.

-- ---------------------------------------------------------------------
-- Staging: reference / master data from source systems
-- ---------------------------------------------------------------------
CREATE TABLE staging.branch_src (
    branch_id    VARCHAR(10) PRIMARY KEY,          -- BR001 .. BR006
    branch_name  VARCHAR(100) NOT NULL,
    city         VARCHAR(50)  NOT NULL,
    region       VARCHAR(50)  NOT NULL,
    address      TEXT,
    manager_name VARCHAR(100),
    phone        VARCHAR(20),
    email        VARCHAR(120),
    opening_date DATE,
    is_active    BOOLEAN NOT NULL DEFAULT TRUE,
    loaded_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE staging.product_src (
    product_sku     VARCHAR(20) PRIMARY KEY,       -- e.g. HW-T002
    product_name    VARCHAR(120) NOT NULL,
    brand           VARCHAR(50),
    category        VARCHAR(60) NOT NULL,
    subcategory     VARCHAR(60),
    unit_of_measure VARCHAR(20) NOT NULL DEFAULT 'Each',
    unit_cost       NUMERIC(12,2) NOT NULL CHECK (unit_cost >= 0),
    list_price      NUMERIC(12,2) NOT NULL CHECK (list_price >= 0),
    warranty_months INT NOT NULL DEFAULT 0,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    loaded_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE staging.customer_src (
    customer_id       VARCHAR(12) PRIMARY KEY,     -- CUST0001 ..
    customer_type     VARCHAR(20) NOT NULL         -- Retail / Contractor / Corporate / Institutional
                      CHECK (customer_type IN ('Retail','Contractor','Corporate','Institutional')),
    first_name        VARCHAR(60) NOT NULL,
    last_name         VARCHAR(60) NOT NULL,
    phone             VARCHAR(20),
    email             VARCHAR(120),
    city              VARCHAR(50),
    region            VARCHAR(50),
    loyalty_member    BOOLEAN NOT NULL DEFAULT FALSE,
    segment           VARCHAR(30),                 -- Regular / Trade / Key Account / ...
    registration_date DATE,
    loaded_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE staging.supplier_src (
    supplier_id        VARCHAR(10) PRIMARY KEY,    -- SUP001 ..
    supplier_name      VARCHAR(120) NOT NULL,
    contact_person     VARCHAR(100),
    phone              VARCHAR(20),
    email              VARCHAR(120),
    city               VARCHAR(50),
    country            VARCHAR(50) NOT NULL DEFAULT 'Uganda',
    payment_terms_days INT NOT NULL DEFAULT 30,
    supplier_rating    NUMERIC(3,1) CHECK (supplier_rating BETWEEN 0 AND 5),
    loaded_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE staging.employee_src (
    employee_id VARCHAR(10) PRIMARY KEY,           -- EMP001 ..
    first_name  VARCHAR(60) NOT NULL,
    last_name   VARCHAR(60) NOT NULL,
    role        VARCHAR(40) NOT NULL,              -- Manager / Cashier / Sales Representative / Storekeeper
    manager_employee_id VARCHAR(10) REFERENCES staging.employee_src(employee_id),  -- hierarchy (NULL for branch managers)
    branch_id   VARCHAR(10) NOT NULL REFERENCES staging.branch_src(branch_id),
    phone       VARCHAR(20),
    email       VARCHAR(120),
    hire_date   DATE,
    loaded_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE staging.payment_method_src (
    payment_code VARCHAR(20) PRIMARY KEY,          -- CASH / MOBILE_MONEY / CARD / BANK_TRANSFER / CREDIT
    payment_name VARCHAR(50) NOT NULL,
    loaded_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE staging.sales_channel_src (
    channel_code VARCHAR(20) PRIMARY KEY,          -- STORE / PHONE / ONLINE / WHOLESALE
    channel_name VARCHAR(50) NOT NULL,
    loaded_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------
-- Staging: transactional data
-- ---------------------------------------------------------------------
CREATE TABLE staging.sales_line_src (
    sale_line_id   BIGSERIAL PRIMARY KEY,
    transaction_id VARCHAR(30) NOT NULL,           -- one POS transaction, many lines
    line_no        INT NOT NULL,
    sale_date      DATE NOT NULL,
    branch_id      VARCHAR(10) NOT NULL,
    product_sku    VARCHAR(20) NOT NULL,
    customer_id    VARCHAR(12),                    -- NULL = walk-in (no loyalty account)
    employee_id    VARCHAR(10) NOT NULL,
    payment_code   VARCHAR(20) NOT NULL,
    channel_code   VARCHAR(20) NOT NULL,
    quantity       INT NOT NULL CHECK (quantity > 0),
    unit_price     NUMERIC(12,2) NOT NULL CHECK (unit_price >= 0),
    discount_pct   NUMERIC(5,2) NOT NULL DEFAULT 0 CHECK (discount_pct BETWEEN 0 AND 100),
    tax_rate       NUMERIC(5,2) NOT NULL DEFAULT 18 CHECK (tax_rate >= 0),  -- VAT %
    is_return      BOOLEAN NOT NULL DEFAULT FALSE,
    return_reason  VARCHAR(120),
    source_system  VARCHAR(30) NOT NULL DEFAULT 'POS',
    loaded_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (transaction_id, line_no)
);

CREATE TABLE staging.purchase_line_src (
    purchase_line_id BIGSERIAL PRIMARY KEY,
    purchase_order_id VARCHAR(20) NOT NULL,
    line_no           INT NOT NULL,
    order_date        DATE NOT NULL,
    receive_date      DATE NOT NULL,
    branch_id         VARCHAR(10) NOT NULL,
    product_sku       VARCHAR(20) NOT NULL,
    supplier_id       VARCHAR(10) NOT NULL,
    employee_id       VARCHAR(10) NOT NULL,        -- receiving storekeeper
    quantity          INT NOT NULL CHECK (quantity > 0),
    unit_cost         NUMERIC(12,2) NOT NULL CHECK (unit_cost >= 0),
    tax_rate          NUMERIC(5,2) NOT NULL DEFAULT 18 CHECK (tax_rate >= 0),
    source_system     VARCHAR(30) NOT NULL DEFAULT 'ERP',
    loaded_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (purchase_order_id, line_no),
    CHECK (receive_date >= order_date)
);

CREATE TABLE staging.inventory_snapshot_src (
    snapshot_date     DATE NOT NULL,
    branch_id         VARCHAR(10) NOT NULL,
    product_sku       VARCHAR(20) NOT NULL,
    quantity_on_hand  INT NOT NULL CHECK (quantity_on_hand >= 0),
    quantity_reserved INT NOT NULL DEFAULT 0 CHECK (quantity_reserved >= 0),
    quantity_on_order INT NOT NULL DEFAULT 0 CHECK (quantity_on_order >= 0),
    unit_cost         NUMERIC(12,2) NOT NULL CHECK (unit_cost >= 0),
    reorder_level     INT NOT NULL DEFAULT 0 CHECK (reorder_level >= 0),
    loaded_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (snapshot_date, branch_id, product_sku)
);

COMMENT ON TABLE staging.sales_line_src IS 'POS sales lines as extracted; returns flagged with is_return (quantity always positive here, signed in the fact)';

-- Historical catalogue prices: one row per product per price-change date.
-- Feeds the SCD Type 2 dim_product (price/cost history over 10 years).
CREATE TABLE staging.product_price_history_src (
    product_sku    VARCHAR(20) NOT NULL REFERENCES staging.product_src(product_sku),
    effective_from DATE NOT NULL,
    unit_cost      NUMERIC(12,2) NOT NULL CHECK (unit_cost >= 0),
    list_price     NUMERIC(12,2) NOT NULL CHECK (list_price >= 0),
    loaded_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (product_sku, effective_from)
);

-- ---------------------------------------------------------------------
-- Metadata (dw governance) - populated by ETL + 11_metadata.sql
-- ---------------------------------------------------------------------
CREATE TABLE meta.source_system_registry (
    source_system_id   SMALLSERIAL PRIMARY KEY,
    system_code        VARCHAR(30) NOT NULL UNIQUE,   -- POS / ERP / HR / CRM
    system_name        VARCHAR(100) NOT NULL,
    owner_department   VARCHAR(100),
    refresh_frequency  VARCHAR(30) NOT NULL DEFAULT 'Daily',
    contact_email      VARCHAR(120),
    notes              TEXT
);

CREATE TABLE meta.etl_run_log (
    run_id         BIGSERIAL PRIMARY KEY,
    procedure_name VARCHAR(80) NOT NULL,
    started_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    finished_at    TIMESTAMPTZ,
    status         VARCHAR(20) NOT NULL DEFAULT 'RUNNING',  -- RUNNING / SUCCESS / FAILED
    rows_affected  BIGINT,
    message        TEXT
);

CREATE TABLE meta.data_lineage (
    lineage_id     SMALLSERIAL PRIMARY KEY,
    source_schema  VARCHAR(60) NOT NULL,
    source_table   VARCHAR(120) NOT NULL,
    target_schema  VARCHAR(60) NOT NULL,
    target_table   VARCHAR(120) NOT NULL,
    transformation TEXT,
    grain          TEXT,
    refresh_type   VARCHAR(30) NOT NULL DEFAULT 'Full/Incremental',  -- Full / Incremental / Full+Incremental
    owner          VARCHAR(100)
);
CREATE UNIQUE INDEX uq_meta_lineage ON meta.data_lineage (source_schema, source_table, target_schema, target_table);

CREATE TABLE meta.data_dictionary (
    dictionary_id  BIGSERIAL PRIMARY KEY,
    schema_name    VARCHAR(60) NOT NULL,
    table_name     VARCHAR(120) NOT NULL,
    column_name    VARCHAR(120) NOT NULL,
    data_type      VARCHAR(60),
    description    TEXT,
    is_key         BOOLEAN NOT NULL DEFAULT FALSE,
    is_pii         BOOLEAN NOT NULL DEFAULT FALSE,
    UNIQUE (schema_name, table_name, column_name)
);

CREATE TABLE meta.data_quality_result (
    dq_result_id   BIGSERIAL PRIMARY KEY,
    check_name     VARCHAR(120) NOT NULL,
    schema_name    VARCHAR(60),
    table_name     VARCHAR(120),
    status         VARCHAR(20) NOT NULL,           -- PASS / WARN / FAIL
    measured_value TEXT,
    details        TEXT,
    run_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE meta.dw_release (
    release_id     SMALLSERIAL PRIMARY KEY,
    version        VARCHAR(20) NOT NULL UNIQUE,
    released_at    DATE NOT NULL DEFAULT CURRENT_DATE,
    description    TEXT
);
INSERT INTO meta.dw_release (version, description) VALUES
 ('1.0.0', 'Initial 10-year star-schema warehouse: 6 branches, sales/purchases/inventory facts,'),
 ('1.1.0', 'Added metadata, data marts, junk + role-playing + SCD dimensions, OLAP aggregate marts.'),
 ('1.2.0', 'Vercel-hostable serverless deployment (Neon PostgreSQL + zero-build web app).');
