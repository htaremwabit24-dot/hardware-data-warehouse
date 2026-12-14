# Warehouse ERD & Data Flow

## Source-to-warehouse flow

```mermaid
flowchart LR
    POS["POS tills<br/>(sales_line_src)"] --> STG["staging schema<br/>(raw extracts + reference data)"]
    ERP["ERP / stock<br/>(purchase_line_src,<br/>inventory_snapshot_src)"] --> STG
    CRM["CRM / HR / catalogue<br/>(customer, employee,<br/>product + price history)"] --> STG
    STG --> ETL["ETL procedures<br/>etl.run_full_load()<br/>SCD1/2/3, junk, hierarchy"]
    ETL --> DW["dw star schema<br/>conformed dims + 3 facts"]
    DW --> OLAP["OLAP MV<br/>mv_sales_monthly_branch_<br/>category"]
    DW --> M1["mart_sales"]
    DW --> M2["mart_inventory"]
    DW --> M3["mart_purchasing"]
    DW --> M4["mart_finance"]
    DW --> BI["BI queries<br/>sql/08_bi_queries.sql"]
    OLAP --> WEB["Vercel dashboard<br/>index.html + api/olap"]
    M1 --> WEB
    M4 --> WEB
    ETL --> META["meta schema<br/>run log, lineage,<br/>dictionary, DQ results"]
```

## Star schema (core)

```mermaid
erDiagram
    dim_date {
        int date_key PK "YYYYMMDD smart key"
        date full_date
        varchar month_name
        int calendar_year
        varchar fiscal_year_label
    }
    dim_branch {
        bigint branch_key PK
        varchar branch_id UK "BR001..BR006"
        varchar branch_name
        varchar region
    }
    dim_product {
        bigint product_key PK "per SCD2 version"
        varchar product_sku "repeats per version"
        varchar category
        numeric current_list_price
        date effective_from
        date effective_to
        boolean is_current
    }
    dim_customer {
        bigint customer_key PK
        varchar customer_id UK
        varchar customer_type
        varchar segment "SCD3 current"
        varchar previous_segment "SCD3 prior"
    }
    dim_supplier {
        bigint supplier_key PK
        varchar supplier_id UK
        varchar supplier_name
    }
    dim_employee {
        bigint employee_key PK
        varchar employee_id UK
        varchar role
        bigint manager_key FK "hierarchy"
        bigint branch_key FK "home branch"
    }
    dim_payment_method {
        bigint payment_key PK
        varchar payment_code UK
    }
    dim_sales_channel {
        bigint channel_key PK
        varchar channel_code UK
    }
    dim_sales_junk {
        bigint junk_key PK
        boolean is_return
        varchar discount_band
        varchar payment_code
        varchar channel_code
        varchar quantity_band
    }
    fact_sales {
        bigint sales_key PK
        varchar transaction_id "degenerate dim"
        int line_no
        int quantity_sold "signed, returns negative"
        numeric sales_inc_tax
        numeric profit_amount
        boolean is_return
    }
    fact_purchases {
        bigint purchase_key PK
        varchar purchase_order_id "degenerate dim"
        int order_date_key "role-playing date"
        int receive_date_key "role-playing date"
        int quantity_purchased
        numeric total_cost_inc_tax
    }
    fact_inventory_snapshot {
        bigint snapshot_key PK
        int quantity_on_hand
        numeric inventory_value
        boolean is_below_reorder
    }

    dim_date ||--o{ fact_sales : date_key
    dim_branch ||--o{ fact_sales : branch_key
    dim_product ||--o{ fact_sales : product_key
    dim_customer ||--o{ fact_sales : customer_key
    dim_employee ||--o{ fact_sales : employee_key
    dim_payment_method ||--o{ fact_sales : payment_key
    dim_sales_channel ||--o{ fact_sales : channel_key
    dim_sales_junk ||--o{ fact_sales : junk_key
    dim_date ||--o{ fact_purchases : order_date_key
    dim_date ||--o{ fact_purchases : receive_date_key
    dim_branch ||--o{ fact_purchases : branch_key
    dim_product ||--o{ fact_purchases : product_key
    dim_supplier ||--o{ fact_purchases : supplier_key
    dim_employee ||--o{ fact_purchases : employee_key
    dim_date ||--o{ fact_inventory_snapshot : date_key
    dim_branch ||--o{ fact_inventory_snapshot : branch_key
    dim_product ||--o{ fact_inventory_snapshot : product_key
    dim_branch ||--o{ dim_employee : home_branch
    dim_employee ||--o{ dim_employee : reports_to
```

Dimension-type map: conformed (`dim_date`, `dim_branch`, ... shared by all
facts/marts) · SCD1 (branch/supplier/payment/channel/employee) · SCD2
(`dim_product` versions) · SCD3 (`dim_customer.segment`) · junk
(`dim_sales_junk`) · degenerate (`transaction_id`, `purchase_order_id`) ·
role-playing (`dim_date` x3 roles) · parent-child (`dim_employee.manager_key`).

Data marts (`mart_sales`, `mart_inventory`, `mart_purchasing`, `mart_finance`)
are dependent marts: aggregate tables keyed to the same conformed
`dw.dim_*` surrogate keys, so every mart reconciles with the core warehouse.

## Deployment topology (GitHub → Vercel → Neon)

```mermaid
flowchart LR
    DEV["Developer<br/>git push main"] --> GH["GitHub repo<br/>htaremwabit24-dot/<br/>hardware-data-warehouse"]
    GH -->|auto-deploy on push| VC["Vercel project<br/>index.html (static)<br/>api/*.js (functions, 60s)"]
    VC -->|"DATABASE_URL<br/>(pooled, sslmode=require)"| NEON[("Neon PostgreSQL<br/>hardware_dw: dw / staging /<br/>etl / meta / marts")]
    MIG["npm run migrate<br/>(local, one-off load)"] -->|"DIRECT_URL (unpooled)"| NEON
    NEON --> VC
    VC --> USER["Browser dashboard"]
```

Vercel hosts functions only — the database stays in Neon. Local `npm run migrate`
(`scripts/migrate.mjs`) loads the warehouse once via the direct connection;
the deployed functions then read through the pooled connection. Full steps:
`docs/VERCEL_DEPLOYMENT.md`; endpoints: `docs/API.md`.
