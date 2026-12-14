-- =====================================================================
-- 11 Metadata: source registry, lineage, data dictionary, catalog views
-- =====================================================================

INSERT INTO meta.source_system_registry
    (system_code, system_name, owner_department, refresh_frequency, contact_email, notes) VALUES
 ('POS',  'Point of Sale (branch tills)',        'Retail Operations', 'Daily (nightly extract)', 'pos-support@hardwareshop.example',  'sales_line_src comes from POS transaction lines'),
 ('ERP',  'ERP / Stock system',                  'Supply Chain',      'Daily (nightly extract)', 'erp-support@hardwareshop.example',  'purchase_line_src and inventory_snapshot_src'),
 ('CRM',  'Customer Relationship Management',    'Marketing',         'Daily (nightly extract)', 'crm-support@hardwareshop.example',  'customer_src master data'),
 ('HR',   'Human Resources / Payroll',           'Human Resources',   'Daily (nightly extract)', 'hr-support@hardwareshop.example',   'employee_src master data'),
 ('CAT',  'Product Catalogue (maintained in ERP)','Merchandising',    'On change',               'catalogue@hardwareshop.example',    'product_src + product_price_history_src (SCD2 prices)')
ON CONFLICT (system_code) DO NOTHING;

INSERT INTO meta.data_lineage
    (source_schema, source_table, target_schema, target_table, transformation, grain, refresh_type, owner) VALUES
 ('staging','branch_src','dw','dim_branch','SCD1 upsert on branch_id','1 row per branch','Full+Incremental','Warehouse Team'),
 ('staging','product_price_history_src + product_src','dw','dim_product','SCD2: effective_from/to versions from price history; current sync expires+inserts','1 row per product version','Full+Incremental','Warehouse Team'),
 ('staging','customer_src','dw','dim_customer','SCD1 upsert; segment change keeps previous_segment (SCD3)','1 row per customer','Full+Incremental','Warehouse Team'),
 ('staging','supplier_src','dw','dim_supplier','SCD1 upsert on supplier_id','1 row per supplier','Full+Incremental','Warehouse Team'),
 ('staging','employee_src','dw','dim_employee','SCD1 upsert; manager_key resolved after insert (hierarchy)','1 row per employee','Full+Incremental','Warehouse Team'),
 ('staging','payment_method_src','dw','dim_payment_method','SCD1 upsert on payment_code','1 row per payment method','Full+Incremental','Warehouse Team'),
 ('staging','sales_channel_src','dw','dim_sales_channel','SCD1 upsert on channel_code','1 row per channel','Full+Incremental','Warehouse Team'),
 ('staging','sales_line_src','dw','fact_sales','Natural keys -> surrogate keys (product version by sale date); signed qty for returns; junk_key band lookup; amounts ex/inc tax','1 row per transaction line','Full+Incremental','Warehouse Team'),
 ('staging','purchase_line_src','dw','fact_purchases','Natural keys -> surrogate keys (product version by receive date); order & receive date_keys (role-playing date)','1 row per PO line','Full+Incremental','Warehouse Team'),
 ('staging','inventory_snapshot_src','dw','fact_inventory_snapshot','quantity_available & inventory_value computed; below-reorder flag','1 row per snapshot date/branch/product','Full+Incremental','Warehouse Team'),
 ('dw','fact_sales','dw','mv_sales_monthly_branch_category','Pre-aggregation month x branch x category (OLAP)','1 row per month/branch/category','Full refresh','Warehouse Team'),
 ('dw','fact_sales + fact_purchases + fact_inventory_snapshot','mart_finance','fact_branch_monthly_pnl','Monthly branch P&L: sales, COGS, gross profit, purchases, closing stock','1 row per month/branch','Full refresh','Finance'),
 ('dw','fact_inventory_snapshot','mart_inventory','fact_inventory_monthly_branch + fact_inventory_current_branch_category','Month-end stock position and latest-snapshot summary','1 row per month/branch(/category)','Full refresh','Supply Chain'),
 ('dw','fact_purchases','mart_purchasing','fact_purchases_monthly_supplier','Supplier spend by receive month','1 row per month/supplier','Full refresh','Procurement'),
 ('dw','fact_sales','mart_sales','fact_sales_daily_branch + fact_sales_monthly_category','Daily branch totals; monthly category profitability','1 row per day/branch, month/category','Full refresh','Retail Operations')
ON CONFLICT (source_schema, source_table, target_schema, target_table) DO NOTHING;

