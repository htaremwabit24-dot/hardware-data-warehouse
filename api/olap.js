// GET /api/olap?action=<name>[&year=2025&branch=BR001]
// Allowlisted OLAP actions over the warehouse views/marts. All user input
// is validated against strict allowlists/regexes and bound as parameters;
// no SQL is ever built from raw request text.
const { query } = require('./_db');

// Shared branch selector for the per-branch product-preference actions:
// BR001..BR006 or ALL (default), validated exactly like monthlyBranch.
function branchParam(q) {
  return /^BR00[1-6]$/.test((q && q.branch) || '') ? q.branch : 'ALL';
}

// Per-branch product aggregates (units sold is the "preference" measure:
// returns are signed negative rows, so SUM(quantity_sold) is net units).
const BRANCH_PRODUCT_AGG = `
  SELECT b.branch_id, b.branch_name, p.product_sku, p.product_name, p.category,
         COUNT(*) AS sales_lines,
         SUM(f.quantity_sold) AS net_quantity,
         SUM(f.sales_inc_tax) AS sales_inc_tax,
         SUM(f.profit_amount) AS profit_amount
  FROM dw.fact_sales f
  JOIN dw.dim_branch b USING (branch_key)
  JOIN dw.dim_product p USING (product_key)
  WHERE p.product_sku <> 'UNKNOWN' AND b.branch_id <> 'UNKNOWN'
    AND ($1 = 'ALL' OR b.branch_id = $1)
  GROUP BY 1, 2, 3, 4, 5`;

