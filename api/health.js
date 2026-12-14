// GET /api/health -> warehouse liveness + headline counts
const { query } = require('./_db');

module.exports = async (req, res) => {
  res.setHeader('Content-Type', 'application/json');
  res.setHeader('Cache-Control', 'public, s-maxage=30, stale-while-revalidate=60');
  try {
    const { rows } = await query(`
      SELECT
        (SELECT count(*) FROM dw.dim_branch WHERE branch_id <> 'UNKNOWN') AS branches,
        (SELECT count(*) FROM dw.fact_sales) AS sales_lines,
        (SELECT count(*) FROM dw.fact_purchases) AS purchase_lines,
        (SELECT count(*) FROM dw.fact_inventory_snapshot) AS inventory_snapshots,
        (SELECT min(full_date) FROM dw.dim_date) AS first_date,
        (SELECT max(full_date) FROM dw.dim_date) AS last_date
    `);
    const r = rows[0];
    res.status(200).json({
      ok: true,
      service: 'hardware-data-warehouse',
      checked_at: new Date().toISOString(),
      branches: Number(r.branches),
      sales_lines: Number(r.sales_lines),
      purchase_lines: Number(r.purchase_lines),
      inventory_snapshots: Number(r.inventory_snapshots),
      first_date: r.first_date,
      last_date: r.last_date,
    });
  } catch (err) {
    const missing = err.code === 'NO_DATABASE_URL';
    res.status(missing ? 500 : 502).json({
      ok: false,
      error: missing
        ? 'DATABASE_URL is not configured. Set it in Vercel > Settings > Environment Variables (see README).'
        : 'Database unreachable: ' + err.message,
    });
  }
};
