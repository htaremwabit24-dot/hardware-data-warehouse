// POST /api/refresh  Header: x-refresh-secret: $REFRESH_SECRET
// Rebuilds the OLAP materialized view and all dependent data marts.
// Intended for Vercel Cron (see README) or manual operator calls.
// Disabled (401) unless REFRESH_SECRET is set AND matches exactly.
const { query } = require('./_db');

module.exports = async (req, res) => {
  res.setHeader('Content-Type', 'application/json');
  if (req.method !== 'POST') {
    return res.status(405).json({ ok: false, error: 'POST required' });
  }
  const expected = process.env.REFRESH_SECRET;
  const provided = req.headers && req.headers['x-refresh-secret'];
  if (!expected || !provided || provided !== expected) {
    return res.status(401).json({ ok: false, error: 'Unauthorized' });
  }
  try {
    await query('CALL etl.refresh_olap_mv()');
    await query('CALL etl.refresh_data_marts()');
    res.status(200).json({ ok: true, refreshed: ['dw.mv_sales_monthly_branch_category', 'all data marts'] });
  } catch (err) {
    res.status(502).json({ ok: false, error: 'Refresh failed: ' + err.message });
  }
};