const ACTIONS = {
  branchSummary: {
    sql: `SELECT branch_id, branch_name, city, region, transactions,
                 sales_inc_tax, profit_amount, margin_pct, revenue_share_pct, revenue_rank
          FROM dw.vw_branch_performance_summary ORDER BY revenue_rank`,
  },
  yearlyTrend: {
    sql: `SELECT d.calendar_year,
                 COUNT(DISTINCT f.transaction_id) AS transactions,
                 SUM(f.sales_inc_tax) AS revenue_inc_tax,
                 SUM(f.profit_amount) AS profit_amount
          FROM dw.fact_sales f JOIN dw.dim_date d USING (date_key)
          GROUP BY 1 ORDER BY 1`,
  },
  yearlyBranchTrend: {
    // Sales trend compared across years AND branches: one row per
    // year x branch (60 rows) with YoY growth and within-year / within-branch
    // revenue shares. Powers the multi-line year chart, branch/year pies
    // and the year x branch pivot table on the dashboard.
    sql: `WITH agg AS (
            SELECT d.calendar_year, b.branch_id, b.branch_name,
                   COUNT(DISTINCT f.transaction_id) AS transactions,
                   SUM(f.sales_inc_tax) AS revenue_inc_tax,
                   SUM(f.profit_amount) AS profit_amount,
                   SUM(f.quantity_sold) AS net_quantity
            FROM dw.fact_sales f
            JOIN dw.dim_date d USING (date_key)
            JOIN dw.dim_branch b USING (branch_key)
            WHERE b.branch_id <> 'UNKNOWN'
            GROUP BY 1, 2, 3),
          with_prev AS (
            SELECT *, LAG(revenue_inc_tax) OVER (PARTITION BY branch_id ORDER BY calendar_year) AS prev_revenue
            FROM agg)
          SELECT calendar_year, branch_id, branch_name, transactions,
                 revenue_inc_tax, profit_amount, net_quantity,
                 round((revenue_inc_tax - prev_revenue) * 100.0 / NULLIF(prev_revenue, 0), 2) AS yoy_growth_pct,
                 round(revenue_inc_tax * 100.0 / NULLIF(SUM(revenue_inc_tax) OVER (PARTITION BY calendar_year), 0), 2) AS share_of_year_pct,
                 round(revenue_inc_tax * 100.0 / NULLIF(SUM(revenue_inc_tax) OVER (PARTITION BY branch_id), 0), 2) AS share_of_branch_10yr_pct
          FROM with_prev ORDER BY calendar_year, branch_id`,
  },
  monthlyBranchCompare: {
    // Monthly revenue for every branch in one year (72 rows), for the
    // month-by-month comparison lines. Year validated like monthlyBranch.
    sql: `SELECT d.calendar_year, d.month_number, d.month_name,
                 b.branch_id, b.branch_name,
                 COUNT(DISTINCT f.transaction_id) AS transactions,
                 SUM(f.sales_inc_tax) AS revenue_inc_tax,
                 SUM(f.profit_amount) AS profit_amount
          FROM dw.fact_sales f
          JOIN dw.dim_date d USING (date_key)
          JOIN dw.dim_branch b USING (branch_key)
          WHERE d.calendar_year = $1 AND b.branch_id <> 'UNKNOWN'
          GROUP BY 1, 2, 3, 4, 5
          ORDER BY d.month_number, b.branch_id`,
    params: (q) => [/^20(1[6-9]|2[0-5])$/.test((q && q.year) || '') ? Number(q.year) : 2025],
  },
  categoryYearlyTrend: {
    // Revenue/units/transactions per category per year (80 rows), for the
    // category comparison line chart on the dashboard.
    sql: `SELECT d.calendar_year, p.category,
                 COUNT(DISTINCT f.transaction_id) AS transactions,
                 SUM(f.quantity_sold) AS net_quantity,
                 SUM(f.sales_inc_tax) AS revenue_inc_tax,
                 SUM(f.profit_amount) AS profit_amount
          FROM dw.fact_sales f
          JOIN dw.dim_date d USING (date_key)
          JOIN dw.dim_product p USING (product_key)
          WHERE p.category <> 'UNKNOWN'
          GROUP BY 1, 2 ORDER BY 1, 2`,
  },
  productMonthlySales: {
    // Monthly units/revenue lines for the 5 most-bought and 5 least-bought
    // products in the selected year (and branch, or ALL branches): shows
    // which products spike in certain months and which barely sell.
    // Params: $1 year (2016-2025, default 2025), $2 branch BR001..BR006|ALL.
    sql: `WITH monthly AS (
            SELECT d.month_number, d.month_name, p.product_sku,
                   MAX(p.product_name) AS product_name,
                   MAX(p.category) AS category,
                   SUM(f.quantity_sold) AS net_quantity,
                   SUM(f.sales_inc_tax) AS revenue_inc_tax
            FROM dw.fact_sales f
            JOIN dw.dim_date d USING (date_key)
            JOIN dw.dim_product p USING (product_key)
            JOIN dw.dim_branch b USING (branch_key)
            WHERE d.calendar_year = $1 AND p.product_sku <> 'UNKNOWN'
              AND b.branch_id <> 'UNKNOWN' AND ($2 = 'ALL' OR b.branch_id = $2)
            GROUP BY 1, 2, 3),
          annual AS (
            SELECT product_sku, MAX(product_name) AS product_name,
                   MAX(category) AS category,
                   SUM(net_quantity) AS annual_units,
                   SUM(revenue_inc_tax) AS annual_revenue
            FROM monthly GROUP BY 1),
          ranked AS (
            SELECT *, ROW_NUMBER() OVER (ORDER BY annual_units DESC, annual_revenue DESC) AS top_rank,
                   ROW_NUMBER() OVER (ORDER BY annual_units ASC, annual_revenue ASC) AS bottom_rank
            FROM annual)
          SELECT m.month_number, m.month_name, m.product_sku, m.product_name, m.category,
                 CASE WHEN r.top_rank <= 5 THEN 'top' ELSE 'bottom' END AS product_group,
                 r.annual_units, r.annual_revenue, m.net_quantity, m.revenue_inc_tax
          FROM monthly m JOIN ranked r USING (product_sku)
          WHERE r.top_rank <= 5 OR r.bottom_rank <= 5
          ORDER BY product_group DESC, r.annual_units DESC, m.month_number`,
    params: (q) => [
      /^20(1[6-9]|2[0-5])$/.test((q && q.year) || '') ? Number(q.year) : 2025,
      branchParam(q),
    ],
  },
  category: {
    sql: `SELECT category, sales_inc_tax, profit_amount, margin_pct
          FROM dw.vw_category_profitability ORDER BY sales_inc_tax DESC`,
  },
  topProducts: {
    sql: `SELECT product_sku, product_name, category, sales_inc_tax, profit_amount, margin_pct
          FROM dw.vw_top_products ORDER BY profit_amount DESC LIMIT 10`,
  },
  rollup: {
    // OLAP roll-up: year -> region -> branch with subtotals
    sql: `SELECT COALESCE(d.calendar_year::text, 'All years') AS year_label,
                 COALESCE(b.region, 'All regions') AS region,
                 COALESCE(b.branch_name, 'All branches') AS branch_name,
                 SUM(f.sales_inc_tax) AS revenue_inc_tax
          FROM dw.fact_sales f
          JOIN dw.dim_date d USING (date_key)
          JOIN dw.dim_branch b USING (branch_key)
          GROUP BY ROLLUP (d.calendar_year, b.region, b.branch_name)
          ORDER BY GROUPING(d.calendar_year), d.calendar_year,
                   GROUPING(b.region), b.region, branch_name
          LIMIT 500`,
  },
  monthlyBranch: {
    // OLAP slice against the pre-aggregated cube materialized view.
    // year: 2016-2025, branch: BR001..BR006 or ALL
    sql: `SELECT calendar_year, month_number, month_name, branch_id, branch_name,
                 transactions, sales_inc_tax, profit_amount
          FROM dw.mv_sales_monthly_branch_category
          WHERE calendar_year = $1 AND ($2 = 'ALL' OR branch_id = $2)
          ORDER BY branch_id, month_number`,
    params: (q) => {
      const year = /^20(1[6-9]|2[0-5])$/.test(q.year || '') ? Number(q.year) : 2025;
      const branch = /^BR00[1-6]$/.test(q.branch || '') ? q.branch : 'ALL';
      return [year, branch];
    },
  },
  branchTopProducts: {
    // Most-bought products per branch: top 5 by net units, with each
    // product's share of that branch's total units (for pie charts).
    sql: `WITH agg AS (${BRANCH_PRODUCT_AGG}),
          ranked AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY branch_id ORDER BY net_quantity DESC, sales_inc_tax DESC) AS qty_rank,
                   round(net_quantity * 100.0 / NULLIF(SUM(net_quantity) OVER (PARTITION BY branch_id), 0), 2) AS qty_share_pct
            FROM agg)
          SELECT branch_id, branch_name, qty_rank, product_sku, product_name, category,
                 sales_lines, net_quantity, sales_inc_tax, profit_amount, qty_share_pct
          FROM ranked WHERE qty_rank <= 5
          ORDER BY branch_id, qty_rank`,
    params: (q) => [branchParam(q)],
  },
  branchProducts: {
    // Every product sold in the selected branch, ranked by net units.
    sql: `SELECT branch_id, branch_name, product_sku, product_name, category,
                 sales_lines, net_quantity, sales_inc_tax, profit_amount
          FROM (${BRANCH_PRODUCT_AGG}) products
          WHERE sales_lines > 0
          ORDER BY net_quantity DESC, sales_inc_tax DESC, product_name`,
    params: (q) => [branchParam(q)],
  },
  branchDailyTrend: {
    // Return every calendar day in the year, including no-sale days as zero.
    sql: `WITH daily_sales AS (
            SELECT d.full_date, SUM(f.sales_inc_tax) AS sales_inc_tax,
                   COUNT(DISTINCT f.transaction_id) AS transactions
            FROM dw.fact_sales f
            JOIN dw.dim_date d USING (date_key)
            JOIN dw.dim_branch b USING (branch_key)
            WHERE b.branch_id = $2 AND d.calendar_year = $1
            GROUP BY d.full_date
          )
          SELECT to_char(d.full_date, 'YYYY-MM-DD') AS sales_date,
                 COALESCE(s.sales_inc_tax, 0) AS sales_inc_tax,
                 COALESCE(s.transactions, 0) AS transactions
          FROM dw.dim_date d
          LEFT JOIN daily_sales s USING (full_date)
          WHERE d.calendar_year = $1
          ORDER BY d.full_date`,
    params: (q) => [
      /^20(1[6-9]|2[0-5])$/.test(q.year || '') ? Number(q.year) : 2025,
      /^BR00[1-6]$/.test(q.branch || '') ? q.branch : 'BR001',
    ],
  },
  branchLeastProducts: {
    // Least-bought products per branch: bottom 5 by net units among
    // products that have sold at least once in that branch.
    sql: `WITH agg AS (${BRANCH_PRODUCT_AGG}),
          ranked AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY branch_id ORDER BY net_quantity ASC, sales_lines ASC) AS qty_rank,
                   round(net_quantity * 100.0 / NULLIF(SUM(net_quantity) OVER (PARTITION BY branch_id), 0), 2) AS qty_share_pct
            FROM agg)
          SELECT branch_id, branch_name, qty_rank, product_sku, product_name, category,
                 sales_lines, net_quantity, sales_inc_tax, profit_amount, qty_share_pct
          FROM ranked WHERE qty_rank <= 5
          ORDER BY branch_id, net_quantity ASC`,
    params: (q) => [branchParam(q)],
  },
  branchCategoryShare: {
    // Category revenue share within each branch (for per-branch pie charts).
    sql: `WITH agg AS (
            SELECT b.branch_id, b.branch_name, p.category,
                   SUM(f.sales_inc_tax) AS sales_inc_tax,
                   SUM(f.profit_amount) AS profit_amount,
                   SUM(f.quantity_sold) AS net_quantity
            FROM dw.fact_sales f
            JOIN dw.dim_branch b USING (branch_key)
            JOIN dw.dim_product p USING (product_key)
            WHERE b.branch_id <> 'UNKNOWN' AND ($1 = 'ALL' OR b.branch_id = $1)
            GROUP BY 1, 2, 3)
          SELECT branch_id, branch_name, category, sales_inc_tax, profit_amount, net_quantity,
                 round(sales_inc_tax * 100.0 / NULLIF(SUM(sales_inc_tax) OVER (PARTITION BY branch_id), 0), 2) AS revenue_share_pct
          FROM agg ORDER BY branch_id, sales_inc_tax DESC`,
    params: (q) => [branchParam(q)],
  },
  monthlyCategory: {
    // Roll-up of the OLAP cube slice: year x category totals from the MV.
    sql: `SELECT calendar_year, category, SUM(sales_lines) AS sales_lines,
                 SUM(transactions) AS transactions, SUM(net_quantity) AS net_quantity,
                 SUM(sales_ex_tax) AS sales_ex_tax, SUM(sales_inc_tax) AS sales_inc_tax,
                 SUM(profit_amount) AS profit_amount
          FROM dw.mv_sales_monthly_branch_category
          GROUP BY 1, 2 ORDER BY 1, sales_inc_tax DESC`,
  },
  paymentChannelMix: {
    sql: `SELECT payment_name, channel_name, transactions,
                 sales_inc_tax, share_pct
          FROM dw.vw_payment_channel_mix ORDER BY sales_inc_tax DESC`,
  },
  customerSegments: {
    sql: `SELECT customer_type, segment, loyalty_member, customers,
                 transactions, sales_lines, sales_inc_tax, avg_basket_inc_tax
          FROM dw.vw_customer_segment_summary ORDER BY sales_inc_tax DESC`,
  },
  supplierPerformance: {
    sql: `SELECT supplier_id, supplier_name, city, country, payment_terms_days,
                 supplier_rating, purchase_lines, purchase_orders,
                 branches_supplied, units_purchased, spend_inc_tax,
                 avg_unit_cost, last_received_date
          FROM dw.vw_supplier_performance ORDER BY spend_inc_tax DESC`,
  },
  inventoryProblems: {
    sql: `SELECT branch_name, product_sku, product_name, category,
                 quantity_on_hand, reorder_level, inventory_value, stock_status
          FROM dw.vw_inventory_current
          WHERE stock_status <> 'OK'
          ORDER BY inventory_value DESC LIMIT 100`,
  },
  metadata: {
    sql: `SELECT procedure_name, status, rows_affected, started_at, finished_at
          FROM meta.vw_etl_run_history LIMIT 10`,
  },
  warehouseCatalog: {
    sql: `SELECT n.nspname AS schema_name, c.relname AS object_name,
                 CASE c.relkind
                   WHEN 'r' THEN 'table'
                   WHEN 'p' THEN 'partitioned table'
                   WHEN 'v' THEN 'view'
                   WHEN 'm' THEN 'materialized view'
                 END AS object_type
          FROM pg_catalog.pg_class c
          JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
          WHERE n.nspname IN ('dw', 'meta', 'mart_sales', 'mart_inventory',
                              'mart_purchasing', 'mart_finance')
            AND c.relkind IN ('r', 'p', 'v', 'm')
          ORDER BY n.nspname, c.relname`,
  },
};

module.exports = async (req, res) => {
  res.setHeader('Content-Type', 'application/json');
  if (req.method && req.method !== 'GET') {
    return res.status(405).json({ ok: false, error: 'GET required' });
  }
  res.setHeader('Cache-Control', 'public, s-maxage=60, stale-while-revalidate=120');
  const action = (req.query && req.query.action) || 'branchSummary';
  const spec = ACTIONS[action];
  if (!spec) {
    return res.status(400).json({
      ok: false,
      error: 'Unknown action. Valid actions: ' + Object.keys(ACTIONS).join(', '),
    });
  }
  try {
    const params = spec.params ? spec.params(req.query || {}) : [];
    const { rows } = await query(spec.sql, params);
    res.status(200).json({ ok: true, action, rows });
  } catch (err) {
    const missing = err.code === 'NO_DATABASE_URL';
    res.status(missing ? 500 : 502).json({
      ok: false,
      error: missing
        ? 'DATABASE_URL is not configured. Set it in Vercel > Settings > Environment Variables (see README).'
        : 'Query failed: ' + err.message,
    });
  }
};