-- Curated dictionary for the core warehouse objects (PII flagged).
INSERT INTO meta.data_dictionary
    (schema_name, table_name, column_name, data_type, description, is_key, is_pii) VALUES
 ('dw','dim_date','date_key','int','Smart key YYYYMMDD; PK; role-playing dimension (sale/order/receive/snapshot)',TRUE,FALSE),
 ('dw','dim_date','full_date','date','Calendar date',FALSE,FALSE),
 ('dw','dim_date','fiscal_year_label','varchar(9)','Fiscal year (Jul-Jun), e.g. FY2025/26',FALSE,FALSE),
 ('dw','dim_branch','branch_key','bigint','Surrogate key; -1 = Unknown',TRUE,FALSE),
 ('dw','dim_branch','branch_id','varchar(10)','Natural key BR001..BR006 (6 branches)',TRUE,FALSE),
 ('dw','dim_product','product_key','bigint','Surrogate key per SCD2 version',TRUE,FALSE),
 ('dw','dim_product','product_sku','varchar(20)','Natural key; repeats across SCD2 versions',TRUE,FALSE),
 ('dw','dim_product','effective_from / effective_to','date','SCD2 validity window for price/cost version',FALSE,FALSE),
 ('dw','dim_customer','customer_key','bigint','Surrogate key; -1 = walk-in',TRUE,FALSE),
 ('dw','dim_customer','segment / previous_segment','varchar(30)','SCD3: current segment and one previous segment',FALSE,FALSE),
 ('dw','dim_customer','phone / email','varchar','Customer contact details',FALSE,TRUE),
 ('dw','dim_employee','full_name / phone / email','varchar','Employee identity and contacts',FALSE,TRUE),
 ('dw','dim_employee','manager_key','bigint','Parent-child hierarchy: this employee''s manager',TRUE,FALSE),
 ('dw','dim_sales_junk','junk_key','bigint','Surrogate key for bundled transaction flags/bands',TRUE,FALSE),
 ('dw','fact_sales','transaction_id / line_no','varchar/int','Degenerate dimension + grain (unique)',TRUE,FALSE),
 ('dw','fact_sales','quantity_sold','int','Signed quantity (negative for returns)',FALSE,FALSE),
 ('dw','fact_sales','sales_ex_tax / sales_inc_tax','numeric(16,2)','Revenue after discount ex-VAT / inc-VAT (UGX)',FALSE,FALSE),
 ('dw','fact_sales','profit_amount / margin_pct','numeric','Ex-tax profit and margin % frozen at sale time',FALSE,FALSE),
 ('dw','fact_sales','is_return / return_reason','bool/varchar','Return flag and reason (also in junk dimension bands)',FALSE,FALSE),
 ('dw','fact_purchases','order_date_key / receive_date_key','int','Role-playing date keys (same dim_date twice)',TRUE,FALSE),
 ('dw','fact_inventory_snapshot','inventory_value','numeric(16,2)','quantity_on_hand x unit_cost at snapshot date',FALSE,FALSE),
 ('meta','etl_run_log','procedure_name / status / rows_affected','varchar/bigint','ETL execution audit trail',FALSE,FALSE)
ON CONFLICT (schema_name, table_name, column_name) DO NOTHING;

CREATE OR REPLACE VIEW meta.vw_table_catalog AS
SELECT table_schema, table_name, table_type
FROM information_schema.tables
WHERE table_schema IN ('dw','staging','etl','meta','mart_sales','mart_inventory','mart_purchasing','mart_finance')
ORDER BY 1, 2;

CREATE OR REPLACE VIEW meta.vw_column_catalog AS
SELECT table_schema, table_name, column_name, data_type, is_nullable
FROM information_schema.columns
WHERE table_schema IN ('dw','staging','meta','mart_sales','mart_inventory','mart_purchasing','mart_finance')
ORDER BY 1, 2, ordinal_position;

CREATE OR REPLACE VIEW meta.vw_etl_run_history AS
SELECT run_id, procedure_name, started_at, finished_at, status, rows_affected, message
FROM meta.etl_run_log
ORDER BY run_id DESC;

CREATE OR REPLACE VIEW meta.vw_data_lineage AS
SELECT source_schema || '.' || source_table AS source_object,
       target_schema || '.' || target_table AS target_object,
       transformation, grain, refresh_type, owner
FROM meta.data_lineage
ORDER BY target_object, source_object;
